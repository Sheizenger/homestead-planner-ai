import Foundation

/// What the owner knows things to cost here, in place of the table's figures.
/// For one thing of a type, built and paid for, so no wage index is applied
/// to it.
public struct PriceBook: Equatable, Codable, Sendable {
    public var landPerM2: Money?
    /// By the catalogue's type, and by `Stages.driveKey` and its like.
    public var each: [String: Money]

    public init(landPerM2: Money? = nil, each: [String: Money] = [:]) {
        self.landPerM2 = landPerM2
        self.each = each
    }

    public var isEmpty: Bool { landPerM2 == nil && each.isEmpty }
}

/// Nobody builds a homestead in one go. This is the order it is usually done
/// in, what each part costs, and when the money for it will be there.
public struct BuildStage: Equatable, Sendable, Identifiable {
    public enum Kind: Int, CaseIterable, Codable, Sendable, Identifiable {
        /// The way in and what is dug in: once, before anything stands on it.
        case ground = 1
        case house
        /// Early, because trees take years over it.
        case garden
        case yard
        case comfort
        public var id: Int { rawValue }

        public var title: String {
            switch self {
            case .ground: return "Road, fence, water and drains"
            case .house: return "The house"
            case .garden: return "The garden"
            case .yard: return "Outbuildings and animals"
            case .comfort: return "Comfort"
            }
        }
    }

    public struct Item: Equatable, Sendable, Identifiable {
        /// The thing's own id on the plan, or one of the keys of `Stages`.
        public let id: String
        /// What its price is kept under.
        public let key: String
        public let label: String
        public let costUsd: Double
        public let isOwnPrice: Bool
        public let isObject: Bool
    }

    public let kind: Kind
    public let items: [Item]
    public var id: Int { kind.rawValue }
    public var costUsd: Double { items.reduce(0) { $0 + $1.costUsd } }
}

/// Money put by, and money coming in.
public struct Budget: Equatable, Codable, Sendable {
    public var saved: Money
    public var yearly: Money
    public init(saved: Money = Money(0), yearly: Money = Money(0)) { self.saved = saved; self.yearly = yearly }
    public var isEmpty: Bool { saved.amount <= 0 && yearly.amount <= 0 }
}

public enum Stages {
    public static let pathsKey = "paths", fenceKey = "fence", servicesKey = "services"

    /// When a kind of thing is usually built, unless its owner says otherwise.
    public static func usual(for typeId: String, hasGrid: Bool = true) -> BuildStage.Kind {
        switch typeId {
        case "house", "house-l": return .house
        // Somewhere to lock the tools up comes before everything.
        case "well", "pump", "water-tank", "septic", "shed", "generator": return .ground
        case "solar-array", "battery-room", "inverter-room", "micro-hydro": return hasGrid ? .comfort : .house
        case "compost", "rainwater-cistern": return .garden
        case "patio", "gazebo", "pool", "banya", "smokehouse", "dock": return .comfort
        default:
            switch ObjectLibrary[typeId]?.category {
            case .foodAnnual, .foodPerennial, .greenhouse: return .garden
            default: return .yard
            }
        }
    }

    /// Where the owner put it, or else where it usually goes. What is on the
    /// roof cannot come before the roof.
    public static func kind(of object: PlanObject, hasGrid: Bool = true) -> BuildStage.Kind {
        let chosen = object.metadata["stage"]?.doubleValue.flatMap { BuildStage.Kind(rawValue: Int($0)) } ?? usual(for: object.typeId, hasGrid: hasGrid)
        return object.isRoofMounted && chosen.rawValue < BuildStage.Kind.house.rawValue ? .house : chosen
    }

