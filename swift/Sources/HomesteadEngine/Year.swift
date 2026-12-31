import Foundation

/// The year where the plot is: how warm each month is, and from that when the
/// frosts stop, how long the house is heated, and what is done when.
public enum Year {
    static let monthDays: [Double] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    static let length = 365.0

    /// Mean temperature of each month, January first: measured where the plot
    /// is, or what is usual for its climate.
    public static func warmth(of plot: Plot) -> [Double] {
        if let known = plot.site?.warmth, known.count == 12 { return known }
        // Berlin, Moscow, Madrid, Tashkent's south, Tbilisi's coast, Perm:
        // rounded, and only until a place is chosen.
        switch plot.climateZone {
        case .temperate: return [0, 1, 5, 10, 14, 18, 20, 20, 15, 10, 5, 1]
        case .continental: return [-9, -8, -2, 7, 13, 17, 19, 17, 12, 5, -2, -7]
        case .mediterranean: return [6, 7, 10, 13, 17, 22, 25, 25, 21, 16, 10, 7]
        case .arid: return [4, 6, 11, 18, 23, 29, 31, 29, 24, 17, 10, 5]
        case .subtropical: return [7, 8, 11, 15, 20, 24, 26, 26, 23, 18, 13, 9]
        case .cold: return [-17, -14, -6, 3, 11, 17, 19, 16, 9, 2, -8, -14]
        }
    }

    /// Degree-days of heating: how far short of 20 °C the air falls, summed
    /// over the days the heating is on, which are those colder than 8 °C, the
    /// limit of SP 131.13330.
    /// Days are spread about the mean of their month by some four degrees, so
    /// a month of twelve has its cold evenings and one of eight its warm days.
    public static func degreeDays(_ warmth: [Double]) -> Double {
        degreeDaysByMonth(warmth).reduce(0, +)
    }

    static func degreeDaysByMonth(_ warmth: [Double]) -> [Double] {
        let spread = 4.0, limit = 8.0
        return zip(warmth, monthDays).map { mean, days in
            let z = (limit - mean) / spread
            guard z > -3 else { return 0 }
            let share = 0.5 * erfc(-z / 2.0.squareRoot()), density = exp(-z * z / 2) / (2 * .pi).squareRoot()
            return ((20 - mean) * share + spread * density) * days
        }
    }

