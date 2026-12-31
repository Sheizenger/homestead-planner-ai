import Foundation

/// Category strings (e.g. `animal`) and specific catalog type ids (e.g.
/// `well`, `septic`) both work as matchers — a single list drives both
/// placement scoring (`Placement.swift`) and post-hoc warnings, per the
/// TypeScript handoff note's "single source of truth". Ported from
/// `src/domain/constraints.ts`, generated from its data rather than
/// retyped — `ConstraintsParityTests` holds this against that source.
public struct Constraint: Equatable, Sendable {
    public let id: String
    public let kind: ConstraintKind
    public let subjectTypes: [String]
    public let relatedTypes: [String]
    /// `separation`/`safety` rules: violated closer than this.
    public let minDistance: Double?
    /// `adjacency` rules: violated farther than this.
    public let maxDistance: Double?
    /// Hard constraints are enforced as placement filters, not just warnings.
    public let hard: Bool
    public let severity: WarningSeverity
    public let message: String
}

extension Constraint {
    /// Herbs are wanted near the kitchen, not near the garage; and a
    /// greenhouse can have its water and its light from the house.
    var nearTheHouseItself: Constraint {
        let houses = ObjectLibrary.houseTypeIDs.sorted()
        let related = id == "kitchen-garden-adjacency" ? houses : id == "greenhouse-utility-adjacency" ? relatedTypes + houses : relatedTypes
        return Constraint(
            id: id, kind: kind, subjectTypes: subjectTypes, relatedTypes: related, minDistance: minDistance,
            maxDistance: maxDistance, hard: hard, severity: severity, message: message
        )
    }

    /// What goes for the goats' shelter goes for a sty and a byre.
    var withNewShelters: Constraint {
        func more(_ types: [String]) -> [String] { types.contains("goat-shelter") ? types + Livestock.newShelters : types }
        return Constraint(
            id: id, kind: kind, subjectTypes: more(subjectTypes), relatedTypes: more(relatedTypes), minDistance: minDistance,
            maxDistance: maxDistance, hard: hard, severity: severity, message: message
        )
    }
}

public enum ConstraintKind: String, CaseIterable, Codable, Sendable {
    case adjacency, separation, sunlight, access, safety
}

public struct BoundarySetback: Equatable, Sendable {
    public let id: String
    /// Type ids or categories this setback applies to.
    public let appliesTo: [String]
    public let minDistanceM: Double
    public let severity: WarningSeverity
    public let message: String
    /// Asked for along the road alone, not towards the neighbours.
    public var isRoadOnly = false
}

/// Which jurisdiction's fire-safety/sanitary/boundary-setback norms layer on
/// top of the baseline `Constraints.all`/`boundarySetbacks`. `.generic` adds
/// nothing — it is exactly that baseline, which is what the golden fixtures
/// are pinned against, so it must stay the default everywhere.
///
/// Every number in every non-`.generic` case below is planning guidance,
/// confirmed with the user as a deliberately simplified reading of a real
/// code family rather than a citation to a specific clause — never
/// certified compliance. Each one's message says so explicitly (matching
/// `RECOMMENDED_M2_PER_PERSON`'s existing wording) and names what to check
/// before relying on it for real construction.
public enum RegulatoryRegion: String, CaseIterable, Codable, Sendable {
    case generic
    /// Russia: the sanitary distances of SP 53.13330 for a garden plot.
    case ruSanPiN = "ru-sanpin"
    /// Germany — `Abstandsflächenrecht`, the building-to-boundary setback
    /// each `Landesbauordnung` sets, which actually scales with wall
    /// height and differs by state; collapsed here to a commonly-cited
    /// flat minimum for a single-story dwelling.
    case deGeneric = "de-generic"
    /// Spain — the building-to-boundary separation a municipal `PGOU`
    /// (Plan General de Ordenación Urbana) typically sets for detached
    /// rural/residential construction; varies by municipality.
    case esGeneric = "es-generic"
    /// The United States, where it is the county and the state that decide.
    case usGeneric = "us-generic"
}

