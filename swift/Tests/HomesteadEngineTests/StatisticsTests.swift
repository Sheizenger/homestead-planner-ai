import Foundation
import Testing
@testable import HomesteadEngine

struct StatisticsTests {
    private let plot = Plot(boundary: PlotShape.rectangle(width: 50, height: 40))

    private func object(_ type: String, _ w: Double, _ h: Double, x: Double = 20, y: Double = 20, _ metadata: [String: JSONValue] = [:]) -> PlanObject {
        let category = ObjectLibrary[type]!.category
        return PlanObject(id: "obj-\(type)", typeId: type, category: category, transform: Transform(x: x, y: y, width: w, height: h), label: type, layerId: category, metadata: metadata)
    }

    private func compute(_ objects: [PlanObject], paths: [PathEntity] = [], on plot: Plot? = nil, people: Int = 2, climate: ClimateZone = .temperate, soil: SoilType = .loam) -> PlanStatistics {
        Statistics.compute(objects: objects, paths: paths, plot: plot ?? self.plot, household: people, climate: climate, soil: soil)
    }

    /// Worked by hand: 100 m², nine tenths of it bed, 2.5 kg a metre.
    @Test func potatoesAddUp() {
        let food = compute([object("potato-area", 10, 10)]).food
        #expect(abs(food.crops[0].kilograms - 225) < 1e-9)
        #expect(abs(food.kilocalories - 225 * 650) < 1e-6)
        #expect(abs(food.neededKilocalories - 2 * 2_250 * 365) < 1e-6)
        #expect(abs(food.coverage - 146_250 / 1_642_500) < 1e-9)
    }

    @Test func soilAndClimateMoveTheHarvestOnlyOutdoors() {
        let field = [object("potato-area", 10, 10)], glass = [object("greenhouse", 6, 10)]
        let good = compute(field).food.kilocalories
        #expect(abs(compute(field, soil: .rocky).food.kilocalories / good - 0.6) < 1e-9)
        #expect((0.3...0.5).contains(compute(field, climate: .cold, soil: .rocky).food.kilocalories / good))
        #expect(compute(glass, soil: .rocky).food == compute(glass).food)
        #expect(compute(glass, climate: .cold).food.kilocalories > compute(glass).food.kilocalories * 0.8)
    }

    @Test func aHandfulOfHensAndGoats() {
        let hens = compute([object("poultry-coop", 4, 4, ["animalCount": .number(10)])]).food
        #expect(abs(hens.crops[0].kilograms - 140) < 1e-9)
        #expect(abs(hens.feedKilograms - 438) < 1e-9)
        let goats = compute([object("goat-paddock", 12, 12, ["animalCount": .number(4)])])
        #expect(abs(goats.food.crops[0].kilograms - 4 * 0.65 * 550) < 1e-9)
        // An empty paddock gives nothing and asks for nothing.
        let empty = compute([object("goat-paddock", 12, 12)])
        #expect(empty.food.crops.isEmpty && empty.labour.tasks.allSatisfy { $0.key == "grass" })
    }

    @Test func aRoofFullOfPanels() {
        let roof = compute([object("solar-array", 5, 4, ["roofMounted": .bool(true)])]).energy
        #expect(abs(roof.peakKilowatts - 20 * 0.21 * 0.95) < 1e-9)
        #expect(abs(roof.produced - roof.peakKilowatts * Weather.usual(for: .temperate).sunYear) < 1e-6)
        // On the ground half of it is the gap between the rows.
        #expect(compute([object("solar-array", 5, 4)]).energy.produced < roof.produced * 0.6)
        #expect(compute([object("house", 12, 9)], people: 4).energy.used == 3_800, "Stromspiegel 2025: four people in a house of their own")
    }

    /// Still water turns nothing, however wide it is.
    @Test func hydroNeedsAStream() {
        #expect(Statistics.hydroWatts(Waterfront(type: .lake, edge: .north, widthM: 30)) == 0)
        let river = Waterfront(type: .river, edge: .north, widthM: 10, flowSpeedMps: 2)
        #expect(abs(Statistics.hydroWatts(river) - 1_200) < 1e-9)
    }

    /// Every square metre of the plot is one thing, and only one.
    @Test func landAddsUpToThePlot() {
        for item in PathNetworkTests.cases {
            let land = compute(item.layout.objects, paths: item.layout.paths, on: item.plot).land
            let sum = land.buildings + land.growing + land.animals + land.paved + land.water + land.open
            #expect(abs(sum - land.total) < 1e-6, Comment(rawValue: "\(item.name): \(sum) of \(land.total)"))
            #expect(land.open > 0)
        }
    }

    /// Nothing in the catalog that people work at or eat from is left out of
    /// the tables because its id was spelt differently there.
    @Test func everyTableSpeaksTheCatalogsLanguage() {
        for id in Array(Statistics.crops.keys) + Array(Statistics.upkeep.keys) + Array(Statistics.buildings) + Array(Statistics.hard) + Array(Statistics.produce.keys) {
            #expect(ObjectLibrary[id] != nil, Comment(rawValue: id))
        }
        // Hay is eaten by the goats and wood by the stove.
        for term in Sizing.cropVocabulary where !["hay", "woodlot"].contains(term.key) {
            for id in term.typeIds { #expect(Statistics.crops[id] != nil && Statistics.produce[id] != nil, Comment(rawValue: id)) }
        }
    }

    // MARK: - The corrected bill

    @Test func anLShapedHouseIsBilledForTheHouseAndNotItsCourtyard() {
        let house = object("house-l", 14, 12)
        #expect(house.footprintAreaM2 < 14 * 12 * 0.9)
        let bill = Costs.estimate(objects: [house], paths: [], fences: [], totalAreaM2: 2_000, region: CostData.costRegions[1])
        #expect(abs(bill.constructionTotalUsd - house.footprintAreaM2 * 2_050) < 1e-6)
    }

    /// Pinning a building in place is not the same as it being there already.
    @Test func lockingAHouseDoesNotMakeItFree() {
        var house = object("house", 12, 9)
        house.locked = true
        let region = CostData.costRegions[1]
        #expect(Costs.estimate(objects: [house], paths: [], fences: [], totalAreaM2: 2_000, region: region).constructionTotalUsd > 0)
        #expect(Costs.estimate(objects: [house], paths: [], fences: [], totalAreaM2: 2_000, region: region, existing: [house.id]).constructionTotalUsd == 0)
    }

    @Test func anOpenFenceIsNotChargedForItsMissingSide() {
        let corners = [Point(x: 0, y: 10), Point(x: 0, y: 0), Point(x: 30, y: 0), Point(x: 30, y: 10)]
        #expect(Fence(id: "f", points: corners, fenceType: .perimeter, gated: true, open: true).lengthM == 50)
        #expect(Fence(id: "f", points: corners, fenceType: .paddock, gated: false).lengthM == 80)
    }

    @Test func theReservedCornerIsNotInTheRiver() {
        for item in PathNetworkTests.cases {
            guard let water = WaterfrontModel.bounds(of: item.plot) else { continue }
            for zone in item.layout.zones {
                #expect(!Rect(bounding: zone.boundary)!.overlaps(water), Comment(rawValue: item.name))
            }
        }
    }
}
