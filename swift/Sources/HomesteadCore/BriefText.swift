import Foundation
import HomesteadEngine

/// Reads a description of a homestead — English or Russian — into the form.
///
/// Built on the engine's own bounded vocabulary rather than on a model: the
/// same words always mean the same thing, it works offline, and what was not
/// understood can be shown instead of guessed at.
public enum BriefText {
    public struct Reading: Equatable, Sendable {
        public var crops: [String] = []
        /// Count is nil where the text named the animal and no number.
        public var animals: [(type: String, count: Int?)] = []
        public var infrastructure: [String] = []
        /// What the text asks to do without.
        public var excluded: Set<String> = []
        public var householdSize: Int?
        public var aestheticDelta = 0.0
        public var mode: PlanningMode?
        /// What the boundary is to be, and its road side if that was named.
        public var fence: FenceStyle?
        public var street: FenceStyle?
        /// The plot, the place and the house.
        public var land = LandWords()

        public init() {}

        public var isEmpty: Bool {
            crops.isEmpty && animals.isEmpty && infrastructure.isEmpty && excluded.isEmpty && householdSize == nil && mode == nil && aestheticDelta == 0
                && fence == nil && street == nil && land.isEmpty
        }

        /// What was understood, one thing at a time and the land first: shown
        /// while it is being written, so that nobody has to guess.
        public var findings: [Finding] {
            var points: [Finding] = []
            if let width = land.width, let depth = land.depth { points.append(.sides(width, depth)) } else if let area = land.area { points.append(.area(area)) }
            if let town = land.town { points.append(.town(town)) }
            if let water = land.water { points.append(.water(water)) }
            if let slope = land.slope { points.append(.slope(slope)) }
            if let soil = land.soil { points.append(.soil(soil)) }
            if let householdSize { points.append(.people(householdSize)) }
            let hasHouse = !excluded.contains("house")
            if hasHouse, let metres = land.sizes["house"] { points.append(.sized("house", metres)) } else if hasHouse, let house = land.house { points.append(.house(house)) }
            if let floors = land.floors { points.append(.floors(floors)) }
            if let shape = land.shape { points.append(.shape(shape)) }
            if let heating = land.heating { points.append(.heating(heating)) }
            if land.isOffGrid { points.append(.offGrid) }
            points += (crops + infrastructure).filter { !excluded.contains($0) }.map { key in land.sizes[key].map { .sized(key, $0) } ?? .wish(key) }
            points += animals.filter { !excluded.contains($0.type) }.map { .animals($0.type, $0.count) }
            if let fence { points.append(.fence(fence)) }
            if let street { points.append(.street(street)) }
            // All of them at once are one thing to say.
            let hasNone = excluded.isSuperset(of: BriefText.animals)
            points += (hasNone ? excluded.subtracting(BriefText.animals).union(["animals"]) : excluded).sorted().map(Finding.without)
            if let mode { points.append(.aim(mode)) }
            return points
        }

        public static func == (a: Reading, b: Reading) -> Bool {
            a.crops == b.crops && a.infrastructure == b.infrastructure && a.excluded == b.excluded && a.householdSize == b.householdSize
                && a.aestheticDelta == b.aestheticDelta && a.mode == b.mode && a.fence == b.fence && a.street == b.street && a.land == b.land
                && a.animals.map(\.type) == b.animals.map(\.type) && a.animals.map(\.count) == b.animals.map(\.count)
        }

