import Foundation

/// A second look at a plan for a small plot.
///
/// Placement puts one thing after another and never takes anything back, so on
/// six ares the hens end up wherever the beds have left a hole. Here whatever
/// breaks a rule looks over the whole plot again, and what stands in its way
/// is found another place; a bed may get smaller for it. The house, the garage
/// and what was pinned stay where they are.
struct Settling {
    private struct Rule { let least: Double?, most: Double?, weight: Double }

    /// Plots above this have room for everything as it is.
    static let largest = 2_400.0

    private let plot: Plot
    private let bounds: Rect
    private let water: Rect?
    private let kept: [Rect]
    private let margins: [Double]
    private let setbacks: [[BoundarySetback]]
    private let rules: [[[Rule]]]
    private let isMovable: [Bool]
    private let isBed: [Bool]
    private let isOnRoof: [Bool]
    private let least: [Size]
    private let weights: [String: Double]
    private var at: [Transform]

    static func settle(_ objects: [PlanObject], plot: Plot, region: RegulatoryRegion) -> [PlanObject] {
        guard var plan = Settling(objects, plot: plot, region: region) else { return objects }
        for _ in 0..<16 where !plan.improve() { break }
        return zip(objects, plan.at).map { object, transform in
            var object = object
            object.transform = transform
            return object
        }
    }

    private init?(_ objects: [PlanObject], plot: Plot, region: RegulatoryRegion) {
        let entries = objects.compactMap { ObjectLibrary[$0.typeId] }
        guard entries.count == objects.count, let bounds = plot.bounds else { return nil }
        self.plot = plot; self.bounds = bounds
        water = WaterfrontModel.bounds(of: plot)
        kept = PathsAndFences.approaches(objects: objects, plot: plot)
        at = objects.map(\.transform)
        margins = entries.map { Constraints.margin(for: $0, in: region, atLeast: Placement.boundaryMargin) }
        isMovable = zip(objects, entries).map { object, entry in
            !object.locked && !object.isRoofMounted && !ObjectLibrary.houseTypeIDs.contains(entry.id) && entry.id != "garage" && !Placement.waterLovingTypes.contains(entry.id)
        }
        isBed = entries.map { ($0.category == .foodAnnual || $0.category == .foodPerennial) && !ObjectLibrary.roofed.contains($0.id) }
        isOnRoof = objects.map(\.isRoofMounted)
        least = entries.map(\.minimumSize)
        // As much as each counts in `Generate.faults`.
        func weight(_ id: String, _ severity: WarningSeverity) -> Double {
            switch severity {
            case .critical: return 100
            case .caution: return Constraints.norms.contains(id) ? 25 : 10
            case .info: return 1
            }
        }
        let every = Constraints.boundarySetbacks(for: region)
        setbacks = entries.map { entry in every.filter { Constraints.matches(entry, $0.appliesTo) } }
        let pairs = Constraints.all(for: region, policy: .corrected).filter { $0.minDistance != nil || $0.maxDistance != nil }
        rules = objects.indices.map { i in
            objects.indices.map { j in
                guard i != j else { return [] }
                return pairs.compactMap { rule in
                    let applies = (Constraints.matches(entries[i], rule.subjectTypes) && Constraints.matches(entries[j], rule.relatedTypes))
                        || (Constraints.matches(entries[i], rule.relatedTypes) && Constraints.matches(entries[j], rule.subjectTypes))
                    let isApart = rule.kind == .separation || rule.kind == .safety
                    guard applies, isApart || rule.kind == .adjacency, !(isApart && (objects[i].isRoofMounted || objects[j].isRoofMounted)) else { return nil }
                    return Rule(least: isApart ? rule.minDistance : nil, most: isApart ? nil : rule.maxDistance, weight: weight(rule.id, rule.severity))
                }
            }
        }
        weights = every.reduce(into: [:]) { $0[$1.id] = weight($1.id, $1.severity) }
    }

    /// How much is wrong with `i` standing at `t`. Half a fault is for how far
    /// short it falls, so that nearly there is better than nowhere near.
    private func faults(_ i: Int, _ t: Transform, but others: Set<Int> = []) -> Double {
        var sum = 0.0
        for setback in setbacks[i] {
            guard let d = Constraints.clearance(t, for: setback, on: plot, .corrected), d < setback.minDistanceM - 1e-6 else { continue }
            sum += weights[setback.id]! * (1 + 0.5 * (1 - max(0, d) / setback.minDistanceM))
        }
        for j in at.indices where !rules[i][j].isEmpty && !others.contains(j) {
            let d = Constraints.separation(t, at[j], .corrected)
            for rule in rules[i][j] {
                if let least = rule.least, d < least { sum += rule.weight * (1 + 0.5 * (1 - d / least)) }
                if let most = rule.most, d > most { sum += rule.weight * (1 + 0.5 * min(1, d / most - 1)) }
            }
        }
        return sum
    }

