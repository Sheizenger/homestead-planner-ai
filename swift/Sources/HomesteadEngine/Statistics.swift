import Foundation

/// What a plan would actually yield, use and ask of the people living on it.
///
/// These replace the two scores the frozen app shows — food production as
/// "share of plot × 220" and upkeep as "weighted share × 12" — which are
/// numbers without a unit and cannot be wrong or right. Everything here is in
/// kilograms, kilocalories, cubic metres, kilowatt-hours and hours, from
/// typical published figures named beside each one. They are planning
/// averages: a real year lands within perhaps a third of them either way.
public struct PlanStatistics: Equatable, Sendable {
    public struct Crop: Equatable, Sendable, Identifiable {
        public var id: String { typeId }
        public let typeId: String
        public let label: String
        /// Kilograms (litres of milk count as kilograms) a year, once mature.
        public let kilograms: Double
        public let kilocalories: Double
    }

    public struct Flow: Equatable, Sendable, Identifiable {
        public var id: String { key }
        public let key: String
        public let label: String
        public let amount: Double
    }

    public struct Food: Equatable, Sendable {
        public let crops: [Crop]
        public let kilocalories: Double
        /// Of those, what the people here can eat: a ton of plums is not a
        /// quarter of a year's food for anybody.
        public let eatenKilocalories: Double
        public let neededKilocalories: Double
        public let people: Double
        /// 1 means a year's calories for everyone.
        public var coverage: Double { neededKilocalories > 0 ? eatenKilocalories / neededKilocalories : 0 }

        public struct Supply: Equatable, Sendable, Identifiable {
            public var id: String { dish.rawValue }
            public let dish: Statistics.Dish
            public let kilograms: Double
            /// What everybody here eats of it in a usual year.
            public let usual: Double
            /// More than they could: to sell, or to give away.
            public let spare: Double
            public var share: Double { usual > 0 ? kilograms / usual : 0 }
        }
        /// By what it is eaten as, in the order of a shopping list.
        public var supplies: [Supply] {
            Statistics.Dish.allCases.compactMap { dish in
                let kilograms = crops.filter { Statistics.dish($0.typeId) == dish }.reduce(0) { $0 + $1.kilograms }
                guard kilograms > 0 else { return nil }
                let usual = dish.kilogramsAYear * people
                return Supply(dish: dish, kilograms: kilograms, usual: usual, spare: max(0, kilograms - usual * Statistics.mostEaten))
            }
        }
        /// Hay for goats and grain for hens, bought or grown elsewhere: what
        /// the plot's own meadow gives is already off it.
        public let feedKilograms: Double
        /// Hay off the plot's own meadow, and how much of it the animals eat.
        public let hayKilograms: Double
        public let hayEaten: Double
    }

    /// Cubic metres a year.
    public struct Water: Equatable, Sendable {
        public let uses: [Flow]
        public let demand: Double
        /// What lands on the roofs and could be kept, and whether anything
        /// on the plan keeps it.
        public let roofCatch: Double
        public let isRoofCatchStored: Bool
        /// What of that the beds get out of the tank.
        public let rainUsed: Double
        /// A day of the thirstiest month, which a pump has to keep up with, m³.
        public let peakDay: Double
        /// By months, January first.
        public let months: [Double]
    }

    /// Kilowatt-hours a year.
    public struct Energy: Equatable, Sendable {
        public let sources: [Flow]
        public let uses: [Flow]
        public let produced: Double
        public let used: Double
        public let peakKilowatts: Double
        /// Days the house runs off a full battery with nothing coming in.
        public let batteryDays: Double
        public var coverage: Double { used > 0 ? produced / used : 0 }

        public struct Month: Equatable, Sendable {
            public let made: Double
            public let used: Double
            /// Of what was used, how much was its own.
            public let own: Double
            public var share: Double { used > 0 ? own / used : 0 }
        }
        /// January first.
        public let months: [Month]
        /// The part of a roof's sun lost because its slope is not to the south.
        public let roofLoss: Double
        public var own: Double { months.reduce(0) { $0 + $1.own } }
        /// The part of a year's use that never comes off the grid. A summer's
        /// surplus does nothing for it: that is what `coverage` hides.
        public var independence: Double { used > 0 ? own / used : 0 }
    }

