import Foundation
import HomesteadEngine

/// The plan as a drawing on paper: to a round scale, with the figures a
/// builder or an official asks for. Worked out here as marks on a page, so
/// that it can be checked without a screen; the app only inks them in.
///
/// The page is in points, 72 to the inch, x to the right and y down.
public struct SitePlan: Sendable {
    public enum Subject: Sendable { case layout, services }

    public enum Ink: String, Sendable { case boundary, building, bed, water, paving, fence, dimension, faint, pipeWater, pipeGarden, pipeSewer, cable, text }

    public enum Mark: Equatable, Sendable {
        case area([Point], fill: Ink?, line: Ink?, width: Double)
        case line([Point], Ink, width: Double, dashed: Bool)
        /// Centred on `at`, and turned `angle` degrees clockwise about it.
        case text(String, at: Point, size: Double, angle: Double, bold: Bool)
    }

    /// A row of the table that says what the numbers on the drawing are.
    public struct Item: Equatable, Sendable, Identifiable {
        public var id: Int { number }
        public let number: Int
        public let objectID: String
        public let typeId: String
        public let label: String
        public let width: Double
        public let depth: Double
        public let area: Double
        public let floors: Int
        /// To the nearest side of the plot.
        public let toBoundary: Double
        public let isExisting: Bool
        public let isOnRoof: Bool
    }

    public let size: Size
    /// One to this many.
    public let scale: Double
    public let marks: [Mark]
    public let items: [Item]

    /// How lengths are written, which the screen and the language decide.
    public struct Words {
        public var length: (Double) -> String
        public var north: String
        public init(length: @escaping (Double) -> String = { String(format: "%.1f", $0) }, north: String = "N") {
            self.length = length; self.north = north
        }
    }

    static let pointsPerMetreOfPaper = 72 / 0.0254
    /// The ones a drawing standard has, and a scale rule is marked with.
    static let scales: [Double] = [50, 75, 100, 200, 250, 400, 500, 800, 1_000, 2_000, 2_500, 5_000, 10_000]

