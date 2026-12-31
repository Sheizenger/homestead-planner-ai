import Testing
@testable import HomesteadEngine

/// What a year's total hides, and what a large plot is for.
struct WholePictureTests {
    private func plot(_ width: Double, _ depth: Double, latitude: Double? = nil) -> Plot {
        var plot = Plot(boundary: PlotShape.rectangle(width: width, height: depth))
        if let latitude { plot.site = Site(name: "", latitude: latitude, longitude: 0, freezing: 0) }
        return plot
    }

    private func object(_ id: String, _ width: Double, _ height: Double, at x: Double = 0, _ y: Double = 0, _ metadata: [String: JSONValue] = [:]) -> PlanObject {
        let entry = ObjectLibrary[id]!
        return PlanObject(id: "\(id)-\(x)-\(y)", typeId: id, category: entry.category, transform: Transform(x: x, y: y, width: width, height: height), label: entry.label, layerId: entry.category, metadata: metadata)
    }

    private func compute(_ objects: [PlanObject], on plot: Plot, people: Int = 4) -> PlanStatistics {
        Statistics.compute(objects: objects, paths: [], plot: plot, household: people, climate: plot.climateZone, soil: .loam)
    }

    // MARK: - Power by the month

    @Test func aYearOfSunAddsUp() {
        for latitude in stride(from: -70.0, through: 70, by: 5) {
            let months = Sunshine.months(at: latitude)
            #expect(months.count == 12 && abs(months.reduce(0, +) - 1) < 1e-9)
            #expect(months.allSatisfy { $0 > 0 })
        }
        // Summer is in January down there.
        #expect(Sunshine.months(at: -52)[0] == Sunshine.months(at: 52)[6])
        #expect(Sunshine.months(at: 60)[11] < Sunshine.months(at: 40)[11] / 2)
    }

    @Test func aSummersSurplusDoesNotLightDecember() {
        let house = object("house", 12, 10, at: 20, 20), battery = object("battery-room", 3, 3, at: 30, 20)
        let roof = object("solar-array", 8, 5, at: 20, 20, ["roofMounted": .bool(true)])
        let energy = compute([house, battery, roof], on: plot(40, 40, latitude: 56)).energy
        #expect(energy.coverage > 1.5, "twice what it needs, by the year")
        #expect(energy.independence < 0.95 && energy.months[11].share < 0.75)
        #expect(energy.months[11].share < energy.months[5].share)
        #expect(energy.months.allSatisfy { $0.own <= $0.used + 1e-9 && $0.own <= $0.made + 1e-9 })
        #expect(abs(energy.months.reduce(0) { $0 + $1.made } - energy.produced) < 1 && abs(energy.months.reduce(0) { $0 + $1.used } - energy.used) < 1)
        // Without somewhere to keep it, the evening is bought.
        let bare = compute([house, roof], on: plot(40, 40, latitude: 56)).energy
        #expect(bare.independence < energy.independence - 0.15 && bare.independence <= Sunshine.byDay)
    }

    @Test func panelsGoByWhatIsUsedAndHowMuchSunThereIs() throws {
        func area(_ people: Int, _ climate: ClimateZone) throws -> Double {
            var inputs = StructuredInputs()
            inputs.householdSize = people; inputs.climateZone = climate; inputs.infrastructure = ["solar"]
            let size = try #require(Sizing.wanted("solar-array", for: inputs, on: plot(50, 50)))
            return size.width * size.height
        }
        #expect(try area(2, .temperate) < area(6, .temperate))
        #expect(try area(4, .mediterranean) < area(4, .cold))
    }

    // MARK: - One is near enough

    @Test func aGreenhouseNeedsATapAndNotEveryTap() throws {
        let house = object("house", 12, 10, at: 70, 70), greenhouse = object("greenhouse", 8, 5, at: 20, 20)
        let far = object("water-tank", 3, 3, at: 75, 20), near = object("well", 2, 2, at: 30, 20)
        let plot = plot(100, 100)
        func warned(_ objects: [PlanObject]) -> [Warning] {
            let analytics = Analytics.compute(objects: objects, zones: [], plot: plot)
            return Warnings.compute(objects: objects, fences: [], analytics: analytics, plot: plot, householdSize: 2, climateZone: .temperate, crops: []).filter { $0.ruleId == "greenhouse-utility-adjacency" }
        }
        #expect(warned([house, greenhouse, far, near]).isEmpty)
        let one = warned([house, greenhouse, far])
        #expect(one.count == 1 && one[0].objectIds.contains(far.id), "the nearest is the one to move")
    }

    // MARK: - Hay and wood