public enum Constraints {
    /// How separation and setback rules are applied — both how the distance
    /// is measured and how hard a shortfall counts against a candidate site.
    ///
    /// The frozen web app measures every one of them centre to centre, which
    /// makes the requirement scale with the size of the objects instead of
    /// staying the distance it says it is: on an ordinary 80 × 60 plot that
    /// leaves a pool 5.7 m from a goat paddock satisfying a 12 m
    /// animal-to-leisure separation, and a house 6.6 m from a shed satisfying
    /// an 8 m *fire* separation — eight real violations in one plan, none of
    /// them reported. It also penalises a shortfall linearly, so being a metre
    /// short and being flat against the fence differ only by a factor of
    /// twelve, which a single strong access or sun pull outbids either way.
    /// Measured, not guessed: `SeparationQualityTests` is the measurement.
    ///
    /// `.frozen` exists because the 48 golden fixtures are that behaviour, and
    /// they are the port's completion criterion — reproducing the frozen app
    /// exactly is a claim worth keeping provable. Everything else, the app
    /// included, uses `.corrected`: wall to wall, fence to fence, which is
    /// what every norm these constraints quote actually means.
    public enum SeparationPolicy: String, CaseIterable, Codable, Sendable {
        case frozen
        case corrected
    }

    /// The gap between two objects, as `policy` measures it.
    public static func separation(_ a: Transform, _ b: Transform, _ policy: SeparationPolicy) -> Double {
        switch policy {
        case .frozen: return distance(a.center, b.center)
        case .corrected:
            guard a.isSquareOn, b.isSquareOn else { return Polygon.clearance(a.corners, b.corners) }
            let a = a.aabb, b = b.aabb
            let across = max(0, a.minX - b.maxX, b.minX - a.maxX), along = max(0, a.minY - b.maxY, b.minY - a.maxY)
            return (across * across + along * along).squareRoot()
        }
    }

    /// The gap between an object and the plot boundary, as `policy` measures
    /// it. `nil` for a plot with no boundary to measure to.
    public static func boundaryClearance(_ transform: Transform, boundary: [Point], _ policy: SeparationPolicy) -> Double? {
        switch policy {
        case .frozen: return Polygon.distanceToBoundary(transform.center, polygon: boundary)
        case .corrected: return Polygon.clearanceToBoundary(transform.corners, polygon: boundary)
        }
    }

    /// How far something is from the line a setback is measured from.
    static func clearance(_ transform: Transform, for setback: BoundarySetback, on plot: Plot, _ policy: SeparationPolicy) -> Double? {
        guard setback.isRoadOnly else { return boundaryClearance(transform, boundary: plot.boundary, policy) }
        guard let road = PathsAndFences.roadSide(of: plot) else { return nil }
        return transform.corners.map { distance($0, Polygon.project($0, onto: road.0, road.1)) }.min()
    }

    /// A fenced meadow is ground and not a building: it may run up to the
    /// neighbour's fence, and it is the shed on it that has to keep away.
    static func applies(_ setback: BoundarySetback, to entry: ObjectLibrary.Entry, _ policy: SeparationPolicy) -> Bool {
        matches(entry, setback.appliesTo) && (policy == .frozen || !Livestock.pastures.contains(entry.id) || setback.appliesTo.contains(entry.id))
    }

    /// The closest to any side something may be built.
    static func margin(for entry: ObjectLibrary.Entry, in region: RegulatoryRegion, atLeast least: Double) -> Double {
        boundarySetbacks(for: region).filter { !$0.isRoadOnly && applies($0, to: entry, .corrected) }.map(\.minDistanceM).reduce(least, max)
    }

    /// Written in a building code, and so the last thing to give way when
    /// there is not room for everything. The rest is for comfort.
    static let norms: Set<String> = [
        "ru-banya-house", "ru-well-compost", "ru-setback-animals", "ru-setback-outbuilding", "ru-setback-road",
        "us-fire-house-outbuilding", "us-fire-outbuilding-mutual", "us-well-drainfield", "us-setback-outbuilding", "us-setback-animals", "us-setback-septic",
        "setback-house", "de-setback-house", "es-setback-house",
    ]

    /// How much of a plot may be built over, where there is a figure for it.
    static func builtShare(for region: RegulatoryRegion) -> Double? { region == .ruSanPiN ? 0.3 : nil }

