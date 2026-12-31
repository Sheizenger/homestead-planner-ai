import Foundation
import Testing
@testable import HomesteadCore
@testable import HomesteadEngine

/// Whatever the climate and the settings, the figures agree with each other
/// and move the way anybody would expect.
@MainActor struct FiguresHoldTests {
    struct Climate: CustomTestStringConvertible, Sendable {
        let name: String, site: Site, zone: ClimateZone
        var testDescription: String { name }
    }
    /// Colder, hotter, drier and wetter than anywhere on the list of towns.
    nonisolated static let climates: [Climate] = [
        .init(name: "Yakutsk", site: Site(name: "Yakutsk", latitude: 62, longitude: 130, freezing: 5_400, country: "RU", warmth: [-39, -34, -20, -5, 8, 16, 20, 15, 6, -8, -28, -38], rain: [10, 8, 6, 10, 20, 35, 40, 40, 30, 20, 15, 12]), zone: .continental),
        .init(name: "Longyearbyen", site: Site(name: "Svalbard", latitude: 78, longitude: 15, freezing: 3_000, country: "NO", warmth: [-13, -13, -13, -9, -3, 3, 7, 6, 1, -5, -8, -11]), zone: .continental),
        .init(name: "Phoenix", site: Site(name: "Phoenix", latitude: 33.4, longitude: -112, freezing: 0, country: "US", warmth: [13, 15, 18, 22, 28, 33, 35, 34, 31, 24, 17, 13], rain: [20, 22, 25, 7, 3, 1, 25, 25, 16, 15, 16, 23]), zone: .arid),
        .init(name: "Singapore", site: Site(name: "Singapore", latitude: 1.3, longitude: 104, freezing: 0, country: "SG", warmth: [Double](repeating: 27, count: 12), rain: [240, 160, 185, 180, 170, 160, 160, 175, 170, 195, 255, 290]), zone: .mediterranean),
        .init(name: "Melbourne", site: Site(name: "Melbourne", latitude: -37.8, longitude: 145, freezing: 0, country: "AU", warmth: [20, 20, 18, 15, 12, 10, 9, 10, 12, 14, 16, 18]), zone: .temperate),
        .init(name: "No place", site: Site(name: "", freezing: 0), zone: .temperate),
    ]

