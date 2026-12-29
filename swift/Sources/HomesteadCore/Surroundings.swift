import Foundation
import HomesteadEngine

/// What is round a real plot, in plan coordinates: the lie of the land, roads,
/// water, woods, fields and the neighbours' houses. Drawn, never planned with;
/// what the planner needs of it goes into the `Plot`.
public struct Surroundings: Codable, Equatable, Sendable {
    public struct Way: Codable, Equatable, Sendable {
        public var kind: String
        public var width: Double
        public var points: [Point]
    }

    public struct Area: Codable, Equatable, Sendable {
        public var kind: String
        public var points: [Point]
        /// Only of a building.
        public var height: Double?
    }

    /// Changes when any of it does.
    public var id: UUID
    /// Half the side of the square it covers, about the middle of the plot.
    public var reach: Double
    public var terrain: Terrain?
    public var roads: [Way]
    public var streams: [Way]
    public var water: [Area]
    public var cover: [Area]
    public var buildings: [Area]
    public var lines: [Way]
}

/// Something off the map, still in degrees.
public struct MapFeature: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case road(String, width: Double), rail
        case stream(String, width: Double), water
        case cover(String)
        case building(height: Double)
        case line
    }
    public var kind: Kind
    public var points: [Coordinate]

    // MARK: - Reading OpenStreetMap

    private struct Reply: Decodable {
        struct Element: Decodable {
            struct Member: Decodable { var type: String; var ref: Int; var role: String? }
            var type: String
            var id: Int
            var lat: Double?
            var lon: Double?
            var nodes: [Int]?
            var members: [Member]?
            var tags: [String: String]?
        }
        var elements: [Element]
    }

    /// The JSON both the Overpass API and OpenStreetMap's own give.
    public static func read(_ data: Data) throws -> [MapFeature] {
        let elements = try JSONDecoder().decode(Reply.self, from: data).elements
        var nodes: [Int: Coordinate] = [:], ways: [Int: [Int]] = [:]
        for e in elements {
            if e.type == "node", let lat = e.lat, let lon = e.lon { nodes[e.id] = Coordinate(latitude: lat, longitude: lon) }
            if e.type == "way", let list = e.nodes { ways[e.id] = list }
        }
        func places(_ ids: [Int]) -> [Coordinate] { ids.compactMap { nodes[$0] } }
        var found: [MapFeature] = []
        var seen: Set<String> = []
        for e in elements where seen.insert("\(e.type)\(e.id)").inserted {
            guard let tags = e.tags, let kind = kind(of: tags) else { continue }
            switch e.type {
            case "way":
                guard let list = e.nodes, list.count > 1 else { continue }
                let closed = list.first == list.last && list.count > 3
                switch kind {
                case .water, .cover, .building: if closed { found.append(MapFeature(kind: kind, points: places(list.dropLast()))) }
                case .road, .rail, .stream, .line: found.append(MapFeature(kind: kind, points: places(list)))
                }
            case "relation":
                // Outer rings only: an island in a lake or a glade in a wood
                // is finer than this picture is.
                let outer = (e.members ?? []).filter { $0.type == "way" && $0.role != "inner" }.compactMap { ways[$0.ref] }
                for ring in rings(outer) { found.append(MapFeature(kind: kind, points: places(ring))) }
            default: break
            }
        }
        return found.filter { $0.points.count > 1 }
    }

    /// Ways end to end until they close. What doesn't is left out: half a
    /// shoreline says nothing about which side the lake is on.
    private static func rings(_ ways: [[Int]]) -> [[Int]] {
        var left = ways.filter { $0.count > 1 }, rings: [[Int]] = []
        while var ring = left.popLast() {
            while ring.first != ring.last {
                guard let next = left.firstIndex(where: { $0.first == ring.last || $0.last == ring.last }) else { break }
                let way = left.remove(at: next)
                ring += way.first == ring.last ? way.dropFirst() : way.reversed().dropFirst()
            }
            if ring.first == ring.last, ring.count > 3 { rings.append(ring.dropLast()) }
        }
        return rings
    }

    private static func kind(of tags: [String: String]) -> Kind? {
        func number(_ key: String) -> Double? { tags[key].flatMap { Double($0.prefix { $0.isNumber || $0 == "." }) } }
        if let building = tags["building"], building != "no" {
            let usual: Double = ["garage", "garages", "shed", "hut", "greenhouse", "carport", "roof"].contains(building) ? 2.8
                : ["apartments", "office", "hospital", "school"].contains(building) ? 12 : ["industrial", "warehouse", "barn", "church"].contains(building) ? 7 : 5
            return .building(height: min(60, max(2.2, number("height") ?? number("building:levels").map { $0 * 3 + 1 } ?? usual)))
        }
        if tags["tunnel"] == "yes" || tags["location"] == "underground" { return nil }
        if let road = tags["highway"] {
            let widths: [String: Double] = [
                "motorway": 14, "trunk": 11, "primary": 9, "secondary": 8, "tertiary": 7, "unclassified": 5.5, "residential": 5, "living_street": 4.5,
                "service": 3.5, "track": 3, "motorway_link": 6, "trunk_link": 6, "primary_link": 6, "secondary_link": 5, "tertiary_link": 5,
                "path": 1.2, "footway": 1.6, "cycleway": 2, "bridleway": 1.5, "pedestrian": 4, "steps": 1.5, "road": 5,
            ]
            guard let usual = widths[road] else { return nil }
            let earth: Set<String> = ["unpaved", "ground", "dirt", "earth", "grass", "sand", "mud", "gravel", "fine_gravel", "compacted", "pebblestone"]
            let onFoot = usual < 2.5
            let isEarth = tags["surface"].map(earth.contains) ?? (road == "track" || road == "path" || road == "bridleway")
            return .road(onFoot ? "path" : isEarth ? "track" : usual >= 6 ? "highway" : "street", width: min(30, number("width") ?? usual))
        }
        if tags["railway"] == "rail" { return .rail }
        if tags["power"] == "line" || tags["power"] == "minor_line" { return .line }
        if let water = tags["waterway"] {
            switch water {
            case "riverbank": return .water
            case "river": return .stream("river", width: min(200, number("width") ?? 14))
            case "canal": return .stream("river", width: min(60, number("width") ?? 8))
            case "stream": return .stream("stream", width: min(12, number("width") ?? 2.2))
            case "ditch", "drain": return .stream("stream", width: min(6, number("width") ?? 1.2))
            default: return nil
            }
        }
        switch (tags["natural"], tags["landuse"]) {
        case ("water", _), (_, "reservoir"), (_, "basin"): return .water
        case ("wood", _), (_, "forest"): return .cover(tags["leaf_type"] == "needleleaved" ? "conifer" : tags["leaf_type"] == "broadleaved" ? "broadleaf" : "wood")
        case ("scrub", _), ("heath", _): return .cover("scrub")
        case (_, "farmland"): return .cover("field")
        case (_, "orchard"), (_, "vineyard"): return .cover("orchard")
        case (_, "meadow"), ("grassland", _), (_, "grass"): return .cover("meadow")
        case ("beach", _), ("sand", _): return .cover("sand")
        default: return nil
        }
    }
}

