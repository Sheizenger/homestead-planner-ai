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

/// How warm a house is kept by its walls.
public enum Insulation: String, CaseIterable, Codable, Sendable {
    /// An old timber or block house, one as new ones have to be, and one with
    /// thick walls, triple panes and air changed through a heat exchanger.
    case thin, usual, thick

    var factor: Double {
        switch self {
        case .thin: return 2
        case .usual: return 1
        case .thick: return 0.45
        }
    }
}

/// A year's heat, for the rooms and for the taps, and what it costs each way.
public struct HeatFigures: Equatable, Sendable {
    public struct Option: Equatable, Sendable, Identifiable {
        public var id: HeatSource { source }
        public let source: HeatSource
        /// Cubic metres of gas or of stacked wood, or kilowatt-hours.
        public let amount: Double
        /// All of it, with the electricity it takes at the price of the grid.
        public let usd: Double
        /// The part of it that is not electricity.
        public let fuelUsd: Double
        /// Kilowatt-hours of electricity, January first.
        let rooms: [Double]
        let taps: [Double]
    }

    /// Kilowatt-hours of heat a year for the rooms, and for hot water.
    /// Whether electricity heats the tank while something else heats the house.
    public var isWaterElectric: Bool { chosen.source == .wood && chosen.taps.contains { $0 > 0 } }

    public let kilowattHours: Double
    public let waterKilowattHours: Double
    /// Electricity to cool the rooms where the summer calls for it, by months.
    let cooling: [Double]
    public let insulation: Insulation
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
    /// floor.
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

    /// Kilowatt-hours of heat a person takes out of the hot tap in a year:
    /// some forty litres a day at 55 °C, and what the tank loses. Published
    /// averages run from 600 to 850.
    static let tapHeat = 800.0

    /// `nil` for a plan with no house in it.
    public static func figures(objects: [PlanObject], plot: Plot, source: HeatSource?, region: CostRegion, household: Int = 2, insulation: Insulation = .usual) -> HeatFigures? {
        let houses = objects.filter { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        guard !houses.isEmpty else { return nil }
        let warmth = Year.warmth(of: plot), coldest = warmth.min() ?? 0, area = houses.reduce(0) { $0 + $1.floorAreaM2 }
        let conductance = houses.reduce(0) { $0 + $1.floorAreaM2 * loss(floors: $1.floors) } * insulation.factor
        let monthly = Year.degreeDaysByMonth(warmth).map { $0 * conductance * 24 / 1_000 }, heat = monthly.reduce(0, +)
        // The coldest week is some fifteen degrees below its month.
        let peak = conductance * max(0, 20 - (coldest - 15)) / 1_000
        let taps = Year.monthDays.map { tapHeat * Double(max(1, household)) * $0 / Year.length }, tap = taps.reduce(0, +)

        let price = prices(region), power = plot.gridPower ? Utilities.tariff(region).power : Utilities.generated(region)
        let ownWood = Statistics.firewood(from: objects), none = [Double](repeating: 0, count: 12)
        // The colder outside, the harder a heat pump works for each degree:
        // field tests find 3.1 over a German year. Water has to be hotter than
        // a warm floor, and takes a fifth more.
        let gains = warmth.map { min(4.2, max(1.8, 2.9 + $0 * 0.06)) }
        let options = HeatSource.allCases.map { source -> HeatFigures.Option in
            func option(amount: Double, fuel: Double = 0, rooms: [Double], taps: [Double]) -> HeatFigures.Option {
                .init(source: source, amount: amount, usd: fuel + (rooms.reduce(0, +) + taps.reduce(0, +)) * power, fuelUsd: fuel, rooms: rooms, taps: taps)
            }
            switch source {
            // 9.3 kWh in a cubic metre, and a condensing boiler.
            case .gas:
                let fuel = heat / 0.92 + tap / 0.85
                return option(amount: fuel / 9.3, fuel: fuel * price.gas, rooms: none, taps: none)
            // 1,900 kWh in a stacked cubic metre of dry birch, three quarters
            // of it kept. Nobody lights a stove in July to wash: the tank is
            // an electric one, unless that means running a generator for it.
            case .wood:
                let stacked = (heat / 0.75 + (plot.gridPower ? 0 : tap / 0.6)) / 1_900
                return option(amount: stacked, fuel: max(0, stacked - ownWood) * price.wood, rooms: none, taps: plot.gridPower ? taps : none)
            case .heatPump:
                let rooms = zip(monthly, gains).map(/), water = zip(taps, gains).map { $0 / $1 * 1.2 }
                return option(amount: rooms.reduce(0, +) + water.reduce(0, +), rooms: rooms, taps: water)
            case .electric: return option(amount: heat + tap, rooms: monthly, taps: taps)
            }
        }
        // American homes average 2,000 kWh a year on it, a fifth of their
        // electricity (EIA), over some 167 m² and 550 degree-days above 20 °C.
        let cooling = zip(warmth, Year.monthDays).map { max(0, $0 - 20) * $1 * area * 0.022 * (insulation == .thick ? 0.6 : 1) }
        // Where the power line does not come, the gas main seldom does.
        let wanted = source ?? (plot.gridPower ? usual(in: region) : .wood)
        return HeatFigures(
            kilowattHours: heat, waterKilowattHours: tap, cooling: cooling, insulation: insulation, peakKilowatts: peak, floorAreaM2: area,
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
