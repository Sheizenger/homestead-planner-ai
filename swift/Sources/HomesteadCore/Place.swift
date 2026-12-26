import Foundation
import HomesteadEngine

/// Towns to choose from when the plot has no coordinates yet.
///
/// `freezing` is `Services.freezing(months:)`, what the depth of frost is
/// worked out from. Taken from
/// NASA POWER's 25-year monthly climatology (2001–2025), which is free to use.
/// It is an average over some fifty kilometres, so mountains and coasts can
/// differ; the depth can be typed over.
public struct Place: Sendable, Identifiable, Equatable {
    public let country: String
    public let name: String
    public let coordinate: Coordinate
    public let freezing: Double
    public let climate: ClimateZone
    public var id: String { country + "/" + name }

    public var site: Site { Site(name: name, freezing: freezing, country: country) }

    /// The building rules that go with the country, where there are any.
    public var rules: RegulatoryRegion? { Self.rules(inCountry: country) }

    public static func rules(inCountry code: String) -> RegulatoryRegion? {
        switch code {
        case "RU": return .ruSanPiN
        case "DE": return .deGeneric
        case "ES": return .esGeneric
        default: return nil
        }
    }

    /// The closest town, if it is close enough to share the weather.
    public static func nearest(to c: Coordinate) -> Place? {
        let d = c.degree
        func away(_ p: Place) -> Double { hypot((p.coordinate.latitude - c.latitude) * d.latitude, (p.coordinate.longitude - c.longitude) * d.longitude) }
        return all.min { away($0) < away($1) }.flatMap { away($0) < 300_000 ? $0 : nil }
    }

    private init(_ country: String, _ name: String, _ latitude: Double, _ longitude: Double, _ freezing: Double, _ climate: ClimateZone) {
        self.country = country; self.name = name; coordinate = Coordinate(latitude: latitude, longitude: longitude)
        self.freezing = freezing; self.climate = climate
    }