    public static func compute(
        objects: [PlanObject], paths: [PathEntity], fences: [Fence], services: [ServiceLine], region: CostRegion,
        prices: PriceBook? = nil, existing: Set<String> = [], hasGrid: Bool = true, insulation: Insulation? = nil
    ) -> [BuildStage] {
        var items: [BuildStage.Kind: [BuildStage.Item]] = [:]
        var stageOf: [String: BuildStage.Kind] = [:]
        for object in objects {
            let kind = kind(of: object, hasGrid: hasGrid)
            stageOf[object.id] = kind
            guard !existing.contains(object.id), let price = Costs.price(of: object, region: region, prices: prices, insulation: insulation) else { continue }
            items[kind, default: []].append(.init(
                id: object.id, key: object.typeId, label: object.label, costUsd: price.install, isOwnPrice: prices?.each[object.typeId] != nil, isObject: true
            ))
        }

        func add(_ kind: BuildStage.Kind, _ key: String, _ label: String, _ cost: Double, isOwn: Bool = false) {
            guard cost > 0 else { return }
            items[kind, default: []].append(.init(id: "\(key)-\(kind.rawValue)", key: key, label: label, costUsd: cost, isOwnPrice: isOwn, isObject: false))
        }
        // A path is laid with the thing it leads to; the drive comes first.
        let ways = shares(prices?.each[pathsKey]?.usd, of: paths.map { path in
            let owner = path.id == "path-driveway" ? .ground : path.id == "path-entrance" || path.id == "path-link" ? .house : stageOf[String(path.id.dropFirst(5))] ?? .garden
            return (owner, Costs.price(of: path, region: region).install)
        })
        for (kind, cost) in ways { add(kind, pathsKey, kind == .ground ? "Drive" : "Paths", cost, isOwn: prices?.each[pathsKey] != nil) }
        let enclosures = shares(prices?.each[fenceKey]?.usd, of: fences.map { fence in
            (fence.fenceType == .perimeter ? .ground : stageOf[String(fence.id.dropFirst(6))] ?? .yard, Costs.price(of: fence, region: region).install)
        })
        for (kind, cost) in enclosures { add(kind, fenceKey, "Fencing", cost, isOwn: prices?.each[fenceKey] != nil) }
        add(.ground, servicesKey, "Pipes & cables", services.isEmpty ? 0 : prices?.each[servicesKey]?.usd ?? Costs.install(services, region: region), isOwn: prices?.each[servicesKey] != nil)

        return BuildStage.Kind.allCases.compactMap { kind in
            guard let found = items[kind], !found.isEmpty else { return nil }
            return BuildStage(kind: kind, items: found.sorted { $0.costUsd != $1.costUsd ? $0.costUsd > $1.costUsd : $0.id < $1.id })
        }
    }

    /// Sums by stage; the owner's price for all of it is shared out the same way.
    private static func shares(_ own: Double?, of parts: [(BuildStage.Kind, Double)]) -> [(BuildStage.Kind, Double)] {
        let total = parts.reduce(0) { $0 + $1.1 }, factor = own.map { total > 0 ? $0 / total : 0 } ?? 1
        let sums = Dictionary(parts, uniquingKeysWith: +)
        return BuildStage.Kind.allCases.compactMap { kind in sums[kind].map { (kind, $0 * factor) } }
    }

    /// In how many years each stage is paid for: 0 is now. `nil` is never.
    public static func years(of stages: [BuildStage], on budget: Budget) -> [BuildStage.Kind: Int?] {
        var spent = 0.0, found: [BuildStage.Kind: Int?] = [:]
        for stage in stages {
            spent += stage.costUsd
            let short = spent - budget.saved.usd
            let years: Int? = short <= 0.5 ? 0 : budget.yearly.usd > 0 ? Int((short / budget.yearly.usd).rounded(.up)) : nil
            found[stage.kind] = .some(years)
        }
        return found
    }

    /// What stands once a stage is done: everything of it and before it, and
    /// everything that was there to begin with.
    public static func standing(after stage: BuildStage.Kind, objects: [PlanObject], existing: Set<String>, hasGrid: Bool = true) -> Set<String> {
        Set(objects.filter { existing.contains($0.id) || kind(of: $0, hasGrid: hasGrid).rawValue <= stage.rawValue }.map(\.id))
    }
}

/// How long the ground takes to give what it can. The figures elsewhere are
/// for a garden grown up.
public enum Growth {
    /// Of a full crop, in each summer from the first. Ordinary figures of
    /// nurseries: apples on a middling stock, currants, vines.
    static func shares(of typeId: String) -> [Double] {
        switch typeId {
        case "orchard-trees": return [0, 0, 0.05, 0.15, 0.3, 0.45, 0.6, 0.75, 0.9]
        case "berry-rows": return [0, 0.35, 0.75]
        case "vineyard": return [0, 0, 0.25, 0.6, 0.85]
        // New ground is poor, weedy ground.
        case "vegetable-area", "raised-beds": return [0.7, 0.9]
        case "potato-area", "grain-field": return [0.8, 0.95]
        case "apiary": return [0.4]
        default: return []
        }
    }

    public static func share(of typeId: String, inSummer summer: Int) -> Double {
        let shares = shares(of: typeId)
        return summer >= 1 && summer <= shares.count ? shares[summer - 1] : summer < 1 ? 0 : 1
    }

    /// Share of the year's food in each summer from the first, until it stops
    /// growing.
    public static func coverage(_ food: PlanStatistics.Food) -> [Double] {
        guard food.neededKilocalories > 0 else { return [] }
        let last = (food.crops.map { shares(of: $0.typeId).count }.max() ?? 0) + 1
        return (1...last).map { summer in Statistics.eaten(food.crops, people: food.people) { share(of: $0, inSummer: summer) } / food.neededKilocalories }
    }
}
