import Foundation
import Testing
@testable import HomesteadEngine

@Suite struct UtilitiesTests {
    private let plot = Plot(boundary: PlotShape.rectangle(width: 60, height: 45))
    private let region = CostData.region(id: "de-national")

    private func figures(_ types: [String], region: CostRegion? = nil, household: Int = 4) -> UtilityFigures {
        var x = 6.0
        let objects = types.enumerated().map { index, id -> PlanObject in
            let entry = ObjectLibrary[id]!
            defer { x += entry.defaultSize.width + 3 }
            return PlanObject(
                id: "o\(index)", typeId: id, category: entry.category,
                transform: Transform(x: x.truncatingRemainder(dividingBy: 48) + 5, y: 10 + Double(index % 3) * 13, width: entry.defaultSize.width, height: entry.defaultSize.height),
                label: entry.label, layerId: entry.category
            )
        }
        let statistics = Statistics.compute(objects: objects, paths: [], plot: plot, household: household, climate: .temperate, soil: .loam)
        return Utilities.figures(objects: objects, plot: plot, services: Services.lines(objects: objects, plot: plot), statistics: statistics, household: household, region: region ?? self.region)
    }

    @Test func everyRegionHasAPriceForPowerAndWater() {
        for region in CostData.costRegions {
            let tariff = Utilities.tariff(region)
            #expect((0.03...0.6).contains(tariff.power), Comment(rawValue: region.id))
            #expect((0.2...8).contains(tariff.water), Comment(rawValue: region.id))
        }
    }

    @Test func aPlainHouseBuysEverythingItUses() {
        let f = figures(["house"])
        #expect(f.made == 0)
        #expect(f.bought == f.used)
        #expect(f.used == 1_300 + 4 * 900)
        #expect(abs(f.electricityUsd - f.used * 0.387) < 0.01)
        #expect(f.savedUsd.magnitude < 0.01)
        // The kitchen in full, and half of the heat pump with it.
        #expect(abs(f.demandKilowatts - 8 - Heating.load(f.heat!) / 2) < 1e-9)
        #expect(f.billUsd > f.electricityUsd + f.waterUsd)
    }

    @Test func whatIsMadeIsEitherUsedOrSpare() {
        for types in [["house", "solar-array"], ["house", "solar-array", "battery-room", "inverter-room"], ["house", "solar-array", "pool", "workshop", "greenhouse"]] {
            let f = figures(types)
            #expect(abs(f.made - f.spare - (f.used - f.bought)) < 0.01)
            #expect(f.bought >= 0 && f.spare >= 0)
            #expect(f.savedUsd > 0)
        }
    }

    @Test func aBatteryUsesMoreOfTheSun() {
        #expect(figures(["house", "solar-array", "battery-room"]).bought < figures(["house", "solar-array"]).bought)
    }

    @Test func aWellPaysForTheWaterAndASepticTankForTheDrain() {
        let street = figures(["house"]), tank = figures(["house", "septic"]), well = figures(["house", "well", "pump"])
        #expect(street.waterUsd > 0)
        #expect(abs(tank.waterUsd - street.waterUsd / 2) < 0.01)
        #expect(well.waterBought == 0 && well.waterUsd == 0)
    }

    @Test func everythingIsNeverOnAtOnce() {
        let f = figures(["house", "workshop", "pool", "pump", "garage"])
        let all = f.loads.reduce(0) { $0 + $1.kilowatts }
        #expect(f.demandKilowatts < all)
        #expect(f.demandKilowatts >= f.loads[0].kilowatts)
    }

    @Test func theRunsAddUpToTheLinesAndToTheBill() {
        let types = ["house", "well", "pump", "septic", "raised-beds", "vertical-beds", "garage"]
        let f = figures(types)
        #expect(Set(f.runs.map(\.kind)) == Set(ServiceKind.allCases))
        for run in f.runs {
            #expect(run.lengthM > 0 && run.installUsd > 0)
            #expect(run.shallowestM <= run.deepestM)
        }
        #expect(f.installUsd > 0)
    }

    /// The point of the thing: they are watered without anybody there.
    @Test func verticalBedsAreOnTheGardenWater() {
        var plan = [PlanObject]()
        for (id, x) in [("house", 15.0), ("vertical-beds", 40.0)] {
            let entry = ObjectLibrary[id]!
            plan.append(PlanObject(id: id, typeId: id, category: entry.category, transform: Transform(x: x, y: 20, width: entry.defaultSize.width, height: entry.defaultSize.height), label: entry.label, layerId: entry.category))
        }
        let lines = Services.lines(objects: plan, plot: plot)
        #expect(lines.contains { $0.kind == .garden && $0.to == "vertical-beds" })
    }

    @Test func verticalBedsAreAskedForInWords() {
        #expect(TextParser.parse("vertical beds and a pool").crops == ["vertical-beds"])
        #expect(TextParser.parse("raised beds").crops == ["raised-beds"])
    }
}