    /// Hours a week, averaged over the year.
    public struct Labour: Equatable, Sendable {
        public let tasks: [Flow]
        public let hoursPerWeek: Double
    }

    /// Square metres, each counted once.
    public struct Land: Equatable, Sendable {
        public let total: Double
        public let buildings: Double
        public let growing: Double
        public let animals: Double
        public let paved: Double
        public let water: Double
        public let open: Double
        public var builtShare: Double { total > 0 ? buildings / total : 0 }
    }

    public let food: Food
    public let water: Water
    public let energy: Energy
    public let labour: Labour
    public let land: Land
    /// Of the house, once it is known whose prices choose what heats it.
    public let heat: HeatFigures?
}

public enum Statistics {
    // MARK: - Reference figures

    /// A mixed household's average need. FAO/WHO/UNU energy requirements put a
    /// moderately active adult at 2,200–2,800 and children well under.
    static let kilocaloriesPerPersonPerDay = 2_250.0

    struct CropFigures {
        /// Share of the footprint that is bed rather than path between beds.
        let bedShare: Double
        /// kg per m² of bed per year. FAOSTAT world and European averages for
        /// field crops; extension-service home-garden figures for the rest.
        let yield: Double
        /// Edible kcal per harvested kg, after peel and waste (USDA FoodData
        /// Central, mixed for mixed plots).
        let kilocalories: Double
        /// How dependent it is on irrigation: 1 is thirsty vegetables.
        let thirst: Double
        /// Hours per m² per year, hand tools and a rototiller.
        let hours: Double
        /// Under glass the weather outside matters far less, and no rain falls.
        var covered = false
    }

    static let crops: [String: CropFigures] = [
        "potato-area": CropFigures(bedShare: 0.9, yield: 2.5, kilocalories: 650, thirst: 0.7, hours: 0.25),
        "grain-field": CropFigures(bedShare: 0.95, yield: 0.38, kilocalories: 3_200, thirst: 0.25, hours: 0.04),
        "vegetable-area": CropFigures(bedShare: 0.7, yield: 3, kilocalories: 230, thirst: 1, hours: 0.7),
        "raised-beds": CropFigures(bedShare: 0.5, yield: 4, kilocalories: 220, thirst: 1.1, hours: 0.8),
        // Four tiers a side: more trough than there is ground under it. Boxes
        // dry out fast, but nothing dripped at the root is lost.
        "vertical-beds": CropFigures(bedShare: 1.1, yield: 4, kilocalories: 260, thirst: 1.1, hours: 0.9),
        "berry-rows": CropFigures(bedShare: 0.7, yield: 1, kilocalories: 480, thirst: 0.7, hours: 0.35),
        "orchard-trees": CropFigures(bedShare: 0.85, yield: 1.8, kilocalories: 470, thirst: 0.4, hours: 0.1),
        "vineyard": CropFigures(bedShare: 0.85, yield: 0.8, kilocalories: 650, thirst: 0.3, hours: 0.25),
        "greenhouse": CropFigures(bedShare: 0.6, yield: 10, kilocalories: 170, thirst: 1.6, hours: 1.6, covered: true),
        "hydroponic-tower": CropFigures(bedShare: 0.8, yield: 22, kilocalories: 150, thirst: 0.8, hours: 5, covered: true),
    ]

    /// Dry hay off a square metre in two cuts, four and a half tonnes a hectare,
    /// and the hours that go into it with a walking mower.
    static let hayPerM2 = 0.45, hayHours = 0.005
    /// What one head eats of it in a year.
    static let hayEaten: [String: Double] = ["goat-paddock": 730, "cow-pasture": 4_000]
    /// A wood that is thinned for ever grows five cubic metres a hectare a
    /// year, which make seven when stacked.
    static let woodPerM2 = 0.0007

    /// Stacked cubic metres of firewood a year from the plot's own trees, once
    /// they are grown.
    static func firewood(from objects: [PlanObject]) -> Double {
        objects.filter { $0.typeId == "woodlot" }.reduce(0) { $0 + $1.footprintAreaM2 } * woodPerM2
    }

