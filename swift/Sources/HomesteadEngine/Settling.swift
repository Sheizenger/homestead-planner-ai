import Foundation

/// A second look at a plan for a small plot.
///
/// Placement puts one thing after another and never takes anything back, so on
/// six ares the hens end up wherever the beds have left a hole. Here whatever
/// breaks a rule looks over the whole plot again, and what stands in its way
/// is found another place; a bed may get smaller for it. What found no room at
/// all is given some the same way. The house, the garage and what was pinned
/// stay where they are.
struct Settling {
    private struct Rule { let least: Double, weight: Double }
    /// Some of the things on the plan. A bit for each: a `Set` of numbers says
    /// the same, and hashing them took half the time it takes to make a plan.
    private struct Some: Sequence {
        static let most = 256
        private var bits: SIMD4<UInt64> = .zero
        init(_ members: some Sequence<Int> = []) { for i in members { insert(i) } }
        func contains(_ i: Int) -> Bool { bits[i >> 6] & (1 << UInt64(i & 63)) != 0 }
        mutating func insert(_ i: Int) { bits[i >> 6] |= 1 << UInt64(i & 63) }
        mutating func remove(_ i: Int) { bits[i >> 6] &= ~(1 << UInt64(i & 63)) }
        func isDisjoint(with other: Some) -> Bool { bits & other.bits == .zero }
        func makeIterator() -> AnyIterator<Int> {
            var i = -1
            return AnyIterator {
                repeat { i += 1 } while i < Some.most && !contains(i)
                return i < Some.most ? i : nil
            }
        }
    }
    /// Something and all that would do for it to stand near.
    private struct Tie { let subject: Int, to: [Int], among: Some, most: Double, weight: Double }

    /// Plots above this have room for everything as it is. Above a small one the
    /// search goes in longer strides: there half a metre decides nothing.
    static let largest = 12_000.0

    private let plot: Plot
    private let stride: Double
    private let isSquare: Bool
    private let bounds: Rect
    private let water: Rect?
    private let kept: [Rect]
    private let margins: [Double]
    private let setbacks: [[BoundarySetback]]
    private let rules: [[[Rule]]]
    private let ties: [[Tie]]
    private let isMovable: [Bool]
    private let isBed: [Bool]
    private let isOnRoof: [Bool]
    private let least: [Size]
    private let weights: [String: Double]
    private let sun: Shade.Sun
    /// How tall each of them is, and whether it wants the sun.
    private let heights: [Double], wantsSun: [Bool]
    private let soaks: [Bool], well: Int?, septic: Int?, house: Int?
    private let road: (Point, Point)?
    private var at: [Transform] { didSet { look() } }
    /// Where they stand, and how the light sees it: asked for a million times
    /// for every time something moves.
    private var boxes: [Rect] = [], seen: [Rect] = [], isTurned: [Bool] = []
    /// Asked for and standing nowhere yet.
    private var absent: Some

    /// The things that stand, moved, and which of `missing` still found no room.
    static func settle(_ objects: [PlanObject], missing: [PlanObject] = [], plot: Plot, region: RegulatoryRegion) -> (objects: [PlanObject], missing: Set<String>) {
        let all = objects + missing, out = Set(missing.map(\.id))
        guard var plan = Settling(all, absent: Some(objects.count..<all.count), plot: plot, region: region) else { return (objects, out) }
        for i in objects.count..<all.count { plan.bringIn(i) }
        for _ in 0..<16 where !plan.improve() { break }
        // Things have moved, and there may be a gap now.
        for i in Array(plan.absent) { plan.bringIn(i) }
        let still = plan.absent
        return (all.indices.filter { !still.contains($0) }.map { i in
            var object = all[i]
            object.transform = plan.at[i]
            return object
        }, Set(still.map { all[$0].id }))
    }