    @Test func hayOfOnesOwnIsNotBought() {
        let goats = object("goat-paddock", 16, 12, at: 20, 20, ["animalCount": .number(4)]), meadow = object("hay-meadow", 80, 60, at: 60, 60)
        let plot = plot(120, 120)
        let bought = compute([goats], on: plot).food, own = compute([goats, meadow], on: plot).food
        #expect(bought.hayEaten == 0 && own.hayKilograms > 2_000)
        #expect(abs(own.hayEaten - min(own.hayKilograms, 4 * 730)) < 1e-6)
        #expect(abs(bought.feedKilograms - own.feedKilograms - own.hayEaten) < 1e-6)
        let region = CostData.costRegions[1]
        func yearly(_ hay: Double) -> Double { Costs.estimate(objects: [goats], paths: [], fences: [], totalAreaM2: 1, region: region, homeHay: hay).annualMaintenanceTotalUsd }
        #expect(yearly(0) > yearly(own.hayEaten) && yearly(own.hayEaten) > 0)
    }

    @Test func woodOfOnesOwnIsNotBought() throws {
        let house = object("house", 12, 10, at: 20, 20), trees = object("woodlot", 70, 70, at: 70, 70)
        let plot = plot(120, 120), region = CostData.costRegions[1]
        let bought = try #require(Heating.figures(objects: [house], plot: plot, source: .wood, region: region)), own = try #require(Heating.figures(objects: [house, trees], plot: plot, source: .wood, region: region))
        #expect(bought.ownWood == 0 && own.ownWood > 3 && own.chosen.usd < bought.chosen.usd && own.chosen.amount == bought.chosen.amount)
    }

    /// Two hectares are not a lawn.
    @Test func onlyWhatIsWalkedOnIsMown() {
        let house = [object("house", 12, 10, at: 100, 100)]
        let small = compute(house, on: plot(200, 200)).labour.tasks.first { $0.key == "grass" }!.amount
        let large = compute(house, on: plot(300, 300)).labour.tasks.first { $0.key == "grass" }!.amount
        #expect(large < small * 2.5 && large < 150)
        #expect(abs(Statistics.lawn(round: house) - (24 * 22 - 120)) < 40)
        #expect(Statistics.lawn(round: [object("woodlot", 30, 30, at: 50, 50)]) == 0)
    }

    @Test func aLargePlotIsPutToUse() throws {
        var inputs = StructuredInputs()
        inputs.crops = ["vegetable", "hay", "woodlot"]; inputs.animals = [AnimalRequest(type: "goats", count: 6)]
        let plot = plot(130, 120)
        let layout = Generate.variant(plot: plot, brief: Brief(structuredInputs: inputs), mode: .beautyBalanced, seed: 1)
        let meadow = try #require(layout.objects.first { $0.typeId == "hay-meadow" }), trees = try #require(layout.objects.first { $0.typeId == "woodlot" })
        #expect(meadow.footprintAreaM2 > 3_000 && trees.footprintAreaM2 > 1_000)
        #expect(!layout.warnings.contains { $0.severity != .info })
    }

    // MARK: - Where people sit

    @Test(arguments: 1...4) func theTerraceIsByTheHouse(_ seed: Int) throws {
        for (width, depth) in [(30.0, 50.0), (50, 50), (90, 70)] {
            var inputs = StructuredInputs()
            inputs.crops = ["vegetable", "berries", "potato", "orchard"]; inputs.animals = [AnimalRequest(type: "goats", count: 4)]; inputs.infrastructure = ["garage", "well", "septic", "pool"]
            let layout = Generate.variant(plot: plot(width, depth), brief: Brief(structuredInputs: inputs), mode: .beautyBalanced, seed: seed)
            let house = try #require(layout.objects.first { $0.typeId == "house" }), patio = try #require(layout.objects.first { $0.typeId == "patio" })
            #expect(Constraints.separation(house.transform, patio.transform, .corrected) < 8, "\(width) × \(depth)")
        }
    }

    // MARK: - Six ares

    /// The commonest plot of all: everything asked for stands somewhere, and
    /// nothing was let go because the beds came first.
    @Test func sixAresTakeWhatIsUsual() throws {
        var inputs = StructuredInputs()
        inputs.householdSize = 2; inputs.crops = ["vegetable", "berries", "greenhouse"]; inputs.animals = [AnimalRequest(type: "poultry", count: 6)]
        inputs.infrastructure = ["garage", "well", "septic", "solar", "gazebo"]
        let plot = plot(20, 30)
        let plan = try #require(Generate.best(of: (1...Generate.tries(for: plot)).map { Generate.variant(plot: plot, brief: Brief(structuredInputs: inputs), mode: .beautyBalanced, seed: $0) }))
        #expect(!plan.warnings.contains { $0.ruleId == "capacity-overflow" }, Comment(rawValue: plan.warnings.map(\.message).joined(separator: " | ")))
        // And nothing stands in anything else.
        let ground = plan.objects.filter { !$0.isRoofMounted }
        for (i, a) in ground.enumerated() { for b in ground[(i + 1)...] { #expect(!a.transform.aabb.overlaps(b.transform.aabb), "\(a.typeId) in \(b.typeId)") } }
    }
}
