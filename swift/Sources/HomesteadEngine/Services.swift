import Foundation

/// What runs under the ground: where the pipes and cables go, how deep, and
/// how much of each there is.
///
/// Worked out from where the objects stand, never stored, like everything
/// else that follows from the plan. Each service is one branching network
/// grown out from its source by the router the paths use, so a trench is dug
/// once, goes round buildings, and keeps its distance from the others.
///
/// The depths are the usual planning ones: a water main half a metre below
/// where the ground freezes, a drain falling two centimetres in the metre and
/// never higher than 0.7 m or 0.3 m above the frost line, a cable at 0.7 m,
/// and garden water in a shallow trench, to be drained for the winter.
public enum ServiceKind: String, CaseIterable, Codable, Sendable {
    case water, garden, sewer, power

    public var label: String {
        switch self {
        case .water: return "House water"
        case .garden: return "Garden water"
        case .sewer: return "Drains"
        case .power: return "Electricity"
        }
    }

    /// Outside diameter of the pipe, or of the sleeve a cable is drawn into.
    public var diameterMm: Int {
        switch self {
        case .water: return 32
        case .garden: return 25
        case .sewer: return 110
        case .power: return 50
        }
    }
}

public struct ServicePoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    /// Metres below the ground straight above.
    public var depth: Double

    public init(x: Double, y: Double, depth: Double) { self.x = x; self.y = y; self.depth = depth }
}

public struct ServiceLine: Codable, Equatable, Sendable {
    public var id: String
    public var kind: ServiceKind
    /// The objects at either end, the way it flows. `nil` is the road, where
    /// the street's own supply is.
    public var from: String?
    public var to: String?
    /// In the direction of flow.
    public var points: [ServicePoint]
    /// Whether each end comes up to the surface; the other kind joins a trunk.
    public var risesAtStart: Bool
    public var risesAtEnd: Bool
    /// A drain that would have to run uphill, or too deep to dig.
    public var pumped: Bool

    public var lengthM: Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance(Point(x: $1.0.x, y: $1.0.y), Point(x: $1.1.x, y: $1.1.y)) }
    }
    public var deepestM: Double { points.map(\.depth).max() ?? 0 }
}

public enum Services {
    public static let drainFall = 0.02
    static let deepestDrain = 3.0

    /// Past this the formula below no longer holds, and the ground may never
    /// thaw at all: pipes there are laid by a thermal calculation.
    public static let deepestFrost = 2.5

    /// The frost of a winter, from the mean temperature of each month: the sum
    /// SP 22.13330 asks for, with one correction. A January of +1 on average
    /// still has a fortnight of frost in it, and by the plain sum the ground in
    /// Berlin or New York would never freeze, where the local codes ask for
    /// 0.8 to 0.9 m. So each month counts the average *frost* of its days,
    /// taken to scatter by `scatter` degrees about the mean. For a real winter
    /// that comes to the plain sum again.
    public static func freezing(months: [Double]) -> Double {
        let scatter = 5.0
        var sum = 0.0
        for mean in months {
            let z = mean / scatter
            let bell = scatter * exp(-z * z / 2) / (2 * Double.pi).squareRoot()
            let tail = erfc(z / 2.0.squareRoot()) / 2
            sum += bell - mean * tail
        }
        return (sum * 10).rounded() / 10
    }

    /// How far down the ground freezes, in metres: d₀·√M, from SP 22.13330,
    /// where M is `Site.freezing` and d₀ goes by the soil.
    public static func frostDepth(freezing: Double, soil: SoilType) -> Double {
        let d0: Double
        switch soil {
        case .loam, .clay: d0 = 0.23
        // Not knowing is no reason to dig less.
        case .sandy, .unknown: d0 = 0.30
        case .rocky: d0 = 0.34
        }
        return min(deepestFrost, (d0 * max(0, freezing).squareRoot() * 20).rounded() / 20)
    }

    public static func frostDepth(of plot: Plot) -> Double {
        plot.frostDepthM ?? frostDepth(freezing: freezing(of: plot), soil: plot.soilType)
    }

    public static func isBeyondFormula(_ plot: Plot) -> Bool {
        plot.frostDepthM == nil && frostDepth(freezing: freezing(of: plot), soil: plot.soilType) >= deepestFrost
    }

    private static func freezing(of plot: Plot) -> Double {
        if let site = plot.site { return site.freezing }
        // Nobody has said where it is: the middle of the climate zone.
        switch plot.climateZone {
        case .temperate: return 8
        case .continental: return 30
        case .cold: return 68
        case .mediterranean, .subtropical: return 1
        case .arid: return 5
        }
    }