    /// What drought and great heat leave of a good temperate season, watered
    /// or not; the cold is counted from the warmth of the place.
    static func most(_ zone: ClimateZone) -> Double {
        switch zone {
        case .arid: return 0.7
        case .subtropical: return 1.05
        case .temperate, .continental, .mediterranean, .cold: return 1
        }
    }

    /// Outdoor yield on this plot against a good temperate season on loam.
    static func growth(on plot: Plot, soil type: SoilType) -> Double {
        Weather.growth(Year.warmth(of: plot), most: most(plot.climateZone)) * soil(type)
    }

    /// What is eaten in a year by one person, kilograms: the norms of the
    /// Russian ministry of health (order 614 of 2016), which are close to other
    /// countries'. Honey stands in for sugar, and an egg is sixty grams.
    public enum Dish: String, CaseIterable, Sendable {
        case potatoes, grain, vegetables, fruit, meat, milk, eggs, honey
        public var label: String {
            switch self {
            case .potatoes: return "Potatoes"
            case .grain: return "Grain"
            case .vegetables: return "Vegetables"
            case .fruit: return "Fruit and berries"
            case .meat: return "Meat"
            case .milk: return "Milk"
            case .eggs: return "Eggs"
            case .honey: return "Honey"
            }
        }
        public var kilogramsAYear: Double {
            switch self {
            case .potatoes: return 90
            case .grain: return 97
            case .vegetables: return 140
            case .fruit: return 100
            case .meat: return 74
            case .milk: return 322
            case .eggs: return 15.6
            case .honey: return 8
            }
        }
    }

    static func dish(_ typeId: String) -> Dish {
        switch typeId {
        case "potato-area": return .potatoes
        case "grain-field": return .grain
        case "berry-rows", "orchard-trees", "vineyard": return .fruit
        case "goat-paddock", "cow-pasture": return .milk
        case "poultry-coop": return .eggs
        case "apiary": return .honey
        case "rabbit-hutches", "pigsty": return .meat
        default: return .vegetables
        }
    }

    /// Who lives off a garden eats more of what grows in it, up to twice the
    /// usual. What is over that is sold or given away, and feeds nobody here.
    static let mostEaten = 2.0

    /// Of these kilocalories, those that people here can eat, when each crop
    /// bears `share` of what it will.
    static func eaten(_ crops: [PlanStatistics.Crop], people: Double, share: (String) -> Double = { _ in 1 }) -> Double {
        Dictionary(grouping: crops) { dish($0.typeId) }.reduce(0) { sum, group in
            let kilograms = group.value.reduce(0) { $0 + $1.kilograms * share($1.typeId) }
            let kilocalories = group.value.reduce(0) { $0 + $1.kilocalories * share($1.typeId) }
            let most = group.key.kilogramsAYear * people * mostEaten
            return sum + (kilograms > most ? kilocalories * most / kilograms : kilocalories)
        }
    }

    static let powerUse = ["household": "Household", "heating": "Heating", "hot-water": "Hot water", "cooling": "Air conditioning"]

    /// Kilowatt-hours a year for light, cooking and appliances, hot water and
    /// heat apart: 2,900 for two and 3,800 for four in a German house
    /// (Stromspiegel 2025). An American home uses 10,570 (EIA), 57 per cent of
    /// it on this, by 2.5 people: nearly twice as much.
    static func everydayPower(people: Double, in plot: Plot, _ region: CostRegion? = nil) -> Double {
        let country = region.map { String($0.id.prefix(2)) } ?? plot.site?.country?.lowercased() ?? ""
        return (2_000 + 450 * people) * (["us", "ca"].contains(country) ? 1.9 : 1)
    }

    static func soil(_ type: SoilType) -> Double {
        switch type {
        case .loam: return 1
        case .clay: return 0.9
        case .sandy: return 0.8
        case .rocky: return 0.6
        case .unknown: return 0.9
        }
    }