    private func planned(_ given: Climate, people: Int = 4, _ change: (inout StructuredInputs) -> Void = { _ in }) -> (ProjectModel, Variant.ID) {
        let model = ProjectModel(document: .blank(name: "", widthM: 50, heightM: 60))
        model.updateSite(given.site, climate: given.zone, rules: .generic)
        model.updateStructuredInputs {
            $0.householdSize = people
            $0.crops = ["vegetable", "potato", "orchard", "berries", "greenhouse", "raised-beds"]
            $0.infrastructure = ["solar", "well", "septic", "garage", "rainwater-cistern", "workshop", "generator", "pool"]
            $0.animals = [.init(type: "poultry", count: 10), .init(type: "goats", count: 3)]
            change(&$0)
        }
        return (model, model.generateVariant(mode: .productionMax, seed: 3))
    }

    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 1e-6 * max(1, abs(a), abs(b)) }

    @Test(arguments: climates) func theyAddUp(_ given: Climate) throws {
        for (people, heating, insulation, isAlone) in [(4, HeatSource?.none, Insulation?.none, false), (1, .wood, .thin, true), (12, .electric, .thick, true), (2, .heatPump, .usual, false), (4, .gas, .thin, false)] {
            let (model, id) = planned(given, people: people) { $0.heating = heating; $0.insulation = insulation; if isAlone { $0.goOffGrid() } }
            for region in CostData.costRegions {
                let figures = try #require(model.statistics(for: id, region: region)), bills = try #require(model.utilities(for: id, region: region))
                let cost = try #require(model.costEstimate(for: id, region: region)), returns = try #require(model.returns(for: id, region: region))
                let energy = figures.energy, water = figures.water, food = figures.food, land = figures.land

                let all = [energy.produced, energy.used, energy.own, energy.peakKilowatts, energy.batteryDays, water.demand, water.roofCatch, water.rainUsed, water.peakDay,
                           food.kilocalories, food.eatenKilocalories, food.neededKilocalories, figures.labour.hoursPerWeek, land.open, land.buildings, land.growing, land.paved,
                           bills.electricityUsd, bills.waterUsd, bills.fuelUsd, bills.demandKilowatts, bills.made, bills.spare, bills.bought,
                           cost.totalUpfrontUsd, cost.annualMaintenanceTotalUsd, returns.foodUsd, returns.upkeepUsd]
                let isSound = all.allSatisfy { $0.isFinite && $0 >= 0 }
                #expect(isSound, "\(given.name) \(region.id) \(all)")
                #expect(returns.netUsd.isFinite && (returns.power?.savesUsd.isFinite ?? true) && bills.savedUsd.isFinite)

                #expect(close(energy.months.reduce(0) { $0 + $1.used }, energy.used))
                #expect(close(energy.months.reduce(0) { $0 + $1.made }, energy.produced))
                let isOwnWithinBoth = energy.months.allSatisfy { $0.own <= $0.made + 1e-6 && $0.own <= $0.used + 1e-6 }
                #expect(isOwnWithinBoth)
                #expect(close(energy.uses.reduce(0) { $0 + $1.amount }, energy.used))
                #expect(close(bills.made, energy.own + bills.spare) && close(bills.used, energy.own + bills.bought))
                #expect(close(bills.billUsd, bills.electricityUsd + bills.waterUsd + bills.fuelUsd))

                #expect(close(water.uses.reduce(0) { $0 + $1.amount }, water.demand))
                #expect(water.rainUsed <= min(water.demand, water.roofCatch) + 1e-6)
                #expect(food.eatenKilocalories <= food.kilocalories + 1e-6)
                #expect(close(food.crops.reduce(0) { $0 + $1.kilocalories }, food.kilocalories))

                #expect(close(cost.rows.reduce(0) { $0 + $1.installUsd }, cost.constructionTotalUsd))
                let stages = model.stages(for: id, region: region).reduce(0) { $0 + $1.costUsd }
                #expect(abs(stages - cost.constructionTotalUsd) < 1 + cost.constructionTotalUsd * 1e-6, "\(region.id): stages \(stages), estimate \(cost.constructionTotalUsd)")
            }
        }
    }

    @Test(arguments: climates) func theyMoveTheRightWay(_ given: Climate) throws {
        let region = CostData.region(id: "de-national")
        func bill(_ change: @escaping (inout StructuredInputs) -> Void) throws -> UtilityFigures {
            let (model, id) = planned(given, change)
            return try #require(model.utilities(for: id, region: region))
        }
        for source in HeatSource.allCases {
            let heat = try [Insulation.thin, .usual, .thick].map { wrap in try bill { $0.heating = source; $0.insulation = wrap } }
            #expect(heat[0].billUsd >= heat[1].billUsd - 1e-6 && heat[1].billUsd >= heat[2].billUsd - 1e-6, "\(given.name) \(source) \(heat.map(\.billUsd))")
        }
        let few = try #require({ let (m, id) = planned(given, people: 2); return m.statistics(for: id) }()), many = try #require({ let (m, id) = planned(given, people: 6); return m.statistics(for: id) }())
        #expect(many.energy.used > few.energy.used && many.water.demand > few.water.demand && many.food.neededKilocalories > few.food.neededKilocalories)

        // The same plan with the panels taken away never costs less to run.
        let (model, id) = planned(given), variant = try #require(model.variant(id)), plot = model.document.plot
        func run(_ objects: [PlanObject], grid: Bool = true) -> UtilityFigures {
            var plot = plot
            plot.gridPower = grid
            let figures = Statistics.compute(objects: objects, paths: [], plot: plot, household: 4, climate: given.zone, soil: .loam, region: region, heating: .heatPump)
            return Utilities.figures(objects: objects, plot: plot, services: [], statistics: figures, household: 4, region: region)
        }
        let bare = variant.objects.filter { $0.typeId != "solar-array" }
        #expect(run(bare).electricityUsd >= run(variant.objects).electricityUsd)
        #expect(run(variant.objects, grid: false).electricityUsd >= run(variant.objects).electricityUsd)
        #expect(run(variant.objects.filter { $0.typeId != "well" }).waterUsd >= run(variant.objects).waterUsd)
    }

    /// Where no line comes the stove heats the house and the water, unless
    /// something else is asked for.
    @Test func aStoveWhereThereIsNoGrid() throws {
        let given = Self.climates[0], region = CostData.region(id: "ru-national")
        func heat(_ change: @escaping (inout StructuredInputs) -> Void) throws -> HeatFigures {
            let (model, id) = planned(given, change)
            return try #require(model.statistics(for: id, region: region)?.heat)
        }
        let far = try heat { $0.goOffGrid() }, near = try heat { $0.heating = .wood }, asked = try heat { $0.goOffGrid(); $0.heating = .gas }
        #expect(far.chosen.source == .wood && !far.isWaterElectric && near.isWaterElectric && asked.chosen.source == .gas)
        #expect(far.chosen.amount > near.chosen.amount)
    }

    /// Asked for nothing, a plan is a house and its bills.
    @Test func nothingButAHouse() throws {
        let model = ProjectModel(document: .blank(name: "", widthM: 30, heightM: 40))
        model.updateStructuredInputs { $0.crops = []; $0.infrastructure = []; $0.animals = [] }
        let id = model.generateVariant(mode: .minimumMaintenance, seed: 1), region = CostData.region(id: "ru-national")
        let returns = try #require(model.returns(for: id, region: region)), figures = try #require(model.statistics(for: id, region: region))
        #expect(returns.foodUsd == 0 && returns.power == nil && figures.energy.own == 0)
        #expect(try #require(model.utilities(for: id, region: region)).billUsd > 0)
    }
}