    /// The depth a service is laid at; for a drain, the least it may have.
    public static func depth(of kind: ServiceKind, frost: Double) -> Double {
        switch kind {
        case .water: return max(0.8, frost + 0.5)
        case .garden: return 0.4
        case .sewer: return max(0.7, frost - 0.3)
        case .power: return 0.7
        }
    }

    private struct Link {
        /// Already on the network; nil is the road.
        var anchor: PlanObject?
        var other: PlanObject?
        /// True when it flows from `other` towards the network.
        var isInflow = false
    }

    public static func lines(objects: [PlanObject], plot: Plot) -> [ServiceLine] {
        guard let bounds = plot.bounds, bounds.width > 1, bounds.height > 1 else { return [] }
        let ground = objects.filter { !$0.isRoofMounted }
        let frost = frostDepth(of: plot)
        let gate = PathsAndFences.gate(objects: objects, plot: plot)
        let clean = PathNetwork.Field(bounds: bounds, plot: plot, water: WaterfrontModel.bounds(of: plot))
        var done: [ServiceLine] = []

        // The hardest to move goes first: a drain cannot go up and over.
        for kind in [ServiceKind.sewer, .water, .power, .garden] {
            var field = clean
            for line in done { field.shun(line.points.map { Point(x: $0.x, y: $0.y) }, within: line.kind == .sewer || kind == .sewer ? 1.5 : 0.8) }
            var trunk: [(points: [Point], distance: [Double])] = []
            var laid: [(link: Link, points: [Point], distance: [Double], tee: Bool)] = []
            for link in links(for: kind, objects: ground, hasGrid: plot.gridPower) {
                let clear = Set([link.anchor?.id, link.other?.id].compactMap { $0 })
                field.block(ground.filter { !clear.contains($0.id) }.map(\.transform.aabb), margin: 0.6, walls: ground.filter { clear.contains($0.id) }.flatMap(walls))
                guard let starts = doors(link.anchor, gate: gate, plot: plot), let ends = doors(link.other, gate: gate, plot: plot),
                      let points = field.route(from: starts, to: ends, apron: 0.9), points.count > 1 else { continue }
                field.lay(points)
                // How far each corner is from the source, along the pipe.
                let start = trunk.lazy.compactMap { distanceAlong($0.points, $0.distance, at: points[0]) }.min()
                var along = [start ?? 0]
                for (a, b) in zip(points, points.dropFirst()) { along.append(along.last! + distance(a, b)) }
                trunk.append((points, along))
                laid.append((link, points, along, start != nil))
            }

            let least = depth(of: kind, frost: frost)
            var fall = 0.0, root = 0.0, isPumped = false
            if kind == .sewer {
                // One level at the tank that lets every branch run down to it.
                func height(_ p: Point) -> Double { ElevationModel.elevation(on: plot, at: p) }
                root = laid.flatMap { zip($0.points, $0.distance) }.map { height($0.0) - least - drainFall * $0.1 }.min() ?? 0
                fall = drainFall
                isPumped = laid.contains { zip($0.points, $0.distance).contains { height($0.0) - root - drainFall * $0.1 > deepestDrain } }
            }
            for (index, run) in laid.enumerated() {
                var points = zip(run.points, run.distance).map { p, d -> ServicePoint in
                    let deep = kind == .sewer && !isPumped ? ElevationModel.elevation(on: plot, at: p) - root - fall * d : least
                    return ServicePoint(x: p.x, y: p.y, depth: deep)
                }
                if run.link.isInflow { points.reverse() }
                done.append(ServiceLine(
                    id: "\(kind.rawValue)-\(index)", kind: kind,
                    from: (run.link.isInflow ? run.link.other : run.link.anchor)?.id, to: (run.link.isInflow ? run.link.anchor : run.link.other)?.id,
                    points: points,
                    risesAtStart: run.link.isInflow || !run.tee, risesAtEnd: !run.link.isInflow || !run.tee,
                    pumped: isPumped
                ))
            }
        }
        return ServiceKind.allCases.flatMap { kind in done.filter { $0.kind == kind } }
    }

    /// Times house water passes a drain: the pipe goes through a sleeve there.
    public static func waterDrainCrossings(_ lines: [ServiceLine]) -> Int {
        func segments(_ kind: ServiceKind) -> [(Point, Point)] {
            lines.filter { $0.kind == kind }.flatMap { line in
                zip(line.points, line.points.dropFirst()).map { (Point(x: $0.x, y: $0.y), Point(x: $1.x, y: $1.y)) }
            }
        }
        func side(_ a: Point, _ b: Point, _ p: Point) -> Double { (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) }
        let drains = segments(.sewer)
        return segments(.water).reduce(0) { count, w in
            count + drains.filter { d in side(w.0, w.1, d.0) * side(w.0, w.1, d.1) < 0 && side(d.0, d.1, w.0) * side(d.0, d.1, w.1) < 0 }.count
        }
    }

