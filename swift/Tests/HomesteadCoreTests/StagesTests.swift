import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

struct StagesTests {
    private let region = CostData.region(id: "us-national")

    private func farm() -> (ProjectModel, Variant.ID) {
        let model = ProjectModel(document: PlanTemplate.farm.document(named: ""))
        model.updateStructuredInputs { $0.infrastructure += ["pool", "solar", "garage"] }
        return (model, model.generateVariant(mode: .productionMax, seed: 3))
    }

    /// The parts cost what the whole does, whatever the owner says of prices.
    @Test func stagesAddUpToTheBill() throws {
        let (model, id) = farm()
        func check() throws {
            let whole = try #require(model.costEstimate(for: id, region: region)).constructionTotalUsd
            let parts = model.stages(for: id, region: region).reduce(0) { $0 + $1.costUsd }
            #expect(abs(whole - parts) < 1, "\(whole) and \(parts)")
        }
        try check()
        model.setPrice(Money(90_000), for: "house"); model.setPrice(Money(4_000), for: Stages.fenceKey); model.setPrice(Money(700), for: Stages.pathsKey); model.setPrice(Money(3_000), for: Stages.servicesKey)
        try check()
        let house = try #require(model.variant(id)?.objects.first { $0.typeId == "house" })
        model.setExisting(true, house.id, in: id)
        try check()
        #expect(!model.stages(for: id, region: region).flatMap(\.items).contains { $0.id == house.id })
    }

    @Test func ownPricesReplaceTheTablesAndGoAway() throws {
        let (model, id) = farm(), before = try #require(model.costEstimate(for: id, region: region))
        model.setPrice(Money(82_000, .rub), for: "house"); model.setLandPrice(perM2: Money(50))
        let after = try #require(model.costEstimate(for: id, region: region))
        #expect(model.stages(for: id, region: region).flatMap(\.items).first { $0.key == "house" }?.costUsd == 1_000)
        #expect(after.landCostUsd == after.landAreaM2 * 50)
        #expect(after.constructionTotalUsd < before.constructionTotalUsd - 50_000)
        let read = try PlanDocumentCodec.decode(PlanDocumentCodec.encode(model.document))
        #expect(read.prices == model.document.prices)
        model.setPrice(nil, for: "house"); model.setLandPrice(perM2: nil)
        #expect(model.document.prices == nil)
        #expect(try #require(model.costEstimate(for: id, region: region)) == before)
    }

    @Test func moneyComesInYearByYear() {
        func stage(_ kind: BuildStage.Kind, _ usd: Double) -> BuildStage { BuildStage(kind: kind, items: [.init(id: "a", key: "a", label: "a", costUsd: usd, isOwnPrice: false, isObject: true)]) }
        let stages = [stage(.ground, 10), stage(.house, 100), stage(.garden, 5)]
        let years = Stages.years(of: stages, on: Budget(saved: Money(20), yearly: Money(30)))
        #expect(years[.ground] == 0 && years[.house] == 3 && years[.garden] == 4)
        #expect(Stages.years(of: stages, on: Budget(saved: Money(20)))[.house] == .some(nil))
    }

    /// Part way through, nothing hangs on what is not there yet.
    @Test(arguments: BuildStage.Kind.allCases) func halfBuiltPlansHoldTogether(_ kind: BuildStage.Kind) throws {
        let (model, id) = farm(), variant = try #require(model.variant(id)), plot = model.document.plot
        let whole = ViewerPlan(plot: plot, variant: variant), part = ViewerPlan(plot: plot, variant: variant, standing: model.standing(after: kind, in: id))
        let ids = Set(part.objects.map(\.id))
        #expect(part.gate == whole.gate)
        for object in part.objects {
            #expect(object.roofOf.map(ids.contains) ?? true)
            let same = try #require(whole.objects.first { $0.id == object.id })
            #expect(same.x == object.x && same.front == object.front)
        }
        // Every path sets off from where it did, off something that is there,
        // and leads to something that is there or to another path.
        func touches(_ point: Point, _ path: ViewerPlan.Path) -> Bool {
            zip(path.points, path.points.dropFirst()).contains { distance(Polygon.project(point, onto: $0, $1), point) < 0.31 }
        }
        for path in part.paths {
            let start = try #require(path.points.first), end = try #require(path.points.last)
            let isRoot = !whole.paths.contains { $0.id != path.id && touches(start, $0) }
            #expect(isRoot || part.paths.contains { $0.id != path.id && touches(start, $0) }, "\(path.id) hangs in the air at \(kind)")
            let isFinished = path.points == whole.paths.first { $0.id == path.id }?.points
            #expect(isFinished || part.paths.contains { $0.id != path.id && $0.points.first.map { distance($0, end) < 0.31 } == true }, "\(path.id) leads nowhere at \(kind)")
        }
        if kind == .ground { #expect(!part.paths.contains { $0.id == "path-entrance" }) }
        if kind == .comfort { #expect(part.objects.count == whole.objects.count && part.paths.count == whole.paths.count && part.services.count == whole.services.count) }
    }

    @Test func theOwnerDecidesWhatComesFirst() throws {
        let (model, id) = farm(), pool = try #require(model.variant(id)?.objects.first { $0.typeId == "pool" })
        #expect(!model.standing(after: .ground, in: id).contains(pool.id))
        model.setStage(.ground, of: pool.id, in: id)
        #expect(model.standing(after: .ground, in: id).contains(pool.id))
        #expect(model.stages(for: id, region: region).first?.items.contains { $0.id == pool.id } == true)
    }

    @Test func treesTakeTheirTime() throws {
        let (model, id) = farm(), food = try #require(model.statistics(for: id)).food, years = Growth.coverage(food)
        #expect(zip(years, years.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 })
        #expect(years.first! < food.coverage && abs(years.last! - food.coverage) < 1e-9)
    }
}
