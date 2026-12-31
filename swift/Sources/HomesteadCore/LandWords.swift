import Foundation
import HomesteadEngine

/// What a description says of the land and the house: how large, by which
/// water, near which town, how many storeys, what it is heated with.
///
/// The same bounded reading as `BriefText`, and for the same reasons. A figure
/// belongs to whatever was named last before it: "дом 120 м² на 10 сотках" is a
/// house and a plot, and "картошка 2 сотки" is neither.
public struct LandWords: Equatable, Sendable {
    /// Square metres of the plot.
    public var area: Double?
    /// Metres along the road and away from it.
    public var width: Double?
    public var depth: Double?
    public var water: WaterfrontType?
    public var town: Place?
    public var slope: TerrainSlope?
    public var soil: SoilType?
    public var floors: Int?
    public var shape: HouseShape?
    public var house: HouseSizePreset?
    public var heating: HeatSource?
    var isOffGrid = false
    /// Metres of what stands or grows there: one number is an area, two are
    /// the sides, as in `StructuredInputs.sizes`.
    public var sizes: [String: [Double]] = [:]

    public init() {}
    public var isEmpty: Bool { self == LandWords() }

    // MARK: - Pieces

    private struct Piece {
        var text: String
        var number: Double?
        /// The end of a clause. Nothing before it is about what comes after.
        var isStop: Bool { text == "|" }
        func starts(_ stems: [String]) -> Bool { stems.contains(where: text.hasPrefix) }
    }

