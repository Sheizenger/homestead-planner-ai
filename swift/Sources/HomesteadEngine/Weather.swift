import Foundation

/// A year of weather where the plot is, month by month, January first: what
/// grows, how much has to be watered, what the roofs catch and what the panels
/// give all come from here.
public struct Weather: Equatable, Sendable {
    /// Mean temperature, °C.
    public var warmth: [Double]
    /// Millimetres of rain and melted snow.
    public var rain: [Double]
    /// Kilowatt-hours from a kilowatt of panels turned to the noon sun.
    public var sun: [Double]
    /// Millimetres a short, watered lawn would drink: FAO-56's reference
    /// evapotranspiration.
    public var thirst: [Double]

    public var rainYear: Double { rain.reduce(0, +) }
    public var sunYear: Double { sun.reduce(0, +) }

    /// Measured where the plot is, as far as that is known, and otherwise what
    /// is usual for the climate.
    public static func of(_ plot: Plot) -> Weather {
        let site = plot.site
        var found = usual(for: plot.climateZone)
        found.warmth = Year.warmth(of: plot)
        // Older plans know a year's totals only.
        if let rain = site?.rain, rain.count == 12 { found.rain = rain } else if let total = site?.rainMm {
            let share = total / found.rainYear
            found.rain = found.rain.map { $0 * share }
        }
        if let sun = site?.sun, sun.count == 12 { found.sun = sun } else if let total = site?.sunHours {
            found.sun = Sunshine.months(at: Sunshine.latitude(of: plot)).map { $0 * total }
        } else if let latitude = site?.latitude {
            let total = found.sunYear
            found.sun = Sunshine.months(at: latitude).map { $0 * total }
        }
        if let thirst = site?.thirst, thirst.count == 12 { found.thirst = thirst }
        return found
    }

    /// The mean of our towns in each climate, from the same source.
    static func usual(for zone: ClimateZone) -> Weather {
        let (rain, sun, thirst): ([Double], [Double], [Double])
        switch zone {
        case .temperate:
            rain = [64, 53, 62, 57, 70, 72, 63, 59, 54, 68, 68, 69]
            sun = [51, 66, 94, 113, 126, 126, 134, 130, 112, 86, 55, 45]
            thirst = [15, 21, 44, 72, 107, 131, 149, 134, 88, 48, 23, 15]
        case .continental:
            rain = [48, 41, 45, 49, 66, 78, 79, 71, 61, 67, 56, 53]
            sun = [39, 61, 99, 109, 127, 123, 125, 117, 93, 61, 34, 28]
            thirst = [4, 7, 22, 53, 96, 113, 124, 103, 59, 26, 10, 5]
        case .mediterranean:
            rain = [77, 62, 59, 49, 36, 18, 9, 11, 32, 65, 80, 86]
            sun = [87, 97, 127, 138, 153, 158, 167, 163, 141, 119, 92, 82]
            thirst = [36, 45, 74, 101, 140, 174, 202, 184, 128, 84, 48, 35]
        case .arid:
            rain = [31, 29, 30, 35, 38, 28, 18, 18, 24, 32, 29, 31]
            sun = [82, 93, 115, 123, 138, 146, 151, 150, 132, 113, 88, 76]
            thirst = [35, 44, 74, 102, 144, 179, 198, 181, 126, 79, 46, 33]
        case .subtropical:
            rain = [78, 82, 89, 86, 110, 112, 99, 100, 112, 110, 96, 88]
            sun = [89, 91, 118, 127, 133, 132, 141, 137, 123, 112, 93, 84]
            thirst = [45, 52, 82, 108, 134, 150, 164, 151, 113, 85, 57, 44]
        case .cold:
            rain = [24, 21, 30, 36, 59, 72, 82, 75, 57, 48, 38, 31]
            sun = [52, 79, 114, 119, 123, 121, 121, 109, 90, 64, 41, 36]
            thirst = [1, 3, 16, 49, 91, 114, 118, 92, 51, 22, 6, 2]
        }
        return Weather(warmth: [], rain: rain, sun: sun, thirst: thirst)
    }

    // MARK: - How much water leaves the ground

    /// Reference evapotranspiration of a month, millimetres a day: the
    /// Penman–Monteith equation of FAO Irrigation and Drainage Paper 56, from
    /// the month's mean temperature and dew point (°C), wind at two metres
    /// (m/s) and light on level ground (MJ/m² a day). Days are taken ten
    /// degrees warmer than nights.
    public static func thirst(warmth t: Double, dew: Double, wind: Double, light: Double, latitude: Double, month: Int) -> Double {
        func vapour(_ t: Double) -> Double { 0.6108 * exp(17.27 * t / (t + 237.3)) }
        let full = (vapour(t + 5) + vapour(t - 5)) / 2, present = min(full, vapour(dew))
        let slope = 4_098 * vapour(t) / ((t + 237.3) * (t + 237.3)), gamma = 0.066
        // The light there would be with no air in the way.
        let day = 15 + 30.4 * Double(month), phi = latitude * .pi / 180
        let distance = 1 + 0.033 * cos(2 * .pi * day / 365), tilt = 0.409 * sin(2 * .pi * day / 365 - 1.39)
        let sunset = acos(max(-1, min(1, -tan(phi) * tan(tilt))))
        let above = 37.6 * distance * (sunset * sin(phi) * sin(tilt) + cos(phi) * cos(tilt) * sin(sunset))
        let clear = max(0.05, min(1, light / max(0.1, 0.75 * above)))
        let lost = 4.903e-9 * pow(t + 273.16, 4) * (0.34 - 0.14 * present.squareRoot()) * (1.35 * clear - 0.35)
        let net = 0.77 * light - lost
        return max(0, (0.408 * slope * net + gamma * 900 / (t + 273) * wind * (full - present)) / (slope + gamma * (1 + 0.34 * wind)))
    }