    private func fits(_ t: Transform, _ i: Int) -> Bool {
        let box = t.aabb
        guard box.minX >= bounds.minX, box.maxX <= bounds.maxX, box.minY >= bounds.minY, box.maxY <= bounds.maxY else { return false }
        if let water, box.overlaps(water) { return false }
        if kept.contains(where: { box.overlaps($0) }) { return false }
        guard Polygon.contains(t, polygon: plot.boundary) else { return false }
        return (Constraints.boundaryClearance(t, boundary: plot.boundary, .corrected) ?? 0) >= min(margins[i], Placement.boundaryMargin)
    }

    private func inTheWay(of t: Transform, _ i: Int) -> [Int] {
        let box = t.aabb
        return at.indices.filter { $0 != i && !isOnRoof[$0] && box.overlaps(at[$0].aabb, margin: 1.2) }
    }

    /// Everywhere something of this size could go, half a metre apart and flush
    /// with either side.
    private func spots(for i: Int, size: Size, step: Double) -> [Transform] {
        let now = at[i], margin = margins[i]
        var turns = [Transform(x: 0, y: 0, width: size.width, height: size.height, rotationDeg: now.rotationDeg)]
        if abs(size.width - size.height) > 0.1 {
            turns.append(isBed[i]
                ? Transform(x: 0, y: 0, width: size.height, height: size.width, rotationDeg: now.rotationDeg)
                : Transform(x: 0, y: 0, width: size.width, height: size.height, rotationDeg: (now.rotationDeg + 90).truncatingRemainder(dividingBy: 180)))
        }
        return turns.flatMap { turn -> [Transform] in
            let box = turn.aabb
            func line(_ low: Double, _ high: Double) -> [Double] {
                guard high >= low else { return [] }
                return Array(stride(from: low, through: high, by: step)) + [high]
            }
            let xs = line(bounds.minX + margin + box.width / 2 + 0.01, bounds.maxX - margin - box.width / 2 - 0.01)
            let ys = line(bounds.minY + margin + box.height / 2 + 0.01, bounds.maxY - margin - box.height / 2 - 0.01)
            return ys.flatMap { y in xs.map { x in Transform(x: x, y: y, width: turn.width, height: turn.height, rotationDeg: turn.rotationDeg) } }.filter { fits($0, i) }
        }
    }

    /// The first thing that can be bettered is. `false` when nothing can.
    private mutating func improve() -> Bool {
        let wrong = at.indices.filter { isMovable[$0] }.map { ($0, faults($0, at[$0])) }.filter { $0.1 >= 1 }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
        for (i, now) in wrong {
            var choices: [(spot: Transform, sum: Double, blocking: [Int])] = []
            for spot in spots(for: i, size: Size(width: at[i].width, height: at[i].height), step: 0.5) {
                let blocking = inTheWay(of: spot, i)
                guard blocking.count < 3, blocking.allSatisfy({ isMovable[$0] }) else { continue }
                // Not across the plot for nothing.
                let sum = faults(i, spot, but: Set(blocking)) + distance(spot.center, at[i].center) * 0.01 + Double(blocking.count)
                if sum < now - 0.6 { choices.append((spot, sum, blocking)) }
            }
            choices.sort { $0.sum < $1.sum }
            if let free = choices.first(where: { $0.blocking.isEmpty }), free.sum < (choices.first?.sum ?? 0) + 1.5 {
                at[i] = free.spot
                return true
            }
            // A few that differ, not twenty half a metre apart.
            var tried: [Transform] = []
            for choice in choices {
                if tried.count > 7 { break }
                if tried.contains(where: { distance($0.center, choice.spot.center) < 1.5 }) { continue }
                tried.append(choice.spot)
                if put(i, at: choice.spot, moving: choice.blocking, now: now) { return true }
            }
        }
        return false
    }

    /// Puts `i` there if what is in its way goes somewhere else and there is
    /// less wrong for it all told.
    private mutating func put(_ i: Int, at spot: Transform, moving blocking: [Int], now: Double) -> Bool {
        let before = at, was = now + blocking.reduce(0) { $0 + faults($1, at[$1], but: [i]) }
        at[i] = spot
        var waiting = Set(blocking), lost = 0.0
        for j in blocking {
            let size = Size(width: at[j].width, height: at[j].height)
            var best: (spot: Transform, sum: Double)?
            for shrink in isBed[j] ? [1, 0.85, 0.7, 0.55] : [1] {
                let smaller = Size(width: size.width * shrink, height: size.height * shrink)
                if shrink < 1, min(smaller.width, smaller.height) < min(least[j].width, least[j].height) || max(smaller.width, smaller.height) < max(least[j].width, least[j].height) { break }
                for t in spots(for: j, size: smaller, step: 1) {
                    if !inTheWay(of: t, j).allSatisfy({ waiting.contains($0) }) { continue }
                    let sum = faults(j, t, but: waiting) + (1 - shrink * shrink) * 20 + distance(t.center, before[j].center) * 0.01
                    if sum < best?.sum ?? .infinity { best = (t, sum) }
                }
                if best != nil { break }
            }
            guard let best else { at = before; return false }
            at[j] = best.spot
            waiting.remove(j)
            lost += best.sum
        }
        if faults(i, spot) + lost < was - 0.6 { return true }
        at = before
        return false
    }
}