    /// The same together with everything paved.
    static func hardShare(for region: RegulatoryRegion) -> Double? { region == .ruSanPiN ? 0.5 : nil }

    /// True if `entry`'s id or category appears in `list` — the matcher both
    /// placement and warnings use to test a `Constraint` or
    /// `BoundarySetback`'s `subjectTypes`/`relatedTypes`/`appliesTo`.
    public static func matches(_ entry: ObjectLibrary.Entry, _ list: [String]) -> Bool {
        list.contains(entry.id) || list.contains(entry.category.rawValue)
    }

    public static let all: [Constraint] = [
        Constraint(
            id: "well-septic-separation",
            kind: .separation,
            subjectTypes: ["well"],
            relatedTypes: ["septic"],
            minDistance: 15,
            maxDistance: nil,
            hard: true,
            severity: .critical,
            message: "Well is closer than the 15 m safe minimum separation from the septic system."
        ),
        Constraint(
            id: "well-tank-water-quality",
            kind: .separation,
            subjectTypes: ["well"],
            relatedTypes: ["compost"],
            minDistance: 10,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Well is close to the compost yard; runoff could affect water quality."
        ),
        Constraint(
            id: "animal-residential-separation",
            kind: .separation,
            subjectTypes: ["animal"],
            relatedTypes: ["residential"],
            minDistance: 10,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Animal zone is close to the house; expect noise and odor at this distance."
        ),
        Constraint(
            id: "animal-leisure-separation",
            kind: .separation,
            subjectTypes: ["animal"],
            relatedTypes: ["leisure"],
            minDistance: 12,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Animal zone is close to a leisure area; odor may reduce comfort there."
        ),
        Constraint(
            id: "compost-residential-separation",
            kind: .separation,
            subjectTypes: ["compost"],
            relatedTypes: ["residential"],
            minDistance: 6,
            maxDistance: nil,
            hard: false,
            severity: .info,
            message: "Compost yard is close to the house."
        ),
        Constraint(
            id: "compost-leisure-separation",
            kind: .separation,
            subjectTypes: ["compost"],
            relatedTypes: ["leisure"],
            minDistance: 8,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Compost yard is close to a leisure area; odor may be noticeable."
        ),
        Constraint(
            id: "generator-noise-separation",
            kind: .separation,
            subjectTypes: ["generator"],
            relatedTypes: ["residential", "leisure"],
            minDistance: 8,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Backup generator is close to a quiet zone; expect noise when running."
        ),
        Constraint(
            id: "kitchen-garden-adjacency",
            kind: .adjacency,
            subjectTypes: ["raised-beds"],
            relatedTypes: ["residential"],
            minDistance: nil,
            maxDistance: 20,
            hard: false,
            severity: .info,
            message: "Kitchen garden is far from the house, adding daily walking distance."
        ),
        Constraint(
            id: "greenhouse-utility-adjacency",
            kind: .adjacency,
            subjectTypes: ["greenhouse", "hydroponic-tower"],
            relatedTypes: ["water", "energy"],
            minDistance: nil,
            maxDistance: 30,
            hard: false,
            severity: .info,
            message: "Greenhouse is far from water/power utilities, complicating irrigation and heating runs."
        ),
        Constraint(
            id: "solar-battery-adjacency",
            kind: .adjacency,
            subjectTypes: ["solar-array"],
            relatedTypes: ["battery-room"],
            minDistance: nil,
            maxDistance: 12,
            hard: false,
            severity: .caution,
            message: "Solar array is far from the battery room, increasing cable losses and cost."
        ),
        Constraint(
            id: "well-pump-adjacency",
            kind: .adjacency,
            subjectTypes: ["well"],
            relatedTypes: ["pump"],
            minDistance: nil,
            maxDistance: 8,
            hard: false,
            severity: .caution,
            message: "Well is far from the pump house."
        ),
        Constraint(
            id: "pump-tank-adjacency",
            kind: .adjacency,
            subjectTypes: ["pump"],
            relatedTypes: ["water-tank"],
            minDistance: nil,
            maxDistance: 10,
            hard: false,
            severity: .info,
            message: "Pump is far from the water tank."
        ),
        Constraint(
            id: "fire-house-outbuilding-separation",
            kind: .safety,
            subjectTypes: ["house", "house-l"],
            relatedTypes: ["barn", "shed", "woodshed", "goat-shelter", "poultry-coop", "banya", "smokehouse"],
            minDistance: 8,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Fire-safety guidance recommends greater separation between the house and combustible outbuildings (typically 8-15 m depending on materials)."
        ),
        Constraint(
            id: "fire-outbuilding-mutual-separation",
            kind: .safety,
            subjectTypes: ["barn", "shed", "woodshed", "goat-shelter", "poultry-coop", "banya", "smokehouse"],
            relatedTypes: ["barn", "shed", "woodshed", "goat-shelter", "poultry-coop", "banya", "smokehouse"],
            minDistance: 6,
            maxDistance: nil,
            hard: false,
            severity: .info,
            message: "Fire-safety guidance recommends at least 6 m between combustible outbuildings."
        ),
        Constraint(
            id: "banya-woodshed-clearance",
            kind: .safety,
            subjectTypes: ["banya", "smokehouse"],
            relatedTypes: ["woodshed"],
            minDistance: 5,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "A wood-fired firebox this close to stored firewood is a fire risk."
        ),
        Constraint(
            id: "apiary-people-separation",
            kind: .safety,
            subjectTypes: ["apiary"],
            relatedTypes: ["leisure", "residential"],
            minDistance: 8,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Beehives this close to a house entrance or leisure area risk stings from foraging bees crossing paths with people."
        ),
        Constraint(
            id: "generator-electrical-fire-clearance",
            kind: .safety,
            subjectTypes: ["generator"],
            relatedTypes: ["house", "house-l", "barn", "shed", "woodshed"],
            minDistance: 3,
            maxDistance: nil,
            hard: true,
            severity: .critical,
            message: "Fuel-fired generators need at least 3 m clearance from combustible structures — exhaust heat and fuel are a fire/electrical hazard at this distance."
        ),
        Constraint(
            id: "generator-woodshed-clearance",
            kind: .safety,
            subjectTypes: ["generator"],
            relatedTypes: ["woodshed"],
            minDistance: 5,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Stored firewood this close to a fuel-fired generator is a fire risk."
        ),
        Constraint(
            id: "battery-woodshed-clearance",
            kind: .safety,
            subjectTypes: ["battery-room"],
            relatedTypes: ["woodshed"],
            minDistance: 2,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Battery storage next to firewood is a fire risk; keep some clearance."
        ),
        Constraint(
            id: "pool-electrical-clearance",
            kind: .safety,
            subjectTypes: ["pool"],
            relatedTypes: ["solar-array", "battery-room", "inverter-room", "generator"],
            minDistance: 3,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Electrical safety codes require clearance between pools and mains-connected electrical equipment."
        ),
        Constraint(
            id: "cistern-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["rainwater-cistern"],
            relatedTypes: ["residential"],
            minDistance: nil,
            maxDistance: 10,
            hard: false,
            severity: .info,
            message: "Rainwater cistern is far from the house, requiring a longer downspout/gutter run."
        ),
        Constraint(
            id: "hydro-battery-adjacency",
            kind: .adjacency,
            subjectTypes: ["micro-hydro"],
            relatedTypes: ["battery-room"],
            minDistance: nil,
            maxDistance: 15,
            hard: false,
            severity: .caution,
            message: "Micro-hydro turbine is far from the battery room, increasing cable losses and cost."
        ),
    ]

