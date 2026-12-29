import Foundation
import HomesteadEngine

/// "Перенеси баню к реке, убери бассейн": what to do with the plan that is on
/// screen, said in English or Russian. The same bounded vocabulary as
/// `BriefText`, so the same words always do the same thing.
public enum PlanCommands {
    public enum Verb: Equatable, Sendable { case add, remove, another, replace, rotate, lock, unlock, grow, shrink, near, away }

    /// Something to go by that need not be an object.
    public enum Mark: Equatable, Sendable { case thing(String), water, gate }

    public struct Command: Equatable, Sendable {
        public var verb: Verb
        /// Catalogue types, any of which the words may have meant.
        public var kinds: [String]
        public var mark: Mark?
        /// How many, where a number was said.
        public var count: Int?
    }

    /// What came of it, by the type of the thing.
    public struct Outcome: Equatable, Sendable {
        public var added: [String] = [], removed: [String] = [], moved: [String] = [], changed: [String] = [], present: [String] = []
        public var noRoom: [String] = [], locked: [String] = [], absent: [String] = []
        public init() {}
        public var isEmpty: Bool { (added + removed + moved + changed + present + noRoom + locked + absent).isEmpty }
        public var didSomething: Bool { !(added + removed + moved + changed).isEmpty }
    }

    // MARK: - Reading

    private static let verbs: [(stem: String, verb: Verb)] = [
        ("убер", .remove), ("убра", .remove), ("удал", .remove), ("снес", .remove), ("снос", .remove), ("убир", .remove), ("выкин", .remove), ("избав", .remove),
        ("delete", .remove), ("remov", .remove), ("drop", .remove),
        ("открепи", .unlock), ("разблокир", .unlock), ("unlock", .unlock), ("закреп", .lock), ("зафиксир", .lock), ("заблокир", .lock), ("lock", .lock),
        ("поверн", .rotate), ("развер", .rotate), ("поворач", .rotate), ("rotat", .rotate), ("turn", .rotate),
        ("перенес", .near), ("перенос", .near), ("передвин", .near), ("передвиг", .near), ("подвин", .near), ("сдвин", .near), ("двига", .near), ("перемест", .near), ("перемещ", .near), ("перестав", .near), ("move", .near), ("moving", .near),
        ("добав", .add), ("завед", .add), ("постав", .add), ("постро", .add), ("строй", .add), ("строи", .add), ("посад", .add), ("add", .add), ("build", .add), ("plant", .add), ("put", .add), ("place", .add),
    ]
    /// Said of how, and so more to the point than the verb beside them:
    /// "поставь подальше" is about where.
    private static let manners: [(stem: String, verb: Verb)] = [
        ("подальше", .away), ("дальше", .away), ("далеко", .away), ("отодвин", .away), ("away", .away), ("farther", .away), ("further", .away),
        ("побольше", .grow), ("больше", .grow), ("увелич", .grow), ("расшир", .grow), ("крупнее", .grow), ("bigger", .grow), ("larger", .grow), ("enlarg", .grow), ("expand", .grow),
        ("поменьше", .shrink), ("меньше", .shrink), ("уменьш", .shrink), ("smaller", .shrink), ("shrink", .shrink), ("reduc", .shrink),
        ("скопир", .another), ("продублир", .another), ("ещё", .another), ("еще", .another), ("втор", .another), ("duplicat", .another), ("copy", .another), ("another", .another), ("clone", .another), ("second", .another),
    ]
    /// A wish, where nothing firmer is said.
    private static let wishes = ["хоч", "хоте", "хоти", "нуж", "надо", "сдела", "want", "need", "like", "make", "have", "get"]
    private static let hands = ["трог", "трож", "touch"]
    private static let swaps = ["замен", "вместо", "replac", "instead"]