    public static let all: [Place] = [
        Place("RU", "Moscow", 55.75, 37.6, 37.3, .continental),
        Place("RU", "Saint Petersburg", 59.9, 30.3, 28.0, .continental),
        Place("RU", "Kaliningrad", 54.7, 20.5, 12.9, .temperate),
        Place("RU", "Murmansk", 68.95, 33.1, 53.9, .cold),
        Place("RU", "Arkhangelsk", 64.55, 40.55, 54.0, .cold),
        Place("RU", "Petrozavodsk", 61.8, 34.35, 45.6, .continental),
        Place("RU", "Syktyvkar", 61.67, 50.8, 64.0, .cold),
        Place("RU", "Vologda", 59.2, 39.9, 45.8, .continental),
        Place("RU", "Pskov", 57.8, 28.3, 28.1, .continental),
        Place("RU", "Smolensk", 54.8, 32.05, 30.1, .continental),
        Place("RU", "Tver", 56.85, 35.9, 35.6, .continental),
        Place("RU", "Yaroslavl", 57.6, 39.9, 42.3, .continental),
        Place("RU", "Tula", 54.2, 37.6, 34.5, .continental),
        Place("RU", "Voronezh", 51.7, 39.2, 29.5, .continental),
        Place("RU", "Nizhny Novgorod", 56.3, 44.0, 43.7, .continental),
        Place("RU", "Kazan", 55.8, 49.1, 50.8, .continental),
        Place("RU", "Samara", 53.2, 50.15, 45.1, .continental),
        Place("RU", "Saratov", 51.55, 46.0, 37.6, .continental),
        Place("RU", "Volgograd", 48.7, 44.5, 23.0, .continental),
        Place("RU", "Astrakhan", 46.35, 48.05, 14.8, .arid),
        Place("RU", "Rostov-on-Don", 47.2, 39.7, 11.6, .temperate),
        Place("RU", "Krasnodar", 45.05, 39.0, 4.8, .temperate),
        Place("RU", "Stavropol", 45.05, 41.95, 8.6, .temperate),
        Place("RU", "Makhachkala", 42.98, 47.5, 2.8, .arid),
        Place("RU", "Sochi", 43.6, 39.75, 2.3, .subtropical),
        Place("RU", "Perm", 58.0, 56.25, 62.6, .cold),
        Place("RU", "Yekaterinburg", 56.85, 60.6, 63.6, .cold),
        Place("RU", "Chelyabinsk", 55.15, 61.4, 59.7, .cold),
        Place("RU", "Ufa", 54.75, 56.0, 54.7, .continental),
        Place("RU", "Orenburg", 51.8, 55.1, 49.6, .continental),
        Place("RU", "Tyumen", 57.15, 65.55, 67.8, .cold),
        Place("RU", "Surgut", 61.25, 73.4, 93.7, .cold),
        Place("RU", "Omsk", 55.0, 73.35, 69.6, .cold),
        Place("RU", "Novosibirsk", 55.05, 82.9, 72.6, .cold),
        Place("RU", "Tomsk", 56.5, 85.0, 78.3, .cold),
        Place("RU", "Barnaul", 53.35, 83.75, 67.0, .cold),
        Place("RU", "Krasnoyarsk", 56.0, 92.85, 74.9, .cold),
        Place("RU", "Irkutsk", 52.3, 104.3, 78.0, .cold),
        Place("RU", "Ulan-Ude", 51.85, 107.6, 86.6, .cold),
        Place("RU", "Chita", 52.05, 113.5, 93.7, .cold),
        Place("RU", "Yakutsk", 62.05, 129.75, 167.8, .cold),
        Place("RU", "Khabarovsk", 48.5, 135.1, 79.0, .cold),
        Place("RU", "Vladivostok", 43.2, 132.0, 28.4, .continental),
        Place("RU", "Yuzhno-Sakhalinsk", 46.95, 142.75, 41.8, .continental),
        Place("RU", "Petropavlovsk-Kamchatsky", 53.05, 158.65, 37.5, .continental),
        Place("BY", "Minsk", 53.9, 27.55, 25.0, .continental),
        Place("UA", "Kyiv", 50.45, 30.5, 18.9, .continental),
        Place("UA", "Lviv", 49.85, 24.0, 13.6, .temperate),
        Place("UA", "Kharkiv", 50.0, 36.25, 22.5, .continental),
        Place("UA", "Odesa", 46.5, 30.65, 6.6, .temperate),
        Place("KZ", "Astana", 51.15, 71.45, 58.4, .cold),
        Place("KZ", "Almaty", 43.35, 76.95, 6.5, .temperate),
        Place("KZ", "Shymkent", 42.3, 69.6, 7.0, .temperate),
        Place("GE", "Tbilisi", 41.7, 44.8, 3.9, .arid),
        Place("AM", "Yerevan", 40.15, 44.5, 5.0, .arid),
        Place("UZ", "Tashkent", 41.3, 69.25, 4.6, .temperate),
        Place("EE", "Tallinn", 59.4, 24.75, 17.3, .temperate),
        Place("LV", "Riga", 56.95, 24.1, 18.1, .continental),
        Place("LT", "Vilnius", 54.7, 25.3, 20.8, .continental),
        Place("FI", "Helsinki", 60.2, 24.95, 15.1, .temperate),
        Place("SE", "Stockholm", 59.35, 18.05, 13.8, .temperate),
        Place("NO", "Oslo", 59.9, 10.75, 23.8, .continental),
        Place("DE", "Berlin", 52.5, 13.4, 7.0, .temperate),
        Place("DE", "Munich", 48.15, 11.6, 8.9, .temperate),
        Place("DE", "Cologne", 50.95, 6.95, 4.3, .temperate),
        Place("PL", "Warsaw", 52.25, 21.0, 13.1, .temperate),
        Place("CZ", "Prague", 50.1, 14.4, 9.6, .temperate),
        Place("AT", "Vienna", 48.2, 16.35, 8.3, .temperate),
        Place("RS", "Belgrade", 44.8, 20.45, 5.2, .temperate),
        Place("BG", "Sofia", 42.7, 23.3, 8.9, .temperate),
        Place("RO", "Bucharest", 44.45, 26.1, 6.8, .temperate),
        Place("FR", "Paris", 48.85, 2.35, 2.7, .temperate),
        Place("FR", "Marseille", 43.4, 5.4, 1.1, .mediterranean),
        Place("GB", "London", 51.5, -0.1, 2.1, .temperate),
        Place("GB", "Edinburgh", 55.95, -3.3, 3.2, .temperate),
        Place("ES", "Madrid", 40.4, -3.7, 1.9, .mediterranean),
        Place("ES", "Valencia", 39.45, -0.4, 0.3, .arid),
        Place("ES", "Seville", 37.4, -6.0, 0.2, .mediterranean),
        Place("PT", "Lisbon", 38.75, -9.1, 0.1, .mediterranean),
        Place("IT", "Rome", 41.9, 12.5, 0.5, .mediterranean),
        Place("IT", "Milan", 45.45, 9.2, 2.3, .subtropical),
        Place("GR", "Athens", 38.0, 23.75, 0.2, .mediterranean),
        Place("TR", "Ankara", 39.95, 32.85, 8.1, .temperate),
        Place("TR", "Antalya", 36.95, 30.7, 0.4, .mediterranean),
        Place("CA", "Toronto", 43.7, -79.6, 11.5, .temperate),
        Place("CA", "Montreal", 45.5, -73.6, 33.6, .continental),
        Place("CA", "Calgary", 51.05, -114.05, 29.4, .continental),
        Place("CA", "Winnipeg", 49.9, -97.15, 57.6, .cold),
        Place("CA", "Vancouver", 49.2, -122.9, 2.0, .temperate),
        Place("US", "New York", 40.8, -74.0, 8.5, .temperate),
        Place("US", "Boston", 42.35, -71.2, 11.8, .temperate),
        Place("US", "Chicago", 41.85, -87.8, 10.3, .temperate),
        Place("US", "Minneapolis", 45.0, -93.25, 31.1, .continental),
        Place("US", "Denver", 39.75, -104.9, 8.3, .temperate),
        Place("US", "Seattle", 47.6, -122.2, 2.2, .temperate),
        Place("US", "Portland", 45.5, -122.65, 2.7, .temperate),
        Place("US", "San Francisco", 37.7, -122.3, 0.1, .mediterranean),
        Place("US", "Los Angeles", 34.05, -118.2, 0.0, .arid),
        Place("US", "Dallas", 32.8, -96.8, 0.5, .subtropical),
        Place("US", "Atlanta", 33.75, -84.4, 1.0, .subtropical),
        Place("US", "Miami", 25.8, -80.3, 0.0, .subtropical),
        Place("US", "Anchorage", 61.2, -149.8, 37.2, .continental),
    ]
}
