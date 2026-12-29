import Foundation
import HomesteadEngine

/// Towns to choose from when the plot has no coordinates yet.
///
/// The mean temperature of each month, millimetres of rain a year and what a
/// kilowatt of panels gives in a year, from NASA POWER's 25-year monthly
/// climatology (2001–2025), which is free to use.
/// It is an average over some fifty kilometres, so mountains and coasts can
/// differ; the depth can be typed over.
public struct Place: Sendable, Identifiable, Equatable {
    public let country: String
    public let name: String
    public let coordinate: Coordinate
    public let climate: ClimateZone
    public let rainMm: Double
    public let sunHours: Double
    public let warmth: [Double]
    /// What the depth of frost is worked out from.
    public var freezing: Double { Services.freezing(months: warmth) }
    public var id: String { country + "/" + name }

    public var site: Site { Site(name: name, freezing: freezing, country: country, rainMm: rainMm, sunHours: sunHours, warmth: warmth) }

    /// The building rules that go with the country, where there are any.
    public var rules: RegulatoryRegion? { Self.rules(inCountry: country) }

    public static func rules(inCountry code: String) -> RegulatoryRegion? {
        switch code {
        case "RU": return .ruSanPiN
        case "DE": return .deGeneric
        case "ES": return .esGeneric
        case "US": return .usGeneric
        default: return nil
        }
    }

    /// The closest town, if it is close enough to share the weather.
    public static func nearest(to c: Coordinate) -> Place? {
        let d = c.degree
        func away(_ p: Place) -> Double { hypot((p.coordinate.latitude - c.latitude) * d.latitude, (p.coordinate.longitude - c.longitude) * d.longitude) }
        return all.min { away($0) < away($1) }.flatMap { away($0) < 300_000 ? $0 : nil }
    }

    /// Where a computer keeping this time most likely is. Nothing is asked of
    /// anybody: the zone is named after a town, and in most countries it is the
    /// largest one. A guess, and shown as one.
    public static func likely(timeZone: String) -> Place? {
        let renamed = [
            "Europe/Kiev": "Kyiv", "Asia/Kamchatka": "Petropavlovsk-Kamchatsky", "Asia/Sakhalin": "Yuzhno-Sakhalinsk",
            "Europe/Ulyanovsk": "Samara", "Europe/Kirov": "Kazan", "Asia/Novokuznetsk": "Novosibirsk", "Asia/Qyzylorda": "Shymkent",
            "Europe/Istanbul": "Ankara", "America/Edmonton": "Calgary", "America/Detroit": "Chicago",
        ]
        let name = renamed[timeZone] ?? timeZone.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") }
        return all.first { $0.name == name }
    }

    private init(_ country: String, _ name: String, _ latitude: Double, _ longitude: Double, _ climate: ClimateZone, _ rainMm: Double, _ sunHours: Double, _ warmth: [Double]) {
        self.country = country; self.name = name; coordinate = Coordinate(latitude: latitude, longitude: longitude)
        self.climate = climate; self.rainMm = rainMm; self.sunHours = sunHours; self.warmth = warmth
    }