    public static let boundarySetbacks: [BoundarySetback] = [
        BoundarySetback(
            id: "setback-house",
            appliesTo: ["house", "house-l"],
            minDistanceM: 3,
            severity: .caution,
            message: "is closer than the typical 3 m property-line setback for a dwelling."
        ),
        BoundarySetback(
            id: "setback-outbuilding",
            appliesTo: ["storage", "animal", "banya"],
            minDistanceM: 4,
            severity: .caution,
            message: "is closer than the typical 4 m setback for outbuildings/animal housing from the neighboring boundary."
        ),
        BoundarySetback(
            id: "setback-perennial",
            appliesTo: ["food-perennial"],
            minDistanceM: 2,
            severity: .info,
            message: "is close enough to the boundary that mature trees/vines may overhang neighboring land."
        ),
        BoundarySetback(
            id: "setback-well",
            appliesTo: ["well"],
            minDistanceM: 5,
            severity: .caution,
            message: "is closer than the typical 5 m sanitary setback for a well from the property line."
        ),
        BoundarySetback(
            id: "setback-septic",
            appliesTo: ["septic"],
            minDistanceM: 2,
            severity: .caution,
            message: "is closer than the typical 2 m setback for a septic system from the property line."
        ),
        BoundarySetback(
            id: "setback-pool",
            appliesTo: ["pool"],
            minDistanceM: 2,
            severity: .info,
            message: "is close to the boundary — keep clearance for maintenance access and safety."
        ),
    ]

