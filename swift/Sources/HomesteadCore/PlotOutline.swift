import Foundation
import HomesteadEngine

/// The outline of a plot as a paper, a file or a register has it.
public struct PlotOutline: Equatable, Sendable {
    /// The number of the plot, where one is given.
    public var name: String?
    /// Metres from `origin`, x east and y south; from its own middle where
    /// nobody says where on Earth it lies.
    public var corners: [Point]
    public var origin: Coordinate?
    /// Where the paper says it is, in words: the region first, the house last.
    public var address: String?

    public var area: Double { Polygon.area(corners) }

    /// `ring` in degrees.
    init?(_ ring: [Coordinate], name: String? = nil) {
        guard let north = ring.map(\.latitude).max(), let south = ring.map(\.latitude).min(), let east = ring.map(\.longitude).max(), let west = ring.map(\.longitude).min() else { return nil }
        let middle = Coordinate(latitude: (north + south) / 2, longitude: (east + west) / 2), frame = LandFrame(origin: middle)
        self.init(corners: ring.map(frame.point), origin: middle, name: name)
    }

    /// `ring` in metres of some national grid. The grid is not looked up:
    /// lengths and angles are what is wanted of it, and those it has right.
    init?(north: [Double], east: [Double], name: String? = nil) {
        guard let n0 = north.min(), let n1 = north.max(), let e0 = east.min(), let e1 = east.max() else { return nil }
        self.init(corners: zip(north, east).map { Point(x: $1 - (e0 + e1) / 2, y: (n0 + n1) / 2 - $0) }, origin: nil, name: name)
    }

    /// `nil` for what nobody could plan: a strip, a dot, half a county.
    private init?(corners: [Point], origin: Coordinate?, name: String?) {
        self.corners = Self.tidied(corners)
        self.origin = origin
        self.name = name
        if PlotDrawing(corners: self.corners).problem != nil { return nil }
    }

    /// Without the corners that are not corners: registers put a point where a
    /// neighbour's side ends, and dozens of them along a stream.
    private static func tidied(_ ring: [Point]) -> [Point] {
        var points: [Point] = []
        for p in ring where points.last.map({ distance($0, p) > 0.05 }) ?? true { points.append(p) }
        while points.count > 1, distance(points[0], points[points.count - 1]) <= 0.05 { points.removeLast() }
        guard points.count > 3 else { return points }
        // Halved at the two corners furthest apart, each half kept to `slack`.
        let first = points.indices.max { distance(points[$0], points[0]) < distance(points[$1], points[0]) }!
        let start = points.indices.max { distance(points[$0], points[first]) < distance(points[$1], points[first]) }!
        points = Array(points[start...] + points[..<start])
        let far = points.indices.max { distance(points[$0], points[0]) < distance(points[$1], points[0]) }!
        func thinned(_ line: ArraySlice<Point>, _ slack: Double) -> [Point] {
            guard line.count > 2, let a = line.first, let b = line.last else { return Array(line) }
            let long = max(0.001, distance(a, b))
            func off(_ p: Point) -> Double { abs((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)) / long }
            let i = line.indices.dropFirst().dropLast().max { off(line[$0]) < off(line[$1]) }!
            return off(line[i]) <= slack ? [a, b] : thinned(line[...i], slack).dropLast() + thinned(line[i...], slack)
        }
        var slack = 0.1, thin = points
        repeat {
            thin = thinned(points[...far], slack).dropLast() + thinned(points[far...] + [points[0]], slack).dropLast()
            slack *= 1.5
        } while thin.count > 40
        return thin
    }

    // MARK: - Files