    public static let all: [Place] = [
        Place("RU", "Moscow", 55.75, 37.6, .continental, 766, 1_057, [-10.7, -9.6, -4.1, 4.2, 12.6, 16.0, 19.0, 17.2, 11.5, 4.2, -2.2, -7.7]),
        Place("RU", "Saint Petersburg", 59.9, 30.3, .continental, 723, 950, [-7.7, -7.4, -3.1, 3.5, 10.3, 14.6, 18.0, 16.6, 11.8, 4.8, -0.5, -4.7]),
        Place("RU", "Kaliningrad", 54.7, 20.5, .temperate, 744, 1_084, [-3.7, -2.6, 1.3, 7.0, 12.5, 15.9, 18.5, 18.1, 13.8, 7.8, 3.4, -1.0]),
        Place("RU", "Murmansk", 68.95, 33.1, .cold, 794, 750, [-12.1, -11.6, -7.6, -2.6, 3.4, 8.7, 13.0, 10.8, 6.5, -0.2, -6.2, -9.2]),
        Place("RU", "Arkhangelsk", 64.55, 40.55, .cold, 813, 853, [-13.6, -12.7, -7.6, -1.4, 6.7, 11.9, 16.1, 13.3, 8.5, 1.6, -5.2, -10.0]),
        Place("RU", "Petrozavodsk", 61.8, 34.35, .continental, 791, 927, [-12.5, -11.2, -5.6, 2.1, 9.9, 14.5, 18.0, 15.8, 10.6, 3.0, -4.2, -9.2]),
        Place("RU", "Syktyvkar", 61.67, 50.8, .cold, 872, 900, [-16.2, -14.7, -7.6, -1.1, 8.5, 13.4, 17.2, 13.9, 8.5, 0.7, -7.4, -13.3]),
        Place("RU", "Vologda", 59.2, 39.9, .continental, 811, 972, [-12.4, -11.2, -5.7, 1.7, 10.8, 14.7, 18.0, 15.7, 10.2, 2.8, -3.8, -9.5]),
        Place("RU", "Pskov", 57.8, 28.3, .continental, 863, 1_031, [-8.0, -7.6, -2.8, 4.6, 11.5, 15.4, 18.3, 16.7, 11.9, 5.0, -0.3, -5.0]),
        Place("RU", "Smolensk", 54.8, 32.05, .continental, 842, 1_093, [-9.0, -7.9, -2.8, 5.1, 12.5, 15.8, 18.4, 17.0, 11.6, 4.9, -0.7, -5.9]),
        Place("RU", "Tver", 56.85, 35.9, .continental, 808, 1_037, [-10.2, -9.2, -3.8, 4.2, 12.1, 15.5, 18.5, 16.7, 11.2, 4.2, -1.8, -7.3]),
        Place("RU", "Yaroslavl", 57.6, 39.9, .continental, 739, 1_031, [-11.8, -10.6, -5.0, 3.0, 11.9, 15.5, 18.7, 16.7, 10.9, 3.5, -2.9, -8.9]),
        Place("RU", "Tula", 54.2, 37.6, .continental, 678, 1_100, [-10.2, -9.0, -3.5, 5.2, 13.4, 16.6, 19.3, 17.8, 12.1, 4.9, -1.5, -7.1]),
        Place("RU", "Voronezh", 51.7, 39.2, .continental, 583, 1_237, [-9.3, -8.1, -1.8, 7.2, 15.0, 19.1, 22.3, 21.6, 14.8, 6.8, -0.2, -6.1]),
        Place("RU", "Nizhny Novgorod", 56.3, 44.0, .continental, 721, 1_064, [-12.2, -11.1, -4.9, 3.6, 12.8, 16.4, 19.5, 17.7, 11.7, 3.9, -3.1, -9.6]),
        Place("RU", "Kazan", 55.8, 49.1, .continental, 647, 1_134, [-13.9, -12.7, -5.6, 3.2, 12.7, 16.5, 19.4, 17.5, 11.5, 3.5, -4.4, -11.8]),
        Place("RU", "Samara", 53.2, 50.15, .continental, 504, 1_205, [-13.3, -12.0, -4.6, 6.0, 14.9, 19.2, 22.5, 21.1, 14.3, 5.4, -2.5, -10.5]),
        Place("RU", "Saratov", 51.55, 46.0, .continental, 460, 1_295, [-11.6, -10.5, -2.9, 7.4, 16.1, 20.4, 23.6, 22.3, 15.2, 6.6, -1.2, -8.5]),
        Place("RU", "Volgograd", 48.7, 44.5, .continental, 370, 1_364, [-7.7, -6.5, 0.9, 9.3, 17.5, 22.6, 25.6, 24.6, 17.2, 8.6, 1.0, -4.8]),
        Place("RU", "Astrakhan", 46.35, 48.05, .arid, 216, 1_444, [-4.8, -3.6, 3.1, 10.9, 19.7, 25.3, 28.1, 26.5, 19.1, 10.6, 2.8, -2.5]),
        Place("RU", "Rostov-on-Don", 47.2, 39.7, .temperate, 518, 1_345, [-3.3, -2.3, 3.3, 10.0, 17.3, 22.4, 25.5, 25.2, 18.7, 10.7, 3.6, -1.3]),
        Place("RU", "Krasnodar", 45.05, 39.0, .temperate, 720, 1_422, [0.4, 1.6, 5.6, 10.8, 17.4, 22.4, 25.9, 26.2, 20.1, 12.9, 6.3, 2.0]),
        Place("RU", "Stavropol", 45.05, 41.95, .temperate, 578, 1_418, [-2.0, -0.5, 4.1, 9.9, 16.3, 20.9, 24.0, 24.0, 18.2, 11.3, 4.4, -0.1]),
        Place("RU", "Makhachkala", 42.98, 47.5, .arid, 378, 1_384, [2.5, 2.8, 6.0, 10.6, 17.6, 23.0, 25.9, 25.8, 21.3, 15.3, 8.9, 4.6]),
        Place("RU", "Sochi", 43.6, 39.75, .subtropical, 1_286, 1_446, [3.1, 3.6, 5.9, 10.1, 15.7, 20.0, 22.9, 23.7, 19.9, 15.0, 9.6, 5.2]),
        Place("RU", "Perm", 58.0, 56.25, .cold, 776, 967, [-16.2, -14.7, -6.7, 0.9, 10.7, 15.1, 18.1, 15.6, 9.7, 1.6, -7.2, -14.6]),
        Place("RU", "Yekaterinburg", 56.85, 60.6, .cold, 623, 1_057, [-16.8, -14.9, -6.9, 1.8, 10.5, 15.2, 18.0, 15.9, 9.6, 1.4, -7.4, -14.6]),
        Place("RU", "Chelyabinsk", 55.15, 61.4, .cold, 499, 1_114, [-16.6, -14.2, -6.4, 3.8, 12.3, 17.1, 19.6, 18.0, 11.4, 2.7, -6.2, -14.2]),
        Place("RU", "Ufa", 54.75, 56.0, .continental, 704, 1_115, [-14.9, -13.3, -6.0, 3.2, 12.7, 16.7, 19.5, 17.8, 11.4, 3.3, -4.9, -13.3]),
        Place("RU", "Orenburg", 51.8, 55.1, .continental, 431, 1_339, [-14.8, -12.6, -5.1, 5.9, 14.9, 19.8, 22.8, 21.5, 14.3, 5.0, -3.4, -11.9]),
        Place("RU", "Tyumen", 57.15, 65.55, .cold, 503, 1_077, [-18.9, -15.8, -6.8, 2.8, 11.5, 16.8, 19.3, 17.3, 10.7, 2.2, -7.8, -16.1]),
        Place("RU", "Surgut", 61.25, 73.4, .cold, 795, 974, [-23.1, -19.8, -9.7, -3.0, 5.8, 14.5, 17.0, 13.8, 7.4, -1.3, -13.9, -20.2]),
        Place("RU", "Omsk", 55.0, 73.35, .cold, 426, 1_180, [-19.7, -16.4, -7.2, 3.6, 11.9, 18.0, 19.6, 17.7, 10.8, 2.3, -7.7, -16.6]),
        Place("RU", "Novosibirsk", 55.05, 82.9, .cold, 515, 1_147, [-20.0, -16.8, -7.6, 2.4, 10.8, 17.6, 19.5, 17.4, 10.5, 1.8, -8.6, -17.1]),
        Place("RU", "Tomsk", 56.5, 85.0, .cold, 604, 1_088, [-20.9, -17.5, -8.2, 0.7, 9.3, 16.7, 18.4, 16.0, 9.3, 0.7, -10.0, -18.1]),
        Place("RU", "Barnaul", 53.35, 83.75, .cold, 479, 1_237, [-18.9, -15.7, -7.0, 3.5, 11.5, 18.5, 20.6, 18.7, 11.4, 2.7, -7.4, -15.9]),
        Place("RU", "Krasnoyarsk", 56.0, 92.85, .cold, 542, 1_089, [-20.1, -16.8, -7.8, 1.6, 8.8, 17.2, 19.0, 16.4, 9.0, 0.5, -9.3, -17.6]),
        Place("RU", "Irkutsk", 52.3, 104.3, .cold, 418, 1_276, [-21.1, -17.9, -8.0, 2.7, 9.7, 17.8, 20.3, 17.3, 9.6, 0.6, -9.6, -18.5]),
        Place("RU", "Ulan-Ude", 51.85, 107.6, .cold, 310, 1_314, [-22.5, -19.4, -9.6, 0.9, 8.3, 16.8, 19.4, 16.3, 8.4, -1.0, -11.1, -19.6]),
        Place("RU", "Chita", 52.05, 113.5, .cold, 374, 1_339, [-24.0, -20.6, -10.7, 0.3, 8.3, 16.8, 19.6, 16.5, 8.6, -1.4, -12.4, -21.2]),
        Place("RU", "Yakutsk", 62.05, 129.75, .cold, 394, 1_065, [-37.4, -34.2, -19.1, -5.7, 6.7, 16.2, 19.8, 15.8, 6.1, -7.5, -25.9, -37.1]),
        Place("RU", "Khabarovsk", 48.5, 135.1, .cold, 693, 1_378, [-22.5, -18.2, -7.8, 3.6, 12.2, 18.2, 21.8, 20.2, 13.7, 3.8, -8.4, -20.5]),
        Place("RU", "Vladivostok", 43.2, 132.0, .continental, 765, 1_378, [-9.5, -6.8, -0.9, 4.9, 10.3, 15.4, 19.5, 21.5, 17.7, 10.5, 1.2, -7.2]),
        Place("RU", "Yuzhno-Sakhalinsk", 46.95, 142.75, .continental, 905, 1_161, [-11.3, -11.2, -5.8, 1.0, 6.9, 12.1, 16.2, 17.5, 13.9, 6.7, -1.5, -8.3]),
        Place("RU", "Petropavlovsk-Kamchatsky", 53.05, 158.65, .continental, 1_184, 1_076, [-8.2, -8.3, -5.4, -2.1, 3.3, 9.2, 13.4, 13.9, 10.4, 4.2, -2.0, -7.0]),
        Place("BY", "Minsk", 53.9, 27.55, .continental, 761, 1_109, [-7.8, -6.5, -1.5, 6.0, 12.5, 16.1, 18.5, 17.5, 12.3, 5.7, 0.6, -4.7]),
        Place("UA", "Kyiv", 50.45, 30.5, .continental, 615, 1_229, [-6.2, -4.7, 1.2, 8.9, 15.6, 19.4, 21.8, 21.0, 15.2, 8.1, 1.9, -3.8]),
        Place("UA", "Lviv", 49.85, 24.0, .temperate, 735, 1_189, [-4.4, -2.7, 2.4, 8.9, 14.4, 18.0, 20.0, 19.6, 14.5, 8.5, 3.4, -2.1]),
        Place("UA", "Kharkiv", 50.0, 36.25, .continental, 584, 1_250, [-7.4, -6.1, 0.1, 8.2, 15.4, 19.6, 22.5, 22.1, 15.6, 7.7, 1.1, -4.4]),
        Place("UA", "Odesa", 46.5, 30.65, .temperate, 474, 1_406, [-1.0, 0.3, 4.6, 10.3, 17.2, 21.9, 24.7, 24.6, 18.9, 12.3, 6.5, 1.3]),
        Place("KZ", "Astana", 51.15, 71.45, .cold, 370, 1_361, [-16.9, -14.3, -5.7, 5.9, 13.9, 19.3, 20.7, 19.3, 12.3, 3.6, -5.8, -14.1]),
        Place("KZ", "Almaty", 43.35, 76.95, .temperate, 467, 1_593, [-0.9, 1.2, 7.9, 13.4, 19.0, 24.2, 26.9, 25.5, 19.7, 12.5, 5.2, -0.1]),
        Place("KZ", "Shymkent", 42.3, 69.6, .temperate, 512, 1_700, [-1.3, 0.8, 8.0, 13.8, 20.4, 26.4, 29.4, 28.0, 21.5, 13.2, 5.6, -0.5]),
        Place("GE", "Tbilisi", 41.7, 44.8, .arid, 377, 1_427, [1.0, 2.6, 7.2, 11.7, 17.6, 22.8, 26.0, 25.6, 20.4, 14.0, 7.1, 2.2]),
        Place("AM", "Yerevan", 40.15, 44.5, .arid, 354, 1_571, [-0.3, 2.3, 7.5, 12.5, 17.9, 23.5, 27.2, 27.0, 22.0, 15.0, 6.8, 1.3]),
        Place("UZ", "Tashkent", 41.3, 69.25, .temperate, 412, 1_704, [0.4, 2.3, 8.5, 14.2, 20.5, 26.3, 29.0, 27.5, 21.5, 13.8, 6.6, 1.2]),
        Place("EE", "Tallinn", 59.4, 24.75, .temperate, 685, 1_002, [-3.9, -4.7, -1.8, 3.6, 9.6, 14.2, 18.2, 17.5, 13.2, 7.0, 2.5, -1.2]),
        Place("LV", "Riga", 56.95, 24.1, .continental, 765, 1_037, [-4.9, -5.1, -1.1, 5.1, 11.3, 15.2, 18.2, 17.3, 12.9, 6.7, 2.2, -1.9]),
        Place("LT", "Vilnius", 54.7, 25.3, .continental, 752, 1_057, [-6.5, -5.5, -0.5, 6.4, 12.6, 16.1, 18.6, 17.8, 12.8, 6.3, 1.5, -3.4]),
        Place("FI", "Helsinki", 60.2, 24.95, .temperate, 712, 950, [-2.9, -3.9, -1.5, 3.1, 8.7, 13.5, 17.6, 17.3, 13.3, 7.4, 3.4, -0.1]),
        Place("SE", "Stockholm", 59.35, 18.05, .temperate, 665, 1_033, [-3.1, -2.7, 0.1, 5.1, 10.5, 15.1, 18.4, 17.4, 12.8, 6.9, 2.5, -1.2]),
        Place("NO", "Oslo", 59.9, 10.75, .continental, 1_048, 984, [-5.9, -5.4, -1.8, 4.1, 9.6, 13.8, 16.1, 14.8, 10.5, 4.5, -0.5, -4.9]),
        Place("DE", "Berlin", 52.5, 13.4, .temperate, 604, 1_047, [-0.7, 0.4, 3.7, 9.1, 14.1, 18.3, 20.5, 19.9, 15.3, 9.7, 4.6, 0.9]),
        Place("DE", "Munich", 48.15, 11.6, .temperate, 1_133, 1_203, [-1.6, -0.7, 3.5, 8.4, 12.7, 16.7, 18.3, 17.9, 13.4, 9.0, 3.7, -0.3]),
        Place("DE", "Cologne", 50.95, 6.95, .temperate, 791, 1_104, [1.4, 2.1, 5.3, 9.6, 13.4, 17.1, 19.4, 18.9, 15.1, 10.5, 5.9, 2.4]),
        Place("PL", "Warsaw", 52.25, 21.0, .temperate, 624, 1_101, [-4.2, -2.4, 2.2, 8.6, 14.2, 17.8, 20.2, 19.6, 14.5, 8.3, 3.4, -1.6]),
        Place("CZ", "Prague", 50.1, 14.4, .temperate, 639, 1_098, [-2.2, -0.7, 3.3, 8.8, 13.6, 17.9, 20.1, 19.5, 14.4, 8.8, 3.6, -0.6]),
        Place("AT", "Vienna", 48.2, 16.35, .temperate, 737, 1_217, [-1.6, -0.1, 4.2, 9.8, 14.4, 18.8, 20.9, 20.4, 15.1, 9.6, 4.4, -0.4]),
        Place("RS", "Belgrade", 44.8, 20.45, .temperate, 676, 1_369, [-0.3, 1.8, 6.9, 12.5, 17.6, 21.9, 24.4, 24.4, 18.8, 12.8, 6.9, 1.1]),
        Place("BG", "Sofia", 42.7, 23.3, .temperate, 704, 1_421, [-2.3, -0.3, 4.0, 8.8, 14.1, 18.3, 21.1, 21.2, 16.3, 10.5, 5.1, -0.6]),
        Place("RO", "Bucharest", 44.45, 26.1, .temperate, 615, 1_415, [-1.6, 1.0, 6.3, 11.9, 17.9, 22.4, 25.0, 25.0, 19.4, 12.5, 6.3, 0.3]),
        Place("FR", "Paris", 48.85, 2.35, .temperate, 662, 1_225, [3.0, 3.6, 6.7, 10.3, 13.8, 17.4, 19.3, 18.9, 15.6, 11.6, 6.9, 3.5]),
        Place("FR", "Marseille", 43.4, 5.4, .mediterranean, 557, 1_642, [5.3, 5.7, 8.9, 12.4, 16.6, 21.8, 24.6, 24.1, 19.5, 15.1, 9.8, 6.1]),
        Place("GB", "London", 51.5, -0.1, .temperate, 709, 1_086, [4.1, 4.3, 6.1, 9.0, 12.3, 15.5, 17.6, 17.3, 14.7, 11.3, 7.3, 4.8]),
        Place("GB", "Edinburgh", 55.95, -3.3, .temperate, 889, 932, [3.4, 3.4, 4.6, 6.9, 9.8, 12.7, 14.4, 14.1, 12.2, 9.2, 6.1, 3.9]),
        Place("ES", "Madrid", 40.4, -3.7, .mediterranean, 447, 1_738, [3.8, 4.7, 7.9, 11.2, 15.7, 21.8, 25.3, 24.8, 20.0, 14.1, 7.6, 4.4]),
        Place("ES", "Valencia", 39.45, -0.4, .arid, 394, 1_721, [8.3, 8.8, 11.6, 14.4, 18.3, 23.3, 26.2, 25.9, 22.0, 17.8, 11.9, 8.8]),
        Place("ES", "Seville", 37.4, -6.0, .mediterranean, 468, 1_857, [9.0, 10.0, 12.7, 15.6, 19.9, 25.3, 28.6, 28.6, 24.2, 19.1, 12.8, 9.8]),
        Place("PT", "Lisbon", 38.75, -9.1, .mediterranean, 575, 1_773, [11.6, 11.7, 13.1, 14.6, 16.7, 18.9, 20.1, 20.6, 19.9, 17.9, 14.4, 12.1]),
        Place("IT", "Rome", 41.9, 12.5, .mediterranean, 775, 1_675, [7.0, 7.6, 10.3, 13.9, 18.0, 22.8, 26.0, 26.1, 21.4, 17.2, 12.4, 8.1]),
        Place("IT", "Milan", 45.45, 9.2, .subtropical, 985, 1_398, [2.7, 4.4, 8.6, 12.8, 17.2, 21.7, 24.1, 23.7, 19.1, 13.9, 8.3, 3.6]),
        Place("GR", "Athens", 38.0, 23.75, .mediterranean, 501, 1_679, [9.2, 9.7, 11.8, 14.8, 19.9, 24.9, 27.5, 27.4, 23.7, 19.1, 14.8, 10.8]),
        Place("TR", "Ankara", 39.95, 32.85, .temperate, 419, 1_732, [-2.1, 0.3, 4.2, 8.9, 14.2, 18.6, 22.2, 22.5, 18.0, 11.9, 5.1, -0.1]),
        Place("TR", "Antalya", 36.95, 30.7, .mediterranean, 827, 1_853, [7.1, 8.2, 11.1, 14.7, 19.4, 24.4, 28.6, 29.0, 25.0, 19.4, 13.5, 9.0]),
        Place("CA", "Toronto", 43.7, -79.6, .temperate, 774, 1_350, [-2.7, -2.8, 0.7, 5.5, 11.3, 17.6, 21.7, 21.6, 18.2, 11.5, 5.4, 0.5]),
        Place("CA", "Montreal", 45.5, -73.6, .continental, 1_086, 1_309, [-11.2, -9.6, -3.3, 5.4, 13.2, 18.5, 21.7, 21.1, 16.9, 8.8, 1.4, -6.6]),
        Place("CA", "Calgary", 51.05, -114.05, .continental, 513, 1_297, [-7.4, -6.6, -1.7, 4.1, 10.2, 14.4, 18.1, 16.8, 11.5, 4.3, -2.3, -7.5]),
        Place("CA", "Winnipeg", 49.9, -97.15, .cold, 573, 1_366, [-17.1, -15.4, -5.6, 4.6, 11.9, 18.0, 21.1, 19.6, 13.8, 5.0, -4.0, -13.6]),
        Place("CA", "Vancouver", 49.2, -122.9, .temperate, 1_284, 1_190, [4.5, 4.7, 6.5, 9.1, 12.8, 15.3, 18.1, 18.3, 15.3, 10.8, 6.9, 4.3]),
        Place("US", "New York", 40.8, -74.0, .temperate, 1_237, 1_483, [-2.2, -1.1, 2.9, 9.1, 15.0, 20.4, 24.0, 23.4, 19.7, 12.9, 6.5, 1.2]),
        Place("US", "Boston", 42.35, -71.2, .temperate, 1_206, 1_410, [-3.5, -2.6, 1.3, 7.4, 13.4, 18.6, 22.4, 22.1, 18.2, 11.5, 5.3, 0.0]),
        Place("US", "Chicago", 41.85, -87.8, .temperate, 982, 1_421, [-2.5, -2.3, 2.0, 6.9, 11.8, 18.1, 22.5, 22.6, 19.1, 12.3, 6.0, 0.5]),
        Place("US", "Minneapolis", 45.0, -93.25, .continental, 840, 1_405, [-10.6, -8.9, -0.6, 7.1, 13.9, 19.8, 22.8, 21.2, 16.7, 8.1, 0.6, -7.1]),
        Place("US", "Denver", 39.75, -104.9, .temperate, 449, 1_793, [-0.6, -0.4, 4.5, 8.5, 13.6, 20.7, 24.1, 22.4, 17.9, 9.9, 3.9, -1.1]),
        Place("US", "Seattle", 47.6, -122.2, .temperate, 1_232, 1_263, [4.4, 4.6, 6.7, 9.0, 12.8, 15.2, 18.2, 18.3, 15.4, 10.8, 6.7, 3.8]),
        Place("US", "Portland", 45.5, -122.65, .temperate, 1_484, 1_356, [3.5, 4.1, 6.3, 8.5, 12.2, 14.9, 18.9, 19.7, 16.5, 10.9, 6.1, 3.1]),
        Place("US", "San Francisco", 37.7, -122.3, .mediterranean, 516, 1_750, [10.7, 11.1, 11.7, 11.9, 12.7, 13.9, 14.8, 15.6, 16.0, 15.2, 13.0, 11.0]),
        Place("US", "Los Angeles", 34.05, -118.2, .arid, 332, 2_087, [12.0, 12.2, 13.8, 15.1, 17.5, 20.4, 23.4, 23.9, 23.0, 19.5, 15.5, 11.8]),
        Place("US", "Dallas", 32.8, -96.8, .subtropical, 922, 1_740, [6.4, 8.6, 13.7, 18.3, 22.9, 27.5, 29.8, 30.1, 25.8, 19.2, 12.9, 7.6]),
        Place("US", "Atlanta", 33.75, -84.4, .subtropical, 1_292, 1_669, [4.7, 6.7, 11.1, 15.7, 20.4, 24.8, 26.5, 26.2, 22.9, 16.8, 10.5, 6.5]),
        Place("US", "Miami", 25.8, -80.3, .subtropical, 1_326, 1_852, [21.2, 22.1, 23.0, 24.7, 26.3, 28.0, 28.7, 29.0, 28.3, 26.9, 24.4, 22.8]),
        Place("US", "Anchorage", 61.2, -149.8, .continental, 822, 939, [-8.3, -6.5, -5.6, 0.4, 6.5, 11.1, 13.5, 12.7, 8.3, 2.0, -5.2, -7.0]),
    ]
}