    /// Of each month, the part that lies inside a stretch of the year.
    static func shares(of span: (start: Double, days: Double)?) -> [Double] {
        guard let span else { return [Double](repeating: 0, count: 12) }
        if span.days >= Year.length { return [Double](repeating: 1, count: 12) }
        var inside = [Double](repeating: 0, count: 12)
        for day in 0..<Int(span.days.rounded()) { inside[Year.month(of: span.start + Double(day))] += 1 }
        return zip(inside, Year.monthDays).map { min(1, $0 / $1) }
    }

    /// Millimetres to be watered in each month for a crop that drinks as
    /// vegetables do. Eight tenths of the reference over a season; two thirds
    /// of the rain is counted on, since some runs off; the ground starts the
    /// season holding forty millimetres; and however wet the month, it has dry
    /// weeks, a sixth of it.
    var irrigation: [Double] {
        let season = Self.shares(of: Year.frostFree(warmth))
        guard let first = season.indices.first(where: { season[$0] > 0 && season[($0 + 11) % 12] < 1 }) ?? season.indices.first(where: { season[$0] > 0 }) else { return [Double](repeating: 0, count: 12) }
        var held = 40.0, needed = [Double](repeating: 0, count: 12)
        for step in 0..<12 {
            let month = (first + step) % 12
            guard season[month] > 0 else { continue }
            let short = (0.8 * thirst[month] - 0.65 * rain[month]) * season[month] - held
            held = min(40, max(0, -short))
            needed[month] = max(0.8 * thirst[month] * season[month] / 6, short)
        }
        return needed
    }

    /// The same under glass, where no rain falls, the air is still and the
    /// season is longer at both ends.
    var irrigationUnderGlass: [Double] {
        zip(Self.shares(of: Year.span(above: 5, warmth)), thirst).map { $0 * $1 * 0.75 }
    }

    // MARK: - What grows

    /// Degree-days of a year above `base`.
    public static func heat(above base: Double, _ warmth: [Double]) -> Double {
        // Between the middles of months, so that a month that is half warm counts by half.
        (0..<365).reduce(0) { $0 + max(0, Year.mean(onDay: Double($1), warmth) - base) }
    }

    /// Outdoor yield against a good temperate season: by the warmth there is
    /// above five degrees. Berlin has 2,200 degree-days of it and Oulu half.
    /// `most` is what drought and great heat leave of it in the south.
    static func growth(_ warmth: [Double], most: Double) -> Double {
        let points: [(Double, Double)] = [(400, 0.1), (800, 0.4), (1_150, 0.62), (1_450, 0.76), (1_750, 0.9), (2_150, 1)]
        let sum = heat(above: 5, warmth)
        guard sum > points[0].0 else { return min(most, points[0].1 * sum / points[0].0) }
        guard let above = points.firstIndex(where: { $0.0 >= sum }) else { return most }
        let (a, b) = (points[above - 1], points[above])
        return min(most, a.1 + (b.1 - a.1) * (sum - a.0) / (b.0 - a.0))
    }

    /// How much of what it bears gets ripe, or lives through the winter: early
    /// grapes want some 1,200 degree-days above ten, and an apple tree 700 and
    /// a January no colder than fifteen below on average.
    public static func ripens(_ typeId: String, _ warmth: [Double]) -> Double {
        func part(_ x: Double, _ from: Double, _ to: Double) -> Double { min(1, max(0, (x - from) / (to - from))) }
        switch typeId {
        case "vineyard": return part(heat(above: 10, warmth), 550, 1_200) * (1 - 0.8 * part(-(warmth.min() ?? 0), 12, 20))
        case "orchard-trees": return part(heat(above: 10, warmth), 200, 700) * (1 - 0.8 * part(-(warmth.min() ?? 0), 15, 23))
        case "grain-field": return part(heat(above: 5, warmth), 600, 1_100)
        default: return 1
        }
    }
}

/// Rain kept in a tank for the beds.
enum Cistern {
    /// Cubic metres a tank of this size round holds: a metre and a half deep.
    static func holds(_ object: PlanObject) -> Double { object.footprintAreaM2 * 1.5 }

    /// Cubic metres it gives the beds in each month. Rain comes about every
    /// four days; what finds the tank full runs over, and snow is not caught.
    static func gives(caught: [Double], wanted: [Double], holds: Double) -> [Double] {
        guard holds > 0 else { return [Double](repeating: 0, count: 12) }
        var held = 0.0, given = [Double](repeating: 0, count: 12)
        // The second time round, starting with what the first left.
        for month in Array(0..<12) + Array(0..<12) {
            given[month] = 0
            for _ in 0..<8 {
                held = min(holds, held + caught[month] / 8)
                let used = min(held, wanted[month] / 8)
                held -= used; given[month] += used
            }
        }
        return given
    }
}
