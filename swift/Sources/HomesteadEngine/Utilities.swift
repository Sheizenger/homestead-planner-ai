import Foundation

/// What the services of a plan come to: metres of each, the connection to ask
/// for, what a year of electricity and water costs, and what is left over.
public struct UtilityFigures: Equatable, Sendable {
    public struct Run: Equatable, Sendable, Identifiable {
        public var id: ServiceKind { kind }
        public let kind: ServiceKind
        public let lengthM: Double
        public let shallowestM: Double
        public let deepestM: Double
        public let installUsd: Double
    }

    /// Kilowatts drawn by one thing at full tilt.
    public struct Load: Equatable, Sendable, Identifiable {
        public var id: String { key }
        public let key: String
        public let label: String
        public let kilowatts: Double
    }

    public let runs: [Run]
    public let frostM: Double
    /// Water pipes that pass a drain, each in a sleeve.
    public let sleeves: Int
    public let isDrainPumped: Bool

    public let loads: [Load]
    /// What the supply has to stand at once: never everything together.
    public let demandKilowatts: Double

    /// Kilowatt-hours a year. What the plan makes goes to its own needs first.
    public let made: Double
    public let used: Double
    public let bought: Double
    public let spare: Double
    /// Cubic metres a year from the street, after the well and the roofs.
    public let waterBought: Double

    public let electricityUsd: Double
    public let waterUsd: Double
    /// What the same year would cost without the panels, the well and the rain.
    public let savedUsd: Double

    public var installUsd: Double { runs.reduce(0) { $0 + $1.installUsd } }
    /// Of the house, when there is one.
    public let heat: HeatFigures?
    /// Gas or firewood. What heats by electricity is in with the electricity.
    public var fuelUsd: Double { heat?.chosen.fuelUsd ?? 0 }
    public var billUsd: Double { electricityUsd + waterUsd + fuelUsd }
    /// No mains: what the plan does not make comes out of a generator.
    public let isOffGrid: Bool
}

/// US dollars for a kilowatt-hour, and for a cubic metre of water in and out.
struct Tariff: Equatable, Sendable {
    let power: Double
    let water: Double
}

public enum Utilities {
    /// Electricity: average household prices, taxes in, March 2026
    /// (globalpetrolprices.com). Water with sewerage: published averages for
    /// the US (about $18 a thousand gallons) and the EU (EurEau, about €4.1 a
    /// cubic metre); the rest are estimates around those.
    static func tariff(_ region: CostRegion) -> Tariff {
        switch region.id.prefix(2) {
        case "us": return Tariff(power: 0.203, water: 4.75)
        case "ca": return Tariff(power: 0.116, water: 3.0)
        case "de": return Tariff(power: 0.387, water: 4.7)
        case "fr": return Tariff(power: 0.248, water: 4.6)
        case "es": return Tariff(power: 0.260, water: 2.5)
        case "pl": return Tariff(power: 0.220, water: 3.4)
        case "uk": return Tariff(power: 0.424, water: 4.8)
        case "ru": return Tariff(power: 0.080, water: 1.1)
        case "ua": return Tariff(power: 0.096, water: 1.2)
        case "kz": return Tariff(power: 0.067, water: 0.5)
        // The world's average household price, for a place not on the list.
        default: return Tariff(power: 0.179, water: 2.5)
        }
    }

    /// The same for a kilowatt-hour out of a small generator: four tenths of a
    /// litre of petrol at the pump prices of 2026, and nothing for its wear.
    static func generated(_ region: CostRegion) -> Double {
        switch region.id.prefix(2) {
        case "us": return 0.38
        case "ca": return 0.48
        case "de", "fr", "uk": return 0.8
        case "es", "pl": return 0.68
        case "ru": return 0.32
        case "ua": return 0.55
        case "kz": return 0.22
        default: return 0.6
        }
    }