    public init(plot: Plot, variant: Variant, subject: Subject = .layout, on size: Size = Size(width: 515, height: 560), words: Words = Words()) {
        self.size = size
        let box = plot.bounds ?? Rect(minX: 0, minY: 0, maxX: 1, maxY: 1)
        // Room for the dimensions outside the boundary.
        let margin = 40.0
        let scale = Self.scales.first { box.width / $0 * Self.pointsPerMetreOfPaper <= size.width - margin * 2 && box.height / $0 * Self.pointsPerMetreOfPaper <= size.height - margin * 2 - 26 } ?? Self.scales.last!
        self.scale = scale
        let k = Self.pointsPerMetreOfPaper / scale
        let left = (size.width - box.width * k) / 2, top = margin + (size.height - 26 - margin * 2 - box.height * k) / 2
        func at(_ p: Point) -> Point { Point(x: left + (p.x - box.minX) * k, y: top + (p.y - box.minY) * k) }
        var marks: [Mark] = []

        // The ground first, then what lies on it, then what stands on it.
        if let shore = WaterfrontModel.shoreline(of: plot), shore.count > 2 { marks.append(.area(shore.map(at), fill: .water, line: nil, width: 0)) }
        for path in variant.paths where path.points.count > 1 {
            marks.append(.line(path.points.map(at), .paving, width: max(0.6, path.widthM * k), dashed: false))
        }
        for fence in variant.fences where fence.fenceType != .perimeter && fence.points.count > 1 {
            marks.append(.line((fence.open == true ? fence.points : fence.points + [fence.points[0]]).map(at), .fence, width: 0.5, dashed: true))
        }

        // The courtyard of an L is paved: the walk ends there, at the door.
        for object in variant.objects where object.typeId == "house-l" && subject == .layout {
            marks.append(.area(LShape.courtyard(of: object.transform).corners.map(at), fill: .paving, line: nil, width: 0))
        }

        // Numbered from the road end, left to right, as a page is read.
        let shown = variant.objects.sorted {
            let isHouse = (ObjectLibrary.houseTypeIDs.contains($0.typeId), ObjectLibrary.houseTypeIDs.contains($1.typeId))
            if isHouse.0 != isHouse.1 { return isHouse.0 }
            return $0.transform.y != $1.transform.y ? $0.transform.y > $1.transform.y : $0.transform.x < $1.transform.x
        }
        let standing = Set(plot.existingObjects.map(\.id))
        var items: [Item] = []
        for (index, object) in shown.enumerated() {
            let outline = object.typeId == "house-l" ? LShape.footprint(of: object.transform) : object.transform.corners
            let isBed = [.foodAnnual, .foodPerennial].contains(object.category) || Livestock.pastures.contains(object.typeId)
            marks.append(.area(outline.map(at), fill: subject == .services ? nil : isBed ? .bed : object.isRoofMounted ? nil : .building, line: isBed || object.isRoofMounted || subject == .services ? .faint : .boundary, width: isBed || subject == .services ? 0.5 : 0.9))
            items.append(Item(
                number: index + 1, objectID: object.id, typeId: object.typeId, label: object.label,
                width: object.transform.width, depth: object.transform.height, area: object.footprintAreaM2, floors: object.floors,
                toBoundary: Polygon.clearanceToBoundary(outline, polygon: plot.boundary) ?? 0, isExisting: standing.contains(object.id), isOnRoof: object.isRoofMounted
            ))
        }

        marks.append(.area(plot.boundary.map(at), fill: nil, line: .boundary, width: 1.6))

        if subject == .services {
            for line in Services.lines(objects: variant.objects, plot: plot) {
                let ink: Ink = switch line.kind { case .water: .pipeWater; case .garden: .pipeGarden; case .sewer: .pipeSewer; case .power: .cable }
                let points = line.points.map { at(Point(x: $0.x, y: $0.y)) }
                marks.append(.line(points, ink, width: 1.4, dashed: line.kind == .power))
            }
        }

        // Every side of the plot, outside it.
        let ring = plot.boundary, turning = Self.signedArea(ring) >= 0 ? 1.0 : -1.0
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count], length = distance(a, b)
            guard length > 0.5 else { continue }
            let normal = Point(x: (b.y - a.y) / length * turning, y: -(b.x - a.x) / length * turning)
            marks += Self.dimension(at(a), at(b), off: 17, normal: normal, text: words.length(length), size: 8.5)
        }

        // How far the house stands from the two nearest sides facing it.
        if subject == .layout, let house = shown.first, ObjectLibrary.houseTypeIDs.contains(house.typeId) {
            let corners = house.typeId == "house-l" ? LShape.footprint(of: house.transform) : house.transform.corners
            var ways: [(from: Point, to: Point, length: Double, along: Point)] = []
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count], length = distance(a, b)
                guard length > 0.5 else { continue }
                guard let (from, to) = corners.map({ ($0, Polygon.project($0, onto: a, b)) }).min(by: { distance($0.0, $0.1) < distance($1.0, $1.1) }),
                      distance(from, to) > 0.3 else { continue }
                ways.append((from, to, distance(from, to), Point(x: (b.x - a.x) / length, y: (b.y - a.y) / length)))
            }
            ways.sort { $0.length < $1.length }
            if let first = ways.first {
                let second = ways.dropFirst().first { abs($0.along.x * first.along.x + $0.along.y * first.along.y) < 0.5 }
                // The figure goes where nothing is drawn: on either side of its
                // line, and anywhere along it.
                var taken = shown.filter { !$0.isRoofMounted }.map { object -> Rect in
                    let box = object.transform.aabb, a = at(Point(x: box.minX, y: box.minY)), b = at(Point(x: box.maxX, y: box.maxY))
                    return Rect(minX: a.x, minY: a.y, maxX: b.x, maxY: b.y)
                }
                for way in [first, second].compactMap({ $0 }) {
                    marks += Self.dimension(at(way.from), at(way.to), off: 0, normal: Point(x: 0, y: 0), text: words.length(way.length), size: 7.5, avoiding: &taken)
                }
            }
        }

        // The numbers last, so that nothing is drawn over them.
        for (item, object) in zip(items, shown) {
            var middle = object.transform.center
            if object.typeId == "house-l" { middle = LShape.wings(of: object.transform).main.center }
            // Beside the number of the house it is on.
            if object.isRoofMounted { middle.x += object.transform.width * 0.3 }
            let room = min(object.transform.width, object.transform.height) * k
            marks.append(.text(String(item.number), at: at(middle), size: min(10, max(6, room * 0.5)), angle: 0, bold: true))
        }

        if let gate = PathsAndFences.gate(objects: variant.objects, plot: plot), let nearest = Self.side(of: ring, nearest: gate) {
            let out = Point(x: nearest.normal.x * turning, y: nearest.normal.y * turning), p = at(gate)
            marks.append(.area([
                Point(x: p.x + out.x * 2, y: p.y + out.y * 2),
                Point(x: p.x + out.x * 10 - out.y * 4, y: p.y + out.y * 10 + out.x * 4),
                Point(x: p.x + out.x * 10 + out.y * 4, y: p.y + out.y * 10 - out.x * 4),
            ], fill: .boundary, line: nil, width: 0))
        }

        // North, a bar to measure by, and the scale.
        let foot = size.height - 14, centre = Point(x: size.width - 24, y: foot - 8), turn = plot.northAngleDeg * .pi / 180
        // `northAngleDeg` is how far the page was turned: north is that far
        // round from straight up.
        let up = Point(x: sin(turn), y: -cos(turn)), side = Point(x: -up.y, y: up.x)
        marks.append(.area([
            Point(x: centre.x + up.x * 15, y: centre.y + up.y * 15), Point(x: centre.x - up.x * 9 + side.x * 6, y: centre.y - up.y * 9 + side.y * 6),
            Point(x: centre.x - up.x * 5, y: centre.y - up.y * 5), Point(x: centre.x - up.x * 9 - side.x * 6, y: centre.y - up.y * 9 - side.y * 6),
        ], fill: .boundary, line: nil, width: 0))
        marks.append(.text(words.north, at: Point(x: centre.x + up.x * 22, y: centre.y + up.y * 22), size: 8.5, angle: 0, bold: true))
        let bar = [1.0, 2, 5, 10, 20, 50, 100, 200].last { $0 * k <= 110 } ?? 1
        for half in 0..<4 {
            let x0 = 4 + bar * k * Double(half) / 4, x1 = 4 + bar * k * Double(half + 1) / 4
            marks.append(.area([Point(x: x0, y: foot), Point(x: x1, y: foot), Point(x: x1, y: foot + 4), Point(x: x0, y: foot + 4)], fill: half % 2 == 0 ? .boundary : nil, line: .boundary, width: 0.5))
        }
        marks.append(.text(words.length(bar), at: Point(x: 4 + bar * k + 18, y: foot + 2), size: 7.5, angle: 0, bold: false))
        marks.append(.text("1 : \(Int(scale))", at: Point(x: size.width / 2, y: foot + 2), size: 10, angle: 0, bold: true))

        self.marks = marks
        self.items = items
    }

    /// A line with a tick at each end and the figure written along it.
    private static func dimension(_ a: Point, _ b: Point, off: Double, normal: Point, text: String, size: Double) -> [Mark] {
        var none: [Rect] = []
        return dimension(a, b, off: off, normal: normal, text: text, size: size, avoiding: &none)
    }

    /// `taken` is what the figure should not lie on; it is added to that.
    private static func dimension(_ a: Point, _ b: Point, off: Double, normal: Point, text: String, size: Double, avoiding taken: inout [Rect]) -> [Mark] {
        let p = Point(x: a.x + normal.x * off, y: a.y + normal.y * off), q = Point(x: b.x + normal.x * off, y: b.y + normal.y * off)
        let length = distance(p, q), way = Point(x: (q.x - p.x) / max(length, 1e-9), y: (q.y - p.y) / max(length, 1e-9))
        var marks: [Mark] = [.line([p, q], .dimension, width: 0.5, dashed: false)]
        if off > 0 {
            for (from, to) in [(a, p), (b, q)] {
                marks.append(.line([Point(x: from.x + normal.x * 3, y: from.y + normal.y * 3), Point(x: to.x + normal.x * 3, y: to.y + normal.y * 3)], .dimension, width: 0.35, dashed: false))
            }
        }
        for end in [p, q] {
            let t = Point(x: (way.x - way.y) * 2.6, y: (way.y + way.x) * 2.6)
            marks.append(.line([Point(x: end.x - t.x, y: end.y - t.y), Point(x: end.x + t.x, y: end.y + t.y)], .dimension, width: 0.8, dashed: false))
        }
        // Never upside down, and clear of the line on its outer side.
        var angle = atan2(way.y, way.x) * 180 / .pi
        if angle > 90.5 { angle -= 180 } else if angle < -89.5 { angle += 180 }
        let out = off > 0 ? normal : { let u = Point(x: way.y, y: -way.x); return u.y > 0.01 || (abs(u.y) <= 0.01 && u.x > 0) ? Point(x: -u.x, y: -u.y) : u }()
        let clear = size * 0.5 + 2.5
        let wide = Double(text.count) * size * 0.56, c = abs(cos(angle * .pi / 180)), s = abs(sin(angle * .pi / 180))
        let half = Point(x: (wide * c + size * s) / 2, y: (wide * s + size * c) / 2)
        func box(_ m: Point) -> Rect { Rect(minX: m.x - half.x, minY: m.y - half.y, maxX: m.x + half.x, maxY: m.y + half.y) }
        var places: [Point] = []
        for side in off > 0 ? [clear] : [clear, -clear] {
            for t in [0.5, 0.35, 0.65, 0.2, 0.8] {
                let x = p.x + (q.x - p.x) * t, y = p.y + (q.y - p.y) * t
                places.append(Point(x: x + out.x * side, y: y + out.y * side))
            }
        }
        let middle = places.first { place in !taken.contains { $0.overlaps(box(place)) } } ?? places[0]
        taken.append(box(middle))
        marks.append(.text(text, at: middle, size: size, angle: angle, bold: false))
        return marks
    }

    private static func signedArea(_ ring: [Point]) -> Double {
        zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } / 2
    }

    private static func side(of ring: [Point], nearest p: Point) -> (normal: Point, distance: Double)? {
        ring.indices.compactMap { i -> (normal: Point, distance: Double)? in
            let a = ring[i], b = ring[(i + 1) % ring.count], length = distance(a, b)
            guard length > 1e-6 else { return nil }
            return (Point(x: (b.y - a.y) / length, y: -(b.x - a.x) / length), HomesteadEngine.distance(p, Polygon.project(p, onto: a, b)))
        }.min { $0.distance < $1.distance }
    }

    // MARK: - Elsewhere

    public static let colours: [Ink: String] = [
        .boundary: "#1d1d1f", .building: "#dcdcdc", .bed: "#dbe8c8", .water: "#cfe3f1", .paving: "#efe6d6", .fence: "#8a7a63",
        .dimension: "#5a5a5e", .faint: "#9a9a9e", .pipeWater: "#2f7fd0", .pipeGarden: "#2f9e83", .pipeSewer: "#8a5a34", .cable: "#d08a1c", .text: "#1d1d1f",
    ]

    public func svg() -> String {
        func n(_ v: Double) -> String { String(format: "%.2f", v) }
        func path(_ p: [Point]) -> String { p.map { n($0.x) + "," + n($0.y) }.joined(separator: " ") }
        func safe(_ t: String) -> String { t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        let body = marks.map { mark -> String in
            switch mark {
            case let .area(points, fill, line, width):
                return "<polygon points=\"\(path(points))\" fill=\"\(fill.map { Self.colours[$0]! } ?? "none")\" stroke=\"\(line.map { Self.colours[$0]! } ?? "none")\" stroke-width=\"\(n(width))\"/>"
            case let .line(points, ink, width, dashed):
                return "<polyline points=\"\(path(points))\" fill=\"none\" stroke=\"\(Self.colours[ink]!)\" stroke-width=\"\(n(width))\" stroke-linejoin=\"round\"\(dashed ? " stroke-dasharray=\"4 3\"" : "")/>"
            case let .text(text, at, size, angle, bold):
                return "<text x=\"\(n(at.x))\" y=\"\(n(at.y))\" font-size=\"\(n(size))\"\(bold ? " font-weight=\"600\"" : "") text-anchor=\"middle\" dominant-baseline=\"central\"\(angle == 0 ? "" : " transform=\"rotate(\(n(angle)) \(n(at.x)) \(n(at.y)))\"")>\(safe(text))</text>"
            }
        }.joined(separator: "\n")
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(n(size.width)) \(n(size.height))\" width=\"\(n(size.width))pt\" height=\"\(n(size.height))pt\" font-family=\"Helvetica, Arial, sans-serif\" fill=\"\(Self.colours[.text]!)\">\n\(body)\n</svg>\n"
    }
}