    /// Hours a year that go into a thing whatever its size, and per m².
    static let upkeep: [String: (fixed: Double, perM2: Double)] = [
        "house": (60, 0.2), "house-l": (60, 0.2), "garage": (6, 0), "barn": (24, 0), "shed": (4, 0), "workshop": (8, 0),
        "cellar": (10, 0), "woodshed": (30, 0), "banya": (20, 0), "smokehouse": (12, 0), "patio": (3, 0.1), "gazebo": (4, 0),
        "pool": (45, 0), "compost": (15, 0), "well": (3, 0), "pump": (4, 0), "water-tank": (3, 0), "rainwater-cistern": (4, 0),
        "septic": (3, 0), "solar-array": (4, 0), "battery-room": (4, 0), "inverter-room": (1, 0), "generator": (6, 0),
        "micro-hydro": (24, 0), "dock": (8, 0), "woodlot": (0, 0.003),
    ]

    /// The roofed buildings, whose roofs shed rain.
    static let roofed: Set<String> = [
        "house", "house-l", "garage", "barn", "shed", "workshop", "woodshed", "banya", "smokehouse", "goat-shelter", "cow-byre", "gazebo", "battery-room",
    ]
    static let buildings: Set<String> = roofed.union(["cellar", "greenhouse", "inverter-room", "pump", "generator", "micro-hydro", "poultry-coop", "rabbit-hutches", "pigsty"])
    static let hard: Set<String> = ["patio", "pool", "septic", "well", "water-tank", "rainwater-cistern", "compost"]

    /// Of a goat herd kept for milk, the share in milk at any time, and what a
    /// good family milker gives over a lactation.
    static let milkingShare = 0.65, litresPerMilker = 550.0, kilocaloriesPerLitre = 690.0
    static let kilogramsOfEggsPerHen = 14.0, kilocaloriesPerKilogramOfEggs = 1_400.0
    static let kilogramsOfHoneyPerHive = 18.0, kilocaloriesPerKilogramOfHoney = 3_040.0

    /// One hive needs a stand and room to work behind it.
    public static func hives(in object: PlanObject) -> Int { max(2, Int(object.footprintAreaM2 / 3)) }

    /// kWp on an array: 0.21 kWp per m² of module. On a roof the footprint is
    /// module; on the ground half of it is the gap that keeps one row's shadow
    /// off the next.
    public static func peakKilowatts(of object: PlanObject) -> Double {
        object.footprintAreaM2 * 0.21 * (object.isRoofMounted ? 0.95 : 0.5)
    }

    /// Continuous watts from a small turbine: the stream's own push on a
    /// one-square-metre wheel, plus 20 l/s falling whatever head there is.
    public static func hydroWatts(_ waterfront: Waterfront) -> Double {
        let speed = waterfront.flowSpeedMps ?? 0, head = waterfront.elevationDropM ?? 0
        return min(5_000, 0.5 * 1_000 * speed * speed * speed * 0.3 + 9.81 * 20 * head * 0.6)
    }

    // MARK: -

