import Foundation
import HomesteadEngine

/// The figures of a plan as a spreadsheet: what stands there, what it costs
/// and in what order, what goes into it and what comes out of it.
public enum PlanTables {
    /// Every heading on it, to be put into the reader's language.
    public enum Word: String, CaseIterable, Sendable {
        case things = "What is on it", cost = "Cost", stages = "Stage by stage", materials = "Materials", harvest = "Harvest", power = "Power", year = "The year"
        case what = "What", width = "Width", depth = "Depth", area = "Area", storeys = "Storeys", toBoundary = "To the boundary", note = "Note", length = "Length"
        case already = "already there", roof = "on the roof"
        case toBuild = "To build", aYear = "A year", total = "Total", stage = "Stage", price = "Price"
        case kilograms = "Kilograms a year", calories = "Kilocalories"
        case month = "Month", made = "Made, kWh", used = "Used, kWh", own = "Own, kWh"
        case from = "From", until = "Until"
    }

    /// How the reader's language and units have it.
    public struct Style {
        public var word: (String) -> String
        public var length: (factor: Double, unit: String)
        public var area: (factor: Double, unit: String)
        public var currency: CurrencyCode
        public var fence: (FenceQuantity) -> String
        public var path: (PathQuantity) -> String
        /// January first.
        public var months: [String]
        public init(word: @escaping (String) -> String, length: (factor: Double, unit: String), area: (factor: Double, unit: String), currency: CurrencyCode,
                    fence: @escaping (FenceQuantity) -> String, path: @escaping (PathQuantity) -> String, months: [String]) {
            self.word = word; self.length = length; self.area = area; self.currency = currency; self.fence = fence; self.path = path; self.months = months
        }
    }

    @MainActor
    public static func spreadsheet(of model: ProjectModel, plan id: Variant.ID, region: CostRegion, style: Style) -> Data? {
        guard let variant = model.variant(id), let figures = model.statistics(for: id, region: region), let cost = model.costEstimate(for: id, region: region), let materials = model.materialsTakeoff(for: id) else { return nil }
        func say(_ word: Word) -> String { style.word(word.rawValue) }
        func money(_ usd: Double) -> Double { Currency.convert(fromUsd: usd, to: style.currency).rounded() }
        func inLengths(_ word: Word) -> String { say(word) + ", " + style.length.unit }
        func inMoney(_ word: Word) -> String { say(word) + ", " + style.currency.rawValue }
        let long = style.length.factor, wide = style.area.factor

        let things = SitePlan(plot: model.document.plot, variant: variant).items.map { item -> [Workbook.Cell] in
            [.number(Double(item.number)), .text(style.word(item.label)), .number(item.width * long, digits: 1), .number(item.depth * long, digits: 1), .number(item.area * wide, digits: 1),
             .number(Double(item.floors)), item.isOnRoof ? .empty : .number(item.toBoundary * long, digits: 1),
             item.isExisting ? .text(say(.already)) : item.isOnRoof ? .text(say(.roof)) : .empty]
        }
        let costs = cost.rows.map { row -> [Workbook.Cell] in [.text(style.word(row.label)), .number(money(row.installUsd)), .number(money(row.annualUsd))] }
        let stages = model.stages(for: id, region: region)
        let steps = stages.enumerated().flatMap { index, stage in
            stage.items.map { item -> [Workbook.Cell] in [.text("\(index + 1). " + style.word(stage.kind.title)), .text(style.word(item.label)), .number(money(item.costUsd))] }
        }
        let fences = materials.fences.map { fence -> [Workbook.Cell] in [.text(style.fence(fence)), .number(fence.lengthM * long, digits: 1), .empty, .empty] }
        let paths = materials.paths.map { path -> [Workbook.Cell] in [.text(style.path(path)), .number(path.lengthM * long, digits: 1), .number(path.widthM * long, digits: 1), .number(path.areaM2 * wide, digits: 1)] }
        let crops = figures.food.crops.map { crop -> [Workbook.Cell] in [.text(style.word(crop.label)), .number(crop.kilograms.rounded()), .number(crop.kilocalories.rounded())] }
        let months = zip(style.months, figures.energy.months).map { name, month -> [Workbook.Cell] in
            [.text(name), .number(month.made.rounded()), .number(month.used.rounded()), .number(month.own.rounded())]
        }
        func day(_ day: Double) -> String { let (month, date) = Calendars.date(of: day); return "\(date) " + (style.months.indices.contains(month) ? style.months[month] : "") }
        let jobs = model.jobs(for: id, region: region).map { job -> [Workbook.Cell] in [.text(style.word(job.title)), .text(day(job.start)), .text(day(job.end))] }

        /// The sum of a column, as the figures in it come to when rounded.
        func sum(_ rows: [[Workbook.Cell]], _ column: Int) -> Workbook.Cell {
            .sum(rows.reduce(0) { if case let .number(value, _) = $1[column] { return $0 + value } else { return $0 } })
        }
        var sheets: [Workbook.Sheet] = [
            .init(name: say(.things), head: ["№", say(.what), inLengths(.width), inLengths(.depth), say(.area) + ", " + style.area.unit, say(.storeys), inLengths(.toBoundary), say(.note)],
                  widths: [5, 30, 12, 12, 14, 10, 20, 18], rows: things),
            .init(name: say(.cost), head: [say(.what), inMoney(.toBuild), inMoney(.aYear)], widths: [36, 20, 18], rows: costs, total: [.text(say(.total)), sum(costs, 1), sum(costs, 2)]),
        ]
        if !steps.isEmpty { sheets.append(.init(name: say(.stages), head: [say(.stage), say(.what), inMoney(.price)], widths: [36, 34, 18], rows: steps, total: [.text(say(.total)), .empty, sum(steps, 2)])) }
        if !fences.isEmpty || !paths.isEmpty { sheets.append(.init(name: say(.materials), head: [say(.what), inLengths(.length), inLengths(.width), say(.area) + ", " + style.area.unit], widths: [30, 14, 14, 14], rows: fences + paths)) }
        if !crops.isEmpty { sheets.append(.init(name: say(.harvest), head: [say(.what), say(.kilograms), say(.calories)], widths: [30, 20, 18], rows: crops, total: [.text(say(.total)), sum(crops, 1), sum(crops, 2)])) }
        if !months.isEmpty { sheets.append(.init(name: say(.power), head: [say(.month), say(.made), say(.used), say(.own)], widths: [16, 16, 16, 16], rows: months, total: [.text(say(.total)), sum(months, 1), sum(months, 2), sum(months, 3)])) }
        if !jobs.isEmpty { sheets.append(.init(name: say(.year), head: [say(.what), say(.from), say(.until)], widths: [44, 18, 18], rows: jobs)) }
        return Workbook(sheets: sheets).data()
    }
}