    /// `all`, with `region`'s own rules replacing whichever baseline entries
    /// it names more specifically (by id) and adding the rest. `.generic`
    /// overrides and adds nothing, so it reproduces `all` exactly — the
    /// golden fixtures depend on that.
    /// Rules the frozen web app does not have, and should.
    ///
    /// `SeparationPolicy` already selects between the frozen app's reading of
    /// the rules and the corrected one; these are part of the corrected
    /// rulebook rather than of the measurement, but they belong to the same
    /// choice — `.frozen` is "the planner as shipped", which the golden
    /// fixtures pin, and `.corrected` is "the planner as it should be".
    ///
    /// The pool is the case that forced this. Measured over eight plans on an
    /// 80 x 60 plot, it landed 20-37 m from the house and 6-12 m from the
    /// nearest animal pen or vegetable bed, because the only rule touching it
    /// was a soft 12 m animal-to-leisure separation and nothing at all pulled
    /// it toward the house. Nobody builds a pool at the bottom of the garden
    /// next to the goats.
    ///
    /// A second, stronger pool-to-animal separation was tried first and made
    /// it worse — 31-43 m from the house — because it simply outbid the pull
    /// toward the house and the pool fled to an empty corner. The existing
    /// 12 m animal-to-leisure rule already covers that side; what was missing
    /// was the pull, so that is all this adds.
    private static let correctedAdditions: [Constraint] = [
        Constraint(
            id: "pool-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["pool"],
            relatedTypes: ["house", "house-l"],
            minDistance: nil,
            maxDistance: 16,
            hard: false,
            severity: .caution,
            message: "Swimming pool is a long way from the house — a wet walk, and nobody can keep an eye on it."
        ),
        Constraint(
            id: "patio-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["patio"],
            relatedTypes: ["house", "house-l"],
            minDistance: nil,
            maxDistance: 5,
            hard: false,
            severity: .caution,
            message: "The terrace stands away from the house, and every plate is carried out to it."
        ),
        Constraint(
            id: "vertical-beds-adjacency",
            kind: .adjacency,
            subjectTypes: ["vertical-beds"],
            relatedTypes: ["residential"],
            minDistance: nil,
            maxDistance: 18,
            hard: false,
            severity: .info,
            message: "Vertical beds are a long way from the house, and they are picked from every day."
        ),
        Constraint(
            id: "goats-roof-adjacency",
            kind: .adjacency,
            subjectTypes: ["goat-shelter"],
            relatedTypes: ["goat-paddock"],
            minDistance: nil,
            maxDistance: 4,
            hard: false,
            severity: .info,
            message: "Goat shelter stands away from the paddock, and has to be next to it."
        ),
        Constraint(
            id: "cows-roof-adjacency",
            kind: .adjacency,
            subjectTypes: ["cow-byre"],
            relatedTypes: ["cow-pasture"],
            minDistance: nil,
            maxDistance: 4,
            hard: false,
            severity: .info,
            message: "The byre stands away from the pasture, and has to be next to it."
        ),
        // Manure is what spoils a shallow well. The US EPA keeps one 50 ft
        // from a livestock yard, and most countries say as much or more.
        Constraint(
            id: "well-animal-separation",
            kind: .separation,
            subjectTypes: ["well"],
            relatedTypes: ["goat-shelter", "goat-paddock", "poultry-coop", "rabbit-hutches", "pigsty", "cow-byre", "cow-pasture"],
            minDistance: 15,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Well is closer than 15 m to the animals: what they leave gets into the water."
        ),
        Constraint(
            id: "compost-beds-adjacency",
            kind: .adjacency,
            subjectTypes: ["compost"],
            relatedTypes: ["raised-beds", "vertical-beds", "vegetable-area", "potato-area", "greenhouse", "berry-rows"],
            minDistance: nil,
            maxDistance: 10,
            hard: false,
            severity: .info,
            message: "Compost is a long way from the beds, and every barrow of it goes there."
        ),
        Constraint(
            id: "woodshed-stove-adjacency",
            kind: .adjacency,
            subjectTypes: ["woodshed"],
            relatedTypes: ["house", "house-l", "banya"],
            minDistance: nil,
            maxDistance: 12,
            hard: false,
            severity: .info,
            message: "The woodshed is a long way from any stove, and it is walked to every winter day."
        ),
        Constraint(
            id: "cellar-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["cellar"],
            relatedTypes: ["house", "house-l"],
            minDistance: nil,
            maxDistance: 15,
            hard: false,
            severity: .info,
            message: "The cellar is a long way from the kitchen."
        ),
        Constraint(
            id: "vegetables-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["vegetable-area"],
            relatedTypes: ["house", "house-l"],
            minDistance: nil,
            maxDistance: 30,
            hard: false,
            severity: .info,
            message: "The vegetables are a long way from the house, and in summer they are seen to every day."
        ),
        Constraint(
            id: "septic-house-separation",
            kind: .separation,
            subjectTypes: ["septic"],
            relatedTypes: ["house", "house-l"],
            minDistance: 3,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "The septic tank is dug in right by the foundations. Most codes want 3 m or more between them."
        ),
        // Two in a hundred is the fall a 110 mm drain wants.
        Constraint(
            id: "septic-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["septic"],
            relatedTypes: ["house", "house-l"],
            minDistance: nil,
            maxDistance: 25,
            hard: false,
            severity: .info,
            message: "The septic tank is a long way from the house: a drain falls 2 cm a metre, and at the far end of a long one the tank sits deep."
        ),
        Constraint(
            id: "well-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["well"],
            relatedTypes: ["house", "house-l"],
            minDistance: nil,
            maxDistance: 25,
            hard: false,
            severity: .info,
            message: "The well is a long way from the house, and every metre of its pipe is dug in below the frost."
        ),
        Constraint(
            id: "banya-house-adjacency",
            kind: .adjacency,
            subjectTypes: ["banya"],
            relatedTypes: ["house", "house-l"],
            minDistance: nil,
            maxDistance: 35,
            hard: false,
            severity: .info,
            message: "The bathhouse is a long way from the house, and people come back from it in a towel."
        ),
        Constraint(
            id: "pool-cultivation-separation",
            kind: .separation,
            subjectTypes: ["pool"],
            relatedTypes: ["foodAnnual", "compost"],
            minDistance: 8,
            maxDistance: nil,
            hard: false,
            severity: .caution,
            message: "Swimming pool sits in among the beds — splash-out carries pool chemicals into cultivated soil."
        ),
    ]

