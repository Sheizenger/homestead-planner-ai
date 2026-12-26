import Foundation
import HomesteadEngine

/// A place on Earth, and the many ways one is written in a listing.
public struct Coordinate: Equatable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }

    private init?(_ latitude: Substring?, _ longitude: Substring?) {
        guard let latitude, let longitude, let a = Double(latitude.replacing(",", with: ".")), let b = Double(longitude.replacing(",", with: ".")),
              abs(a) <= 85, abs(b) <= 180, a != 0 || b != 0 else { return nil }
        self.init(latitude: a, longitude: b)
    }

    /// Out of a map link, a page, or anything somebody typed or pasted.
    public static func read(from text: String) -> Coordinate? {
        let text = text.removingPercentEncoding ?? text
        // Yandex and 2GIS put the longitude first, everybody else last.
        let isBackwards = text.contains(/yandex\.|2gis\./)
        if isBackwards {
            // The marker before the middle of the map.
            for pattern in [
                /(?:whatshere\[point\]|poi\[point\]|pt)=(-?\d+\.\d+),(-?\d+\.\d+)/, /geo\/\d+\/(-?\d+\.\d+),(-?\d+\.\d+)/,
                /(?:ll|m)=(-?\d+\.\d+),(-?\d+\.\d+)/, /\/(-?\d+\.\d+),(-?\d+\.\d+)/,
            ] {
                if let m = text.firstMatch(of: pattern), let found = Coordinate(m.2, m.1) { return found }
            }
        }
        for pattern in [
            /!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)/, /mlat=(-?\d+\.\d+)&mlon=(-?\d+\.\d+)/, /#map=\d+(?:\.\d+)?\/(-?\d+\.\d+)\/(-?\d+\.\d+)/,
            /[?&](?:q|query|ll|center|daddr|destination|coordinate|loc)=(?:loc:)?(-?\d+\.\d+),\s?\+?(-?\d+\.\d+)/, /cp=(-?\d+\.\d+)~(-?\d+\.\d+)/,
            /@(-?\d+\.\d+),(-?\d+\.\d+)/, /geo:(-?\d+\.\d+),(-?\d+\.\d+)/,
        ] {
            if let m = text.firstMatch(of: pattern), let found = Coordinate(m.1, m.2) { return found }
        }
        if let found = inData(text) ?? inDegrees(text) { return found }
        // A bare pair, with enough decimals not to be a price or a size.
        if let m = text.firstMatch(of: /(?:^|[^\d.,])(-?\d{1,2}\.\d{3,})\s*[,;\s]\s*(-?\d{1,3}\.\d{3,})(?![\d.])/) { return Coordinate(m.1, m.2) }
        if let m = text.firstMatch(of: /(?:^|[^\d.,])(-?\d{1,2},\d{3,})\s*[;\s]\s*(-?\d{1,3},\d{3,})(?![\d,])/) { return Coordinate(m.1, m.2) }
        return nil
    }

    /// `"latitude": 55.7, "longitude": 37.6` and its relations, as pages have
    /// it in their scripts and attributes.
    private static func inData(_ text: String) -> Coordinate? {
        let latitudes = text.matches(of: /\b(?:lat|latitude|map-lat)\\?["']?\s*[:=]\s*\\?["']?(-?\d{1,2}\.\d{3,})/.ignoresCase())
        for m in latitudes.prefix(20) {
            let near = text[(text.index(m.range.lowerBound, offsetBy: -160, limitedBy: text.startIndex) ?? text.startIndex)..<(text.index(m.range.upperBound, offsetBy: 160, limitedBy: text.endIndex) ?? text.endIndex)]
            if let other = near.firstMatch(of: /\b(?:lng|lon|long|longitude|map-lon|map-lng)\\?["']?\s*[:=]\s*\\?["']?(-?\d{1,3}\.\d{3,})/.ignoresCase()),
               let found = Coordinate(m.1, other.1) { return found }
        }
        return nil
    }

    /// 55°45′21″N 37°37′04″E, with or without the seconds, in either alphabet.
    private static func inDegrees(_ text: String) -> Coordinate? {
        let part = /([NSEW])?\s*(\d{1,3}(?:[.,]\d+)?)\s?°\s?(?:(\d{1,2}(?:[.,]\d+)?)\s?['′’]\s?)?(?:(\d{1,2}(?:[.,]\d+)?)\s?(?:["″”]|'')\s?)?\s*([NSEWСЮВЗ])?/
        func value(_ m: Regex<Regex<(Substring, Substring?, Substring, Substring?, Substring?, Substring?)>.RegexOutput>.Match) -> Double? {
            func number(_ s: Substring?) -> Double { s.flatMap { Double($0.replacing(",", with: ".")) } ?? 0 }
            let size = number(m.output.2) + number(m.output.3) / 60 + number(m.output.4) / 3_600
            return ["S", "W", "Ю", "З"].contains(String(m.output.1 ?? m.output.5 ?? "")) ? -size : size
        }
        let found = text.replacing("с.ш", with: "С").replacing("с. ш", with: "С").replacing("в.д", with: "В").replacing("в. д", with: "В").matches(of: part)
        guard found.count >= 2, let a = value(found[0]), let b = value(found[1]), abs(a) <= 85, abs(b) <= 180, a != 0, b != 0 else { return nil }
        // Decimal degrees with a sign after them have none of the rest.
        return Coordinate(latitude: a, longitude: b)
    }

    /// Metres to a degree here, northwards and eastwards.
    var degree: (latitude: Double, longitude: Double) {
        let f = latitude * .pi / 180
        return (111_132.92 - 559.82 * cos(2 * f) + 1.175 * cos(4 * f), 111_412.84 * cos(f) - 93.5 * cos(3 * f))
    }
}

/// What a listing says about the land besides where it is.
public enum Listing {
    /// The size of the plot, in m². Ares, hectares and acres are only ever
    /// said of land; plain square metres could be the house, so they come last.
    public static func area(in text: String) -> Double? {
        let units: [(Regex<(Substring, Substring)>, Double)] = [
            (/(\d+(?:[.,]\d+)?)\s*(?:сот(?:ок|ки|ка)\b|сот\.|ares?\b)/, 100),
            (/(\d+(?:[.,]\d+)?)\s*(?:га\b|гектар|ha\b|hectares?\b)/, 10_000),
            (/(\d+(?:[.,]\d+)?)[\s-]*(?:acres?\b|ac\b)/, 4_046.86),
            (/(\d[\d\s,]*)\s*(?:sq\.?\s?ft|square feet|sqft)/, 0.092903),
            (/(\d[\d\s]*(?:[.,]\d+)?)\s*(?:m²|м²|м2\b|m2\b|кв\.?\s?м|qm\b|sq\.?\s?m\b)/, 1),
        ]
        for (pattern, size) in units {
            guard let m = text.firstMatch(of: pattern.ignoresCase()) else { continue }
            var number = m.1.filter { !$0.isWhitespace }
            // "10,890 sq ft" is ten thousand; "0,5 га" is a half.
            number = size < 1 ? number.filter { $0 != "," } : number.replacing(",", with: ".")
            if let value = Double(number), value * size >= 100, value * size <= 1_000_000 { return value * size }
        }
        return nil
    }

    /// What to look an address up by: as it is written, then with less and
    /// less of it, down to the village. A listing says more than a map knows,
    /// and names districts that were renamed years ago.
    public static func addresses(in text: String) -> [String] {
        // "Plot 12 ares," and the price are not part of the address.
        let line = text.split(whereSeparator: \.isNewline).max { $0.count(where: { $0 == "," }) < $1.count(where: { $0 == "," }) } ?? ""
        let size = /\d+(?:[.,]\d+)?\s*(?:сот|ares?\b|га\b|гектар|ha\b|acres?\b|m²|м²|кв|sq|₽|руб|\$|€)/.ignoresCase()
        let kind = /(?:^|\s)(?:деревня|дер\.|д\.|село|с\.|посёлок|поселок|пос\.|п\.|город|гор\.|г\.|улица|ул\.|дом|снт|днп|кп|тсн|ижс)(?=\s|$)/.ignoresCase()
        let district = /район|р-н|округ|г\.\s?о\.|сельское поселение/.ignoresCase()
        let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0.firstMatch(of: size) == nil }
        guard !parts.isEmpty else { return [] }
        let plain = parts.map { $0.replacing(kind, with: " ").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let known = plain.filter { $0.firstMatch(of: district) == nil }
        // Which end is the general one? Regions and countries are said in words.
        let region = /област|край$|республик|россия|^москва$|^санкт-петербург$/.ignoresCase()
        let isGeneralFirst = known.first.map { $0.firstMatch(of: region) != nil } ?? false
        var all = [parts, plain, known], less = known
        while less.count > 2 {
            if isGeneralFirst { less.removeLast() } else { less.removeFirst() }
            all.append(less)
        }
        var seen = Set<String>()
        return Array(all.map { $0.joined(separator: ", ") }.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(6))
    }

    public static func link(in text: String) -> URL? {
        text.firstMatch(of: /https?:\/\/[^\s<>"«»]+/).flatMap { URL(string: String($0.output)) }
    }
}

/// How the plan lies on the Earth: where its zero is and how far it is turned.
public struct LandFrame: Equatable, Codable, Sendable {
    public var origin: Coordinate
    /// The plan's `northAngleDeg`: clockwise, from up to north.
    public var turnDeg: Double
    /// Where `origin` is on the plan.
    public var shift: Point

    public init(origin: Coordinate, turnDeg: Double = 0, shift: Point = Point(x: 0, y: 0)) {
        self.origin = origin; self.turnDeg = turnDeg; self.shift = shift
    }

    public func point(_ c: Coordinate) -> Point {
        let d = origin.degree
        let p = Self.turned(Point(x: (c.longitude - origin.longitude) * d.longitude, y: -(c.latitude - origin.latitude) * d.latitude), by: turnDeg)
        return Point(x: p.x + shift.x, y: p.y + shift.y)
    }

    public func coordinate(_ p: Point) -> Coordinate {
        let d = origin.degree, q = unturned(p)
        return Coordinate(latitude: origin.latitude - q.y / d.latitude, longitude: origin.longitude + q.x / d.longitude)
    }

    /// From the page back to metres east and south of `origin`.
    func unturned(_ p: Point) -> Point { Self.turned(Point(x: p.x - shift.x, y: p.y - shift.y), by: -turnDeg) }

    static func turned(_ p: Point, by degrees: Double) -> Point {
        let a = degrees * .pi / 180
        return Point(x: p.x * cos(a) - p.y * sin(a), y: p.x * sin(a) + p.y * cos(a))
    }
}