    private init?(_ objects: [PlanObject], absent: Some, plot: Plot, region: RegulatoryRegion) {
        self.absent = absent
        let entries = objects.compactMap { ObjectLibrary[$0.typeId] }
        guard entries.count == objects.count, objects.count <= Some.most, let bounds = plot.bounds else { return nil }
        self.plot = plot; self.bounds = bounds
        isSquare = plot.boundary.count == 4 && plot.boundary.allSatisfy { ($0.x == bounds.minX || $0.x == bounds.maxX) && ($0.y == bounds.minY || $0.y == bounds.maxY) }
        stride = Polygon.area(plot.boundary) > 1_800 ? 1.2 : 0.5
        water = WaterfrontModel.bounds(of: plot)
        kept = PathsAndFences.approaches(objects: objects.indices.filter { !absent.contains($0) }.map { objects[$0] }, plot: plot)
        at = objects.map(\.transform)
        margins = entries.map { Constraints.margin(for: $0, in: region, atLeast: Placement.boundaryMargin) }
        isMovable = zip(objects, entries).map { object, entry in
            !object.locked && !object.isRoofMounted && !ObjectLibrary.houseTypeIDs.contains(entry.id) && entry.id != "garage" && !Placement.waterLovingTypes.contains(entry.id)
        }
        isBed = entries.map { ($0.category == .foodAnnual || $0.category == .foodPerennial) && !ObjectLibrary.roofed.contains($0.id) }
        isOnRoof = objects.map(\.isRoofMounted)
        least = entries.map(\.minimumSize)
        sun = Shade.Sun(plot)
        road = PathsAndFences.roadSide(of: plot)
        heights = objects.map { $0.isRoofMounted ? 0 : Shade.height($0) }
        wantsSun = zip(objects, entries).map { !$0.isRoofMounted && $1.sunNeed == .full }
        soaks = entries.map { Warnings.soaking.contains($0.id) }
        well = entries.firstIndex { $0.id == "well" }
        septic = entries.firstIndex { $0.id == "septic" }
        house = entries.firstIndex { ObjectLibrary.houseTypeIDs.contains($0.id) }
        // As much as each counts in `Generate.faults`.
        func weight(_ id: String, _ severity: WarningSeverity) -> Double {
            switch severity {
            case .critical: return 100
            case .caution: return Constraints.norms.contains(id) ? 25 : 10
            case .info: return 1
            }
        }
        let every = Constraints.boundarySetbacks(for: region)
        setbacks = entries.map { entry in every.filter { Constraints.applies($0, to: entry, .corrected) } }
        let all = Constraints.all(for: region, policy: .corrected)
        let pairs = all.filter { ($0.kind == .separation || $0.kind == .safety) && $0.minDistance != nil }
        rules = objects.indices.map { i in
            objects.indices.map { j in
                guard i != j else { return [] }
                return pairs.compactMap { rule in
                    let applies = (Constraints.matches(entries[i], rule.subjectTypes) && Constraints.matches(entries[j], rule.relatedTypes))
                        || (Constraints.matches(entries[i], rule.relatedTypes) && Constraints.matches(entries[j], rule.subjectTypes))
                    guard applies, !objects[i].isRoofMounted, !objects[j].isRoofMounted else { return nil }
                    return Rule(least: rule.minDistance!, weight: weight(rule.id, rule.severity))
                }
            }
        }
        let nearby = all.filter { $0.kind == .adjacency && $0.maxDistance != nil }.flatMap { rule in
            objects.indices.filter { Constraints.matches(entries[$0], rule.subjectTypes) }.compactMap { i -> Tie? in
                let to = objects.indices.filter { $0 != i && Constraints.matches(entries[$0], rule.relatedTypes) }
                return to.isEmpty ? nil : Tie(subject: i, to: to, among: Some(to), most: rule.maxDistance!, weight: weight(rule.id, rule.severity))
            }
        }
        ties = objects.indices.map { i in nearby.filter { $0.subject == i || $0.among.contains(i) } }
        weights = every.reduce(into: [:]) { $0[$1.id] = weight($1.id, $1.severity) }
        look()
    }

    private mutating func look() {
        boxes = at.map(\.aabb)
        seen = at.map { Shade.seen($0, sun) }
        isTurned = at.map { !$0.isSquareOn }
    }

    /// `Constraints.separation`, from something standing at `t`.
    private func gap(_ t: Transform, _ box: Rect, _ j: Int) -> Double {
        if isTurned[j] || !t.isSquareOn { return Constraints.separation(t, at[j], .corrected) }
        let other = boxes[j]
        let across = max(0, box.minX - other.maxX, other.minX - box.maxX), along = max(0, box.minY - other.maxY, other.minY - box.maxY)
        return (across * across + along * along).squareRoot()
    }

    /// `Constraints.clearance`, which on a plot with four square corners is
    /// the distance to the nearest side.
    private func clearance(_ t: Transform, _ box: Rect, _ setback: BoundarySetback) -> Double? {
        if setback.isRoadOnly {
            guard let road else { return nil }
            return t.corners.reduce(.infinity) { min($0, distance($1, Polygon.project($1, onto: road.0, road.1))) }
        }
        guard isSquare, t.isSquareOn else { return Constraints.clearance(t, for: setback, on: plot, .corrected) }
        return max(0, min(box.minX - bounds.minX, bounds.maxX - box.maxX, box.minY - bounds.minY, bounds.maxY - box.maxY))
    }