    public static func all(for region: RegulatoryRegion, policy: SeparationPolicy = .corrected) -> [Constraint] {
        policy == .frozen ? all(for: region) : all(for: region).map(\.withNewShelters).map(\.nearTheHouseItself)
            // Russia has its own figure for that one.
            + correctedAdditions.filter { region != .ruSanPiN || $0.id != "septic-house-separation" }
    }

    /// What one more thing would be tied to, on a plan with `placed` on it.
    ///
    /// A greenhouse wants a tap within reach, not every tap, tank and battery
    /// on the plot: whichever of them is nearest is the one that counts.
    struct Tie {
        let ruleId: String
        /// Near enough to any of these will do.
        let to: [(typeId: String, transform: Transform)]
        let most: Double

        func shortest(from transform: Transform) -> (typeId: String, distance: Double) {
            to.lazy.map { ($0.typeId, Constraints.separation(transform, $0.transform, .corrected)) }.min { $0.1 < $1.1 } ?? ("", 0)
        }
    }

    static func ties(of entry: ObjectLibrary.Entry, among placed: [PlanObject], in rules: [Constraint]) -> [Tie] {
        let known = placed.compactMap { object in ObjectLibrary[object.typeId].map { (object, $0) } }
        return rules.flatMap { rule -> [Tie] in
            guard rule.kind == .adjacency, let most = rule.maxDistance else { return [] }
            let related = known.filter { matches($0.1, rule.relatedTypes) }.map { (typeId: $0.0.typeId, transform: $0.0.transform) }
            if matches(entry, rule.subjectTypes) { return related.isEmpty ? [] : [Tie(ruleId: rule.id, to: related, most: most)] }
            guard matches(entry, rule.relatedTypes) else { return [] }
            // The other way round it helps only who has nothing near yet.
            return known.filter { matches($0.1, rule.subjectTypes) }.compactMap { subject, _ in
                if related.contains(where: { separation(subject.transform, $0.transform, .corrected) <= most }) { return nil }
                return Tie(ruleId: rule.id, to: [(subject.typeId, subject.transform)], most: most)
            }
        }
    }