    // MARK: - What is joined to what

    private static let drinkers: Set<String> = Set(["banya", "hydroponic-tower"] + Livestock.all.map(\.ground))
    private static let growers: Set<String> = ["greenhouse", "raised-beds", "vertical-beds", "vegetable-area", "potato-area", "orchard-trees", "berry-rows", "vineyard", "pool"]
    private static let powered: Set<String> = ["garage", "barn", "workshop", "pump", "banya", "greenhouse", "hydroponic-tower", "pool"]

    private static func links(for kind: ServiceKind, objects: [PlanObject], hasGrid: Bool) -> [Link] {
        func first(_ ids: String...) -> PlanObject? { ids.lazy.compactMap { id in objects.first { $0.typeId == id } }.first }
        let house = objects.first { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        /// Near ones first, so that the trunk is there for the far ones.
        func served(_ types: Set<String>, from hub: PlanObject) -> [PlanObject] {
            objects.enumerated().filter { types.contains($0.element.typeId) && $0.element.id != hub.id }.sorted { a, b in
                let l = distance(a.element.transform.center, hub.transform.center), r = distance(b.element.transform.center, hub.transform.center)
                return l != r ? l < r : a.offset < b.offset
            }.map(\.element)
        }

        switch kind {
        case .water:
            var links: [Link] = [], last: PlanObject?
            for next in [first("well"), first("pump"), first("water-tank"), house].compactMap({ $0 }) {
                // Without a well the water comes from the street.
                if last != nil { links.append(Link(anchor: last, other: next)) } else if next.typeId != "well" { links.append(Link(anchor: nil, other: next)) }
                last = next
            }
            guard let last else { return links }
            return links + served(drinkers, from: last).map { Link(anchor: last, other: $0) }
        case .garden:
            guard let source = first("rainwater-cistern", "water-tank", "pump", "well") ?? house else { return [] }
            let roof = source.typeId == "rainwater-cistern" ? house.map { [Link(anchor: source, other: $0, isInflow: true)] } ?? [] : []
            return roof + served(growers, from: source).map { Link(anchor: source, other: $0) }
        case .sewer:
            guard let tank = first("septic") else { return [] }
            return served(ObjectLibrary.houseTypeIDs.union(["banya"]), from: tank).map { Link(anchor: tank, other: $0, isInflow: true) }
        case .power:
            let battery = first("battery-room"), inverter = first("inverter-room")
            guard let board = house ?? inverter ?? battery else { return [] }
            var links = hasGrid ? [Link(anchor: board, other: nil, isInflow: true)] : []
            var hub = board
            for next in [inverter, battery].compactMap({ $0 }) where next.id != hub.id {
                links.append(Link(anchor: hub, other: next, isInflow: true)); hub = next
            }
            // Panels on the roof are not among them: their cable comes down
            // inside the house.
            links += served(["solar-array", "micro-hydro", "generator"], from: hub).map { Link(anchor: hub, other: $0, isInflow: true) }
            return links + served(powered, from: board).map { Link(anchor: board, other: $0) }
        }
    }

    // MARK: - Geometry

    private static func walls(of object: PlanObject) -> [Rect] {
        guard object.typeId == "house-l" else { return [object.transform.aabb] }
        let wings = LShape.wings(of: object.transform)
        return [wings.main.aabb, wings.cross.aabb]
    }

    private static func doors(_ object: PlanObject?, gate: Point?, plot: Plot) -> [PathNetwork.Door]? {
        if let object { return PathNetwork.doors(of: object) }
        guard let gate else { return nil }
        // Beside the gate rather than down the middle of the drive.
        let inwards = PathNetwork.inward(at: gate, plot: plot)
        for aside in [3.0, -3.0] {
            let p = Point(x: gate.x - inwards.y * aside, y: gate.y + inwards.x * aside)
            if Polygon.contains(Point(x: p.x + inwards.x, y: p.y + inwards.y), polygon: plot.boundary) { return [PathNetwork.Door(at: p, out: inwards)] }
        }
        return [PathNetwork.Door(at: gate, out: inwards)]
    }

    private static func distanceAlong(_ points: [Point], _ distances: [Double], at p: Point) -> Double? {
        for i in 0..<max(0, points.count - 1) {
            let q = Polygon.project(p, onto: points[i], points[i + 1])
            if distance(p, q) < 0.02 { return distances[i] + distance(points[i], q) }
        }
        return nil
    }
}
