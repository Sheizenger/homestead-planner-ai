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
            if let house = land.house { points.append(.house(house)) }
            if let floors = land.floors { points.append(.floors(floors)) }
            if let shape = land.shape { points.append(.shape(shape)) }
            if let heating = land.heating { points.append(.heating(heating)) }
            points += (crops + infrastructure).filter { !excluded.contains($0) }.map(Finding.wish)
            points += animals.filter { !excluded.contains($0.type) }.map { .animals($0.type, $0.count) }
            if let fence { points.append(.fence(fence)) }
            if let street { points.append(.street(street)) }
            points += excluded.sorted().map(Finding.without)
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
        }
    }

    public enum Finding: Hashable, Sendable {
        case sides(Double, Double), area(Double), town(Place), water(WaterfrontType), slope(TerrainSlope), soil(SoilType)
        case people(Int), house(HouseSizePreset), floors(Int), shape(HouseShape), heating(HeatSource)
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
    ]

    /// Words that can only be about a fence, and those that are when a fence
    /// is spoken of.
    private static let fences: [(stem: String, style: FenceStyle)] = [
        ("hedge", .hedge), ("штакетник", .picket), ("picket", .picket), ("частокол", .picket), ("профлист", .metal), ("профнастил", .metal),
        ("рабиц", .mesh), ("chain-link", .mesh),
    ]
    private static let fenceMaterials: [(stem: String, style: FenceStyle)] = [
        ("дощат", .boards), ("доск", .boards), ("досок", .boards), ("глух", .boards), ("board", .boards), ("privacy", .boards), ("solid", .boards),
        ("металл", .metal), ("metal", .metal), ("corrugated", .metal), ("сетк", .mesh), ("сетч", .mesh), ("mesh", .mesh), ("wire", .mesh),
        ("камен", .stone), ("камн", .stone), ("stone", .stone), ("жерд", .rails), ("rail", .rails), ("ранчо", .rails), ("ranch", .rails),
    ]

    /// The fence a clause speaks of, if it does.
    private static func fence(in words: [String], isDenied: Bool) -> FenceStyle? {
        let names = words.contains { word in ["забор", "огражден", "ограда", "ограду", "ограды", "изгород", "fence", "wall"].contains { word.hasPrefix($0) } }
        let own = words.compactMap { word in fences.first { word.hasPrefix($0.stem) }?.style }.first
        if isDenied { return names && own == nil ? FenceStyle.none : nil }
        guard own == nil, names else { return own }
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

    /// Whether a word is one of the things a plan can have on it.
    static func names(_ word: String) -> Bool {
        if russian.contains(where: { word.hasPrefix($0.stem) }) || ["пастбищ", "выпас", "загон", "pasture", "paddock", "garden", "bed", "field", "поле"].contains(where: word.hasPrefix) { return true }
        let english = TextParser.parse(word)
        return !(english.crops + english.animals + english.infrastructure).isEmpty
    }

    public static func read(_ text: String, metresPerUnit: Double = 1) -> Reading {
        var reading = Reading()
        reading.land = LandWords.read(text, metresPerUnit: metresPerUnit)
        let lower = text.lowercased()

        // Clause by clause, so that "no goats" is about goats only.
        for clause in lower.split(whereSeparator: { ",.;:!?\n".contains($0) }).flatMap({ String($0).components(separatedBy: " but ") }).flatMap({ $0.components(separatedBy: " но ") }) {
            let words = clause.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
            let english = TextParser.parse(clause)
            var named = english.crops + english.animals + english.infrastructure
            var before = ""
            for word in words {
                if let key = russian.first(where: { word.hasPrefix($0.stem) })?.key, !named.contains(key) {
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
            reading.mode = reading.mode ?? english.suggestedModes.first
            reading.aestheticDelta += english.aestheticDelta
            if let size = english.householdSize ?? household(in: clause) { reading.householdSize = size }

            let isDenied = words.contains(where: denials.contains)
            if let style = fence(in: words, isDenied: isDenied) {
                let isStreet = words.contains { word in ["улиц", "дорог", "фасад", "street", "road", "front"].contains { word.hasPrefix($0) } }
                if isStreet { reading.street = style } else { reading.fence = style }
            }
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
        return reading
    }

    private static let numbers: [String: Int] = [
        "один": 1, "одну": 1, "одна": 1, "одного": 1, "одно": 1, "два": 2, "две": 2, "двух": 2, "двоих": 2, "пара": 2, "пару": 2, "три": 3, "трёх": 3, "трех": 3, "троих": 3, "тройку": 3,
        "четыре": 4, "четырёх": 4, "четырех": 4, "пять": 5, "пяти": 5, "пятёрку": 5, "пятерку": 5, "шесть": 6, "семь": 7, "восемь": 8, "девять": 9, "десять": 10, "десяток": 10, "десятка": 10, "десяти": 10, "шести": 6, "семи": 7, "восьми": 8, "девяти": 9, "двенадцать": 12, "двенадцати": 12, "пятнадцать": 15, "пятнадцати": 15, "двадцати": 20, "тридцать": 30, "тридцати": 30, "сорок": 40, "сорока": 40, "пятьдесят": 50, "пятидесяти": 50, "дюжину": 12, "дюжина": 12, "двадцать": 20,
        "one": 1, "two": 2, "couple": 2, "pair": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "dozen": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
    ]
    /// A number in figures or in a word.
    static func number(_ word: String) -> Int? { Int(word) ?? numbers[word] }

    /// The number right before the animal, if there is one.
    private static func count(of animal: String, in words: [String]) -> Int? {
        for (before, word) in zip(words, words.dropFirst()) {
            guard let number = number(before), number > 0 else { continue }
            if russian.contains(where: { $0.key == animal && word.hasPrefix($0.stem) }) || TextParser.parse(word).animals.contains(animal) { return number }
        }
        return nil
    }

    private static func household(in clause: String) -> Int? {
        for pattern in [#"семь[яюеи] из (\d+)"#, #"(\d+)\s*(?:человек|чел\b|люд|взросл)"#, #"нас (\d+)"#] {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: clause, range: NSRange(clause.startIndex..., in: clause)),
                  let range = Range(match.range(at: 1), in: clause) else { continue }
            return Int(clause[range])
        }
        return nil
    }
}