        func apply(to inputs: inout StructuredInputs) {
            if let householdSize { inputs.householdSize = min(20, max(1, householdSize)) }
            for crop in crops where !inputs.crops.contains(crop) { inputs.crops.append(crop) }
            for item in infrastructure where !inputs.infrastructure.contains(item) { inputs.infrastructure.append(item) }
            for (type, count) in animals {
                let kept = inputs.animals.first { $0.type == type }?.count ?? 0
                inputs.animals.removeAll { $0.type == type }
                inputs.animals.append(AnimalRequest(type: type, count: min(200, count ?? (kept > 0 ? kept : type == "poultry" ? 10 : min(3, Livestock.of(type)?.usual ?? 3)))))
            }
            inputs.crops.removeAll(where: excluded.contains)
            inputs.infrastructure.removeAll(where: excluded.contains)
            inputs.animals.removeAll { excluded.contains($0.type) }
            inputs.aestheticPreference = min(100, max(0, inputs.aestheticPreference + aestheticDelta))
            land.apply(to: &inputs)
            var sizes = inputs.sizes ?? [:]
            // Another size of house in a word takes the place of the figures.
            if land.house != nil { sizes["house"] = nil }
            for (key, metres) in land.sizes where key == "house" || (crops + infrastructure).contains(key) { sizes[key] = metres }
            inputs.sizes = sizes.isEmpty ? nil : sizes
            // What was spoken of is there, and what was spoken against is not.
            var without = Set(inputs.without ?? []).subtracting(infrastructure)
            if land.house != nil || land.floors != nil || land.shape != nil { without.remove("house") }
            without.formUnion(excluded.intersection(Sizing.unasked))
            inputs.without = without.isEmpty ? nil : without.sorted()
        }
    }

    public enum Finding: Hashable, Sendable {
        case sides(Double, Double), area(Double), town(Place), water(WaterfrontType), slope(TerrainSlope), soil(SoilType)
        case people(Int), house(HouseSizePreset), floors(Int), shape(HouseShape), heating(HeatSource), offGrid
        /// One number is square metres, two are the sides.
        case sized(String, [Double])
        case wish(String), animals(String, Int?), without(String), fence(FenceStyle), street(FenceStyle), aim(PlanningMode)
    }

    /// Beginnings of words, because Russian changes their ends.
    static let russian: [(stem: String, key: String)] = [
        ("картоф", "potato"), ("картошк", "potato"), ("зерн", "grain"), ("пшениц", "grain"), ("рожь", "grain"), ("ячмен", "grain"),
        ("овощ", "vegetable"), ("огород", "vegetable"), ("ягод", "berries"), ("малин", "berries"), ("смородин", "berries"),
        ("клубник", "berries"), ("фруктов", "orchard"), ("яблон", "orchard"), ("сад", "orchard"), ("виноград", "vineyard"),
        ("сенокос", "hay"), ("сено", "hay"), ("луг", "hay"), ("рощ", "woodlot"), ("лесополос", "woodlot"), ("перелес", "woodlot"),
        ("теплиц", "greenhouse"), ("парник", "greenhouse"), ("гидропон", "hydroponic"), ("вертикальн", "vertical-beds"), ("грядк", "raised-beds"), ("грядок", "raised-beds"),
        ("коз", "goats"), ("кур", "poultry"), ("птиц", "poultry"), ("несуш", "poultry"), ("кролик", "rabbits"), ("крольч", "rabbits"), ("свин", "pigs"), ("поросят", "pigs"), ("поросен", "pigs"), ("хряк", "pigs"), ("коров", "cows"), ("телят", "cows"),
        ("солнечн", "solar"), ("колод", "well"), ("скважин", "well"), ("септик", "septic"), ("канализац", "septic"),
        ("бак", "water-tank"), ("генератор", "generator"), ("компост", "compost"), ("погреб", "cellar"), ("дровник", "woodshed"),
        ("дров", "woodshed"), ("гараж", "garage"), ("амбар", "barn"), ("бассейн", "pool"), ("беседк", "gazebo"),
        ("пасек", "apiary"), ("ульи", "apiary"), ("ульев", "apiary"), ("пчел", "apiary"), ("пчёл", "apiary"), ("бан", "banya"),
        ("саун", "banya"), ("коптильн", "smokehouse"), ("мастерск", "workshop"), ("цистерн", "rainwater-cistern"),
        ("дождев", "rainwater-cistern"), ("причал", "dock"), ("пирс", "dock"), ("пристан", "dock"), ("гидротурбин", "micro-hydro"),
        ("микрогэс", "micro-hydro"),
        // And what the frozen parser has no English for.
        ("парков", "garage"), ("carport", "garage"), ("parking", "garage"), ("сарай", "shed"), ("сарая", "shed"), ("сараю", "shed"), ("сарае", "shed"), ("сараи", "shed"), ("shed", "shed"),
        ("террас", "patio"), ("патио", "patio"), ("patio", "patio"), ("terrace", "patio"),
    ]
    /// Begin like one of those and are something else: Kursk is no place for
    /// hens, nor a garden plot an orchard.
    private static let impostors = ["курск", "курорт", "курил", "курит", "курс", "банк", "банан", "козыр", "садик", "садовы", "садово", "садова", "бакалавр", "птичк"]
    static func russianKey(_ word: String) -> String? {
        impostors.contains(where: word.hasPrefix) ? nil : russian.first { word.hasPrefix($0.stem) }?.key
    }

