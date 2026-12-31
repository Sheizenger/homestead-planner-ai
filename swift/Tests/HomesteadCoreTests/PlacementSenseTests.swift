import Foundation
import Testing
@testable import HomesteadCore
@testable import HomesteadEngine

/// What anybody would say on seeing the plan: the greens by the kitchen, the
/// well above the goats, nothing planted in the shadow of the barn.
@MainActor struct PlacementSenseTests {
    private func thing(_ type: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> PlanObject {
        let category = ObjectLibrary[type]!.category
        return PlanObject(id: type, typeId: type, category: category, transform: Transform(x: x, y: y, width: w, height: h), label: type, layerId: category)
    }

    private func model(_ width: Double, _ height: Double, _ town: String, high: PlotEdge) -> ProjectModel {
        let model = ProjectModel(document: .blank(name: "", widthM: width, heightM: height)), place = Place.all.first { $0.name == town }!
        model.updateSite(place.site, climate: place.climate, rules: place.rules)
        model.updateElevation(PlotElevation(highEdge: high, dropM: 3))
        model.updateStructuredInputs {
            $0.householdSize = 4
            $0.crops = ["vegetable", "potato", "orchard", "berries", "greenhouse", "raised-beds"]
            $0.infrastructure = ["solar", "well", "septic", "garage", "rainwater-cistern", "banya", "woodshed", "cellar", "apiary", "workshop", "generator"]
            $0.animals = [.init(type: "poultry", count: 10), .init(type: "goats", count: 3)]
        }
        return model
    }

    @Test(arguments: [(50.0, 60.0, "Moscow", PlotEdge.east), (70, 90, "Berlin", .south), (90, 110, "Dallas", .east)])
    func aRoomyPlanIsLaidOutTheWayPeopleLive(_ width: Double, _ height: Double, _ town: String, _ high: PlotEdge) throws {
        let model = model(width, height, town, high: high)
        for mode in [PlanningMode.beautyBalanced, .productionMax] {
            let made = (1...6).map { Generate.variant(plot: model.document.plot, brief: model.document.brief, mode: mode, seed: $0) }
            let plan = try #require(Generate.best(of: made)), house = try #require(plan.objects.first { $0.typeId == "house" })
            func far(_ type: String) -> Double { plan.objects.first { $0.typeId == type }.map { Constraints.separation($0.transform, house.transform, .corrected) } ?? 0 }
            #expect(far("raised-beds") <= 24)
            #expect(far("vegetable-area") <= 33)
            #expect(far("banya") <= 38)
            #expect(far("cellar") <= 24)
            #expect(far("septic") >= 3)
            #expect(far("septic") <= 45)
            // Berries in Texas are the climate's fault and not the plan's.
            let wrong = plan.warnings.filter { $0.severity != .info && !$0.objectIds.isEmpty }.map(\.id)
            #expect(wrong.isEmpty, "\(town) \(mode)")
        }
    }

    @Test func aBedInTheShadeIsSaidToBeAndGivesLess() {
        let plot = Plot(boundary: PlotShape.rectangle(width: 60, height: 60))
        let barn = thing("barn", 30, 30, 14, 8), behind = thing("vegetable-area", 30, 23, 12, 5), before = thing("vegetable-area", 30, 37, 12, 5)
        func kilograms(_ bed: PlanObject) -> Double {
            Statistics.compute(objects: [barn, bed], paths: [], plot: plot, household: 4, climate: .temperate, soil: .loam).food.crops.first?.kilograms ?? 0
        }
        #expect(Warnings.shadeWarnings(plot: plot, objects: [barn, before]).isEmpty)
        #expect(Warnings.shadeWarnings(plot: plot, objects: [barn, behind]).map(\.severity) == [.caution])
        #expect(kilograms(behind) < kilograms(before) * 0.75)
        #expect(kilograms(behind) > kilograms(before) * 0.45)
        // South of the equator it is the other one.
        var south = plot
        south.site = Site(name: "South", latitude: -35, longitude: 0, freezing: 0)
        #expect(Warnings.shadeWarnings(plot: south, objects: [barn, behind]).isEmpty)
        #expect(!Warnings.shadeWarnings(plot: south, objects: [barn, before]).isEmpty)
    }

    @Test func theWellIsNotBelowWhatSoaksIn() {
        var plot = Plot(boundary: PlotShape.rectangle(width: 60, height: 60))
        let well = thing("well", 30, 40, 2, 2), septic = thing("septic", 30, 18, 4, 5), coop = thing("poultry-coop", 10, 35, 5, 4)
        #expect(Warnings.wellWarnings(plot: plot, objects: [well, septic, coop]).isEmpty)
        plot.elevation = PlotElevation(highEdge: .north, dropM: 4)
        #expect(Warnings.wellWarnings(plot: plot, objects: [well, septic, coop]).map(\.severity) == [.caution, .info])
        plot.elevation = PlotElevation(highEdge: .south, dropM: 4)
        #expect(Warnings.wellWarnings(plot: plot, objects: [well, septic, coop]).isEmpty)
    }

    /// The box the light sees, against the corners it is worked out from.
    @Test(arguments: [0.0, 30, 90, 135, 270]) func theShadowOfSomethingTurned(_ degrees: Double) {
        var plot = Plot(boundary: PlotShape.rectangle(width: 60, height: 60))
        plot.northAngleDeg = 25
        let sun = Shade.Sun(plot), it = Transform(x: 12, y: 31, width: 9, height: 4, rotationDeg: degrees)
        let exact = Rect(bounding: it.corners.map { Point(x: $0.x * sun.towards.y - $0.y * sun.towards.x, y: -($0.x * sun.towards.x + $0.y * sun.towards.y)) })!
        let seen = Shade.seen(it, sun)
        for (a, b) in [(exact.minX, seen.minX), (exact.maxX, seen.maxX), (exact.minY, seen.minY), (exact.maxY, seen.maxY)] { #expect(abs(a - b) < 1e-9) }
    }
}