    /// How much is wrong with `i` standing at `t`. Half a fault is for how far
    /// short it falls, so that nearly there is better than nowhere near.
    private func faults(_ i: Int, _ t: Transform, but others: Some = Some()) -> Double {
        var sum = 0.0
        let box = t.aabb
        for setback in setbacks[i] {
            guard let d = clearance(t, box, setback), d < setback.minDistanceM - 1e-6 else { continue }
            sum += weights[setback.id]! * (1 + 0.5 * (1 - max(0, d) / setback.minDistanceM))
        }
        for j in at.indices where !rules[i][j].isEmpty && !others.contains(j) && !absent.contains(j) {
            let d = gap(t, box, j)
            for rule in rules[i][j] {
                if d < rule.least { sum += rule.weight * (1 + 0.5 * (1 - d / rule.least)) }
            }
        }
        for tie in ties[i] where !others.contains(tie.subject) && !absent.contains(tie.subject) && tie.among.isDisjoint(with: others) {
            var d = Double.infinity
            for j in tie.to where !absent.contains(j) {
                d = min(d, tie.subject == i ? gap(t, box, j) : j == i ? gap(t, box, tie.subject) : gap(at[tie.subject], boxes[tie.subject], j))
            }
            guard d < .infinity else { continue }
            if d > tie.most { sum += tie.weight * (1 + 0.5 * min(1, d / tie.most - 1)) }
        }
        return sum + inShadow(i, t, but: others) + uphill(i, t, but: others)
    }

    /// Beds in the shadow of something, whichever of the two is being moved.
    private func inShadow(_ i: Int, _ t: Transform, but others: Some) -> Double {
        guard wantsSun[i] || heights[i] > 0 else { return 0 }
        var mine = 0.0, theirs = 0.0
        let box = Shade.seen(t, sun)
        for j in at.indices where j != i && !others.contains(j) && !absent.contains(j) {
            if wantsSun[i], heights[j] > 0 { mine += Shade.share(of: box, behind: seen[j], length: heights[j] * sun.reach) }
            if heights[i] > 0, wantsSun[j] { theirs += worth(ofShadow: Shade.share(of: seen[j], behind: box, length: heights[i] * sun.reach)) }
        }
        return worth(ofShadow: mine) + theirs
    }

    /// A corner in the shade is nothing to move a bed for.
    private func worth(ofShadow share: Double) -> Double { share < 0.15 ? 0 : min(1, share) * 8 }

    /// Waste runs downhill: into the septic, and not into the well.
    private func uphill(_ i: Int, _ t: Transform, but others: Some) -> Double {
        guard plot.elevation != nil, soaks[i] || i == well else { return 0 }
        func stands(_ j: Int?) -> Int? { j.flatMap { absent.contains($0) || others.contains($0) ? nil : $0 } }
        func level(_ t: Transform) -> Double { ElevationModel.elevation(on: plot, at: t.center) }
        var sum = 0.0
        if i == septic, let house = stands(house), level(t) > level(at[house]) + 0.05 { sum += 10 }
        let pairs = i == well ? at.indices.filter { soaks[$0] && stands($0) != nil }.map { (it: at[$0], well: t, isSeptic: $0 == septic) }
            : stands(well).map { [(it: t, well: at[$0], isSeptic: i == septic)] } ?? []
        for pair in pairs where level(pair.it) > level(pair.well) + 0.3 && Constraints.separation(pair.it, pair.well, .corrected) < 30 {
            sum += pair.isSeptic ? 10 : 1
        }
        return sum
    }

    private func fits(_ t: Transform, _ i: Int) -> Bool {
        let box = t.aabb
        guard box.minX >= bounds.minX, box.maxX <= bounds.maxX, box.minY >= bounds.minY, box.maxY <= bounds.maxY else { return false }
        if let water, box.overlaps(water) { return false }
        if kept.contains(where: { box.overlaps($0) }) { return false }
        // On a plot with four square corners the box says it all.
        if isSquare { return min(box.minX - bounds.minX, bounds.maxX - box.maxX, box.minY - bounds.minY, bounds.maxY - box.maxY) >= min(margins[i], Placement.boundaryMargin) }
        guard Polygon.contains(t, polygon: plot.boundary) else { return false }
        return (Constraints.boundaryClearance(t, boundary: plot.boundary, .corrected) ?? 0) >= min(margins[i], Placement.boundaryMargin)
    }

    /// `nil` when it is more than `most`, or something that has to stay.
    private func inTheWay(of t: Transform, _ i: Int, most: Int) -> [Int]? {
        let box = t.aabb
        var found: [Int] = []
        for j in boxes.indices where box.overlaps(boxes[j], margin: 1.2) && j != i && !isOnRoof[j] && !absent.contains(j) {
            guard found.count < most, isMovable[j] else { return nil }
            found.append(j)
        }
        return found
    }

