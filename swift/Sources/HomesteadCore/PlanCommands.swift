import Foundation
import HomesteadEngine

/// "Перенеси баню к реке, убери бассейн": what to do with the plan that is on
/// screen, said in English or Russian. The same bounded vocabulary as
/// `BriefText`, so the same words always do the same thing.
public enum PlanCommands {
    public enum Verb: Equatable, Sendable { case add, remove, another, rotate, lock, unlock, grow, shrink, near, away }

    /// Something to go by that need not be an object.
    public enum Mark: Equatable, Sendable { case thing(String), water, gate }

    public struct Command: Equatable, Sendable {
        public var verb: Verb
        /// Catalogue types, any of which the words may have meant.
        public var kinds: [String]
        public var mark: Mark?
    }

    /// What came of it, by the type of the thing.
    public struct Outcome: Equatable, Sendable {
        public var added: [String] = [], removed: [String] = [], moved: [String] = [], changed: [String] = []
        public var noRoom: [String] = [], locked: [String] = [], absent: [String] = []
        public var isEmpty: Bool { (added + removed + moved + changed + noRoom + locked + absent).isEmpty }
        public var didSomething: Bool { !(added + removed + moved + changed).isEmpty }
    }

    // MARK: - Reading

    private static let verbs: [(stem: String, verb: Verb)] = [
        ("убер", .remove), ("убра", .remove), ("удал", .remove), ("снес", .remove), ("убир", .remove), ("delete", .remove), ("remove", .remove), ("drop", .remove),
        ("открепи", .unlock), ("разблокир", .unlock), ("unlock", .unlock), ("закреп", .lock), ("зафиксир", .lock), ("заблокир", .lock), ("lock", .lock),
        ("поверн", .rotate), ("разверн", .rotate), ("rotate", .rotate), ("turn", .rotate),
        ("скопир", .another), ("продублир", .another), ("ещё", .another), ("еще", .another), ("duplicate", .another), ("copy", .another), ("another", .another), ("clone", .another),
        ("подальше", .away), ("дальше", .away), ("далеко", .away), ("отодвин", .away), ("away", .away), ("farther", .away), ("further", .away),
        ("побольше", .grow), ("больше", .grow), ("увелич", .grow), ("расшир", .grow), ("крупнее", .grow), ("bigger", .grow), ("larger", .grow), ("enlarge", .grow), ("expand", .grow),
        ("поменьше", .shrink), ("меньше", .shrink), ("уменьш", .shrink), ("smaller", .shrink), ("shrink", .shrink), ("reduce", .shrink),
        ("перенес", .near), ("передвин", .near), ("подвин", .near), ("сдвин", .near), ("перемест", .near), ("move", .near),
        ("добав", .add), ("завед", .add), ("постав", .add), ("постро", .add), ("посад", .add), ("add", .add), ("build", .add), ("plant", .add), ("put", .add),
    ]
    private static let places: Set<String> = ["ближе", "поближе", "рядом", "возле", "около", "у", "near", "closer", "beside", "by", "next"]
    private static let denials: Set<String> = ["без", "не", "нет", "no", "without", "not"]

    /// Things a brief has no word for, and things that go by one word and are
    /// several in the catalogue.
    private static let more: [(stem: String, kinds: [String])] = [
        ("дом", ["house", "house-l"]), ("house", ["house", "house-l"]), ("home", ["house", "house-l"]),
        ("патио", ["patio"]), ("террас", ["patio"]), ("patio", ["patio"]), ("terrace", ["patio"]),
        ("сара", ["shed", "barn"]), ("shed", ["shed"]), ("barn", ["barn"]), ("аккумулятор", ["battery-room"]), ("батаре", ["battery-room"]), ("battery", ["battery-room"]),
        ("инвертор", ["inverter-room"]), ("inverter", ["inverter-room"]), ("насос", ["pump"]), ("pump", ["pump"]),
        ("панел", ["solar-array"]), ("panels", ["solar-array"]), ("курятник", ["poultry-coop"]), ("козлятник", ["goat-shelter"]), ("хлев", ["cow-byre"]), ("коровник", ["cow-byre"]),
        ("свинарник", ["pigsty"]), ("крольчатник", ["rabbit-hutches"]), ("выгул", ["goat-paddock"]), ("пастбищ", ["cow-pasture", "goat-paddock"]),
    ]
    private static let marks: [(stem: String, mark: Mark)] = [
        ("рек", .water), ("вод", .water), ("озер", .water), ("берег", .water), ("пруд", .water), ("river", .water), ("water", .water), ("lake", .water), ("shore", .water), ("bank", .water),
        ("ворот", .gate), ("калитк", .gate), ("дорог", .gate), ("улиц", .gate), ("въезд", .gate), ("gate", .gate), ("road", .gate), ("street", .gate),
    ]