/// Heights off terrarium tiles: metres in the colours of a picture.
public struct HeightField: Sendable {
    let zoom: Int
    let left: Int, top: Int
    let width: Int
    var metres: [Float]
    static let tile = 256

    /// The tiles that cover a square about a place.
    public struct Tiles: Sendable {
        public let zoom: Int
        public let columns: ClosedRange<Int>
        public let rows: ClosedRange<Int>

        public init(about c: Coordinate, reach: Double, zoom: Int = 14) {
            let d = c.degree, east = reach / d.longitude, north = reach / d.latitude
            let a = HeightField.pixel(Coordinate(latitude: c.latitude + north, longitude: c.longitude - east), zoom: zoom)
            let b = HeightField.pixel(Coordinate(latitude: c.latitude - north, longitude: c.longitude + east), zoom: zoom)
            self.zoom = zoom
            columns = Int(a.x) / HeightField.tile ... Int(b.x) / HeightField.tile
            rows = Int(a.y) / HeightField.tile ... Int(b.y) / HeightField.tile
        }

        public var addresses: [(x: Int, y: Int, url: URL)] {
            rows.flatMap { y in columns.map { x in (x, y, URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(zoom)/\(x)/\(y).png")!) } }
        }
    }

    public init(_ tiles: Tiles) {
        zoom = tiles.zoom
        left = tiles.columns.lowerBound * Self.tile; top = tiles.rows.lowerBound * Self.tile
        width = tiles.columns.count * Self.tile
        metres = Array(repeating: 0, count: width * tiles.rows.count * Self.tile)
    }

    /// One tile's pixels, red green blue, row by row.
    public mutating func set(x: Int, y: Int, rgb: [UInt8]) {
        guard rgb.count == Self.tile * Self.tile * 3 else { return }
        for row in 0..<Self.tile {
            let start = (y * Self.tile - top + row) * width + x * Self.tile - left
            for column in 0..<Self.tile {
                let i = (row * Self.tile + column) * 3
                metres[start + column] = Float(rgb[i]) * 256 + Float(rgb[i + 1]) + Float(rgb[i + 2]) / 256 - 32_768
            }
        }
    }

    static func pixel(_ c: Coordinate, zoom: Int) -> Point {
        let size = Double(tile << zoom), f = c.latitude * .pi / 180
        return Point(x: (c.longitude + 180) / 360 * size, y: (1 - log(tan(f) + 1 / cos(f)) / .pi) / 2 * size)
    }

    public func height(at c: Coordinate) -> Double {
        let p = Self.pixel(c, zoom: zoom), rows = metres.count / width
        let u = min(Double(width - 2), max(0, p.x - Double(left) - 0.5)), v = min(Double(rows - 2), max(0, p.y - Double(top) - 0.5))
        let i = Int(u), j = Int(v), s = u - Double(i), t = v - Double(j)
        func at(_ i: Int, _ j: Int) -> Double { Double(metres[j * width + i]) }
        return (at(i, j) * (1 - s) + at(i + 1, j) * s) * (1 - t) + (at(i, j + 1) * (1 - s) + at(i + 1, j + 1) * s) * t
    }
}

// MARK: - Onto the plan

extension Surroundings {
    /// Everything within `reach` of the plot, cut off at the edge of the square
    /// and no finer than it will be seen.
    public init(features: [MapFeature], heights: HeightField?, frame: LandFrame, boundary: [Point], reach: Double) {
        let box = Rect(bounding: boundary) ?? Rect(minX: 0, minY: 0, maxX: 1, maxY: 1)
        let square = Rect(minX: box.midX - reach, minY: box.midY - reach, maxX: box.midX + reach, maxY: box.midY + reach)
        id = UUID()
        self.reach = reach
        roads = []; streams = []; water = []; cover = []; buildings = []; lines = []

        for feature in features {
            let points = feature.points.map(frame.point)
            func ways(_ kind: String, _ width: Double) -> [Way] {
                Self.clip(line: points, to: square).map { Way(kind: kind, width: width, points: Self.tidy($0, within: 0.4)) }
            }
            func area(_ kind: String, height: Double? = nil, within: Double = 1) -> [Area] {
                let cut = Self.tidy(Self.clip(area: points, to: square), within: within)
                return cut.count > 2 ? [Area(kind: kind, points: cut, height: height)] : []
            }
            switch feature.kind {
            case let .road(kind, width): roads += ways(kind, width)
            case .rail: roads += ways("rail", 3)
            case let .stream(kind, width): streams += ways(kind, width)
            case .water: water += area("water")
            case let .cover(kind): cover += area(kind, within: 2)
            case let .building(height):
                // What stands on the plot itself is on the plan: `Standing`.
                let middle = Point(x: points.reduce(0) { $0 + $1.x } / Double(points.count), y: points.reduce(0) { $0 + $1.y } / Double(points.count))
                guard abs(middle.x - box.midX) < reach, abs(middle.y - box.midY) < reach, !Polygon.contains(middle, polygon: boundary), !points.contains(where: { Polygon.contains($0, polygon: boundary) }) else { continue }
                buildings.append(Area(kind: "building", points: Self.tidy(points, within: 0.3), height: height))
            case .line: lines += ways("power", 0)
            }
        }
        func far(_ a: Area) -> Double { a.points.map { hypot($0.x - box.midX, $0.y - box.midY) }.min() ?? 0 }
        buildings = Array(buildings.sorted { far($0) < far($1) }.prefix(700))

        if let heights {
            let columns = 65, step = reach * 2 / Double(columns - 1)
            var values: [Double] = []
            for j in 0..<columns {
                for i in 0..<columns {
                    // Averaged over some thirty metres, which is as fine as
                    // the survey is: closer in it is treetops and noise.
                    var sum = 0.0, weight = 0.0
                    for dy in -2...2 {
                        for dx in -2...2 {
                            let w = exp(-Double(dx * dx + dy * dy) / 3)
                            let p = Point(x: square.minX + Double(i) * step + Double(dx) * 9, y: square.minY + Double(j) * step + Double(dy) * 9)
                            sum += w * heights.height(at: frame.coordinate(p)); weight += w
                        }
                    }
                    values.append(sum / weight)
                }
            }
            var ground = Terrain(x: square.minX, y: square.minY, step: step, columns: columns, heights: values)
            let lowest = boundary.map(ground.height).min() ?? 0
            ground.heights = values.map { (($0 - lowest) * 100).rounded() / 100 }
            terrain = ground
        }
    }

    /// The bank a plot has, if it has one, as the planner knows it: a strip
    /// along one side of the page.
    public func waterfront(of boundary: [Point]) -> Waterfront? {
        guard let box = Rect(bounding: boundary) else { return nil }
        func isWet(_ p: Point) -> Bool {
            water.contains { Polygon.contains(p, polygon: $0.points) }
                || streams.contains { s in s.kind == "river" && zip(s.points, s.points.dropFirst()).contains { distance(Polygon.project(p, onto: $0, $1), p) < s.width / 2 } }
        }
        var best: (edge: PlotEdge, reach: Double, share: Double)?
        for edge in PlotEdge.allCases {
            let sideways = edge == .north || edge == .south
            let across = sideways ? box.height : box.width
            var reaches: [Double] = []
            let samples = 24
            for i in 0..<samples {
                let t = (Double(i) + 0.5) / Double(samples)
                func at(_ d: Double) -> Point {
                    switch edge {
                    case .north: return Point(x: box.minX + box.width * t, y: box.minY + d)
                    case .south: return Point(x: box.minX + box.width * t, y: box.maxY - d)
                    case .west: return Point(x: box.minX + d, y: box.minY + box.height * t)
                    case .east: return Point(x: box.maxX - d, y: box.minY + box.height * t)
                    }
                }
                // From a little outside, inwards, for as long as it stays wet.
                guard let start = stride(from: -6.0, through: 3, by: 1).first(where: { isWet(at($0)) }) else { continue }
                var d = start
                while d < across / 2, isWet(at(d + 1)) { d += 1 }
                reaches.append(max(0, d))
            }
            let share = Double(reaches.count) / Double(samples)
            if share >= 0.5, share > best?.share ?? 0 { best = (edge, reaches.sorted()[reaches.count / 2], share) }
        }
        guard let best else { return nil }
        let middle = Point(x: box.midX, y: box.midY), nearby = max(box.width, box.height)
        let isRiver = streams.contains { s in s.kind == "river" && zip(s.points, s.points.dropFirst()).contains { distance(Polygon.project(middle, onto: $0, $1), middle) < nearby } }
        return Waterfront(type: isRiver ? .river : .lake, edge: best.edge, widthM: max(2, best.reach.rounded()), flowSpeedMps: isRiver ? 0.5 : nil)
    }

    /// The side of a drawing nearest to a road a car can use.
    public static func front(of drawing: PlotDrawing, roads features: [MapFeature], frame: LandFrame) -> Int? {
        let roads = features.compactMap { f -> [Point]? in
            if case let .road(kind, _) = f.kind, kind != "path" { return f.points.map(frame.point) }
            return nil
        }
        let sides = drawing.corners.indices.map { i -> (side: Int, away: Double) in
            let (a, b) = drawing.side(i)
            // The whole side, not one end: a road that passes a corner is not in front.
            let away = [0.15, 0.5, 0.85].map { t -> Double in
                let p = Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                return roads.flatMap { r in zip(r, r.dropFirst()).map { distance(Polygon.project(p, onto: $0, $1), p) } }.min() ?? .infinity
            }
            return (i, away.reduce(0, +) / 3 - min(6, drawing.length(ofSide: i) / 10))
        }
        guard let nearest = sides.min(by: { $0.away < $1.away }), nearest.away < 120 else { return nil }
        return nearest.side
    }

    // MARK: Cutting

    static func clip(line: [Point], to r: Rect) -> [[Point]] {
        var runs: [[Point]] = [], run: [Point] = []
        for (a, b) in zip(line, line.dropFirst()) {
            var t0 = 0.0, t1 = 1.0
            let dx = b.x - a.x, dy = b.y - a.y
            var misses = false
            for (p, q) in [(-dx, a.x - r.minX), (dx, r.maxX - a.x), (-dy, a.y - r.minY), (dy, r.maxY - a.y)] {
                if p == 0 { if q < 0 { misses = true } } else if p < 0 { t0 = max(t0, q / p) } else { t1 = min(t1, q / p) }
            }
            if misses || t0 > t1 { if run.count > 1 { runs.append(run) }; run = []; continue }
            let from = Point(x: a.x + dx * t0, y: a.y + dy * t0), to = Point(x: a.x + dx * t1, y: a.y + dy * t1)
            if run.isEmpty || t0 > 0 { if run.count > 1 { runs.append(run) }; run = [from] }
            run.append(to)
            if t1 < 1 { runs.append(run); run = [] }
        }
        if run.count > 1 { runs.append(run) }
        return runs
    }

    static func clip(area: [Point], to r: Rect) -> [Point] {
        var points = area
        let edges: [(Point) -> Double] = [{ $0.x - r.minX }, { r.maxX - $0.x }, { $0.y - r.minY }, { r.maxY - $0.y }]
        for depth in edges {
            var next: [Point] = []
            for i in points.indices {
                let a = points[i], b = points[(i + 1) % points.count], da = depth(a), db = depth(b)
                if da >= 0 { next.append(a) }
                if da * db < 0 { let t = da / (da - db); next.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) }
            }
            points = next
        }
        return points
    }

    /// Douglas–Peucker, then to the decimetre.
    static func tidy(_ points: [Point], within: Double) -> [Point] {
        guard points.count > 2 else { return points }
        var keep = Set([0, points.count - 1]), spans = [(0, points.count - 1)]
        while let (from, to) = spans.popLast() {
            var worst = within, at: Int?
            for i in from + 1..<max(from + 1, to) {
                let d = distance(points[i], Polygon.project(points[i], onto: points[from], points[to]))
                if d > worst { worst = d; at = i }
            }
            if let at { keep.insert(at); spans += [(from, at), (at, to)] }
        }
        return keep.sorted().map { Point(x: (points[$0].x * 10).rounded() / 10, y: (points[$0].y * 10).rounded() / 10) }
    }
}