    private func isClear(_ t: Transform, _ i: Int, but others: Some) -> Bool {
        let box = t.aabb
        for j in boxes.indices where box.overlaps(boxes[j], margin: 1.2) && j != i && !isOnRoof[j] && !absent.contains(j) && !others.contains(j) { return false }
        return true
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
                return Array(Swift.stride(from: low, through: high, by: step)) + [high]
            }
            let xs = line(bounds.minX + margin + box.width / 2 + 0.01, bounds.maxX - margin - box.width / 2 - 0.01)
            let ys = line(bounds.minY + margin + box.height / 2 + 0.01, bounds.maxY - margin - box.height / 2 - 0.01)
            return ys.flatMap { y in xs.map { x in Transform(x: x, y: y, width: turn.width, height: turn.height, rotationDeg: turn.rotationDeg) } }.filter { fits($0, i) }
        }
    }

    /// Finds a place for what has none, at its own size or a smaller one, and
    /// moves up to three things out of the way for it. Being left out counts
    /// for as much as it does against the whole plan.
    private mutating func bringIn(_ i: Int) {
        guard isMovable[i], absent.contains(i) else { return }
        absent.remove(i)
        let usual = at[i], worth = 100.0
        for shrink in [1, 0.8, 0.65] {
            let size = Size(width: max(usual.width * shrink, min(usual.width, least[i].width)), height: max(usual.height * shrink, min(usual.height, least[i].height)))
            var choices: [(spot: Transform, sum: Double, blocking: [Int])] = []
            for spot in spots(for: i, size: size, step: max(1, stride)) {
                guard let blocking = inTheWay(of: spot, i, most: 3) else { continue }
                let sum = faults(i, spot, but: Some(blocking)) + blocking.reduce(0) { $0 + (isBed[$1] ? 1 : 3) }
                if sum < worth * 0.6 { choices.append((spot, sum, blocking)) }
            }
            choices.sort { $0.sum < $1.sum }
            // What will not budge from one spot will not from the next: a few
            // tries at each neighbour, and not all of them at the first.
            var tried: [[Int]: [Transform]] = [:], count = 0
            for choice in choices {
                if count > 23 { break }
                let before = tried[choice.blocking] ?? []
                if before.count > 2 || before.contains(where: { distance($0.center, choice.spot.center) < 1.5 }) { continue }
                tried[choice.blocking] = before + [choice.spot]
                count += 1
                if put(i, at: choice.spot, moving: choice.blocking, now: worth * 0.6) { return }
            }
        }
        at[i] = usual
        absent.insert(i)
    }

    /// The first thing that can be bettered is. `false` when nothing can.
    private mutating func improve() -> Bool {
        let wrong = at.indices.filter { isMovable[$0] && !absent.contains($0) }.map { ($0, faults($0, at[$0])) }.filter { $0.1 >= 1 }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
        for (i, now) in wrong {
            var choices: [(spot: Transform, sum: Double, blocking: [Int])] = []
            for spot in spots(for: i, size: Size(width: at[i].width, height: at[i].height), step: stride) {
                guard let blocking = inTheWay(of: spot, i, most: 2) else { continue }
                // Not across the plot for nothing.
                let sum = faults(i, spot, but: Some(blocking)) + distance(spot.center, at[i].center) * 0.01 + Double(blocking.count)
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

    /// How a bed gives way: a strip off one side, or a little all round.
    private static let cuts = [(1, 1), (0.8, 1), (1, 0.8), (0.85, 0.85), (0.6, 1), (1, 0.6), (0.7, 0.7), (0.55, 0.55)].map { Size(width: $0.0, height: $0.1) }

    /// Puts `i` there if what is in its way goes somewhere else and there is
    /// less wrong for it all told.
    private mutating func put(_ i: Int, at spot: Transform, moving blocking: [Int], now: Double) -> Bool {
        let before = at, was = now + blocking.reduce(0) { $0 + faults($1, at[$1], but: Some([i])) }
        at[i] = spot
        var waiting = Some(blocking), lost = 0.0
        for j in blocking {
            let size = Size(width: at[j].width, height: at[j].height)
            var best: (spot: Transform, sum: Double)?
            for shrink in isBed[j] ? Self.cuts : [Size(width: 1, height: 1)] {
                let left = shrink.width * shrink.height
                let smaller = Size(width: size.width * shrink.width, height: size.height * shrink.height)
                if left < 1, min(smaller.width, smaller.height) < min(least[j].width, least[j].height) || max(smaller.width, smaller.height) < max(least[j].width, least[j].height) { continue }
                for t in spots(for: j, size: smaller, step: max(1, stride)) {
                    if !isClear(t, j, but: waiting) { continue }
                    let sum = faults(j, t, but: waiting) + (1 - left) * 20 + distance(t.center, before[j].center) * 0.01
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