    private static let kindsByKey: [String: [String]] = Dictionary(
        (Sizing.cropVocabulary + Sizing.infrastructureVocabulary).map { ($0.key, [$0.typeIds[0]]) } + Livestock.all.map { ($0.key, [$0.ground]) },
        uniquingKeysWith: { first, _ in first }
    )

    /// The commands in a text, and the clauses that are something else: how
    /// many people, what the fence is to be. A text with no command in it is
    /// wholly something else — a description of a place, for the form.
    public static func read(_ text: String) -> (commands: [Command], rest: String) {
        var commands: [Command] = [], rest: [String] = [], isTold = false, last: Verb?
        let clauses = text.lowercased().split(whereSeparator: { ",.;!?\n".contains($0) }).map(String.init)
            .flatMap { $0.components(separatedBy: " but ") }.flatMap { $0.components(separatedBy: " но ") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for clause in clauses {
            let words = clause.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
            var verb = words.contains(where: denials.contains) ? Verb.remove : nil
            if verb == nil {
                let found = words.compactMap { word in verbs.first { word.hasPrefix($0.stem) }?.verb }
                // "Поставь подальше" is about where, whatever the first verb is.
                verb = found.first { [.away, .grow, .shrink, .another].contains($0) } ?? found.first
            }
            if verb != nil { isTold = true }
            let isPlaced = words.contains(where: places.contains) || verb == .near || verb == .away

            var things: [(kinds: [String], at: Int)] = [], mark: (Mark, Int)?
            for (index, word) in words.enumerated() {
                if verbs.contains(where: { word.hasPrefix($0.stem) }) { continue }
                if isPlaced, mark == nil, let found = marks.first(where: { word.hasPrefix($0.stem) }) { mark = (found.mark, index); continue }
                let kinds = more.first { word.hasPrefix($0.stem) }?.kinds
                    ?? BriefText.russian.first { word.hasPrefix($0.stem) }.flatMap { kindsByKey[$0.key] }
                    ?? english(word, before: index > 0 ? words[index - 1] : "")
                guard let kinds, !things.contains(where: { $0.kinds == kinds }) else { continue }
                // "Вертикальные грядки" are one thing, not two.
                if kinds == ["raised-beds"], things.last?.kinds == ["vertical-beds"] { continue }
                things.append((kinds, index))
            }

            // A number is how many head, a matter for the form.
            let isCounted = words.contains { Int($0) != nil }
            guard !things.isEmpty, !isCounted, BriefText.read(clause).householdSize == nil, let does = verb ?? last ?? (isPlaced ? .near : nil) else {
                rest.append(clause)
                continue
            }
            last = does == .remove && verb != nil && words.contains(where: denials.contains) ? last : does
            if isPlaced, does == .near || does == .away || does == .add {
                let place: Mark
                if let mark { place = mark.0 } else if things.count > 1 { place = .thing(things.removeLast().kinds[0]) } else { rest.append(clause); continue }
                commands += things.map { Command(verb: does, kinds: $0.kinds, mark: place) }
            } else {
                commands += things.map { Command(verb: does, kinds: $0.kinds) }
            }
        }
        return isTold ? (commands, rest.joined(separator: ", ")) : ([], text)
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
                    if let id = addObject(typeId: wanted, near: command.mark.flatMap { place(of: $0, for: nil, in: variant) }, in: variantID) {
                        outcome.added.append(wanted)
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
            switch command.verb {
            case .add where command.mark == nil: outcome.changed.append(kind)
            case .remove:
                deleteObjects(Set(ids), in: variantID)
                outcome.removed.append(kind)
            case .another:
                duplicateObjects([ids[0]], in: variantID)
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
