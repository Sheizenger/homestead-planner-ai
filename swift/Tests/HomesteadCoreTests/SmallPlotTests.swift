import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

/// The plots people really buy in the greatest number: six hundredths of a
/// hectare, twenty metres by thirty. Everything was placed largest first with
/// room to spare round it, so the beds came last and there was no garden.
struct SmallPlotTests {
    struct Dacha: CustomTestStringConvertible, Sendable {
        let width: Double, depth: Double, rules: RegulatoryRegion, floors: Int
        var testDescription: String { "\(Int(width * depth)) m², \(rules.rawValue), \(floors) floors" }
    }
    static let dachas: [Dacha] = [(20.0, 30.0), (25, 32), (25, 40), (30, 40)].flatMap { size in
        [RegulatoryRegion.generic, .ruSanPiN, .usGeneric].flatMap { rules in [1, 2].map { Dacha(width: size.0, depth: size.1, rules: rules, floors: $0) } }
    }

    private func model(_ given: Dacha) -> ProjectModel {
        let model = ProjectModel(document: .blank(name: "", widthM: given.width, heightM: given.depth))
        model.updateRegulatoryRegion(given.rules)
        model.updateStructuredInputs {
            $0.householdSize = 4; $0.houseFloors = given.floors
            $0.crops = ["vegetable", "berries", "greenhouse", "orchard"]
            $0.infrastructure = ["banya", "septic", "well"]
        }
        return model
    }

    private func plan(_ model: ProjectModel) -> Layout {
        Generate.best(of: (1...Generate.tries(for: model.document.plot)).map { Generate.variant(plot: model.document.plot, brief: model.document.brief, mode: .beautyBalanced, seed: $0) })!
    }

    @Test(arguments: dachas) func thereIsAGarden(_ given: Dacha) {
        let model = model(given), plan = plan(model)
        #expect(!plan.warnings.contains { $0.ruleId == "capacity-overflow" }, "something did not fit")
        #expect(!plan.warnings.contains { $0.severity == .critical })
        let beds = plan.objects.filter { $0.category == .foodAnnual || $0.category == .foodPerennial }.reduce(0) { $0 + $1.footprintAreaM2 }
        // A tenth of the plot at the very least, more where there is more.
        #expect(beds > given.width * given.depth * 0.1, "only \(Int(beds)) m² of beds")
    }

    /// Growing into free ground must not run into anything.
    @Test(arguments: dachas) func bedsSpreadOverNothing(_ given: Dacha) {
        let model = model(given), plan = plan(model), boundary = model.document.plot.boundary
        let standing = plan.objects.filter { !$0.isRoofMounted }
        for (i, a) in standing.enumerated() {
            #expect(Polygon.contains(a.transform, polygon: boundary), "\(a.typeId) is over the boundary")
            for b in standing.dropFirst(i + 1) { #expect(!a.transform.aabb.overlaps(b.transform.aabb, margin: 0.5), "\(a.typeId) and \(b.typeId)") }
        }
    }

    /// Nobody walks along the fence, or through it.
    @Test(arguments: dachas) func pathsKeepOffTheFence(_ given: Dacha) {
        let model = model(given), plan = plan(model), boundary = model.document.plot.boundary
        for path in plan.paths {
            // All but where it comes in from the road.
            for (a, b) in zip(path.points.dropFirst(), path.points.dropFirst(2)) {
                let middle = Point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                #expect(Polygon.contains(middle, polygon: boundary) && Polygon.distanceToBoundary(middle, polygon: boundary)! > path.widthM / 2 - 0.05, "\(path.id) at \(middle)")
            }
        }
    }

    /// Six hundredths of a hectare will not feed four, and nobody said it would.
    @Test func aSmallPlotIsNotAnError() {
        let plan = plan(model(Dacha(width: 20, depth: 30, rules: .ruSanPiN, floors: 1)))
        #expect(plan.warnings.first { $0.ruleId == "household-area-norm" }?.severity == .info)
    }

    @Test func aSecondStoreyGivesItsGroundToTheGarden() {
        // Over several plots: one plan is one throw of the dice.
        func beds(_ floors: Int) -> Double {
            [18.0, 20, 22, 24].reduce(0) { sum, width in
                sum + plan(model(Dacha(width: width, depth: 30, rules: .ruSanPiN, floors: floors))).objects.filter { $0.category == .foodAnnual || $0.category == .foodPerennial }.reduce(0) { $0 + $1.footprintAreaM2 }
            }
        }
        #expect(beds(2) > beds(1))
    }

    /// A roomy plot is planned as it was: nothing asked for comes out smaller.
    @Test func aRoomyPlotIsNotSqueezed() {
        let plan = plan(model(Dacha(width: 60, depth: 50, rules: .generic, floors: 1)))
        #expect(plan.objects.allSatisfy { $0.metadata["askedArea"] == nil })
    }
}

/// Six ares with everything on them: what a building code asks for is kept,
/// and what gives way is how near the hens are, which no arrangement of a plot
/// twenty metres wide can help.
@Test func sixAresKeepEveryLineOfTheCode() throws {
    let m = ProjectModel(document: .blank(name: "", widthM: 20, heightM: 30))
    m.updateRegulatoryRegion(.ruSanPiN)
    m.fillIn(from: "Дом, баня, теплица, грядки, скважина, септик, гараж, куры")
    let plot = m.document.plot, brief = m.document.brief
    let plan = try #require(Generate.best(of: (1...Generate.tries(for: plot)).map { Generate.variant(plot: plot, brief: brief, mode: .safetyFirst, seed: $0) }))
    #expect(plan.warnings.filter { Constraints.norms.contains($0.ruleId) }.map(\.ruleId) == [])
    #expect(!plan.warnings.contains { $0.severity == .critical })
}