    static func load(of object: PlanObject) -> Double {
        switch object.typeId {
        case "workshop": return 3
        case "garage": return 1.5
        case "barn": return 1
        case "pump": return 1.1
        case "pool": return 1.2
        // Stoves are wood-fired; this is light and a kettle.
        case "banya": return 0.5
        case "greenhouse": return 0.5
        // 180 kWh a year from each square metre, over twelve-hour days.
        case "hydroponic-tower": return object.footprintAreaM2 * 0.04
        default: return 0
        }
    }

    public static func figures(objects: [PlanObject], plot: Plot, services: [ServiceLine], statistics: PlanStatistics, household: Int, region: CostRegion) -> UtilityFigures {
        let runs = ServiceKind.allCases.compactMap { kind -> UtilityFigures.Run? in
            let lines = services.filter { $0.kind == kind }
            guard !lines.isEmpty else { return nil }
            let depths = lines.flatMap(\.points).map(\.depth)
            return .init(
                kind: kind, lengthM: lines.reduce(0) { $0 + $1.lengthM },
                shallowestM: depths.min() ?? 0, deepestM: depths.max() ?? 0,
                installUsd: Costs.install(lines, region: region)
            )
        }

        var loads: [UtilityFigures.Load] = []
        if objects.contains(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }) {
            // Hob and oven, a kettle, a washing machine: seven kilowatts, and a
            // little more for each person past the second.
            loads.append(.init(key: "household", label: "Household", kilowatts: 7 + 0.5 * Double(max(0, household - 2))))
        }
        for object in objects {
            let kilowatts = load(of: object)
            guard kilowatts > 0 else { continue }
            if let i = loads.firstIndex(where: { $0.key == object.typeId }) {
                loads[i] = .init(key: loads[i].key, label: loads[i].label, kilowatts: loads[i].kilowatts + kilowatts)
            } else {
                loads.append(.init(key: object.typeId, label: ObjectLibrary[object.typeId]?.label ?? object.typeId, kilowatts: kilowatts))
            }
        }
        let heat = statistics.heat
        if let heat, Heating.load(heat) > 0 { loads.append(.init(key: "heating", label: "Heating", kilowatts: Heating.load(heat))) }
        // A tank with a heater of two kilowatts, unless gas or a heat pump does it.
        if let heat, heat.chosen.source == .electric || heat.chosen.source == .wood && plot.gridPower { loads.append(.init(key: "hot-water", label: "Hot water", kilowatts: 2)) }
        if let heat, heat.cooling.reduce(0, +) > 100 { loads.append(.init(key: "cooling", label: "Air conditioning", kilowatts: max(1, heat.floorAreaM2 * 0.02))) }
        loads.sort { $0.kilowatts > $1.kilowatts }
        // The largest in full, and half of the others with it.
        let demand = (loads.first?.kilowatts ?? 0) + loads.dropFirst().reduce(0) { $0 + $1.kilowatts } * 0.5

        func has(_ id: String) -> Bool { objects.contains { $0.typeId == id } }
        let energy = statistics.energy, water = statistics.water
        let own = energy.own
        let bought = max(0, energy.used - own)

        let waterBought = has("well") ? 0 : max(0, water.demand - water.rainUsed)

        let tariff = tariff(region)
        // With its own septic tank it pays for the water in, not for the way out.
        let perCubicMetre = tariff.water * (has("septic") ? 0.5 : 1)
        let electricityUsd = bought * (plot.gridPower ? tariff.power : generated(region)), waterUsd = waterBought * perCubicMetre
        return UtilityFigures(
            runs: runs, frostM: Services.frostDepth(of: plot),
            sleeves: Services.waterDrainCrossings(services), isDrainPumped: services.contains { $0.pumped },
            loads: loads, demandKilowatts: demand,
            made: energy.produced, used: energy.used, bought: bought, spare: max(0, energy.produced - own),
            waterBought: waterBought,
            electricityUsd: electricityUsd, waterUsd: waterUsd,
            savedUsd: energy.used * (plot.gridPower ? tariff.power : generated(region)) + water.demand * tariff.water - electricityUsd - waterUsd,
            heat: heat, isOffGrid: !plot.gridPower
        )
    }
}
