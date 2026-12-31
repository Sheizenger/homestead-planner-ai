import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HomesteadEngine

/// Asks the open sources about a place. All of them are free, need no key and
/// are told nothing but the coordinates:
///
/// - heights: Terrain Tiles (Mapzen/Tilezen, on AWS Open Data; SRTM, 3DEP, EU-DEM and others)
/// - roads, water, woods, houses: OpenStreetMap, © its contributors, ODbL
/// - temperature, rain, sun: NASA POWER
/// - soil: SoilGrids, ISRIC, CC BY 4.0
///
/// Each may fail on its own. A plan with hills and no houses is still better
/// than none, so what is missing is reported and the rest is used.
public struct LandService: Sendable {
    public enum Source: String, CaseIterable, Sendable { case heights, map, climate, soil }

    /// What came back, before it is laid out on a plan.
    public struct Survey: Sendable {
        public var centre: Coordinate
        public var reach: Double
        public var features: [MapFeature] = []
        public var heights: HeightField?
        public var site: Site
        public var climate: ClimateZone?
        public var soil: SoilType?
        public var rules: RegulatoryRegion?
        public var missing: [Source] = []
    }

    /// PNG to red, green, blue: the one thing the platform has to do.
    let decode: @Sendable (Data) -> [UInt8]?
    let session: URLSession

    public init(decode: @escaping @Sendable (Data) -> [UInt8]?) {
        self.decode = decode
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 25
        configuration.httpAdditionalHeaders = ["User-Agent": "HomesteadPlanner/1.0"]
        session = URLSession(configuration: configuration)
    }

    public func survey(_ centre: Coordinate, reach: Double) async -> Survey {
        async let heights = heights(about: centre, reach: reach)
        async let features = features(about: centre, reach: reach)
        async let weather = weather(at: centre)
        async let soil = soil(at: centre)
        async let address = address(of: centre)

        let near = Place.nearest(to: centre)
        var survey = await Survey(centre: centre, reach: reach, heights: heights, site: Site(name: address?.name ?? near?.name ?? "", latitude: centre.latitude, longitude: centre.longitude, freezing: 0))
        survey.site.country = await address?.country ?? near?.country
        survey.rules = survey.site.country.flatMap(Place.rules)
        if let found = await features { survey.features = found } else { survey.missing.append(.map) }
        if survey.heights == nil { survey.missing.append(.heights) }
        if let weather = await weather {
            survey.site.freezing = Services.freezing(months: weather.temperatures)
            func whole(_ months: [Double]?) -> [Double]? { months.map { $0.map { $0.rounded() } } }
            survey.site.rain = whole(weather.rain)
            survey.site.sun = whole(weather.sun)
            survey.site.thirst = whole(weather.thirst)
            survey.site.rainMm = survey.site.rain?.reduce(0, +)
            survey.site.sunHours = survey.site.sun?.reduce(0, +)
            survey.site.warmth = weather.temperatures
            survey.climate = weather.climate
        } else {
            survey.missing.append(.climate)
            survey.site.freezing = near?.freezing ?? 0
            survey.site.rain = near?.rain
            survey.site.sun = near?.sun
            survey.site.thirst = near?.thirst
            survey.site.rainMm = near?.site.rainMm
            survey.site.sunHours = near?.site.sunHours
            survey.site.warmth = near?.warmth
            survey.climate = near?.climate
        }
        if let soil = await soil { survey.soil = soil } else { survey.missing.append(.soil) }
        return survey
    }

    /// The coordinates in what was pasted, opening the link in it if they are
    /// not in the text itself.
    public func locate(_ text: String) async -> Coordinate? {
        if let found = Coordinate.read(from: text) { return found }
        guard let link = Listing.link(in: text), let (data, reply) = try? await session.data(from: link) else { return nil }
        // Short links lead to one with the numbers in it.
        if let end = reply.url, let found = Coordinate.read(from: end.absoluteString) { return found }
        return Coordinate.read(from: String(decoding: data.prefix(6_000_000), as: UTF8.self))
    }

    /// An address or the name of a place. `isExact` is false when only a
    /// part of it was found: the village, but not the street.
    public func search(_ text: String) async -> (place: Coordinate, isExact: Bool)? {
        for (n, address) in Listing.addresses(in: text).enumerated() {
            // One question a second is what the service asks for.
            if n > 0 { try? await Task.sleep(for: .seconds(1.1)) }
            if Task.isCancelled { return nil }
            if let place = await look(up: address) {
                let last = address.split(separator: ",").count
                return (place, last >= Listing.addresses(in: text)[0].split(separator: ",").count)
            }
        }
        return nil
    }

    /// Whether nothing was found because there was nobody to ask.
    public func isOffline() async -> Bool {
        do {
            _ = try await session.data(from: URL(string: "https://nominatim.openstreetmap.org/status")!)
            return false
        } catch {
            return (error as? URLError).map { Self.meansNoNetwork($0.code) } ?? false
        }
    }

    static func meansNoNetwork(_ code: URLError.Code) -> Bool {
        [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut].contains(code)
    }