    private static func all(for region: RegulatoryRegion) -> [Constraint] {
        let extra = regionalOverrides(region)
        return all.filter { !extra.overriddenConstraintIds.contains($0.id) } + extra.constraints
    }

    /// `boundarySetbacks`, with the same override-by-id contract as
    /// `all(for:)` above.
    public static func boundarySetbacks(for region: RegulatoryRegion) -> [BoundarySetback] {
        let extra = regionalOverrides(region)
        return boundarySetbacks.filter { !extra.overriddenSetbackIds.contains($0.id) } + extra.setbacks
    }

    private static func regionalOverrides(_ region: RegulatoryRegion) -> (
        overriddenConstraintIds: Set<String>, constraints: [Constraint],
        overriddenSetbackIds: Set<String>, setbacks: [BoundarySetback]
    ) {
        switch region {
        case .generic:
            return ([], [], [], [])

        case .ruSanPiN:
            // Between buildings on one plot SP 4.13130 sets no fire distance:
            // its 6-15 m are for the neighbour's. What is left is sanitary,
            // from SP 53.13330, and it is what decides a plan on 600 m².
            func apart(_ id: String, _ subject: [String], _ related: [String], _ metres: Double, _ message: String) -> Constraint {
                Constraint(id: id, kind: .separation, subjectTypes: subject, relatedTypes: related, minDistance: metres, maxDistance: nil, hard: false, severity: .caution, message: message)
            }
            return (
                ["fire-house-outbuilding-separation", "fire-outbuilding-mutual-separation", "animal-residential-separation", "well-tank-water-quality"],
                [
                    apart("ru-animals-house", ["animal"], ["house", "house-l"], 10, "Animals are better kept 10 m from the house, for the smell and the flies. No rule asks for it on your own plot."),
                    apart("ru-banya-house", ["banya"], ["house", "house-l"], 8, "SP 53.13330 keeps a bathhouse at least 8 m from the house."),
                    apart("ru-well-compost", ["well"], ["compost"], 8, "SP 53.13330 keeps compost at least 8 m from the well."),
                    apart("ru-septic-house", ["septic"], ["house", "house-l"], 5, "A septic tank is usually kept at least 5 m from the foundations."),
                ],
                // A well is one of the outbuildings there, by 3.14.
                ["setback-outbuilding", "setback-well"],
                [
                    BoundarySetback(id: "ru-setback-animals", appliesTo: ["animal"], minDistanceM: 4, severity: .caution, message: "is closer to the neighbours than the 4 m SP 53.13330 asks for animals."),
                    BoundarySetback(id: "ru-setback-outbuilding", appliesTo: ["storage", "banya", "garage", "well"], minDistanceM: 1, severity: .caution, message: "is closer to the neighbours than the 1 m SP 53.13330 asks for outbuildings."),
                    BoundarySetback(id: "ru-setback-road", appliesTo: ["storage", "banya", "greenhouse", "goat-shelter", "poultry-coop", "rabbit-hutches", "pigsty", "cow-byre"], minDistanceM: 5, severity: .caution, message: "is closer to the road than the 5 m SP 53.13330 asks for outbuildings. Only a garage may stand at the fence.", isRoadOnly: true),
                    // Three metres from a drive between the plots, which every
                    // house keeps anyway; five from a street. Only the owner
                    // knows which of the two it is.
                    BoundarySetback(id: "ru-setback-street-house", appliesTo: ["house", "house-l"], minDistanceM: 5, severity: .info, message: "is less than 5 m from the road. By SP 53.13330 that is enough beside a drive (3 m), but not beside a street.", isRoadOnly: true),
                ]
            )

        case .usGeneric:
            // There is no national figure: zoning is the county's and the
            // septic code the state's. These are the common ones.
            func apart(_ id: String, _ subject: [String], _ related: [String], _ metres: Double, _ kind: ConstraintKind, _ message: String) -> Constraint {
                Constraint(id: id, kind: kind, subjectTypes: subject, relatedTypes: related, minDistance: metres, maxDistance: nil, hard: false, severity: .caution, message: message)
            }
            let outbuildings = ["barn", "shed", "woodshed", "goat-shelter", "poultry-coop", "banya", "smokehouse"]
            return (
                ["fire-house-outbuilding-separation", "fire-outbuilding-mutual-separation"],
                [
                    apart("us-fire-house-outbuilding", ["house", "house-l"], outbuildings, 3, .safety, "Most US codes want about 10 ft (3 m) between a house and an outbuilding, or a fire-rated wall. Check with the county."),
                    apart("us-fire-outbuilding-mutual", outbuildings, outbuildings, 3, .safety, "Most US codes want about 10 ft (3 m) between outbuildings, or a fire-rated wall. Check with the county."),
                    apart("us-well-drainfield", ["well"], ["septic"], 30, .separation, "Most US states want 100 ft (30 m) between a private well and a septic drain field. Check the state’s septic code."),
                ],
                ["setback-outbuilding", "setback-septic"],
                [
                    BoundarySetback(id: "us-setback-outbuilding", appliesTo: ["storage", "banya"], minDistanceM: 1.5, severity: .caution, message: "is closer to the property line than the 5 ft (1.5 m) most US zoning asks for outbuildings."),
                    BoundarySetback(id: "us-setback-animals", appliesTo: ["animal"], minDistanceM: 7.5, severity: .caution, message: "is closer to the property line than the 25 ft (7.5 m) many US counties ask for animals. Some ask for 50 or 100 ft: check with yours."),
                    BoundarySetback(id: "us-setback-septic", appliesTo: ["septic"], minDistanceM: 3, severity: .caution, message: "is closer to the property line than the 10 ft (3 m) most US septic codes ask for."),
                ]
            )

        case .deGeneric:
            // Germany's Abstandsflächenrecht sets this per building height,
            // not as a flat number, and each Land's Bauordnung sets its own
            // formula — this is a commonly-cited flat floor for an ordinary
            // single-story dwelling, not a substitute for the real formula.
            return (
                [], [],
                ["setback-house"],
                [
                    BoundarySetback(
                        id: "de-setback-house",
                        appliesTo: ["house", "house-l"],
                        minDistanceM: 3,
                        severity: .caution,
                        message: "is closer than a commonly-cited flat minimum for Germany's Abstandsflächenrecht boundary setback. The real distance scales with wall height and is set per Landesbauordnung (varies by state) — this is a planning orientation, not certified compliance; confirm against your state's current Bauordnung before building."
                    ),
                ]
            )

        case .esGeneric:
            // Spain's separación a linderos for detached rural/residential
            // construction is set by each municipality's PGOU, not a
            // national figure — this is a commonly-cited flat minimum, not
            // a substitute for the local plan.
            return (
                [], [],
                ["setback-house"],
                [
                    BoundarySetback(
                        id: "es-setback-house",
                        appliesTo: ["house", "house-l"],
                        minDistanceM: 3,
                        severity: .caution,
                        message: "is closer than a commonly-cited flat minimum for a Spanish municipal PGOU's building-to-boundary separation for detached rural/residential construction. The real distance is set locally and varies widely by municipality — this is a planning orientation, not certified compliance; confirm against your municipality's current PGOU before building."
                    ),
                ]
            )
        }
    }
}