    private static let denials: Set<String> = ["не", "нет", "not"]
    /// Speak of what comes after them, never of what came before.
    private static let absences: Set<String> = ["без", "no", "without"]
    private static let joints: Set<String> = ["и", "а", "and", "then", "потом", "затем", "also", "plus"]
    private static let nearness: Set<String> = ["ближе", "поближе", "рядом", "вплотную", "near", "nearer", "closer", "next", "beside"]
    private static let towards: Set<String> = ["к", "ко", "to", "towards"]
    /// What follows one of these is where, not what.
    private static let prepositions: Set<String> = nearness.union(towards).union([
        "у", "возле", "около", "от", "из", "на", "в", "вдоль", "за", "перед", "под", "напротив", "между",
        "by", "at", "on", "along", "from", "behind", "before", "opposite", "between", "of",
    ])
    private static let pronouns: Set<String> = ["его", "её", "ее", "их", "него", "неё", "нее", "них", "it", "them"]

    /// Things a brief has no word for, and things that go by one word and are
    /// several in the catalogue.
    private static let more: [(stem: String, kinds: [String])] = [
        ("патио", ["patio"]), ("террас", ["patio"]), ("patio", ["patio"]), ("terrace", ["patio"]),
        ("сара", ["shed", "barn"]), ("shed", ["shed"]), ("barn", ["barn"]), ("аккумулятор", ["battery-room"]), ("батаре", ["battery-room"]), ("battery", ["battery-room"]),
        ("инвертор", ["inverter-room"]), ("inverter", ["inverter-room"]), ("насос", ["pump"]), ("pump", ["pump"]),
        ("панел", ["solar-array"]), ("panels", ["solar-array"]), ("курятник", ["poultry-coop"]), ("козлятник", ["goat-shelter"]), ("хлев", ["cow-byre"]), ("коровник", ["cow-byre"]),
        ("свинарник", ["pigsty"]), ("крольчатник", ["rabbit-hutches"]), ("выгул", ["goat-paddock"]), ("пастбищ", ["cow-pasture", "goat-paddock"]),
    ]
    /// Whole words: "домашняя птица" is no house, and nor is a household.
    private static let house: Set<String> = ["дом", "дома", "дому", "домом", "доме", "домик", "домика", "домику", "house", "home"]
    private static let marks: [(stem: String, mark: Mark)] = [
        ("рек", .water), ("вод", .water), ("озер", .water), ("берег", .water), ("пруд", .water), ("river", .water), ("water", .water), ("lake", .water), ("shore", .water), ("bank", .water),
        ("ворот", .gate), ("калитк", .gate), ("дорог", .gate), ("улиц", .gate), ("въезд", .gate), ("gate", .gate), ("road", .gate), ("street", .gate),
    ]

    private static let kindsByKey: [String: [String]] = Dictionary(
        (Sizing.cropVocabulary + Sizing.infrastructureVocabulary).map { ($0.key, [$0.typeIds[0]]) } + Livestock.all.map { ($0.key, [$0.ground]) },
        uniquingKeysWith: { first, _ in first }
    )

    /// A word, and what it is doing in the sentence.
    private struct Word {
        enum Role: Equatable { case verb(Verb), manner(Verb), wish, hands, swap, denial, absence, joint, near, preposition, pronoun, number, thing([String]), mark(Mark), other
            var isMark: Bool { if case .mark = self { true } else { false } }
        }
        let text: String
        let role: Role
        /// Named as a place to go by, and by what kind of word.
        var place: String?

        var kinds: [String]? { if case let .thing(kinds) = role { kinds } else { nil } }
        var isSubject: Bool { kinds != nil && place == nil }
        var isTelling: Bool {
            switch role {
            case .verb, .manner, .wish, .hands, .swap, .denial, .absence: true
            default: false
            }
        }
    }

