import Foundation
import Testing
@testable import HomesteadEngine

@Suite struct UtilitiesTests {
    private let plot = Plot(boundary: PlotShape.rectangle(width: 60, height: 45))
    private let region = CostData.region(id: "de-national")

    private func figures(_ types: [String], region: CostRegion? = nil, household: Int = 4, heating: HeatSource? = nil, insulation: Insulation? = nil, plot: Plot? = nil) -> UtilityFigures {
        let plot = plot ?? self.plot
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
        let statistics = Statistics.compute(objects: objects, paths: [], plot: plot, household: household, climate: .temperate, soil: .loam, region: region ?? self.region, heating: heating, insulation: insulation)
        return Utilities.figures(objects: objects, plot: plot, services: Services.lines(objects: objects, plot: plot), statistics: statistics, household: household, region: region ?? self.region)
    }

    /// A step out of the front door, on the side that is south before it is turned.
    private func front(of house: PlanObject) -> Point {
        let turn = house.transform.rotationDeg * .pi / 180, out = house.transform.height / 2 + 1
        return Point(x: house.transform.x - sin(turn) * out, y: house.transform.y + cos(turn) * out)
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
        // Light and appliances, and a heat pump for the rooms and the taps.
        let pump = f.heat!.chosen
        #expect(abs(f.used - 3_800 - pump.amount) < 0.01 && f.fuelUsd == 0)
        #expect(abs(f.electricityUsd - f.used * 0.387) < 0.01)
        #expect(f.savedUsd.magnitude < 0.01)
        // The kitchen in full, and half of the heat pump with it.
        #expect(abs(f.demandKilowatts - 8 - Heating.load(f.heat!) / 2) < 1e-9)
        #expect(abs(f.billUsd - f.electricityUsd - f.waterUsd) < 0.01, "a heat pump is on the electricity bill and nowhere else")
    }

    /// What a house is heated with is on one bill, once.
    @Test func heatIsPaidForOnce() {
        let gas = figures(["house"], heating: .gas), wood = figures(["house"], heating: .wood), heaters = figures(["house"], heating: .electric)
        #expect(gas.used == 3_800 && abs(gas.billUsd - gas.electricityUsd - gas.waterUsd - gas.heat!.chosen.usd) < 0.01)
        // The stove leaves the taps to electricity.
        #expect(abs(wood.used - 3_800 - 4 * 800) < 0.01 && wood.fuelUsd > 0 && wood.fuelUsd < wood.heat!.chosen.usd)
        #expect(abs(heaters.used - 3_800 - heaters.heat!.kilowattHours - 4 * 800) < 0.01 && heaters.fuelUsd == 0)
        #expect(heaters.demandKilowatts > gas.demandKilowatts + 1)
        for f in [gas, wood, heaters] { #expect(f.savedUsd.magnitude < 0.01) }
    }

    /// Panels do little for a heat pump: it wants its power in January.
    @Test func winterIsNotCoveredBySummer() {
        let gas = figures(["house", "solar-array"], heating: .gas), pump = figures(["house", "solar-array"], heating: .heatPump)
        #expect(pump.used > gas.used * 1.5)
        #expect((pump.used - pump.bought) / pump.used < (gas.used - gas.bought) / gas.used - 0.05)
        #expect(pump.used - pump.bought > gas.used - gas.bought, "but it does use more of its own")
    }

    @Test func wallsMatter() {
        let old = figures(["house"], insulation: .thin).heat!, new = figures(["house"]).heat!, thick = figures(["house"], insulation: .thick).heat!
        #expect(abs(old.kilowattHours / new.kilowattHours - 2) < 1e-9 && thick.kilowattHours < new.kilowattHours / 2)
        #expect(old.waterKilowattHours == thick.waterKilowattHours, "the taps run as before")
        #expect(old.peakKilowatts > thick.peakKilowatts)
    }

    @Test func withNoGridTheRestIsPetrol() {
        var plot = self.plot
        plot.gridPower = false
        let grid = figures(["house", "solar-array", "battery-room"], heating: .gas), off = figures(["house", "solar-array", "battery-room"], heating: .gas, plot: plot)
        #expect(off.isOffGrid && !grid.isOffGrid && off.bought == grid.bought)
        #expect(off.electricityUsd > grid.electricityUsd * 1.5)
    }

    @Test func aHotSummerIsCooledAndAMildOneIsNot() {
        var south = plot
        south.climateZone = .subtropical
        let objects = [PlanObject(id: "h", typeId: "house", category: .residential, transform: Transform(x: 20, y: 20, width: 12, height: 10), label: "", layerId: .residential)]
        let dallas = Heating.figures(objects: objects, plot: south, source: .gas, region: CostData.region(id: "us-national"))!, berlin = Heating.figures(objects: objects, plot: plot, source: .gas, region: region)!
        #expect((300...3_000).contains(dallas.cooling.reduce(0, +)) && dallas.cooling[0] < 1)
        #expect(berlin.cooling.reduce(0, +) < 60)
    }

    /// The same panels, on a roof turned round the compass.
    @Test func whichWayTheRoofLooks() {
        func made(_ turn: Double, north: Double = 0) -> (made: Double, lost: Double) {
            var plot = self.plot
            plot.northAngleDeg = north
            let house = PlanObject(id: "h", typeId: "house", category: .residential, transform: Transform(x: 20, y: 20, width: 12, height: 10, rotationDeg: turn), label: "", layerId: .residential)
            let door = PathEntity(id: "path-entrance", points: [Point(x: 20, y: 40), front(of: house)], widthM: 1.2, surfaceType: .gravel, category: .access)
            let panels = PlanObject(id: "s", typeId: "solar-array", category: .energy, transform: Transform(x: 20, y: 20, width: 5, height: 4), label: "", layerId: .energy, metadata: ["roofMounted": .bool(true)])
            let energy = Statistics.compute(objects: [house, panels], paths: [door], plot: plot, household: 2, climate: .temperate, soil: .loam).energy
            return (energy.produced, energy.roofLoss)
        }
        let south = made(0)
        #expect(south.lost < 1e-9 && abs(made(180).made - south.made) < 1e-6, "one of its two slopes is to the south either way")
        #expect(abs(made(90).lost - 0.19) < 1e-9 && abs(made(0, north: 90).lost - 0.19) < 1e-9)
        #expect((0.03...0.07).contains(made(45).lost))
        #expect(made(90, north: 90).lost < 1e-9)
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
