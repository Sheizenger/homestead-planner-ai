import Foundation

/// What keeps the house warm.
public enum HeatSource: String, CaseIterable, Codable, Sendable {
    case gas, wood, heatPump = "heat-pump", electric

    public var label: String {
        switch self {
        case .gas: return "Mains gas"
        case .wood: return "Firewood"
        case .heatPump: return "Heat pump"
        case .electric: return "Electric heaters"
        }
    }
}

/// A winter's heat, and what it costs each way.
public struct HeatFigures: Equatable, Sendable {
    public struct Option: Equatable, Sendable, Identifiable {
        public var id: HeatSource { source }
        public let source: HeatSource
        /// Cubic metres of gas or of stacked wood, or kilowatt-hours.
        public let amount: Double
        public let usd: Double
    }

    /// Kilowatt-hours of heat a year.
    public let kilowattHours: Double
    /// Kilowatts of heat on the coldest days.
    public let peakKilowatts: Double
    public let floorAreaM2: Double
    /// Stacked cubic metres a year from the plot's own trees: not bought.
    public let ownWood: Double
    public let options: [Option]
    public let chosen: Option
}

public enum Heating {
    /// Watts lost through each square metre of floor for a degree of
    /// difference, air changes in and sun and people off: a house insulated as
    /// new ones have to be. A second storey shares its roof and its ground
    /// floor. An old timber house loses twice as much.
    static func loss(floors: Int) -> Double { floors > 1 ? 1.0 : 1.2 }

    /// Dollars for a kilowatt-hour of gas, and for a stacked cubic metre of
    /// dry firewood. Gas is the household price from globalpetrolprices.com
    /// for 2026 where they have one; for Russia it is what the Moscow region
    /// pays from October 2026, 9.33 roubles a cubic metre with a meter. Wood is
    /// what it sells for in 2026, split and delivered: 145 euros for beech and
    /// 110 for spruce in Germany, 92 in France, 351 zloty for birch in Poland,
    /// 250 to 400 dollars a cord in the United States, 3,000 to 3,500 roubles
    /// and the delivery near Moscow. The rest are estimates.
    static func prices(_ region: CostRegion) -> (gas: Double, wood: Double) {
        switch region.id.prefix(2) {
        case "us": return (0.05, 95)
        case "ca": return (0.04, 85)
        case "de": return (0.114, 140)
        case "fr": return (0.139, 100)
        case "es": return (0.101, 85)
        case "pl": return (0.09, 95)
        case "uk": return (0.090, 130)
        case "ru": return (0.012, 45)
        case "ua": return (0.020, 35)
        case "kz": return (0.008, 35)
        default: return (0.086, 80)
        }
    }

    public static func usual(in region: CostRegion) -> HeatSource {
        ["de", "fr", "es"].contains(region.id.prefix(2)) ? .heatPump : .gas
    }

    /// `nil` for a plan with no house in it.
    public static func figures(objects: [PlanObject], plot: Plot, source: HeatSource?, region: CostRegion) -> HeatFigures? {
        let houses = objects.filter { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        guard !houses.isEmpty else { return nil }
        let warmth = Year.warmth(of: plot), degreeDays = Year.degreeDays(warmth), coldest = warmth.min() ?? 0
        let conductance = houses.reduce(0) { $0 + $1.floorAreaM2 * loss(floors: $1.floors) }
        let heat = conductance * degreeDays * 24 / 1_000
        // The coldest week is some fifteen degrees below its month.
        let peak = conductance * max(0, 20 - (coldest - 15)) / 1_000

        let price = prices(region), power = Utilities.tariff(region).power
        let ownWood = Statistics.firewood(from: objects)
        // The colder outside, the harder a heat pump works for each degree.
        let gain = min(4, max(1.8, 2.9 + coldest * 0.06))
        let options = HeatSource.allCases.map { source -> HeatFigures.Option in
            switch source {
            // 9.3 kWh in a cubic metre, and a condensing boiler.
            case .gas: let fuel = heat / 0.92; return .init(source: source, amount: fuel / 9.3, usd: fuel * price.gas)
            // 1,900 kWh in a stacked cubic metre of dry birch, three quarters of it kept.
            case .wood: let stacked = heat / 0.75 / 1_900; return .init(source: source, amount: stacked, usd: max(0, stacked - ownWood) * price.wood)
            case .heatPump: return .init(source: source, amount: heat / gain, usd: heat / gain * power)
            case .electric: return .init(source: source, amount: heat, usd: heat * power)
            }
        }
        let wanted = source ?? usual(in: region)
        return HeatFigures(
            kilowattHours: heat, peakKilowatts: peak, floorAreaM2: houses.reduce(0) { $0 + $1.floorAreaM2 },
            ownWood: ownWood, options: options, chosen: options.first { $0.source == wanted }!
        )
    }

    /// Kilowatts off the mains on the coldest day.
    static func load(_ heat: HeatFigures) -> Double {
        switch heat.chosen.source {
        case .gas, .wood: return 0
        case .electric: return heat.peakKilowatts
        // At its worst in the cold, when it is needed most.
        case .heatPump: return heat.peakKilowatts / 1.8
        }
    }
}

extension PlanObject {
    /// Storeys, of a house that has more than one.
    public var floors: Int { max(1, Int(metadata["floors"]?.doubleValue ?? 1)) }
    /// Every storey counted: what is lived in, heated and paid for.
    public var floorAreaM2: Double { footprintAreaM2 * Double(floors) }
}
