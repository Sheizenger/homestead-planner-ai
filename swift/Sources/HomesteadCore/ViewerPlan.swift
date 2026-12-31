import Foundation
import HomesteadEngine

/// Everything the 3D renderer is told about a plan, as one JSON value.
///
/// The renderer (`viewer/`, bundled into the app as `SceneViewer.html`) draws
/// what it is given and decides nothing about the plan: which way a building
/// faces, where the gate is and where the water starts are answered here,
/// under test, and only *how a barn looks* is answered there.
///
/// Coordinates are the engine's own — metres, x east, y south — and the
/// renderer lifts them into its Y-up space in exactly one function.
public struct ViewerPlan: Codable, Equatable, Sendable {
    public struct Object: Codable, Equatable, Sendable {
        public var id: String
        public var type: String
        public var category: String
        public var label: String
        public var x: Double
        public var y: Double
        /// Footprint before rotation.
        public var w: Double
        public var d: Double
        public var rot: Double
        public var locked: Bool
        /// Storeys, of a house with more than one.
        public var floors: Int?
        /// Which of the footprint's own sides the front is on.
        public var front: Side
        /// Animals kept here, when the object keeps any.
        public var animals: Int?
        /// The building whose roof this stands on, if it is not on the ground.
        public var roofOf: String?
        /// True when a path actually arrives at the front.
        public var reached: Bool
        /// As small as it can be made: width and depth.
        public var least: [Double]?
    }

    /// A side of a footprint, in the object's own unrotated frame.
    public enum Side: String, Codable, Sendable, CaseIterable {
        case north = "n", east = "e", south = "s", west = "w"

        /// Outward, in the object's own frame.
        var direction: Point {
            switch self {
            case .north: return Point(x: 0, y: -1)
            case .east: return Point(x: 1, y: 0)
            case .south: return Point(x: 0, y: 1)
            case .west: return Point(x: -1, y: 0)
            }
        }
    }

    public struct Path: Codable, Equatable, Sendable {
        public var id: String
        public var points: [Point]
        public var width: Double
        public var surface: String
        public var service: Bool
    }

    public struct Fence: Codable, Equatable, Sendable {
        public var id: String
        public var points: [Point]
        public var type: String
        /// Whether the last point joins back to the first.
        public var closed: Bool
        /// What a boundary is made of.
        public var style: String?
    }

    public struct Water: Codable, Equatable, Sendable {
        public var type: String
        public var edge: String
        public var width: Double
        /// The waterline, walked along the frontage.
        public var bank: [Point]
        public var flow: Double
    }

    public struct Slope: Codable, Equatable, Sendable {
        public var highEdge: String
        public var drop: Double
    }

    public struct Zone: Codable, Equatable, Sendable {
        public var label: String
        public var points: [Point]
    }

    /// A pipe or a cable, in the direction it flows.
    public struct Service: Codable, Equatable, Sendable {
        public var id: String
        public var kind: String
        public var label: String
        public var from: String
        public var to: String
        public var points: [ServicePoint]
        public var rises: [Bool]
        public var diameter: Int
        public var length: Double
        public var pumped: Bool
    }

    /// Changes only when the camera should be re-framed: another plan, or the
    /// same plan on a different piece of land.
    public var frameKey: String
    public var boundary: [Point]
    public var gate: Point?
    /// The gate for people, where they have one of their own.
    public var wicket: Point?
    public var objects: [Object]
    public var paths: [Path]
    public var fences: [Fence]
    public var zones: [Zone]
    public var water: Water?
    public var slope: Slope?
    public var climate: String
    public var soil: String
    /// How deep the ground freezes.
    public var frost: Double
    /// Mean temperature of each month, January first: what the seasons are
    /// drawn by.
    public var warmth: [Double]
    /// Too cold a place for the sum behind `frost`.
    public var isFrozenGround: Bool
    public var services: [Service]
    /// Of a real plot, what is really there.
    public var around: Surroundings?
    public var latitude: Double?
    public var northDeg: Double