    /// Words that can only be about a fence, and those that are when a fence
    /// is spoken of.
    private static let fences: [(stem: String, style: FenceStyle)] = [
        ("hedge", .hedge), ("штакетник", .picket), ("picket", .picket), ("частокол", .picket), ("профлист", .metal), ("профнастил", .metal),
        ("рабиц", .mesh), ("chain-link", .mesh),
    ]
    private static let fenceMaterials: [(stem: String, style: FenceStyle)] = [
        ("дощат", .boards), ("доск", .boards), ("досок", .boards), ("глух", .boards), ("board", .boards), ("privacy", .boards), ("solid", .boards),
        ("металл", .metal), ("metal", .metal), ("corrugated", .metal), ("сетк", .mesh), ("сетч", .mesh), ("mesh", .mesh), ("wire", .mesh),
        ("камен", .stone), ("камн", .stone), ("stone", .stone), ("кирпич", .stone), ("brick", .stone), ("жерд", .rails), ("rail", .rails), ("ранчо", .rails), ("ranch", .rails),
    ]

    /// The fence a clause speaks of, if it does.
    private static func fence(in words: [String], isDenied: Bool) -> FenceStyle? {
        let names = words.contains { word in ["забор", "огражден", "ограда", "ограду", "ограды", "изгород", "fence", "wall"].contains { word.hasPrefix($0) } }
        let own = words.compactMap { word in fences.first { word.hasPrefix($0.stem) }?.style }.first
        if isDenied { return names && own == nil ? FenceStyle.none : nil }
        // "Со стороны улицы кирпичный": what else is there on that side.
        let isStreet = words.contains { word in ["улиц", "street"].contains { word.hasPrefix($0) } }
        guard own == nil, names || isStreet else { return own }
        let material = words.compactMap { word in fenceMaterials.first { word.hasPrefix($0.stem) }?.style }.first
        // "Изгородь" is a living one unless it is said to be of something.
        return material ?? (words.contains { $0.hasPrefix("изгород") } ? .hedge : nil)
    }

    private static let russianModes: [(stem: String, mode: PlanningMode, delta: Double)] = [
        ("красив", .beautyBalanced, 20), ("декоративн", .beautyBalanced, 20), ("урожа", .productionMax, 0), ("максимум", .productionMax, 0),
        ("безопасн", .safetyFirst, 0), ("неприхотлив", .minimumMaintenance, -10), ("практичн", .minimumMaintenance, -15),
    ]

    private static let denials: Set<String> = ["no", "without", "not", "без", "не", "нет"]
    /// Speak of what comes after them only.
    private static let absences: Set<String> = ["no", "without", "без"]
    private static let animals: Set<String> = Set(Sizing.animalVocabulary.map(\.key))
    private static let crops: Set<String> = Set(Sizing.cropVocabulary.map(\.key))

    /// What a brief calls the thing this word is about, animals aside.
    static func key(_ word: String) -> String? {
        let english = TextParser.parse(word)
        return russianKey(word).flatMap { animals.contains($0) ? nil : $0 } ?? (english.crops + english.infrastructure).first
    }

    /// Whether a word is one of the things a plan can have on it.
    static func names(_ word: String) -> Bool {
        if russianKey(word) != nil || ["пастбищ", "выпас", "загон", "pasture", "paddock", "garden", "bed", "field", "поле"].contains(where: word.hasPrefix) { return true }
        let english = TextParser.parse(word)
        return !(english.crops + english.animals + english.infrastructure).isEmpty
    }