    private static let pattern = try! NSRegularExpression(pattern: #"\d{1,3}(?:[  ]\d{3})+(?!\d)|\d+,\d{3}(?!\d)(?= ?(?:sq|ft|feet|foot|square))|\d+(?:[.,]\d+)?|[\p{L}]+(?:-[\p{L}]+)*[²2]?|[×,.;:!?\n]"#)

    private static func pieces(_ text: String) -> [Piece] {
        // "Quarter-acre" and "пол-гектара" are a number and its unit.
        let apart = BriefText.figures(in: text.lowercased()).replacingOccurrences(of: #"\b(half|quarter|пол|\d+)-(?=acre|hectare|гектар|акр|сот)"#, with: "$1 ", options: .regularExpression)
        let plain = apart.replacingOccurrences(of: #"(\d)\s*[xх×*]\s*(?=\d)"#, with: "$1 × ", options: .regularExpression)
        return pattern.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)).compactMap { match in
            guard let range = Range(match.range, in: plain) else { return nil }
            let word = String(plain[range])
            if word.count == 1, ",.;:!?\n".contains(word) { return Piece(text: "|") }
            guard word.first!.isNumber else { return Piece(text: word, number: BriefText.number(word).map(Double.init) ?? fractions[word]) }
            let isGrouped = word.contains { $0.isWhitespace } || word.range(of: #"^\d+,\d{3}$"#, options: .regularExpression) != nil && plain[range.upperBound...].range(of: #"^ ?(sq|ft|feet|foot|square)"#, options: .regularExpression) != nil
            let digits = isGrouped ? word.filter(\.isNumber) : word.replacingOccurrences(of: ",", with: ".")
            return Piece(text: word, number: Double(digits))
        }
    }

    private static let fractions: [String: Double] = ["полтора": 1.5, "полторы": 1.5, "полутора": 1.5, "half": 0.5, "quarter": 0.25, "четверть": 0.25, "пол": 0.5]
    private static let plots = ["участ", "земл", "надел", "территор", "plot", "land", "lot", "parcel", "property", "homestead", "дач"]
    private static let houses = ["дом", "house", "home", "cottage", "коттедж"]
    private static let feet = ["ft", "feet", "foot", "фут"]
    private static let metres: Set<String> = ["м", "m", "метр", "метра", "метров", "метрах", "meters", "metres", "meter", "metre"]

    /// Square metres in one of what this word names, and how many words it took.
    private static func areaUnit(_ pieces: ArraySlice<Piece>) -> (size: Double, words: Int, isLand: Bool)? {
        guard let first = pieces.first else { return nil }
        let next = pieces.dropFirst().first
        switch first.text {
        case "м2", "м²", "m2", "m²", "sqm": return (1, 1, false)
        case "sqft": return (0.09290304, 1, false)
        case "га", "ha": return (10_000, 1, true)
        // Not "are": "four are children".
        case "ар", "ара", "аров", "сот", "ares", "sotka", "sotkas", "sotok": return (100, 1, true)
        case "кв", "sq", "square", "квадратных", "квадратные", "квадратный":
            // "Кв." comes with a stop after it.
            let after = next?.isStop == true ? pieces.dropFirst(2).first : next, words = next?.isStop == true ? 3 : 2
            guard let after else { return nil }
            if after.starts(["ft", "feet", "foot", "фут"]) { return (0.09290304, words, false) }
            return after.text.hasPrefix("м") || after.text.hasPrefix("m") ? (1, words, false) : nil
        default:
            if first.starts(["соток", "сотк"]) { return (100, 1, true) }
            if first.starts(["гектар", "hectare"]) { return (10_000, 1, true) }
            if first.starts(["полгектар"]) { return (5_000, 1, true) }
            if first.starts(["полакр"]) { return (2_023.43, 1, true) }
            if first.starts(["acre", "акр"]) { return (4_046.86, 1, true) }
            if first.starts(["квадрат"]) { return (1, 1, false) }
            return nil
        }
    }

    private enum Owner: Equatable { case plot, house, thing(String?) }

    // MARK: - Reading

    /// `metresPerUnit` is for a length nobody gave a unit: a foot, where feet
    /// are what people count in.
    public static func read(_ text: String, metresPerUnit: Double = 1) -> LandWords {
        var found = LandWords()
        let all = pieces(text)

        /// Whatever was named last before `i` in the same breath.
        func owner(before i: Int) -> Owner? {
            for piece in all[..<i].reversed() {
                if piece.isStop { return nil }
                if piece.starts(plots) { return .plot }
                if piece.starts(houses) { return .house }
                if BriefText.names(piece.text) { return .thing(BriefText.key(piece.text)) }
            }
            return nil
        }
        /// "30 acre plot", "120 м² дом".
        func owner(after i: Int) -> Owner? {
            for piece in all[min(i, all.count)...].prefix(2) {
                if piece.isStop || ["и", "с", "со", "для", "под", "у", "and", "with", "for", "by"].contains(piece.text) { return nil }
                if piece.starts(plots) { return .plot }
                if piece.starts(houses) { return .house }
                if BriefText.names(piece.text) { return .thing(BriefText.key(piece.text)) }
            }
            return nil
        }
        func clause(_ i: Int) -> ArraySlice<Piece> {
            let start = all[..<i].lastIndex(where: \.isStop).map { $0 + 1 } ?? 0
            return all[start..<(all[i...].firstIndex(where: \.isStop) ?? all.count)]
        }
        /// "Без реки", "no river", "газа нет".
        func isDenied(_ i: Int) -> Bool {
            all[max(0, i - 3)..<i].reversed().prefix { !$0.isStop }.contains { ["без", "нет", "no", "without", "not", "не"].contains($0.text) }
                || (i + 1 < all.count && ["нет", "не"].contains(all[i + 1].text))
        }
        /// Rooms and storeys of a house of `m2` in all, as near as the form has it.
        func size(_ m2: Double) -> HouseSizePreset {
            let ground = m2 / Double(found.floors ?? 1)
            return HouseSizePreset.allCases.min { abs(Sizing.houseArea($0, shape: .rect) - ground) < abs(Sizing.houseArea($1, shape: .rect) - ground) }!
        }

        // Storeys first: the ground a house takes goes by them.
        for (i, piece) in all.enumerated() {
            let next = i + 1 < all.count ? all[i + 1] : nil
            if piece.starts(["двухэтаж", "двухуровн", "трехэтаж", "трёхэтаж", "two-stor", "double-stor", "second-stor"]) { found.floors = 2 }
            if piece.starts(["одноэтаж", "one-stor", "single-stor", "bungalow"]) { found.floors = 1 }
            if let n = piece.number, let next, next.starts(["этаж", "stor", "floor"]), !next.starts(["storage", "store "]) { found.floors = n > 1 ? 2 : 1 }
            if piece.starts(["второй", "second"]), let next, next.starts(["этаж", "stor", "floor"]), !isDenied(i) { found.floors = 2 }
        }

        // How many sleep there says how large it is, until its size is named.
        for (i, piece) in all.enumerated() where piece.starts(["спальн", "спален", "bedroom"]) {
            guard i > 0, let n = all[i - 1].number, n >= 1 else { continue }
            found.house = n >= 4 ? .large : n >= 3 ? .medium : .small
        }

        for (i, piece) in all.enumerated() where !piece.isStop {
            let previous = i > 0 ? all[i - 1] : nil, next = i + 1 < all.count ? all[i + 1] : nil

            // Sides: "20 на 30", "20 × 30 м", "65 by 100 feet".
            if let a = piece.number, i + 2 < all.count, ["на", "×", "by"].contains(all[i + 1].text) || (["м", "m", "ft"].contains(all[i + 1].text) && i + 3 < all.count && ["на", "×", "by"].contains(all[i + 2].text)) {
                let hasUnit = !["на", "×", "by"].contains(all[i + 1].text), j = i + (hasUnit ? 3 : 2)
                if let b = all[j].number, areaUnit(all[(j + 1)...]) == nil {
                    let unit = j + 1 < all.count ? all[j + 1] : nil
                    let isFeet = unit.map { $0.starts(feet) } == true || hasUnit && all[i + 1].text == "ft"
                    let isMetric = unit.map { metres.contains($0.text) } == true || hasUnit && all[i + 1].text != "ft"
                    let scale = isFeet ? 0.3048 : isMetric ? 1 : metresPerUnit
                    let w = a * scale, d = b * scale
                    let whose = owner(before: i) ?? owner(after: j + (isFeet || isMetric ? 2 : 1)) ?? (min(w, d) >= 12 ? .plot : nil)
                    if whose == .plot, min(w, d) >= 10, max(w, d) <= 1_000 { found.width = w; found.depth = d; found.area = nil }
                    if whose == .house, (25...600).contains(w * d), min(w, d) >= 3 { found.house = size(w * d * Double(found.floors ?? 1)); found.sizes["house"] = [w, d] }
                    if case let .thing(key?) = whose, min(w, d) >= 1.5, max(w, d) <= 150 { found.sizes[key] = [w, d] }
                }
            }

            // An area: "10 соток", "half an acre", "полгектара", "1200 м²".
            if let unit = areaUnit(all[i...]) {
                var k = i - 1, amount: Double?
                while k >= 0, ["a", "an", "of"].contains(all[k].text) { k -= 1 }
                if k >= 0, let number = all[k].number { amount = number }
                else if unit.isLand, i > 0 || piece.starts(["полгектар", "полакр", "гектар"]) { amount = piece.starts(["acre"]) && k == i - 1 ? nil : 1 }
                if let amount {
                    let m2 = amount * unit.size, start = max(0, k)
                    // "Дом, огород и баня на 10 сотках": what stands on it all.
                    let isOn = unit.isLand && all[..<start].last { !["a", "an", "the"].contains($0.text) }.map { ["на", "on"].contains($0.text) } == true
                    let whose = isOn && m2 >= 300 ? .plot : owner(before: start) ?? owner(after: i + unit.words) ?? (unit.isLand || m2 >= 300 ? .plot : nil)
                    if whose == .plot, (100...1_000_000).contains(m2), found.width == nil { found.area = m2 }
                    if whose == .house, (20...1_000).contains(m2) { found.house = size(m2); found.sizes["house"] = [m2] }
                    if case let .thing(key?) = whose, (4...20_000).contains(m2) { found.sizes[key] = [m2] }
                }
            }

            // Water, and not how far off it is.
            let isDistance = ["до", "от", "from", "к", "to"].contains(previous?.text ?? "") || (previous?.text == "the" && i > 1 && ["from", "to"].contains(all[i - 2].text))
            if !isDistance, !isDenied(i), found.water == nil {
                if ["река", "реки", "реке", "реку", "рекой", "river", "riverside", "riverbank", "riverfront", "stream", "creek", "ручей", "ручья", "ручье", "ручьём", "ручьем"].contains(piece.text) || piece.starts(["речк"]) { found.water = .river }
                else if piece.starts(["озер", "озёр"]) || ["lake", "lakeside", "lakefront", "lakeshore"].contains(piece.text) { found.water = .lake }
                else if ["пруд", "пруда", "пруду", "прудом", "прудик", "pond"].contains(piece.text) { found.water = .pond }
            }

            let around = clause(i)
            if piece.starts(["склон", "уклон", "пригор", "холм", "slope", "sloping", "hillside", "hilly"]), !isDenied(i) {
                found.slope = around.contains { $0.starts(["крут", "steep"]) } ? .steep : .gentle
            }
            if piece.starts(["ровн", "flat"]), let next, next.starts(plots + ["ground", "мест"]) { found.slope = .flat }
            if !isDenied(i) {
                if piece.starts(["глин"]) || piece.text == "clay" { found.soil = .clay }
                if piece.starts(["песчан", "песок", "песке", "sandy"]) { found.soil = .sandy }
                if piece.starts(["суглин", "чернозем", "чернозём", "loam"]) { found.soil = .loam }
                if piece.starts(["каменист", "скалист", "rocky"]) { found.soil = .rocky }
            }

            if ["г-образный", "г-образного", "г-образным", "l-shaped", "l-образный", "l-образного", "l-образным"].contains(piece.text), next.map({ $0.starts(plots) }) != true, previous.map({ $0.starts(plots) }) != true { found.shape = .lshape }
            if piece.starts(["домик"]) { found.house = found.house ?? .small }
            if let next, next.starts(houses), !next.starts(["homestead", "домаш"]) {
                if piece.starts(["маленьк", "небольш", "small", "tiny", "little"]) { found.house = .small }
                if piece.starts(["больш", "просторн", "large", "big", "spacious"]) { found.house = .large }
            }

            if !isDenied(i) {
                let warms = around.contains { $0.starts(["отоп", "отапл", "котел", "котёл", "котл", "heat", "boiler", "топи", "греть", "грее"]) }
                if ["газ", "газом", "газу"].contains(piece.text) || (warms && (piece.starts(["газов"]) || piece.text == "gas")) { found.heating = .gas }
                if ["печь", "печью", "печка", "печкой", "печное", "печи"].contains(piece.text) || (warms && piece.starts(["дров", "wood", "stove"])) { found.heating = .wood }
                if piece.starts(["теплов", "heat"]), let next, next.starts(["насос", "pump"]) { found.heating = .heatPump }
                if piece.starts(["электроотоп", "электрокот"]) || (warms && piece.starts(["electric", "электрич"])) { found.heating = .electric }
            }

            // "Off-grid", "без электричества", "света нет", "автономный дом";
            // an autonomous sewer is a septic tank.
            if ["off-grid", "offgrid"].contains(piece.text) || (piece.text == "off" && next.map { ["grid", "the"].contains($0.text) } == true && around.contains { $0.text == "grid" }) { found.isOffGrid = true }
            if ["автономный", "автономно", "автономная", "автономного"].contains(piece.text), !around.contains(where: { $0.starts(["канализ", "септик", "отоп"]) }) { found.isOffGrid = true }
            if piece.starts(["электричеств", "электросет", "электроэнерг"]) || ["свет", "света", "mains", "grid", "electricity"].contains(piece.text), isDenied(i) { found.isOffGrid = true }

            if found.town == nil, !isDistance || previous?.text == "от" { found.town = town(at: i, in: all) }
        }
        return found
    }

    // MARK: - Towns

    /// By the beginning of a word, and by the whole of it where the beginning
    /// is that of another: "казан" is also what pilaf is made in.
    static let stems: [(stem: String, name: String)] = [
        ("москв", "Moscow"), ("московск", "Moscow"), ("подмосков", "Moscow"), ("петербург", "Saint Petersburg"), ("санкт-петербург", "Saint Petersburg"), ("ленинградск", "Saint Petersburg"), ("ленобласт", "Saint Petersburg"),
        ("калининград", "Kaliningrad"), ("мурманск", "Murmansk"), ("архангельск", "Arkhangelsk"), ("петрозаводск", "Petrozavodsk"), ("карели", "Petrozavodsk"), ("сыктывкар", "Syktyvkar"), ("вологд", "Vologda"), ("вологодск", "Vologda"),
        ("псков", "Pskov"), ("смоленск", "Smolensk"), ("тверск", "Tver"), ("ярославл", "Yaroslavl"), ("ярославск", "Yaroslavl"), ("тульск", "Tula"), ("воронеж", "Voronezh"), ("нижегородск", "Nizhny Novgorod"), ("казанск", "Kazan"), ("татарстан", "Kazan"),
        ("самар", "Samara"), ("саратов", "Saratov"), ("волгоград", "Volgograd"), ("астрахан", "Astrakhan"), ("ростов", "Rostov-on-Don"), ("краснодар", "Krasnodar"), ("кубан", "Krasnodar"), ("ставропол", "Stavropol"), ("махачкал", "Makhachkala"), ("дагестан", "Makhachkala"),
        ("сочинск", "Sochi"), ("пермск", "Perm"), ("екатеринбург", "Yekaterinburg"), ("свердловск", "Yekaterinburg"), ("челябинск", "Chelyabinsk"), ("башкири", "Ufa"), ("оренбург", "Orenburg"), ("тюмен", "Tyumen"), ("сургут", "Surgut"), ("омск", "Omsk"),
        ("новосибирск", "Novosibirsk"), ("томск", "Tomsk"), ("барнаул", "Barnaul"), ("алтайск", "Barnaul"), ("красноярск", "Krasnoyarsk"), ("иркутск", "Irkutsk"), ("улан-удэ", "Ulan-Ude"), ("бурят", "Ulan-Ude"), ("забайкал", "Chita"), ("якутск", "Yakutsk"), ("якути", "Yakutsk"),
        ("хабаровск", "Khabarovsk"), ("владивосток", "Vladivostok"), ("приморск", "Vladivostok"), ("приморье", "Vladivostok"), ("сахалин", "Yuzhno-Sakhalinsk"), ("камчатк", "Petropavlovsk-Kamchatsky"),
        ("калуг", "Kaluga"), ("калужск", "Kaluga"), ("рязан", "Ryazan"), ("владимирск", "Vladimir"), ("ивановск", "Ivanovo"), ("костром", "Kostroma"), ("орловск", "Oryol"), ("брянск", "Bryansk"), ("курск", "Kursk"), ("белгород", "Belgorod"),
        ("липецк", "Lipetsk"), ("тамбов", "Tambov"), ("пенз", "Penza"), ("ульяновск", "Ulyanovsk"), ("кировск", "Kirov"), ("чебоксар", "Cheboksary"), ("чуваш", "Cheboksary"), ("йошкар-ол", "Yoshkar-Ola"), ("саранск", "Saransk"), ("мордови", "Saransk"),
        ("ижевск", "Izhevsk"), ("удмурт", "Izhevsk"), ("курганск", "Kurgan"), ("нальчик", "Nalchik"), ("владикавказ", "Vladikavkaz"), ("хакаси", "Abakan"), ("абакан", "Abakan"), ("кемеров", "Kemerovo"), ("кузбасс", "Kemerovo"), ("благовещенск", "Blagoveshchensk"), ("магадан", "Magadan"),
        ("минск", "Minsk"), ("киев", "Kyiv"), ("львов", "Lviv"), ("харьков", "Kharkiv"), ("одесс", "Odesa"), ("астан", "Astana"), ("алматы", "Almaty"), ("алма-ат", "Almaty"), ("шымкент", "Shymkent"), ("тбилиси", "Tbilisi"), ("ереван", "Yerevan"), ("ташкент", "Tashkent"),
        ("таллин", "Tallinn"), ("вильнюс", "Vilnius"), ("хельсинки", "Helsinki"), ("стокгольм", "Stockholm"), ("берлин", "Berlin"), ("мюнхен", "Munich"), ("бавари", "Munich"), ("кёльн", "Cologne"), ("кельн", "Cologne"), ("варшав", "Warsaw"), ("белград", "Belgrade"),
        ("бухарест", "Bucharest"), ("париж", "Paris"), ("марсел", "Marseille"), ("лондон", "London"), ("эдинбург", "Edinburgh"), ("мадрид", "Madrid"), ("валенси", "Valencia"), ("севиль", "Seville"), ("лиссабон", "Lisbon"), ("милан", "Milan"), ("афин", "Athens"),
        ("анкар", "Ankara"), ("антали", "Antalya"), ("торонто", "Toronto"), ("монреал", "Montreal"), ("калгари", "Calgary"), ("ванкувер", "Vancouver"), ("нью-йорк", "New York"), ("бостон", "Boston"), ("чикаго", "Chicago"), ("сиэтл", "Seattle"), ("майами", "Miami"),
        ("bavaria", "Munich"), ("texas", "Dallas"), ("colorado", "Denver"), ("massachusetts", "Boston"), ("minnesota", "Minneapolis"), ("oregon", "Portland"), ("alaska", "Anchorage"), ("illinois", "Chicago"), ("scotland", "Edinburgh"),
    ]
    static let whole: [String: String] = Dictionary(uniqueKeysWithValues: [
        ("Moscow", ["мск"]), ("Saint Petersburg", ["питер", "питере", "питером", "питера", "спб", "petersburg"]), ("Tver", ["тверь", "твери", "тверью"]), ("Tula", ["тула", "туле", "тулой", "тулы"]),
        ("Kazan", ["казань", "казани", "казанью"]), ("Sochi", ["сочи"]), ("Perm", ["пермь", "перми", "пермью"]), ("Ufa", ["уфа", "уфе", "уфы", "уфой"]), ("Barnaul", ["алтай", "алтае"]), ("Chita", ["чита", "чите", "читы", "читой"]),
        ("Oryol", ["орёл", "орел", "орле", "орлом"]), ("Kirov", ["киров", "кирове", "кировом"]), ("Kurgan", ["курган", "кургане", "курганом"]), ("Ivanovo", ["иваново", "иванове", "ивановом"]), ("Vladimir", ["владимир", "владимире"]),
        ("Riga", ["рига", "риге", "риги", "ригой"]), ("Oslo", ["осло"]), ("Prague", ["прага", "праге", "праги", "прагой"]), ("Vienna", ["вена", "вене", "вены", "веной"]), ("Sofia", ["софия", "софии", "софией"]), ("Rome", ["рим", "риме", "рима", "римом"]),
    ].flatMap { name, words in words.map { ($0, name) } })

    private static func town(at i: Int, in all: [Piece]) -> Place? {
        let word = all[i].text, next = i + 1 < all.count ? all[i + 1].text : ""
        if word.hasPrefix("нижн"), next.hasPrefix("новгород") { return Place.named("Nizhny Novgorod") }
        // On its own it is the old one, on the Volkhov.
        if word.hasPrefix("новгород") || word.hasPrefix("велик") && next.hasPrefix("новгород") { return Place.named("Veliky Novgorod") }
        if let name = whole[word] ?? stems.first(where: { word.hasPrefix($0.stem) })?.name { return Place.named(name) }
        return Place.all.first { place in
            let parts = place.name.lowercased().split(separator: " ").map(String.init)
            return parts.count <= all.count - i && zip(parts, all[i...]).allSatisfy { $0 == $1.text }
        }
    }

    // MARK: - Writing it down

    /// The outline asked for, given the one there is.
    func boundary(from now: [Point]) -> [Point]? {
        if let width, let depth { return PlotShape.rectangle(width: width, height: depth) }
        guard let area, let bounds = Rect(bounding: now) else { return nil }
        let present = Polygon.area(now)
        guard present > 0, abs(present - area) > 1 else { return nil }
        // Nobody has chosen the shape yet: narrow along the road and half as
        // deep again, the way land is mostly cut.
        if now == PlotShape.rectangle(width: 60, height: 45) {
            let width = max(10, (area / 1.5).squareRoot().rounded())
            return PlotShape.rectangle(width: width, height: (area / width * 10).rounded() / 10)
        }
        let factor = (area / present).squareRoot()
        return now.map { Point(x: bounds.minX + ($0.x - bounds.minX) * factor, y: bounds.minY + ($0.y - bounds.minY) * factor) }
    }

    func apply(to inputs: inout StructuredInputs) {
        if let slope { inputs.terrainSlope = slope }
        if let soil { inputs.soilType = soil }
        if let floors { inputs.houseFloors = floors > 1 ? floors : nil }
        if let shape { inputs.houseShape = shape }
        if let house { inputs.houseSizePreset = house }
        if let heating { inputs.heating = heating }
        if isOffGrid { inputs.goOffGrid() }
    }
}

extension Place {
    static func named(_ name: String) -> Place? { all.first { $0.name == name } }
}

extension StructuredInputs {
    /// No mains: it makes its own, and has a generator for December.
    public mutating func goOffGrid() {
        gridPower = false
        for key in ["solar", "generator"] where !infrastructure.contains(key) { infrastructure.append(key) }
    }

    /// A size goes with what it was the size of, and the figures of a house
    /// with the choice of another in the form. What is ticked is not unwanted.
    mutating func forget(since before: StructuredInputs) {
        if let left = without?.filter({ !infrastructure.contains($0) }) { without = left.isEmpty ? nil : left }
        guard var sizes else { return }
        sizes = sizes.filter { $0.key == "house" || (crops + infrastructure).contains($0.key) }
        if houseSizePreset != before.houseSizePreset, sizes["house"] == before.sizes?["house"] { sizes["house"] = nil }
        self.sizes = sizes.isEmpty ? nil : sizes
    }
}