    private static func split(into clause: String) -> [Word] {
        var clause = clause.replacingOccurrences(of: "’", with: "'")
        clause = clause.replacingOccurrences(of: #"\b(do not|\w+n't)\b"#, with: "not", options: .regularExpression)
        for (from, to) in [("take away", "remove"), ("get rid of", "remove"), ("instead of", "instead"), ("по соседству с", "рядом")] {
            clause = clause.replacingOccurrences(of: from, with: to)
        }
        let texts = clause.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
        var words: [Word] = []
        for (index, text) in texts.enumerated() {
            let before = index > 0 ? texts[index - 1] : ""
            // Only what a word of place leads to: "к большому дому", "by the river".
            var lead: String?
            for word in words.reversed().prefix(3) {
                if word.role == .near || word.role == .preposition {
                    if word.text != "of" || words.dropLast(1).last?.role != .number { lead = word.text }
                    break
                }
                // "A couple of cows" are the cows.
                guard word.role == .other || word.role == .number else { break }
            }
            func starts(_ stems: [String]) -> Bool { stems.contains(where: text.hasPrefix) }
            let role: Word.Role
            if denials.contains(text) { role = .denial }
            else if absences.contains(text) { role = .absence }
            else if joints.contains(text) { role = .joint }
            else if nearness.contains(text) { role = .near }
            else if prepositions.contains(text) { role = .preposition }
            else if pronouns.contains(text) { role = .pronoun }
            else if BriefText.number(text) != nil { role = .number }
            else if lead != nil, let mark = marks.first(where: { text.hasPrefix($0.stem) })?.mark { role = .mark(mark) }
            else if let manner = manners.first(where: { text.hasPrefix($0.stem) })?.verb { role = .manner(manner) }
            else if starts(swaps) { role = .swap }
            else if starts(hands) { role = .hands }
            else if let verb = verbs.first(where: { text.hasPrefix($0.stem) })?.verb { role = .verb(verb) }
            else if house.contains(text) {
                // A hen house is for hens.
                role = words.last?.kinds == nil ? .thing(["house", "house-l"]) : .other
            } else if let kinds = more.first(where: { text.hasPrefix($0.stem) })?.kinds
                ?? BriefText.russian.first(where: { text.hasPrefix($0.stem) }).flatMap({ kindsByKey[$0.key] })
                ?? english(text, before: before) {
                // "Вертикальные грядки" are one thing, not two.
                let isSame = words.last?.kinds == kinds || kinds == ["raised-beds"] && words.last?.kinds == ["vertical-beds"]
                role = isSame ? .other : .thing(kinds)
            }
            else if starts(wishes) { role = .wish }
            else { role = .other }
            words.append(Word(text: text, role: role, place: lead))
        }
        return words
    }

    /// "Убери сарай и поставь теплицу" is two things to do, and "убери сарай и
    /// баню" is one.
    private static func parts(of words: [Word]) -> [[Word]] {
        var parts: [[Word]] = []
        for piece in words.split(whereSeparator: { $0.role == .joint }).map(Array.init) {
            guard let before = parts.last else { parts.append(piece); continue }
            let verb = piece.firstIndex(where: \.isTelling), thing = piece.firstIndex(where: \.isSubject)
            let isSaid = before.contains(where: \.isTelling), isPlaced = before.contains { $0.place != nil && ($0.kinds != nil || $0.role.isMark) }
            // "Баню и сарай убери": the verb is for both.
            let isShared = !isSaid && !isPlaced && verb.map { verb in thing.map { $0 < verb } ?? false } ?? true
            let isOwn = verb != nil || isPlaced && thing != nil && piece.contains { $0.place != nil }
            if isOwn, !isShared { parts.append(piece) } else { parts[parts.count - 1] += piece }
        }
        return parts
    }

    /// The commands in a text, and the clauses that are something else: how
    /// many people, what the fence is to be. A text with no command in it is
    /// wholly something else — a description of a place, for the form.
    ///
    /// What is not understood for certain is left alone. Something named only
    /// to say where, or in the same breath as "without", is never touched.
    public static func read(_ text: String) -> (commands: [Command], rest: String) {
        var commands: [Command] = [], rest: [String] = [], isTold = false, last: Verb?, them: [[String]] = []
        let clauses = text.lowercased().split(whereSeparator: { ",.;:!?\n".contains($0) }).map(String.init)
            .flatMap { $0.components(separatedBy: " but ") }.flatMap { $0.components(separatedBy: " но ") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for clause in clauses {
            for part in parts(of: split(into: clause)) {
                let said = part.map(\.text).joined(separator: " ")
                if BriefText.read(said).householdSize == nil, let read = understand(part, last: last, them: them) {
                    commands += read.commands
                    last = read.goesOn ?? last
                    them = read.commands.map(\.kinds)
                    isTold = isTold || read.isTold
                } else {
                    them = part.filter(\.isSubject).compactMap(\.kinds)
                    rest.append(said)
                }
            }
        }
        return isTold && !commands.isEmpty ? (commands, rest.joined(separator: ", ")) : ([], text)
    }

    /// `goesOn` is the verb that a list after a comma goes on with.
    private static func understand(_ part: [Word], last: Verb?, them: [[String]]) -> (commands: [Command], goesOn: Verb?, isTold: Bool)? {
        let subjects = part.filter(\.isSubject)
        var named = subjects.compactMap(\.kinds)
        if named.isEmpty, part.contains(where: { $0.role == .pronoun }) { named = them }

        func strong(_ words: some Sequence<Word>) -> [Verb] { words.compactMap { if case let .verb(verb) = $0.role { verb } else { nil } } }
        func manner(_ words: some Sequence<Word>) -> Verb? { words.lazy.compactMap { if case let .manner(verb) = $0.role { verb } else { nil } }.first }

        // One thing in place of another.
        if let swap = part.firstIndex(where: { $0.role == .swap }) {
            let all = part.compactMap(\.kinds)
            // "Баню вместо сарая", but "сарай замени на баню".
            let isInstead = part[swap].text.hasPrefix("вместо") || part[swap].text == "instead"
            guard let old = isInstead ? part[swap...].compactMap(\.kinds).first : all.first else { return nil }
            if all.count == 1, isInstead, part.contains(where: { $0.role == .pronoun }) { return ([Command(verb: .add, kinds: old)], nil, true) }
            guard all.count == 2, let new = all.first(where: { $0 != old }) else { return nil }
            return ([Command(verb: .replace, kinds: old, mark: .thing(new[0]))], nil, true)
        }

        // "Дом без бассейна" is about the pool.
        if let absence = part.firstIndex(where: { $0.role == .absence }) {
            let gone = part[absence...].filter(\.isSubject).compactMap(\.kinds)
            return gone.isEmpty ? nil : (gone.map { Command(verb: .remove, kinds: $0) }, last, true)
        }

        var verb: Verb?, mains = strong(part)
        if let denial = part.firstIndex(where: { $0.role == .denial }) {
            let next = part[(denial + 1)...].first?.text ?? "", denied = strong(part[denial...])
            if ["хвата", "забуд", "forget"].contains(where: next.hasPrefix) {
                verb = denied.first ?? .add
            } else if let denied = denied.first {
                // Not to be done is to be left as it is.
                verb = denied == .add ? .remove : .lock
            } else if part.contains(where: { $0.role == .hands }) {
                verb = .lock
            } else if manner(part[denial...]) != nil && !part[denial...].contains(where: { $0.role == .wish }) {
                return nil
            } else if part[denial].text == "нет" || part[(denial + 1)...].contains(where: { $0.role == .wish }) {
                verb = .remove
            } else {
                return nil
            }
            mains = []
        }
        // Two different things to do with nothing between them to say which is
        // to be done to what.
        guard Set(mains.map { "\($0)" }).count < 2 else { return nil }

        let to = part.last { $0.place.map(towards.contains) == true && ($0.kinds != nil || $0.role.isMark) }
        let by = part.last { $0.place != nil && ($0.kinds != nil || $0.role.isMark) }
        if verb == nil {
            if mains.first == .remove { verb = .remove } else if let manner = manner(part) { verb = manner } else if let main = mains.first { verb = main }
            else if to != nil || part.contains(where: { $0.role == .near }) { verb = by == nil ? nil : .near }
            else if part.contains(where: { $0.role == .wish }) { verb = .add }
        }
        let isTold = verb != nil
        guard !named.isEmpty, let does = verb ?? last else { return nil }

        let count = subjects.count == 1 ? zip(part, part.dropFirst()).first { $0.0.role == .number && $0.1.isSubject }.flatMap { BriefText.number($0.0.text) } : nil
        var command = Command(verb: does, kinds: [], mark: nil, count: count)
        if [.near, .away, .add, .another].contains(does) {
            // "Подальше от дома, к реке": where to matters more than where from.
            let place = to ?? by
            if to != nil, does == .away { command.verb = .near }
            if to == nil, does == .near, place?.place == "от" || place?.place == "from" { command.verb = .away }
            command.mark = place.flatMap { word in
                if case let .mark(mark) = word.role { mark } else { word.kinds.map { .thing($0[0]) } }
            }
            if command.mark == nil, [.near, .away].contains(does) { return nil }
        }
        return (named.map { var one = command; one.kinds = $0; return one }, part.contains { $0.role == .denial } ? last : does, isTold)
    }

    private static func english(_ word: String, before: String) -> [String]? {
        let found = TextParser.parse(before + " " + word)
        let known = TextParser.parse(before)
        let keys = (found.crops + found.animals + found.infrastructure).filter { !(known.crops + known.animals + known.infrastructure).contains($0) }
        return keys.first.flatMap { kindsByKey[$0] }
    }
}

extension ProjectModel {
    /// Does to the plan what was said, and says what came of each thing.
    @discardableResult
    public func carryOut(_ commands: [PlanCommands.Command], in variantID: Variant.ID) -> PlanCommands.Outcome {
        var outcome = PlanCommands.Outcome()
        for command in commands {
            guard let variant = variant(variantID) else { break }
            // The first of the kinds that is there, or the first to be had.
            let kind = command.kinds.first { kind in variant.objects.contains { $0.typeId == kind } }
            guard let kind else {
                let wanted = command.kinds[0]
                if [.add, .another].contains(command.verb) || command.mark != nil && command.verb == .near {
                    let point = command.mark.flatMap { place(of: $0, for: nil, in: variant) }
                    if let id = addObject(typeId: wanted, near: point, in: variantID) {
                        outcome.added.append(wanted)
                        if let count = command.count {
                            if Livestock.on(wanted) != nil { setHeads(count, of: id, in: variantID) }
                            else { _ = addObjects(count - 1, typeId: wanted, near: point, in: variantID) }
                        }
                        // A goat needs its shed as well as its paddock.
                        if let shelter = Livestock.on(wanted)?.shelter, !variant.objects.contains(where: { $0.typeId == shelter }),
                           let ground = self.variant(variantID)?.objects.first(where: { $0.id == id }) {
                            _ = addObject(typeId: shelter, near: ground.transform.center, in: variantID)
                        }
                    } else {
                        outcome.noRoom.append(wanted)
                    }
                } else {
                    outcome.absent.append(wanted)
                }
                continue
            }
            let animals = Livestock.on(kind)
            let all = variant.objects.filter { $0.typeId == kind || command.verb != .another && animals?.shelter == $0.typeId }
            let subjects = all.filter { $0.locked == (command.verb == .unlock) }
            guard !subjects.isEmpty else { outcome.locked.append(kind); continue }
            let ids = subjects.map(\.id)
            // "Добавь пять кур", "убери двух коз".
            if animals != nil, let count = command.count, [.add, .another, .remove].contains(command.verb), command.mark == nil, let ground = subjects.first(where: { $0.typeId == kind }) {
                let left = Int(ground.metadata["animalCount"]?.doubleValue ?? 0) + (command.verb == .remove ? -count : count)
                if left > 0 {
                    setHeads(left, of: ground.id, in: variantID)
                    outcome.changed.append(kind)
                    continue
                }
            }
            switch command.verb {
            case .add where command.count != nil:
                let point = command.mark.flatMap { place(of: $0, for: nil, in: variant) }
                if addObjects(command.count ?? 1, typeId: kind, near: point, in: variantID) > 0 { outcome.added.append(kind) } else { outcome.noRoom.append(kind) }
            case .add where command.mark == nil: outcome.present.append(kind)
            case .remove where command.count != nil && command.count! < ids.count:
                deleteObjects(Set(ids.suffix(max(1, command.count!))), in: variantID)
                outcome.removed.append(kind)
            case .replace:
                guard case let .thing(new)? = command.mark, let old = subjects.first else { continue }
                let before = document
                deleteObjects(Set(ids), in: variantID)
                if addObject(typeId: new, near: old.transform.center, in: variantID) != nil {
                    outcome.removed.append(kind)
                    outcome.added.append(new)
                } else {
                    // Nothing is given up for something there is no room for.
                    restore(before)
                    outcome.noRoom.append(new)
                }
            case .remove:
                deleteObjects(Set(ids), in: variantID)
                outcome.removed.append(kind)
            case .another:
                for _ in 0..<min(10, max(1, command.count ?? 1)) { duplicateObjects([ids[0]], in: variantID) }
                outcome.added.append(kind)
            case .rotate:
                for id in ids { rotateObject90(id, in: variantID) }
                outcome.changed.append(kind)
            case .lock, .unlock:
                for id in ids { toggleLock(id, in: variantID) }
                outcome.changed.append(kind)
            case .grow, .shrink:
                for subject in subjects {
                    guard let entry = ObjectLibrary[subject.typeId] else { continue }
                    let size = EditCommands.resizeTransform(entry: entry, current: subject.transform, grow: command.verb == .grow)
                    var transform = subject.transform
                    transform.width = size.width; transform.height = size.height
                    resizeObject(subject.id, in: variantID, to: transform)
                }
                outcome.changed.append(kind)
            case .add, .near, .away:
                var isMoved = false
                for subject in subjects {
                    guard let mark = command.mark, let now = self.variant(variantID), let point = place(of: mark, for: subject, in: now) else { continue }
                    let others = now.objects.filter { $0.id != subject.id }
                    let target: Transform?
                    if command.verb == .away {
                        var there = subject
                        there.transform = Transform(x: point.x, y: point.y, width: 1, height: 1)
                        target = EditCommands.findRepositionTarget(objects: now.objects, plot: document.plot, subject: subject, reference: there, mode: .away)
                    } else {
                        target = Placement.freeSpot(
                            for: subject.typeId, size: Size(width: subject.transform.width, height: subject.transform.height), near: point,
                            objects: others, plot: document.plot, rotationDeg: subject.transform.rotationDeg
                        )
                    }
                    guard let target else { continue }
                    moveObject(subject.id, in: variantID, to: target)
                    isMoved = true
                }
                if isMoved { outcome.moved.append(kind) } else { outcome.noRoom.append(kind) }
            }
        }
        return outcome
    }

    private func place(of mark: PlanCommands.Mark, for subject: PlanObject?, in variant: Variant) -> Point? {
        switch mark {
        case let .thing(kind): return variant.objects.first { $0.typeId == kind || kind == "house" && ObjectLibrary.houseTypeIDs.contains($0.typeId) }?.transform.center
        case .gate: return PathsAndFences.gate(objects: variant.objects, plot: document.plot)
        case .water:
            let from = subject?.transform.center ?? variant.objects.first { ObjectLibrary.houseTypeIDs.contains($0.typeId) }?.transform.center
            guard let from, let bank = WaterfrontModel.waterline(of: document.plot) else { return nil }
            return zip(bank, bank.dropFirst()).map { Polygon.project(from, onto: $0, $1) }.min { distance($0, from) < distance($1, from) }
        }
    }
}
