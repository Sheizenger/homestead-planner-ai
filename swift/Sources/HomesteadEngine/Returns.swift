import Foundation

/// What a plan gives back in a year, in money.
public struct Returns: Equatable, Sendable {
    public struct Power: Equatable, Sendable {
        /// Panels, batteries, inverter, turbine: to put up what is not there.
        public let costUsd: Double
        /// A year off the bill, less their own upkeep.
        public let savesUsd: Double
        public init(costUsd: Double, savesUsd: Double) { self.costUsd = costUsd; self.savesUsd = savesUsd }
        /// `nil` where they never pay for themselves, or not while they last.
        public var years: Double? {
            guard savesUsd > 0 else { return nil }
            let years = costUsd / savesUsd
            return years <= 30 ? years : nil
        }
    }

    public struct Worth: Equatable, Sendable, Identifiable {
        public var id: String { dish.rawValue }
        public let dish: Statistics.Dish
        public let usd: Double
    }

    /// What people here would have paid in a shop for what they eat of it.
    public let food: [Worth]
    /// Power and water that were not bought.
    public let savedUsd: Double
    /// Seed and feed, and the upkeep of beds, animals, wells and panels. The
    /// house and the drive would be kept up without a garden too.
    public let upkeepUsd: Double
    public let power: Power?

    public var foodUsd: Double { food.reduce(0) { $0 + $1.usd } }
    public var netUsd: Double { foodUsd + savedUsd - upkeepUsd }

    public static let powerPlant: Set<String> = ["solar-array", "battery-room", "inverter-room", "micro-hydro"]
    private static let working: Set<ZoneCategory> = [.foodAnnual, .foodPerennial, .greenhouse, .animal, .water, .energy]

    public init(food: PlanStatistics.Food, cost: CostEstimate, savedUsd: Double, power: Power?, region: CostRegion) {
        let index = Self.shops(region)
        self.food = food.supplies.map { supply in
            let crops = food.crops.filter { Statistics.dish($0.typeId) == supply.dish }
            let all = crops.reduce(0) { $0 + $1.kilograms * (Self.shelf[$1.typeId] ?? 2) }
            return Worth(dish: supply.dish, usd: all * (1 - supply.spare / supply.kilograms) * index)
        }.sorted { $0.usd > $1.usd }
        self.savedUsd = savedUsd
        self.upkeepUsd = cost.rows.filter { $0.category.map(Self.working.contains) == true }.reduce(0) { $0 + $1.annualUsd }
        self.power = power
    }

    /// Dollars a kilogram in an American shop. Potatoes, milk, eggs, flour,
    /// tomatoes, lettuce, strawberries, pork and chicken are the averages of
    /// the Bureau of Labor Statistics for the autumn of 2026; a garden's
    /// vegetables are mostly roots and cabbage, and the rest are estimates.
    static let shelf: [String: Double] = [
        "potato-area": 2.1, "grain-field": 0.8, "vegetable-area": 2.4, "raised-beds": 3, "vertical-beds": 4.3, "hydroponic-tower": 4.3, "greenhouse": 5,
        "berry-rows": 9, "orchard-trees": 3, "vineyard": 4.5, "goat-paddock": 1.1, "cow-pasture": 1.1, "poultry-coop": 3.2,
        "rabbit-hutches": 10, "pigsty": 8, "apiary": 13,
    ]

    /// Food in the shops there against that. Estimates.
    static func shops(_ region: CostRegion) -> Double {
        switch region.id.prefix(2) {
        case "us": return 1
        case "fr": return 0.95
        case "de", "uk", "ca": return 0.85
        case "es": return 0.75
        case "pl": return 0.65
        case "ru": return 0.55
        case "ua", "kz": return 0.45
        default: return 0.75
        }
    }
}