    /// The temperature on one day of the year, between the middles of months.
    static func mean(onDay day: Double, _ warmth: [Double]) -> Double {
        let at = (day.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(dividingBy: length) / length * 12 - 0.5
        let low = Int(floor(at)), share = at - Double(low)
        return warmth[(low + 12) % 12] * (1 - share) + warmth[(low + 1) % 12] * share
    }

    /// The part of the year warmer than `threshold`: its first day, 0 being
    /// New Year, and how many days it lasts. In the south it runs over the new
    /// year. `nil` where it is never that warm.
    static func span(above threshold: Double, _ warmth: [Double]) -> (start: Double, days: Double)? {
        let isWarm = (0..<365).map { mean(onDay: Double($0), warmth) >= threshold }
        guard isWarm.contains(true) else { return nil }
        guard isWarm.contains(false) else {
            // Never cold: a year begins after its coolest day.
            let coolest = (0..<365).min { mean(onDay: Double($0), warmth) < mean(onDay: Double($1), warmth) }!
            return (Double(coolest), length)
        }
        var best = (start: 0, days: 0)
        for start in 0..<365 where isWarm[start] && !isWarm[(start + 364) % 365] {
            var days = 0
            while isWarm[(start + days) % 365] { days += 1 }
            if days > best.days { best = (start, days) }
        }
        return (Double(best.start), Double(best.days))
    }

    /// Days between the last frost of spring and the first of autumn. A mean
    /// of 11 °C in May still has nights below zero until about then; autumns
    /// are milder for the same mean.
    static func frostFree(_ warmth: [Double]) -> (start: Double, days: Double)? {
        guard let spring = span(above: 11, warmth), let autumn = span(above: 9, warmth) else { return nil }
        if spring.days >= length { return spring }
        let end = autumn.start + autumn.days
        var start = spring.start
        if start < autumn.start { start += length }
        return (spring.start, max(0, min(length, end - start)))
    }

    /// One thing to do, and when: days from New Year, `start` within the year
    /// and `end` perhaps past its end.
    public struct Job: Equatable, Sendable, Identifiable {
        public var id: String { typeId + "/" + title }
        /// What it is about, for its picture and its name.
        public let typeId: String
        public let title: String
        public let start: Double
        public let end: Double

        /// The months it touches, January being 0.
        public var months: [Int] {
            var found: [Int] = [], day = start
            while day <= end { let m = Year.month(of: day); if found.last != m { found.append(m) }; day += 1 }
            return found
        }
    }

    static func month(of day: Double) -> Int {
        var left = (day.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(dividingBy: length)
        for (month, days) in monthDays.enumerated() { if left < days { return month }; left -= days }
        return 11
    }

    /// The work of a year on this plan, in the order it comes.
    /// `heating` is what the house is heated by, where that is known.
    public static func jobs(objects: [PlanObject], plot: Plot, heating: HeatSource? = nil) -> [Job] {
        let warmth = warmth(of: plot)
        // Too cold to grow anything outside: under glass and indoors only.
        let growing = span(above: 5, warmth), frostFree = frostFree(warmth)
        guard let growing, let frostFree, frostFree.days > 20 else { return [] }
        let spring = growing.start, winter = growing.start + growing.days
        // Counted on from the start of spring, so that nothing runs backwards.
        let last = frostFree.start < spring ? frostFree.start + length : frostFree.start
        let first = last + frostFree.days
        let present = Set(objects.map(\.typeId))
        var jobs: [Job] = []
        func add(_ types: [String], _ title: String, _ from: Double, _ to: Double) {
            guard let type = types.first(where: present.contains), to > from else { return }
            let start = (from.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(dividingBy: length)
            jobs.append(Job(typeId: type, title: title, start: start.rounded(), end: (start + to - from).rounded()))
        }
        add(["orchard-trees"], "Prune the fruit trees", spring - 25, spring)
        add(["vineyard"], "Prune the vines", spring - 25, spring)
        add(["berry-rows"], "Prune the berries", spring - 10, spring + 10)
        add(["greenhouse", "vegetable-area"], "Sow seedlings indoors", last - 60, last - 40)
        add(["goat-paddock"], "Kids are born, milk begins", spring - 15, spring + 15)
        let houses = ["house", "house-l"]
        add(["woodshed", "banya", "smokehouse"] + (heating == nil || heating == .wood ? houses : []), "Cut and stack firewood", spring, spring + 40)
        add(["apiary"], "Look into the hives", spring + 10, spring + 25)
        add(["raised-beds", "vertical-beds"], "Sow salads and herbs", spring + 5, first - 40)
        add(["vegetable-area"], "Sow carrots, onions and peas", spring + 10, spring + 30)
        add(["grain-field"], "Sow the grain", spring + 7, spring + 21)
        add(["greenhouse"], "Plant out under glass", last - 15, last)
        add(["potato-area"], "Plant the potatoes", last - 7, last + 8)
        add(["vegetable-area"], "Plant out seedlings", last + 3, last + 18)
        add(["berry-rows"], "Pick the berries", last + 35, min(first, last + 90))
        add(["cow-pasture"], "Turn the cow out to grass", spring + 20, spring + 35)
        add(["rabbit-hutches"], "First litters of rabbits", spring - 10, spring + 20)
        add(["pigsty"], "Bring the piglets home", spring + 15, spring + 30)
        add(["pigsty"], "Slaughter the pigs", winter, winter + 20)
        add(["hay-meadow", "goat-paddock", "cow-pasture"], "Make hay", last + 35, last + 60)
        add(["woodlot"], "Thin the wood for next winter", winter + 10, winter + 60)
        add(["greenhouse"], "Pick tomatoes and cucumbers", last + 45, first + 10)
        add(["vegetable-area"], "Pick the vegetables", last + 55, first + 10)
        add(["septic"], "Empty the septic tank", last + 60, last + 75)
        add(["apiary"], "Take the honey", min(last + 75, first - 30), min(last + 95, first - 10))
        add(["grain-field"], "Bring in the grain", min(last + 90, first - 15), min(last + 105, first))
        add(["potato-area"], "Lift the potatoes", min(last + 100, first - 15), min(last + 120, first + 5))
        add(["orchard-trees"], "Pick the fruit", min(last + 90, first - 30), first + 10)
        add(["vineyard"], "Pick the grapes", first - 25, first)
        add(houses, heating == .electric || heating == .heatPump ? "Check the heating before winter" : "Sweep the chimney, check the heating", first - 15, first)
        if let swimming = span(above: 16, warmth) {
            add(["pool"], "Fill and start the pool", swimming.start - 15, swimming.start)
            if swimming.days < length { add(["pool"], "Close the pool for winter", swimming.start + swimming.days, swimming.start + swimming.days + 14) }
        }
        if (warmth.min() ?? 0) < 1 { add(["pump", "well", "greenhouse", "vegetable-area"], "Drain the garden pipes", winter - 15, winter) }
        return jobs.sorted { $0.start != $1.start ? $0.start < $1.start : $0.title < $1.title }
    }

    /// Every title above, for the translations to be checked against.
    static let titles = [
        "Prune the fruit trees", "Prune the vines", "Prune the berries", "Sow seedlings indoors", "Kids are born, milk begins",
        "Turn the cow out to grass", "First litters of rabbits", "Bring the piglets home", "Slaughter the pigs",
        "Cut and stack firewood", "Thin the wood for next winter", "Look into the hives", "Sow salads and herbs", "Sow carrots, onions and peas", "Sow the grain",
        "Plant out under glass", "Plant the potatoes", "Plant out seedlings", "Pick the berries", "Make hay", "Pick tomatoes and cucumbers",
        "Pick the vegetables", "Empty the septic tank", "Take the honey", "Bring in the grain", "Lift the potatoes", "Pick the fruit",
        "Pick the grapes", "Sweep the chimney, check the heating", "Check the heating before winter", "Fill and start the pool", "Close the pool for winter", "Drain the garden pipes",
    ]

    /// The frost-free part of the year, for a sentence about it.
    public static func growingDays(of plot: Plot) -> (start: Int, end: Int, days: Int)? {
        guard let span = frostFree(warmth(of: plot)), span.days > 0 else { return nil }
        return (Int(span.start), Int((span.start + span.days).truncatingRemainder(dividingBy: length)), Int(span.days))
    }
}