    /// `standing` shows only those of the plan's things, as it is part way
    /// through being built. Everything stays where the finished plan has it.
    public init(plot: Plot, variant: Variant, surroundings: Surroundings? = nil, standing: Set<String>? = nil) {
        let bounds = plot.bounds ?? Rect(minX: 0, minY: 0, maxX: 0, maxY: 0)
        frameKey = "\(variant.id.uuidString)|\(bounds.minX),\(bounds.minY),\(bounds.maxX),\(bounds.maxY)"
        boundary = plot.boundary
        climate = plot.climateZone.rawValue
        northDeg = plot.northAngleDeg
        around = surroundings
        latitude = plot.site?.latitude
        soil = plot.soilType.rawValue
        frost = Services.frostDepth(of: plot)
        warmth = Year.warmth(of: plot)
        isFrozenGround = Services.isBeyondFormula(plot)
        let labels = Dictionary(variant.objects.map { ($0.id, $0.label) }, uniquingKeysWith: { first, _ in first })
        services = Services.lines(objects: variant.objects, plot: plot).map { line in
            Service(
                id: line.id, kind: line.kind.rawValue, label: line.kind.label,
                from: line.from.flatMap { labels[$0] } ?? "Street", to: line.to.flatMap { labels[$0] } ?? "Street",
                points: line.points, rises: [line.risesAtStart, line.risesAtEnd],
                diameter: line.kind.diameterMm, length: line.lengthM, pumped: line.pumped
            )
        }

        let house = variant.objects.first { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        let gate = PathsAndFences.gate(objects: variant.objects, plot: plot)
        self.gate = gate
        wicket = PathsAndFences.entrances(objects: variant.objects, plot: plot)?.walk

        objects = variant.objects.map { object in
            let arrival = Self.arrival(at: object, paths: variant.paths, isHouse: object.id == house?.id)
            let target = arrival ?? (object.id == house?.id ? gate : house?.transform.center) ?? gate
            return Object(
                id: object.id,
                type: object.typeId,
                category: object.category.rawValue,
                label: object.label,
                x: object.transform.x,
                y: object.transform.y,
                w: object.transform.width,
                d: object.transform.height,
                rot: object.transform.rotationDeg,
                locked: object.locked,
                floors: object.floors > 1 ? object.floors : nil,
                front: Self.front(of: object.transform, towards: target),
                animals: object.metadata["animalCount"]?.doubleValue.map { Int($0) },
                roofOf: object.metadata["roofMounted"]?.boolValue == true
                    ? Self.host(of: object, among: variant.objects)?.id : nil,
                reached: arrival != nil,
                least: ObjectLibrary[object.typeId].map { [$0.minimumSize.width, $0.minimumSize.height] }
            )
        }

        paths = variant.paths.map {
            Path(id: $0.id, points: $0.points, width: $0.widthM, surface: $0.surfaceType.rawValue, service: $0.category == .service)
        }
        fences = variant.fences.map { fence in
            Fence(
                id: fence.id,
                points: fence.points,
                type: fence.fenceType.rawValue,
                closed: fence.open != true,
                style: fence.style?.rawValue
            )
        }
        zones = variant.zones.map { Zone(label: $0.label, points: $0.boundary) }
        if let standing { keep(standing, of: variant, plot: plot) }

        if let waterfront = plot.waterfront, let bank = WaterfrontModel.waterline(of: plot) {
            water = Water(
                type: waterfront.type.rawValue,
                edge: waterfront.edge.rawValue,
                width: waterfront.widthM,
                bank: bank,
                flow: waterfront.flowSpeedMps ?? 0
            )
        }
        if let elevation = plot.elevation {
            slope = Slope(highEdge: elevation.highEdge.rawValue, drop: elevation.dropM)
        }
    }

    private mutating func keep(_ standing: Set<String>, of variant: Variant, plot: Plot) {
        objects.removeAll { !standing.contains($0.id) || $0.roofOf.map { !standing.contains($0) } == true }
        fences.removeAll { fence in fence.type != FenceType.perimeter.rawValue && !standing.contains(String(fence.id.dropFirst("fence-".count))) }
        let lines = Set(Services.lines(objects: variant.objects, plot: plot).filter { line in [line.from, line.to].allSatisfy { $0.map(standing.contains) ?? true } }.map(\.id))
        services.removeAll { !lines.contains($0.id) }

        // Where none is meant to be, nothing waits for it.
        let houses = variant.objects.filter { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        let hasHouse = houses.isEmpty || houses.contains { standing.contains($0.id) }
        /// How far along a path another sets off from it, and nothing where it
        /// does not.
        func branch(_ child: Path, off parent: Path) -> Double? {
            guard child.id != parent.id, let start = child.points.first else { return nil }
            var walked = 0.0
            for (a, b) in zip(parent.points, parent.points.dropFirst()) {
                let at = Polygon.project(start, onto: a, b)
                if distance(at, start) < 0.3 { return walked + distance(a, at) }
                walked += distance(a, b)
            }
            return nil
        }
        // Down from the gate: what is laid is what leads to something there,
        // and from the house only once there is one.
        var laid: [String: Double] = [:]
        func walk(_ path: Path, seen: Set<String>) -> Double? {
            let isWanted: Bool
            switch path.id {
            case "path-driveway": isWanted = true
            case "path-entrance", "path-link": isWanted = hasHouse
            default: isWanted = standing.contains(String(path.id.dropFirst("path-".count)))
            }
            var reach = isWanted ? Double.infinity : nil
            for child in paths where !seen.contains(child.id) {
                guard let at = branch(child, off: path), walk(child, seen: seen.union([child.id])) != nil else { continue }
                reach = max(reach ?? 0, at)
            }
            if let reach { laid[path.id] = max(laid[path.id] ?? 0, reach) }
            return reach
        }
        for path in paths where !paths.contains(where: { branch(path, off: $0) != nil }) {
            if !hasHouse, path.id != "path-driveway" { continue }
            _ = walk(path, seen: [path.id])
        }
        paths = paths.compactMap { path in
            guard let reach = laid[path.id], reach > 0.2 else { return nil }
            var path = path
            path.points = path.points.cut(at: reach)
            return path.points.count > 1 ? path : nil
        }
    }

    public func json() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    // MARK: - Decisions

    /// Where the path that serves this object reaches it, if one does.
    static func arrival(at object: PlanObject, paths: [PathEntity], isHouse: Bool) -> Point? {
        let id: String
        if isHouse {
            id = "path-entrance"
        } else if object.typeId == "garage" {
            id = "path-driveway"
        } else {
            id = "path-\(object.id)"
        }
        return paths.first { $0.id == id }?.points.last
    }

    /// The side of the footprint a point is on. A door goes where the path
    /// arrives; a garage door goes where the drive does.
    static func front(of transform: Transform, towards target: Point?) -> Side {
        guard let target else { return .south }
        let radians = -transform.rotationDeg * .pi / 180
        let dx = target.x - transform.x
        let dy = target.y - transform.y
        let local = Point(x: dx * cos(radians) - dy * sin(radians), y: dx * sin(radians) + dy * cos(radians))
        // Measured against the half-extents, so a point off the long side of a
        // long building is off its long side.
        let across = local.x / max(transform.width / 2, 1e-9)
        let along = local.y / max(transform.height / 2, 1e-9)
        if abs(across) > abs(along) { return across > 0 ? .east : .west }
        return along >= 0 ? .south : .north
    }

    static func host(of object: PlanObject, among objects: [PlanObject]) -> PlanObject? {
        let centre = object.transform.center
        return objects.first {
            guard $0.id != object.id, ObjectLibrary.houseTypeIDs.contains($0.typeId) else { return false }
            let box = $0.transform.aabb
            return centre.x >= box.minX && centre.x <= box.maxX && centre.y >= box.minY && centre.y <= box.maxY
        }
    }
}

private extension [Point] {
    /// The line as far as this along it.
    func cut(at length: Double) -> [Point] {
        var kept: [Point] = [], walked = 0.0
        for point in self {
            guard let last = kept.last else { kept.append(point); continue }
            let step = hypot(point.x - last.x, point.y - last.y)
            if walked + step >= length, step > 0 {
                let share = (length - walked) / step
                kept.append(Point(x: last.x + (point.x - last.x) * share, y: last.y + (point.y - last.y) * share))
                return kept
            }
            walked += step
            kept.append(point)
        }
        return kept
    }
}