    private func look(up address: String) async -> Coordinate? {
        struct Hit: Decodable { var lat: String; var lon: String }
        let query = address.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
        guard !query.isEmpty, let q = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&q=\(q)"), let data = await get(url),
              let hit = try? JSONDecoder().decode([Hit].self, from: data).first, let a = Double(hit.lat), let b = Double(hit.lon) else { return nil }
        return Coordinate(latitude: a, longitude: b)
    }

    // MARK: - One source each

    func get(_ url: URL, body: String? = nil) async -> Data? {
        var request = URLRequest(url: url)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = Data(body.utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        guard let (data, reply) = try? await session.data(for: request), (reply as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private func heights(about c: Coordinate, reach: Double) async -> HeightField? {
        let tiles = HeightField.Tiles(about: c, reach: reach * 1.5)
        var field = HeightField(tiles)
        let count = await withTaskGroup(of: (Int, Int, [UInt8]?).self) { group in
            for tile in tiles.addresses { group.addTask { (tile.x, tile.y, await get(tile.url).flatMap(decode)) } }
            var count = 0
            for await (x, y, rgb) in group { if let rgb { field.set(x: x, y: y, rgb: rgb); count += 1 } }
            return count
        }
        // One tile short is a cliff eight kilometres high.
        return count == tiles.addresses.count ? field : nil
    }

    private func features(about c: Coordinate, reach: Double) async -> [MapFeature]? {
        let d = c.degree, r: Double = reach * 1.42
        let north: Double = r / d.latitude, east: Double = r / d.longitude
        let south = c.latitude - north, west = c.longitude - east, top = c.latitude + north, right = c.longitude + east
        let box: [String] = [south, west, top, right].map { (v: Double) -> String in String(format: "%.5f", v) }
        let bounds = box.joined(separator: ",")
        let query: String = """
        [out:json][timeout:20][bbox:\(bounds)];(way[highway];way[building];way[waterway];way[natural~"^(water|wood|scrub|heath|grassland|beach|sand)$"];\
        way[landuse~"^(forest|farmland|meadow|grass|orchard|vineyard|reservoir|basin)$"];relation[type=multipolygon][natural~"^(water|wood)$"];\
        relation[type=multipolygon][landuse~"^(forest|farmland|meadow)$"];way[railway=rail];way[power~"^(line|minor_line)$"];);out body;>;out skel qt;
        """
        let body = "data=" + (query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        for mirror in ["https://overpass-api.de/api/interpreter", "https://overpass.private.coffee/api/interpreter", "https://maps.mail.ru/osm/tools/overpass/api/interpreter"] {
            if let data = await get(URL(string: mirror)!, body: body), let found = try? MapFeature.read(data), !found.isEmpty { return found }
        }
        // They are run by volunteers and are often full. OpenStreetMap itself
        // answers for a square this small.
        guard let url = URL(string: "https://api.openstreetmap.org/api/0.6/map.json?bbox=\(box[1]),\(box[0]),\(box[3]),\(box[2])"), let data = await get(url) else { return nil }
        return try? MapFeature.read(data)
    }

    private func address(of c: Coordinate) async -> (name: String, country: String?)? {
        struct Reply: Decodable {
            struct Address: Decodable { var country_code: String?; var village: String?; var hamlet: String?; var isolated_dwelling: String?; var locality: String?; var city_district: String?; var town: String?; var city: String?; var suburb: String?; var municipality: String?; var county: String?; var state: String? }
            var address: Address?
        }
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        guard let url = URL(string: "https://nominatim.openstreetmap.org/reverse?format=jsonv2&zoom=14&accept-language=\(language)&lat=\(c.latitude)&lon=\(c.longitude)"),
              let data = await get(url), let a = try? JSONDecoder().decode(Reply.self, from: data).address else { return nil }
        // The smallest place with a name, and the region it is in.
        let near: [String?] = [a.hamlet, a.village, a.isolated_dwelling, a.locality, a.town, a.city, a.suburb, a.city_district, a.municipality, a.county]
        let place: String? = near.compactMap { $0 }.first
        let name = [place, a.state].compactMap { $0 }.joined(separator: ", ")
        return name.isEmpty ? nil : (name, a.country_code?.uppercased())
    }

    struct Weather: Sendable {
        var temperatures: [Double]
        var rain: [Double]
        /// Kilowatt-hours a month from a kilowatt of panels, and millimetres
        /// that leave the ground, where that is known.
        var sun: [Double]?
        var thirst: [Double]?
        var climate: ClimateZone
    }

    private func weather(at c: Coordinate) async -> Weather? {
        guard let url = URL(string: "https://power.larc.nasa.gov/api/temporal/climatology/point?parameters=T2M,T2MDEW,WS2M,PRECTOTCORR,ALLSKY_SFC_SW_DWN,SI_TILTED_AVG_LATITUDE&community=AG&format=JSON&latitude=\(c.latitude)&longitude=\(c.longitude)"),
              let data = await get(url) else { return nil }
        return Self.weather(data, latitude: c.latitude)
    }

    static func weather(_ data: Data, latitude: Double) -> Weather? {
        struct Reply: Decodable {
            struct Properties: Decodable { var parameter: [String: [String: Double]] }
            var properties: Properties
        }
        guard let all = try? JSONDecoder().decode(Reply.self, from: data).properties.parameter else { return nil }
        let names = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"], days = [31.0, 28.25, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        func months(_ key: String) -> [Double]? {
            let list = names.compactMap { all[key]?[$0] }
            // -999 is theirs for "not known".
            return list.count == 12 && list.allSatisfy { $0 > -100 } ? list : nil
        }
        guard let warmth = months("T2M"), let wet = months("PRECTOTCORR") else { return nil }
        let rain = zip(wet, days).map { $0 * $1 }
        // MJ/m² a day on a slope as steep as the latitude → kWh/m² a month. A
        // fifth of it is lost on the way to the socket.
        let sun = months("SI_TILTED_AVG_LATITUDE").map { zip($0, days).map { max(0, $0) * $1 / 3.6 * 0.8 } }
        var thirst: [Double]?
        if let dew = months("T2MDEW"), let wind = months("WS2M"), let light = months("ALLSKY_SFC_SW_DWN") {
            thirst = (0..<12).map { HomesteadEngine.Weather.thirst(warmth: warmth[$0], dew: dew[$0], wind: wind[$0], light: light[$0], latitude: latitude, month: $0) * days[$0] }
        }
        return Weather(temperatures: warmth, rain: rain, sun: sun, thirst: thirst, climate: climate(temperatures: warmth, rain: rain))
    }

    /// Köppen's lines, near enough, onto the six climates the planner has.
    static func climate(temperatures t: [Double], rain: [Double]) -> ClimateZone {
        let mean = t.reduce(0, +) / 12, coldest = t.min() ?? 0, warmest = t.max() ?? 0, total = rain.reduce(0, +)
        // Whichever half of the year is the summer here.
        let half = 3..<9
        let isNorth = half.reduce(0.0) { $0 + t[$1] } > mean * 6
        let warmRain = half.reduce(0.0) { $0 + rain[$1] }
        let summer = isNorth ? warmRain : total - warmRain
        let extra: Double = summer > total * 0.7 ? 280 : summer > total * 0.3 ? 140 : 0
        let dryLine = 20 * mean + extra
        if mean < 1.5 || coldest < -16 { return .cold }
        if total < dryLine { return .arid }
        if coldest < -5 { return .continental }
        if coldest > 3, warmest > 20 || coldest > 9, summer < total * 0.4 { return .mediterranean }
        return coldest > 2.5 && warmest > 22 ? .subtropical : .temperate
    }

    private func soil(at c: Coordinate) async -> SoilType? {
        guard let url = URL(string: "https://rest.isric.org/soilgrids/v2.0/properties/query?lon=\(c.longitude)&lat=\(c.latitude)&property=clay&property=sand&property=cfvo&depth=30-60cm&value=mean"),
              let data = await get(url) else { return nil }
        return Self.soil(data)
    }

    static func soil(_ data: Data) -> SoilType? {
        struct Reply: Decodable {
            struct Properties: Decodable { var layers: [Layer] }
            struct Layer: Decodable { var name: String; var depths: [Depth] }
            struct Depth: Decodable { var values: [String: Double?] }
            var properties: Properties
        }
        guard let layers = try? JSONDecoder().decode(Reply.self, from: data).properties.layers else { return nil }
        func share(_ name: String) -> Double? { layers.first { $0.name == name }?.depths.first?.values["mean"].flatMap { $0 }.map { $0 / 1_000 } }
        guard let clay = share("clay"), let sand = share("sand") else { return nil }
        if (share("cfvo") ?? 0) > 0.35 { return .rocky }
        return clay > 0.38 ? .clay : sand > 0.65 && clay < 0.15 ? .sandy : .loam
    }
}

/// A finished choice of plot, ready to go into a document.
public struct LandChoice: Sendable {
    public var boundary: [Point]
    public var frame: LandFrame
    public var surroundings: Surroundings
    public var survey: LandService.Survey
    /// What the map shows standing on it now.
    public var standing: [ExistingObject]

    /// Turns the drawing to the road, the one marked or else the nearest.
    public init?(_ drawing: PlotDrawing, at origin: Coordinate, survey: LandService.Survey) {
        var drawing = drawing
        if drawing.road == nil { drawing.road = Surroundings.front(of: drawing, roads: survey.features, frame: LandFrame(origin: origin)) }
        guard let plan = drawing.plan(at: origin) else { return nil }
        boundary = plan.boundary; frame = plan.frame
        self.survey = survey
        surroundings = Surroundings(features: survey.features, heights: survey.heights, frame: frame, boundary: boundary, reach: survey.reach)
        standing = Standing.objects(features: survey.features, frame: frame, boundary: boundary)
    }

    /// How far to look round a plot: wide enough to see the hill it is on.
    public static func reach(for drawing: PlotDrawing) -> Double {
        guard let b = Rect(bounding: drawing.corners) else { return 350 }
        return min(900, max(350, max(b.width, b.height) * 3))
    }
}
