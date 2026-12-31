import Foundation

/// How a year of sun falls on its months. Panels are bought by the year's
/// total, and it is December that decides whether they are enough.
public enum Sunshine {
    /// Per cent of a year's light on a slope turned to the noon sun, January
    /// first, by degrees from the equator. NASA POWER's monthly means for
    /// Cairo; Madrid and Denver; Berlin and Kyiv; Moscow; Stockholm; Oulu.
    static let shares: [(latitude: Double, months: [Double])] = [
        (0, [Double](repeating: 100.0 / 12, count: 12)),
        (30, [6.5, 6.5, 8.5, 8.8, 9.6, 9.7, 9.9, 9.8, 9.2, 8.4, 6.9, 6.3]),
        (40, [6.3, 6.8, 8.5, 8.8, 9.4, 9.7, 10.4, 10.2, 9.3, 8.1, 6.5, 6.0]),
        (51.5, [3.5, 5.2, 8.6, 11.0, 12.4, 12.2, 12.3, 11.8, 9.9, 7.0, 3.4, 2.7]),
        (55.8, [3.5, 5.6, 10.3, 11.2, 12.9, 12.4, 12.7, 11.9, 9.2, 5.2, 2.8, 2.3]),
        (59.3, [2.0, 4.1, 8.9, 12.0, 13.9, 13.8, 13.7, 12.5, 9.5, 5.7, 2.6, 1.4]),
        (65, [0.9, 4.0, 10.4, 13.5, 14.5, 14.5, 14.4, 12.6, 8.6, 5.0, 1.5, 0.2]),
    ]

    /// Twelve shares that add up to one.
    public static func months(at latitude: Double) -> [Double] {
        let far = min(abs(latitude), shares.last!.latitude)
        let above = shares.firstIndex { $0.latitude >= far } ?? shares.count - 1, below = max(0, above - 1)
        let (a, b) = (shares[below], shares[above])
        let part = b.latitude > a.latitude ? (far - a.latitude) / (b.latitude - a.latitude) : 1
        let mixed = zip(a.months, b.months).map { $0 * (1 - part) + $1 * part }, sum = mixed.reduce(0, +)
        // Below the equator the year starts in summer.
        return (0..<12).map { mixed[latitude < 0 ? ($0 + 6) % 12 : $0] / sum }
    }

    /// Where the plot is, or where its climate usually is.
    static func latitude(of plot: Plot) -> Double {
        if let known = plot.site?.latitude { return known }
        switch plot.climateZone {
        case .cold: return 62
        case .continental: return 52
        case .temperate: return 48
        case .mediterranean: return 40
        case .arid: return 32
        case .subtropical: return 28
        }
    }

    /// What a roof gives by how many degrees its slope is off the noon sun: one
    /// to the east or to the west gives a fifth less than one to the south.
    static func turned(_ degrees: Double) -> Double { 1 - 0.19 * (degrees / 90) * (degrees / 90) }

    /// Of a day's use, what falls while the sun is up.
    static let byDay = 0.4
    /// Days are not alike: some are dull, and on some nobody is home.
    static let evenness = 0.95

    /// Kilowatt-hours of its own a home gets to use in a day, of `sun` from the
    /// panels and `steady` from a turbine, with a battery that takes `battery`.
    static func ownUse(sun: Double, steady: Double, used: Double, battery: Double) -> Double {
        let left = max(0, used - steady), atOnce = min(sun, left * byDay)
        // A tenth is lost on the way in and out.
        let kept = min(battery, sun - atOnce, (left - atOnce) / 0.9) * 0.9
        return min(used, steady) + (atOnce + max(0, kept)) * evenness
    }
}