    public static func read(_ text: String, metresPerUnit: Double = 1) -> Reading {
        var reading = Reading()
        reading.land = LandWords.read(text, metresPerUnit: metresPerUnit)
        let lower = figures(in: text.lowercased())

        // Clause by clause, so that "no goats" is about goats only.
        for clause in lower.split(whereSeparator: { ",.;:!?\n".contains($0) }).flatMap({ String($0).components(separatedBy: " but ") }).flatMap({ $0.components(separatedBy: " но ") }) {
            let words = clause.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
            let english = TextParser.parse(clause)
            var named = english.crops + english.animals + english.infrastructure
            var before = ""
            for word in words {
                if let key = russianKey(word), !named.contains(key) {
                    // "Вертикальные грядки" are one thing, not two.
                    let isSame = before.hasPrefix("вертикальн") && ["raised-beds", "vegetable", "orchard"].contains(key)
                    if !isSame { named.append(key) }
                }
                before = word
                if let hit = russianModes.first(where: { word.hasPrefix($0.stem) }) {
                    reading.mode = reading.mode ?? hit.mode
                    reading.aestheticDelta += hit.delta
                }
            }
            // "Минимум ухода", "меньше работы" — but "минимум три козы" is about goats.
            if words.contains(where: { word in ["миним", "меньше", "поменьше", "less", "least", "little", "minim"].contains { word.hasPrefix($0) } }),
               words.contains(where: { word in ["уход", "работ", "хлопот", "труд", "забот", "work", "maintenance", "upkeep", "effort"].contains { word.hasPrefix($0) } }) {
                reading.mode = reading.mode ?? .minimumMaintenance
            }
            reading.mode = reading.mode ?? english.suggestedModes.first
            reading.aestheticDelta += english.aestheticDelta
            if let size = english.householdSize { reading.householdSize = size }

            let isDenied = words.contains(where: denials.contains)
            if let style = fence(in: words, isDenied: isDenied) {
                let isStreet = words.contains { word in ["улиц", "дорог", "фасад", "street", "road", "front"].contains { word.hasPrefix($0) } }
                if isStreet { reading.street = style } else { reading.fence = style }
            }
            // "Без животных" is a word against every kind of them.
            if isDenied, words.contains(where: { word in ["животн", "живност", "скот", "animal", "livestock"].contains { word.hasPrefix($0) } }) { reading.excluded.formUnion(animals) }
            if clause.range(of: #"\b(?:без|no|without)(?: a| the| any)? (?:жилого )?(?:дома|house)\b(?! на)|\bдома? (?:не (?:нужен|надо|будет|строим|строить)|уже есть)|\bне строи(?:м|ть) дом\b"#, options: .regularExpression) != nil { reading.excluded.insert("house") }
            if isDenied {
                // "Сад без теплицы" is no word against the garden.
                if let absence = words.firstIndex(where: absences.contains), !words[..<absence].contains(where: { $0 == "не" || $0 == "not" }) {
                    let gone = read("не " + words[(absence + 1)...].joined(separator: " ")).excluded
                    reading.excluded.formUnion(gone)
                    named.removeAll(where: gone.contains)
                } else {
                    reading.excluded.formUnion(named)
                    continue
                }
            }
            for key in named {
                if animals.contains(key) {
                    if !reading.animals.contains(where: { $0.type == key }) { reading.animals.append((key, count(of: key, in: words))) }
                } else if crops.contains(key) {
                    if !reading.crops.contains(key) { reading.crops.append(key) }
                } else if !reading.infrastructure.contains(key) {
                    reading.infrastructure.append(key)
                }
            }
        }
        if let size = household(in: lower) { reading.householdSize = size }
        return reading
    }

    private static let numbers: [String: Int] = [
        "один": 1, "одну": 1, "одна": 1, "одного": 1, "одно": 1, "два": 2, "две": 2, "двух": 2, "двоих": 2, "пара": 2, "пару": 2, "три": 3, "трёх": 3, "трех": 3, "троих": 3, "двое": 2, "трое": 3, "четверо": 4, "пятеро": 5, "шестеро": 6, "семеро": 7, "двумя": 2, "тремя": 3, "четырьмя": 4, "пятью": 5, "пятнадцать": 15, "восемнадцать": 18, "тройку": 3,
        "четыре": 4, "четырёх": 4, "четырех": 4, "пять": 5, "пяти": 5, "пятёрку": 5, "пятерку": 5, "шесть": 6, "семь": 7, "восемь": 8, "девять": 9, "десять": 10, "десяток": 10, "десятка": 10, "десяти": 10, "шести": 6, "семи": 7, "восьми": 8, "девяти": 9, "двенадцать": 12, "двенадцати": 12, "пятнадцати": 15, "двадцати": 20, "тридцать": 30, "тридцати": 30, "сорок": 40, "сорока": 40, "пятьдесят": 50, "пятидесяти": 50, "дюжину": 12, "дюжина": 12, "двадцать": 20,
        "one": 1, "two": 2, "couple": 2, "pair": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "dozen": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "сто": 100, "hundred": 100,
    ]
    /// A number in figures or in a word.
    static func number(_ word: String) -> Int? { Int(word) ?? numbers[word] }

    /// The same text with its numbers in figures: "двадцать пять" is one of
    /// them and not two. Lower case in, lower case out.
    static func figures(in text: String) -> String {
        var out = "", tens: Int?
        /// What stood after the tens, kept until it is known what follows.
        var gap = ""
        func close() { if let n = tens { out += "\(n)" + gap }; tens = nil; gap = "" }
        for match in text.matches(of: /\p{L}+(?:-\p{L}+)*|[^\p{L}]+/) {
            let part = String(match.0)
            guard part.first?.isLetter == true else {
                if tens != nil, gap.isEmpty, part == " " { gap = part } else { close(); out += part }
                continue
            }
            let halves = part.split(separator: "-").map(String.init)
            if halves.count == 2, let a = numbers[halves[0]], let b = numbers[halves[1]], a >= 20, a % 10 == 0, b < 10 { close(); out += "\(a + b)"; continue }
            guard let n = numbers[part] else { close(); out += part; continue }
            if let whole = tens, (1...9).contains(n) { out += "\(whole + n)"; tens = nil; gap = "" } else { close(); if n >= 20, n % 10 == 0 { tens = n } else { out += "\(n)" } }
        }
        close()
        return out
    }

    /// The number right before the animal, if there is one.
    private static func count(of animal: String, in words: [String]) -> Int? {
        for (before, word) in zip(words, words.dropFirst()) {
            guard let number = number(before), number > 0 else { continue }
            if russianKey(word) == animal || TextParser.parse(word).animals.contains(animal) { return number }
        }
        return nil
    }

    /// Everybody who lives there. Whoever counts only the children has two
    /// grown-ups to go with them.
    private static func household(in text: String) -> Int? {
        func number(_ pattern: String) -> Int? {
            guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { return nil }
            return Int(text[range])
        }
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        let people = #"(?:человек|чел\b|люд|душ\b|people|persons?\b)"#
        if let all = number(#"(?:семь[яюеи]|семьёй|семьей)\s*(?:из|в|на|-|—|:)?\s*(\d+)"#) ?? number(#"(\d+)\s*"# + people) ?? number(#"family of (\d+)"#)
            // "У нас 10 соток" counts no people: nothing else may come after.
            ?? number(#"\bнас (?:будет |всего |теперь |пока )?(\d+)(?=\s*(?:$|[,.;:!?\n]|и |плюс|будет))"#) ?? number(#"\b(?:we are|there are|us)\s+(\d+)(?=\s*(?:$|[,.;:!?\n]|of us))"#) ?? number(#"(\d+) of us"#) { return all }
        let grown = number(#"(\d+)\s*(?:взросл|adults?)"#), children = number(#"(\d+)\s*(?:дет(?:ей|ьми|и|ям)|реб[её]н|kids|children|child\b)"#) ?? (has(#"\b(?:с|и) реб[её]нком|\ba (?:kid|child|baby)\b"#) ? 1 : nil)
        let isCouple = has(#"вдво[её]м|\bс (?:женой|мужем|супругой|супругом)|\bcouple\b(?! of)|my (?:wife|husband)"#)
        if let children { return (grown ?? 2) + children }
        return grown ?? (isCouple ? 2 : has(#"втро[её]м"#) ? 3 : has(#"вчетвером"#) ? 4 : nil)
    }
}