/// The jobs of the year for a calendar program: each on the day it can begin,
/// every year.
public enum Calendars {
    /// The month, January being 0, and the day of it, of a day of the year.
    static func date(of day: Double) -> (month: Int, date: Int) {
        let lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        var left = ((Int(day.rounded()) % 365) + 365) % 365
        for (month, length) in lengths.enumerated() { if left < length { return (month, left + 1) }; left -= length }
        return (11, 31)
    }

    /// `title` names a job, and `until` says when it has to be over.
    public static func file(jobs: [Year.Job], plan: UUID, now: Date = Date(), title: (Year.Job) -> String, until: (_ month: Int, _ day: Int) -> String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let today = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        func two(_ n: Int?) -> String { String(format: "%02d", n ?? 0) }
        let stamp = "\(today.year ?? 2026)\(two(today.month))\(two(today.day))T\(two(today.hour))\(two(today.minute))\(two(today.second))Z"
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Homestead//Homestead//EN", "CALSCALE:GREGORIAN"]
        for job in jobs {
            let start = date(of: job.start), end = date(of: job.end)
            // The next time it comes round.
            let isPast = (start.month + 1, start.date) < (today.month ?? 1, today.day ?? 1)
            let year = (today.year ?? 2026) + (isPast ? 1 : 0)
            lines += [
                "BEGIN:VEVENT", "UID:\(plan.uuidString)-\(job.id.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 })@homestead", "DTSTAMP:\(stamp)",
                "DTSTART;VALUE=DATE:\(year)\(two(start.month + 1))\(two(start.date))", "RRULE:FREQ=YEARLY",
                "SUMMARY:" + escape(title(job)), "DESCRIPTION:" + escape(until(end.month, end.date)), "TRANSP:TRANSPARENT", "END:VEVENT",
            ]
        }
        return (lines + ["END:VCALENDAR"]).map(fold).joined(separator: "\r\n") + "\r\n"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
    }

    /// No line longer than 75 bytes; the rest of it goes on after a space.
    private static func fold(_ line: String) -> String {
        var out = "", width = 0
        for character in line {
            let size = character.utf8.count
            if width + size > 73 { out += "\r\n "; width = 1 }
            out.append(character); width += size
        }
        return out
    }
}

/// The 3D view with a plan in it, as one page that opens in any browser, on a
/// telephone too, and asks nothing of the network.
public enum PlanPage {
    public struct About: Codable, Sendable {
        public var title: String
        /// A few figures: what each is, and how much.
        public var facts: [[String]]
        public var note: String
        public init(title: String, facts: [[String]], note: String) { self.title = title; self.facts = facts; self.note = note }
    }

    /// `viewer` is the page the app itself draws with; `options` are the ones
    /// it is told, as JSON.
    public static func html(viewer: String, plan: ViewerPlan, options: String, about: About, language: String) -> String? {
        // The page is handed round: where on the Earth it is stays here, and
        // the sun needs no more than the nearest degree.
        var plan = plan
        plan.latitude = plan.latitude?.rounded()
        guard let plan = try? plan.json(), let words = try? String(decoding: JSONEncoder().encode(about), as: UTF8.self),
              let end = viewer.range(of: "</body>", options: .backwards) else { return nil }
        // Nothing in a name may end the script, or begin a tag.
        func inside(_ json: String) -> String { json.replacingOccurrences(of: "<", with: "\\u003c") }
        let start = "<script>(() => { const wait = setInterval(() => { if (!homestead.ready) return; clearInterval(wait); homestead.setOptions(\(inside(options))); homestead.setPlan(\(inside(plan))); homestead.about(\(inside(words))); }, 30); })();</script>\n"
        var page = viewer
        page.insert(contentsOf: start, at: end.lowerBound)
        return page
            .replacingOccurrences(of: "<html lang=\"en\">", with: "<html lang=\"\(Workbook.escape(language))\">", range: page.startIndex..<page.index(page.startIndex, offsetBy: min(400, page.count)))
            .replacingOccurrences(of: "<title>Homestead</title>", with: "<title>\(Workbook.escape(about.title))</title>", range: page.startIndex..<page.index(page.startIndex, offsetBy: min(400, page.count)))
    }
}