    public static func compute(
        objects: [PlanObject], paths: [PathEntity], plot: Plot,
        household: Int, climate zone: ClimateZone, soil soilType: SoilType, fences: [Fence] = [],
        region: CostRegion? = nil, heating: HeatSource? = nil, insulation: Insulation? = nil
    ) -> PlanStatistics {
        var plot = plot
        plot.climateZone = zone
        let weather = Weather.of(plot), ground = soil(soilType)
        let growth = Weather.growth(weather.warmth, most: most(zone))
        let open = weather.irrigation, underGlass = weather.irrigationUnderGlass
        let season = (Year.span(above: 5, weather.warmth)?.days ?? 0) / 7
        let people = Double(max(1, household))
        func label(_ id: String) -> String { ObjectLibrary[id]?.label ?? id }
        func animals(_ object: PlanObject) -> Double { object.metadata["animalCount"]?.doubleValue ?? 0 }

        var harvest = Tally(), calories = Tally(), uses = Tally(), sources = Tally(), power = Tally(), tasks = Tally()
        var hay = 0.0, hayWanted = 0.0
        var feed = 0.0, roofs = 0.0, peak = 0.0, batteries = 0.0, tank = 0.0, roofLoss = 0.0
        var watering = [Double](repeating: 0, count: 12)

        let sun = Shade.Sun(plot)
        for object in objects {
            let area = object.footprintAreaM2, id = object.typeId, shaded = Shade.share(on: object, among: objects, sun: sun)
            if let crop = crops[id] {
                let bed = area * crop.bedShare
                // Glass takes most of the edge off a bad climate, not all.
                let bears = crop.covered ? 0.7 + 0.3 * growth : growth * ground * Weather.ripens(id, weather.warmth)
                let kilograms = bed * crop.yield * bears * Shade.bears(shaded)
                harvest.add(id, kilograms)
                calories.add(id, kilograms * crop.kilocalories)
                let months = (crop.covered ? underGlass : open).map { $0 / 1_000 * bed * crop.thirst }
                uses.add("irrigation", months.reduce(0, +))
                watering = zip(watering, months).map(+)
                tasks.add(id, area * crop.hours)
                if id == "hydroponic-tower" { power.add(id, area * 180) }
                if id == "greenhouse" { power.add(id, area * 6) }
            }
            if let time = upkeep[id] { tasks.add(id, time.fixed + time.perM2 * object.floorAreaM2) }
            if roofed.contains(id) { roofs += area }
            hayWanted += animals(object) * (hayEaten[id] ?? 0)

            switch id {
            case "goat-paddock":
                let head = animals(object), milk = head * milkingShare * litresPerMilker
                harvest.add(id, milk); calories.add(id, milk * kilocaloriesPerLitre)
                uses.add("animals", head * 8 * 365 / 1_000)
                // Two kilos of hay a day each; grazing a small paddock saves little.
                feed += head * 2 * 365
                tasks.add(id, head > 0 ? 180 + head * 25 : 0)
            case "poultry-coop":
                let hens = animals(object), eggs = hens * kilogramsOfEggsPerHen
                harvest.add(id, eggs); calories.add(id, eggs * kilocaloriesPerKilogramOfEggs)
                uses.add("animals", hens * 0.3 * 365 / 1_000)
                feed += hens * 0.12 * 365
                tasks.add(id, hens > 0 ? 75 + hens * 1.5 : 0)
            case "hay-meadow":
                hay += area * hayPerM2 * growth * ground
                tasks.add(id, area * hayHours)
            case "apiary":
                let count = Double(hives(in: object)), honey = count * kilogramsOfHoneyPerHive * min(1, growth)
                harvest.add(id, honey); calories.add(id, honey * kilocaloriesPerKilogramOfHoney)
                tasks.add(id, count * 14)
            case "pool":
                // Evaporation and splash over a season, plus a yearly top-up.
                uses.add("pool", area * 1.1)
                power.add(id, 1_100)
            case "solar-array":
                let kw = peakKilowatts(of: object)
                peak += kw
                var share = 1.0
                if object.isRoofMounted, let house = Fronts.host(of: object, among: objects) {
                    let face = Fronts.face(of: house, among: objects, paths: paths, gate: PathsAndFences.gate(objects: objects, plot: plot))
                    share = Sunshine.turned(Fronts.offNoon(house, side: face.side, northAngleDeg: plot.northAngleDeg))
                    roofLoss = 1 - share
                } else {
                    share = Shade.generates(shaded)
                }
                sources.add(id, kw * weather.sunYear * share)
            case "micro-hydro":
                // Ice, floods, leaves in the screen: six tenths of the year.
                if let water = plot.waterfront { sources.add(id, hydroWatts(water) / 1_000 * 8_760 * 0.6) }
            case "battery-room": batteries += 10
            case "rainwater-cistern": tank += Cistern.holds(object)
            case "workshop": power.add(id, 350)
            case "garage": power.add(id, 60)
            case "barn": power.add(id, 150)
            case "banya": uses.add("household", 8)
            default:
                guard let kind = Livestock.on(id), let keep = kind.keep else { break }
                let head = animals(object), kilograms = head * keep.kilograms
                harvest.add(id, kilograms); calories.add(id, kilograms * keep.kilocaloriesPerKilogram)
                uses.add("animals", head * keep.litresPerDay * 365 / 1_000)
                feed += head * keep.feedKilograms
                tasks.add(id, head > 0 ? keep.fixedHours + head * keep.hours : 0)
            }
        }

        let hasHouse = objects.contains { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        if hasHouse {
            // 120 l a day each, and electricity without electric heating:
            // about 1,300 kWh for a house and 900 more for each person in it.
            uses.add("household", people * 120 * 365 / 1_000)
            power.add("household", everydayPower(people: people, in: plot, region))
        }
        let demand = uses.total
        if objects.contains(where: { $0.typeId == "pump" }) { power.add("pump", demand * 0.6) }

        // Land, each square metre once.
        let plotArea = Polygon.area(plot.boundary)
        let standing = objects.filter { !$0.isRoofMounted }
        func area(where test: (PlanObject) -> Bool) -> Double { standing.filter(test).reduce(0) { $0 + $1.footprintAreaM2 } }
        let wet = WaterfrontModel.shoreline(of: plot).map { min(plotArea, Polygon.area($0)) } ?? 0
        let built = area { buildings.contains($0.typeId) && !Placement.waterLovingTypes.contains($0.typeId) }
        let growing = area { (crops[$0.typeId] != nil || $0.typeId == "hay-meadow" || $0.typeId == "woodlot") && !buildings.contains($0.typeId) }
        let grazing = area { Livestock.pastures.contains($0.typeId) || $0.typeId == "apiary" }
        let laid = paths.reduce(0.0) { sum, path in
            sum + zip(path.points, path.points.dropFirst()).reduce(0.0) { $0 + distance($1.0, $1.1) } * path.widthM
        }
        let paved = laid + area { hard.contains($0.typeId) || ($0.typeId == "solar-array") }
        let free = max(0, plotArea - wet - built - growing - grazing - paved)
        // Round the house and the beds grass gets cut, by something with an
        // engine, as often as it grows. What is further off is let stand, and
        // cut once a summer.
        let lawn = min(free, self.lawn(round: standing))
        tasks.add("grass", (lawn * season * 0.5 + (free - lawn)) * 0.0011)
        for fence in fences where fence.fenceType == .perimeter {
            let style = fence.style ?? .rails
            tasks.add(style == .hedge ? "hedge" : "fence", fence.lengthM * style.hoursPerM)
        }

        // Heat comes when it is cold, which is when the sun does not.
        let heat = region.flatMap { Heating.figures(objects: objects, plot: plot, source: heating, region: $0, household: household, insulation: insulation ?? .usual) }
        var seasonal = [Double](repeating: 0, count: 12)
        if let heat {
            for (key, months) in [("heating", heat.chosen.rooms), ("hot-water", heat.chosen.taps), ("cooling", heat.cooling)] where months.reduce(0, +) > 1 {
                power.add(key, months.reduce(0, +))
                seasonal = zip(seasonal, months).map(+)
            }
        }
        let constant = power.total - power["pool"] - seasonal.reduce(0, +)
        let everyday = power.total / 365
        // The pool runs in the warm months, and everything else all year.
        let sunny = weather.sun.map { $0 / max(1, weather.sunYear) }
        let swimming = weather.warmth.map { $0 >= 14 ? 1.0 : 0 }, swims = swimming.reduce(0, +)
        let steady = sources["micro-hydro"], bySun = sources.total - steady
        let months = (0..<12).map { month -> PlanStatistics.Energy.Month in
            let days = Year.monthDays[month], part = days / Year.length
            let used = constant * part + seasonal[month] + power["pool"] * (swims > 0 ? swimming[month] / swims : part)
            let sun = bySun * sunny[month], flow = steady * part
            let own = Sunshine.ownUse(sun: sun / days, steady: flow / days, used: used / days, battery: batteries * 0.9) * days
            return .init(made: sun + flow, used: used, own: own)
        }
        // The same for water: beds in the dry months, the pool while it is
        // full, and people and animals every day.
        let caught = zip(weather.rain, weather.warmth).map { $1 > 0 ? roofs * $0 / 1_000 * 0.8 : 0 }
        let rainUsed = Cistern.gives(caught: caught, wanted: watering, holds: tank).reduce(0, +)
        let everyDay = uses.total - uses["irrigation"] - uses["pool"]
        let drawn = (0..<12).map { month -> Double in
            let part = Year.monthDays[month] / Year.length
            return watering[month] + uses["pool"] * (swims > 0 ? swimming[month] / swims : part) + everyDay * part
        }
        let borne = harvest.order.filter { harvest[$0] > 0 }.map {
            PlanStatistics.Crop(typeId: $0, label: Self.produce[$0] ?? Livestock.on($0)?.keep?.produce ?? label($0), kilograms: harvest[$0], kilocalories: calories[$0])
        }.sorted { $0.kilocalories > $1.kilocalories }
        return PlanStatistics(
            food: .init(
                crops: borne, kilocalories: calories.total, eatenKilocalories: eaten(borne, people: people),
                neededKilocalories: people * kilocaloriesPerPersonPerDay * 365, people: people,
                feedKilograms: feed - min(hay, hayWanted), hayKilograms: hay, hayEaten: min(hay, hayWanted)
            ),
            water: .init(
                uses: uses.flows { Self.waterUse[$0] ?? $0 },
                demand: demand,
                roofCatch: caught.reduce(0, +),
                isRoofCatchStored: objects.contains { $0.typeId == "rainwater-cistern" },
                rainUsed: rainUsed,
                peakDay: zip(drawn, Year.monthDays).map { $0 / $1 }.max() ?? 0, months: drawn
            ),
            energy: .init(
                sources: sources.flows(label), uses: power.flows { Self.powerUse[$0] ?? label($0) },
                produced: sources.total, used: power.total, peakKilowatts: peak,
                batteryDays: everyday > 0 ? batteries * 0.9 / everyday : 0, months: months, roofLoss: roofLoss
            ),
            labour: .init(
                tasks: tasks.flows { ["grass": "Mowing", "hedge": "Cutting the hedge", "fence": "Fence upkeep"][$0] ?? label($0) }.sorted { $0.amount > $1.amount },
                hoursPerWeek: tasks.total / 52
            ),
            land: .init(total: plotArea, buildings: built, growing: growing, animals: grazing, paved: paved, water: wet, open: free),
            heat: heat
        )
    }

    /// Metres of mown grass kept round whatever is walked to.
    static let lawnMargin = 6.0
    /// Let grow on their own, right up to their edges.
    static let wild: Set<String> = ["hay-meadow", "woodlot", "grain-field", "goat-paddock", "cow-pasture"]

    /// Square metres of that, each counted once: in squares of two metres.
    static func lawn(round objects: [PlanObject]) -> Double {
        var near = Set<Int>(), under = Set<Int>()
        let side = 2.0
        func mark(_ box: Rect, in cells: inout Set<Int>) {
            for x in Int((box.minX / side).rounded())..<max(Int((box.minX / side).rounded()), Int((box.maxX / side).rounded())) {
                for y in Int((box.minY / side).rounded())..<max(Int((box.minY / side).rounded()), Int((box.maxY / side).rounded())) { cells.insert(x * 100_003 + y) }
            }
        }
        for object in objects {
            let box = object.transform.aabb
            mark(box, in: &under)
            if !wild.contains(object.typeId) {
                mark(Rect(minX: box.minX - lawnMargin, minY: box.minY - lawnMargin, width: box.width + lawnMargin * 2, height: box.height + lawnMargin * 2), in: &near)
            }
        }
        return Double(near.subtracting(under).count) * side * side
    }

    static let produce: [String: String] = [
        "potato-area": "Potatoes", "grain-field": "Grain", "vegetable-area": "Vegetables", "raised-beds": "Salads & herbs", "vertical-beds": "Strawberries & greens",
        "berry-rows": "Berries", "orchard-trees": "Fruit", "vineyard": "Grapes", "greenhouse": "Tomatoes & cucumbers",
        "hydroponic-tower": "Leafy greens", "goat-paddock": "Goat milk", "poultry-coop": "Eggs", "apiary": "Honey",
    ]
    static let waterUse: [String: String] = [
        "irrigation": "Irrigation", "household": "Household", "animals": "Animals", "pool": "Pool",
    ]

    private struct Tally {
        private(set) var order: [String] = []
        private var amounts: [String: Double] = [:]
        subscript(_ key: String) -> Double { amounts[key] ?? 0 }
        var total: Double { order.reduce(0) { $0 + amounts[$1]! } }
        mutating func add(_ key: String, _ amount: Double) {
            guard amount > 0 else { return }
            if amounts[key] == nil { order.append(key) }
            amounts[key, default: 0] += amount
        }
        func flows(_ label: (String) -> String) -> [PlanStatistics.Flow] {
            order.map { .init(key: $0, label: label($0), amount: amounts[$0]!) }
        }
    }
}