/// The plan for a drawing program: life size, in metres, a layer for each kind
/// of thing. Release 12 of the format, which everything still reads.
public enum DXF {
    public static func text(plot: Plot, variant: Variant, label: (String) -> String = { $0 }) -> String {
        var out: [String] = []
        func put(_ code: Int, _ value: String) { out.append(String(code)); out.append(value) }
        func n(_ v: Double) -> String { String(format: "%.4f", v) }
        // Up the page is north there and down the page is plus here.
        func poly(_ points: [Point], _ layer: String, closed: Bool) {
            guard points.count > 1 else { return }
            put(0, "POLYLINE"); put(8, layer); put(66, "1"); put(70, closed ? "1" : "0")
            for p in points { put(0, "VERTEX"); put(8, layer); put(10, n(p.x)); put(20, n(-p.y)); put(30, "0.0") }
            put(0, "SEQEND"); put(8, layer)
        }
        func write(_ text: String, _ at: Point, _ layer: String, _ height: Double) {
            put(0, "TEXT"); put(8, layer); put(10, n(at.x)); put(20, n(-at.y)); put(30, "0.0"); put(40, n(height)); put(1, plain(text)); put(72, "1"); put(11, n(at.x)); put(21, n(-at.y)); put(31, "0.0")
        }
        let layers: [(String, Int)] = [("BOUNDARY", 7), ("BUILDINGS", 1), ("PLANTING", 3), ("PATHS", 8), ("FENCES", 34), ("WATER", 5), ("LABELS", 7), ("PIPE_WATER", 4), ("PIPE_GARDEN", 93), ("PIPE_SEWER", 32), ("CABLE", 40)]
        // $INSUNITS 6 is metres.
        put(0, "SECTION"); put(2, "HEADER"); put(9, "$ACADVER"); put(1, "AC1009"); put(9, "$INSUNITS"); put(70, "6"); put(0, "ENDSEC")
        put(0, "SECTION"); put(2, "TABLES"); put(0, "TABLE"); put(2, "LAYER"); put(70, String(layers.count))
        for (name, colour) in layers { put(0, "LAYER"); put(2, name); put(70, "0"); put(62, String(colour)); put(6, "CONTINUOUS") }
        put(0, "ENDTAB"); put(0, "ENDSEC")
        put(0, "SECTION"); put(2, "ENTITIES")
        poly(plot.boundary, "BOUNDARY", closed: true)
        if let shore = WaterfrontModel.shoreline(of: plot) { poly(shore, "WATER", closed: true) }
        for object in variant.objects {
            let isBed = [.foodAnnual, .foodPerennial].contains(object.category) || Livestock.pastures.contains(object.typeId)
            poly(object.typeId == "house-l" ? LShape.footprint(of: object.transform) : object.transform.corners, isBed ? "PLANTING" : "BUILDINGS", closed: true)
            write(label(object.label), object.transform.center, "LABELS", 0.5)
        }
        for path in variant.paths { poly(path.points, "PATHS", closed: false) }
        for fence in variant.fences where fence.fenceType != .perimeter { poly(fence.points, "FENCES", closed: fence.open != true) }
        for line in Services.lines(objects: variant.objects, plot: plot) {
            let layer = switch line.kind { case .water: "PIPE_WATER"; case .garden: "PIPE_GARDEN"; case .sewer: "PIPE_SEWER"; case .power: "CABLE" }
            poly(line.points.map { Point(x: $0.x, y: $0.y) }, layer, closed: false)
        }
        put(0, "ENDSEC"); put(0, "EOF")
        return out.joined(separator: "\r\n") + "\r\n"
    }

    /// Release 12 has no alphabets but ours: the rest is written by number.
    private static func plain(_ text: String) -> String {
        text.unicodeScalars.map { $0.value < 128 && $0.value >= 32 ? String($0) : String(format: "\\U+%04X", $0.value) }.joined()
    }
}