    /// Everything in a file that could be a plot, the largest first: an extract
    /// of the Russian land register (XML), GeoJSON, KML, GPX, GML, WKT, or a
    /// table of coordinates copied out of a paper. Zipped, as the register sends
    /// its own, or not.
    public static func read(_ data: Data) -> [PlotOutline] {
        if Unzip.isArchive(data) {
            return Unzip.files(in: data, kinds: ["xml", "kml", "gml", "gpx", "json", "geojson", "wkt", "txt", "csv"]).flatMap(read).sorted { $0.area > $1.area }
        }
        let text = data.prefix(40_000_000)
        let start = text.first { $0 > 32 && $0 < 128 }
        let found: [PlotOutline]
        switch start {
        case UInt8(ascii: "{"), UInt8(ascii: "["): found = json(text)
        case UInt8(ascii: "<"): found = xml(text)
        default: found = table(String(decoding: text.prefix(1_000_000), as: UTF8.self))
        }
        return found.sorted { $0.area > $1.area }
    }

    // MARK: GeoJSON

    private static func json(_ data: Data) -> [PlotOutline] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let crs = ((root as? [String: Any])?["crs"]).map { "\($0)" } ?? ""
        return shapes(root, isMercator: crs.contains("3857") || crs.contains("900913"), name: nil)
    }

    private static func shapes(_ value: Any, isMercator: Bool, name: String?) -> [PlotOutline] {
        guard let object = value as? [String: Any] else {
            return (value as? [Any])?.flatMap { shapes($0, isMercator: isMercator, name: name) } ?? []
        }
        for key in ["features", "geometries", "results"] {
            if let list = object[key] as? [Any] { return list.flatMap { shapes($0, isMercator: isMercator, name: name) } }
        }
        if let geometry = object["geometry"] as? [String: Any] {
            let facts = object["properties"] as? [String: Any] ?? [:]
            let known = ["cad_num", "cad_number", "cadastral_number", "cn", "name", "tunnus", "idu"].lazy.compactMap { facts[$0] as? String }.first { !$0.isEmpty }
            return shapes(geometry, isMercator: isMercator, name: known ?? name)
        }
        // The first ring is the outside; the others are holes in it.
        switch object["type"] as? String {
        case "Polygon": return [(object["coordinates"] as? [Any])?.first].compactMap { $0.flatMap { ring($0, isMercator, name) } }
        case "MultiPolygon": return (object["coordinates"] as? [[Any]] ?? []).compactMap { $0.first.flatMap { ring($0, isMercator, name) } }
        case "LineString": return [object["coordinates"].flatMap { ring($0, isMercator, name) }].compactMap { $0 }
        default: return []
        }
    }

    private static func ring(_ value: Any, _ isMercator: Bool, _ name: String?) -> PlotOutline? {
        let pairs = (value as? [Any] ?? []).compactMap { point -> (Double, Double)? in
            guard let numbers = point as? [Any], numbers.count > 1, let x = (numbers[0] as? NSNumber)?.doubleValue, let y = (numbers[1] as? NSNumber)?.doubleValue else { return nil }
            return (x, y)
        }
        if isMercator {
            let k = 180 / (.pi * 6_378_137.0)
            return PlotOutline(pairs.map { Coordinate(latitude: atan(sinh($0.1 / 6_378_137)) * 180 / .pi, longitude: $0.0 * k) }, name: name)
        }
        return outline(pairs, name: name)
    }

    /// Longitude and latitude, or metres east and north.
    private static func outline(_ pairs: [(x: Double, y: Double)], name: String?) -> PlotOutline? {
        pairs.allSatisfy { abs($0.x) <= 180 && abs($0.y) <= 85 }
            ? PlotOutline(pairs.map { Coordinate(latitude: $0.y, longitude: $0.x) }, name: name)
            : PlotOutline(north: pairs.map(\.y), east: pairs.map(\.x), name: name)
    }

    // MARK: XML

    private static func xml(_ data: Data) -> [PlotOutline] {
        // The Russian register puts plots, quarters, zones and whole districts
        // into one file. Where there are plots in it, the rest is not wanted.
        var plots: [PlotOutline] = [], found: [PlotOutline] = [], isPlot = false, isPart = false, isAbout = false, isContour = false
        // Of the plot, and of one of several pieces with a number of its own.
        var name: String?, piece: String?
        // Its address, a part at a time, and what kind of a part the next is.
        var address: [String] = [], isAddress = false, isRegion = false, kind = "", first = 0
        // The ring being read, x east and y north, and those before it in the
        // same piece; or a walk in degrees.
        var ring: [Point] = [], rings: [[Point]] = [], walked: [Coordinate] = [], x: Double?
        func close() {
            if ring.count > 2, !isPart { rings.append(ring) }
            ring = []
        }
        /// What lies within another ring of the piece is a hole in it.
        func finish() {
            close()
            var outer: [[Point]] = []
            for ring in rings.sorted(by: { Polygon.area($0) > Polygon.area($1) }) where !outer.contains(where: { Polygon.contains(ring[0], polygon: $0) }) { outer.append(ring) }
            let read = outer.compactMap { PlotOutline(north: $0.map(\.y), east: $0.map(\.x), name: piece ?? name) }
            if isPlot { plots += read } else { found += read }
            rings = []
        }
        func add(_ n: Double, _ e: Double) {
            // Back at the start: the next one begins another ring.
            let p = Point(x: e, y: n)
            if ring.count > 2, ring[0] == p { return close() }
            ring.append(p)
        }
        scan(data) { tag, attributes, text in
            func value(_ key: String) -> String? { attribute(key, in: attributes()) }
            switch tag {
            case "land_record": (isPlot, name, piece, address, first) = (true, nil, nil, [], plots.count)
            case "parcel": (isPlot, name, piece) = (true, value("cadastralnumber"), nil)
            case "/land_record", "/parcel":
                finish()
                if !address.isEmpty { for i in first..<plots.count { plots[i].address = address.joined(separator: ", ") } }
                (isPlot, name, piece, address, first) = (false, nil, nil, [], plots.count)
            case "address_fias": isAddress = isPlot && address.isEmpty
            case "/address_fias": isAddress = false
            case "region": isRegion = true
            case "/region": isRegion = false
            case "value" where isAddress && isRegion: address.append(word(text()))
            case "type_district", "type_city", "type_locality", "type_street", "type_level1": kind = word(text())
            case "name_district", "name_city", "name_locality", "name_street", "name_level1":
                let it = word(text())
                if isAddress, !it.isEmpty { address.append(tag == "name_level1" ? it : ["р-н", "район"].contains(kind) ? it + " район" : [kind.count < 3 && !kind.isEmpty ? kind + "." : kind, it].filter { !$0.isEmpty }.joined(separator: " ")) }
                kind = ""
            case "common_data": isAbout = true
            case "/common_data": isAbout = false
            case "contour": (isContour, piece) = (true, nil)
            case "/contour": isContour = false; piece = nil
            case "entryparcel": piece = value("cadastralnumber")
            case "/entryparcel": piece = nil
            case "object_parts", "subparcels": isPart = true
            case "/object_parts", "/subparcels": close(); isPart = false
            case "cad_number":
                // Others in there are what the plot was made of, or stands on it.
                let number = word(text())
                if isAbout { name = number } else if isContour, !number.isEmpty { piece = number }
            case "/entity_spatial", "/entityspatial": finish()
            case "nationalcadastralreference": found.indices.last.map { found[$0].name = word(text()) }
            case "spatial_element", "/spatial_element": close()
            case "x": x = number(text())
            case "y", "_y": if let n = x, let e = number(text()) { add(n, e); x = nil }
            case "ordinate", "newordinate": if let n = value("x").flatMap(number), let e = value("y").flatMap(number) { add(n, e) }
            case "poslist":
                // In these the latitude comes first.
                let v = text().split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
                if let outline = outline(stride(from: 0, to: v.count - 1, by: 2).map { (v[$0 + 1], v[$0]) }, name: nil) { found.append(outline) }
            case "coordinates":
                let pairs = text().split(whereSeparator: \.isWhitespace).compactMap { point -> (Double, Double)? in
                    let v = point.split(separator: ",").compactMap { Double($0) }
                    return v.count > 1 ? (v[0], v[1]) : nil
                }
                if let outline = outline(pairs, name: nil) { found.append(outline) }
            case "trkpt", "rtept": if let a = value("lat").flatMap(Double.init), let b = value("lon").flatMap(Double.init) { walked.append(Coordinate(latitude: a, longitude: b)) }
            case "/trkseg", "/rte":
                if let outline = PlotOutline(walked) { found.append(outline) }
                walked = []
            default: break
            }
        }
        finish()
        return plots.isEmpty ? found : plots
    }

    private static func word(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func number(_ text: String) -> Double? { Double(word(text).replacing(",", with: ".")) }

    private static func attribute(_ key: String, in text: String) -> String? {
        guard let start = text.range(of: "(^|\\s)\(key)\\s*=\\s*[\"']", options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(text[start.upperBound...].prefix { $0 != "\"" && $0 != "'" })
    }

    /// Every tag with what is in it and what follows it. No more than these
    /// files need, and quick enough for the plan of a whole district.
    private static func scan(_ data: Data, _ visit: (_ tag: String, _ attributes: () -> String, _ text: () -> String) -> Void) {
        let bytes = [UInt8](data)
        func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        var i = bytes.firstIndex(of: UInt8(ascii: "<")) ?? bytes.count
        while i < bytes.count {
            let end = bytes[i...].firstIndex(of: UInt8(ascii: ">")) ?? bytes.count
            let next = bytes[end...].firstIndex(of: UInt8(ascii: "<")) ?? bytes.count
            var stop = i + 1
            while stop < end, bytes[stop] > 32 { stop += 1 }
            var tag = string(min(i + 1, stop)..<stop).lowercased()
            if tag.last == "/" { tag.removeLast() }
            // Whatever name space it is in.
            if let colon = tag.lastIndex(of: ":") { tag = (tag.first == "/" ? "/" : "") + tag[tag.index(after: colon)...] }
            visit(tag, { string(stop..<max(stop, end)) }, { string(min(end + 1, next)..<next) })
            i = next
        }
    }

    // MARK: A table

    /// Rows of two coordinates, whatever else is in them; X is north in them,
    /// as surveyors have it.
    private static func table(_ text: String) -> [PlotOutline] {
        if let shape = text.firstMatch(of: /POLYGON\s*Z?\s*\(+([^()]+)\)/.ignoresCase()) {
            let pairs = shape.1.split(separator: ",").compactMap { point -> (Double, Double)? in
                let v = point.split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
                return v.count > 1 ? (v[0], v[1]) : nil
            }
            return [outline(pairs, name: nil)].compactMap { $0 }
        }
        var rings: [[(Double, Double)]] = [[]], isDegrees = true
        for line in text.split(whereSeparator: \.isNewline) {
            guard let (a, b, fine) = row(line) else { continue }
            if !fine || abs(a) > 85 || abs(b) > 180 { isDegrees = false }
            let ring = rings[rings.count - 1]
            if ring.count > 2, ring[0] == (a, b) { rings.append([]) } else { rings[rings.count - 1].append((a, b)) }
        }
        return rings.compactMap { ring in
            isDegrees ? PlotOutline(ring.map { Coordinate(latitude: $0.0, longitude: $0.1) }) : PlotOutline(north: ring.map(\.0), east: ring.map(\.1))
        }
    }

    /// `fine` when there are decimals enough for degrees.
    private static func row(_ line: Substring) -> (Double, Double, fine: Bool)? {
        if line.contains("°"), let c = Coordinate.read(from: String(line)) { return (c.latitude, c.longitude, true) }
        // "470123,45" is one number, "55.7512,37.6184" is two.
        let hasPoints = line.contains(".")
        let numbers = line.split { $0.isWhitespace || $0 == ";" || $0 == "|" || (hasPoints && $0 == ",") }.compactMap { word -> (Double, Int)? in
            let word = word.replacing(",", with: ".")
            guard let value = Double(word) else { return nil }
            return (value, word.split(separator: ".").dropFirst().first?.count ?? 0)
        }
        // Not the number of the row, which has neither decimals nor thousands.
        guard let first = numbers.firstIndex(where: { $0.1 > 0 || abs($0.0) >= 1_000 }), first + 1 < numbers.count else { return nil }
        let a = numbers[first], b = numbers[first + 1]
        return (a.0, b.0, a.1 > 3 && b.1 > 3)
    }
}
