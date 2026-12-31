import Foundation

/// The autoplanning search, ported from `src/engine/placement.ts`.
///
/// This is the highest-risk file in the whole port. A single shared RNG
/// stream feeds both the candidate-position jitter and the object-id suffix,
/// and every candidate the search grid visits draws from it — including ones
/// rejected a moment later — so the loop structure has to visit the same grid
/// points, in the same order, drawing at the same points, as the original.
/// One skipped or extra iteration desyncs every draw after it, and with it
/// every object placed afterward. `PlacementTests` checks this the only way
/// that actually proves it: byte-for-byte equality against `placement.json`,
/// generated straight from `placeObjects` itself, ids included — a matching
/// id is what proves the draw sequence stayed aligned this far.
public enum Placement {
    public struct Result: Equatable, Sendable {
        public var objects: [PlanObject]
        public var unplaced: [Sizing.ProgramItem]
    }

    /// How closely a plan may be packed.
    public enum Packing: CaseIterable, Sendable {
        /// Every distance kept, and room to breathe where the plot allows.
        case roomy
        /// Only the distances that must be kept.
        case close
        /// Things stand a path's width apart and the ground is shared out, so
        /// that on 600 m² there is still a garden.
        case tight
    }

    private struct ModeWeights {
        var access: Double
        var separation: Double
        var sun: Double
        var beauty: Double
    }

    private struct LayoutParams {
        var spacingPad: Double
        var comfortDist: Double
        var compactPullScale: Double
    }

    private struct Candidate {
        var transform: Transform
        var score: Double
        var reasons: [String]
    }

    /// Fraction of the house footprint realistically usable for roof-mount PV
    /// (one south-facing slope, minus dormers/chimneys/valleys) — a coarse
    /// stand-in for a real roof-plane model.
    private static let roofUsableFraction = 0.5

    /// How much harder a near-total separation failure is penalised than a
    /// near-miss. Chosen from a 144-plan sweep (`SeparationQualityTests` runs
    /// a smaller version of it); the total shortfall across the sweep falls
    /// monotonically as this rises, so the value is set by what it costs
    /// rather than by where it stops helping:
    ///
    ///     gain   shortfall   path length   unplaced
    ///        0     985.8 m       23684 m          1
    ///        3     661.3 m       24313 m          0
    ///        8     487.6 m       24520 m          0
    ///       12     408.2 m       24641 m          0
    ///       20     330.1 m       24546 m          1
    ///
    /// 12 is the last point that still fits the whole program: past it the
    /// penalty starts outbidding placement itself and an item goes unplaced,
    /// which is a worse plan than a close one. Paths grow 4% along the way —
    /// the real cost of keeping things apart, and a deliberate trade.
    ///
    /// 0 under `.frozen`, which is the flat penalty the fixtures are pinned
    /// against: the policy covers how a shortfall is *weighed* as well as how
    /// it is measured, because changing only the measurement still moves every
    /// fixture.
    /// 0 under `.frozen`, which is the flat pull the fixtures are pinned
    /// against. Chosen by the same method as its separation counterpart — a
    /// sweep, with the counter-metric being how far the pool ends up from the
    /// house and how many adjacency warnings survive.
    private static func adjacencyExcessGain(_ policy: Constraints.SeparationPolicy) -> Double {
        switch policy {
        case .frozen: return 0
        // Swept on eight plans, measuring how far the pool ends up from the
        // house: 35 m worst case flat, 29 m at this value, and no further
        // improvement past it.
        case .corrected: return 6
        }
    }

    private static func separationShortfallGain(_ policy: Constraints.SeparationPolicy) -> Double {
        switch policy {
        case .frozen: return 0
        case .corrected: return 12
        }
    }

    /// Belong on/right at the water and are the only types allowed inside the
    /// waterfront strip — everything else is excluded from it. Public because
    /// placement *drops* these when the plot has no waterfront, and a UI that
    /// offers them needs to be able to say so rather than let them vanish.
    public static let waterLovingTypes: Set<String> = ["dock", "micro-hydro"]

    /// Categories that read as "private/technical" and shouldn't crowd the
    /// direct house-to-gate approach — the one strip of yard every visitor
    /// actually sees and walks through.
    private static let frontAvoidCategories: Set<ObjectCategory> = [.utility, .water, .energy, .storage, .animal, .leisure]
    private static let sideYardCategories: Set<ObjectCategory> = [.utility, .water, .energy]

    /// Coarse placement tiers: structures/utilities go first as spatial
    /// anchors, then animals, then food zones, then incidental extras. Within
    /// a tier, items place largest-first so big fields claim open space
    /// before small beds nibble at what's left — plain priority-order
    /// placement otherwise starves large production-scaled fields that
    /// happen to sort late.
    private static let placementTiers: [[String]] = [
        ["house", "house-l"],
        ["garage", "shed", "barn", "cellar", "woodshed", "workshop"],
        ["well", "pump", "septic", "water-tank", "rainwater-cistern", "solar-array", "battery-room", "inverter-room", "generator", "micro-hydro", "dock"],
        // Greenhouses/hydroponics need both sun AND close utility hookups —
        // their own tier right after utilities, rather than lumped in with
        // the big annual fields below, so they get first pick of a spot
        // satisfying both instead of large fields claiming all the good
        // ground first.
        ["greenhouse", "hydroponic-tower"],
        ["goat-shelter", "goat-paddock", "poultry-coop", "apiary", "rabbit-hutches", "pigsty", "cow-byre", "cow-pasture"],
        ["raised-beds", "vertical-beds", "vegetable-area", "potato-area", "grain-field", "orchard-trees", "berry-rows", "vineyard"],
        ["compost", "patio", "pool", "gazebo", "banya", "smokehouse"],
        // Last, on what is left: they go anywhere.
        ["hay-meadow", "woodlot"],
    ]

    private static let dailyBeds: Set<String> = ["raised-beds", "vertical-beds", "vegetable-area"]
    private static let beds: Set<String> = ["raised-beds", "vertical-beds", "vegetable-area", "potato-area", "berry-rows", "greenhouse"]

    private static func tier(of typeId: String) -> Int {
        placementTiers.firstIndex { $0.contains(typeId) } ?? placementTiers.count
    }

    private static let modeWeights: [PlanningMode: ModeWeights] = [
        .productionMax: ModeWeights(access: 1, separation: 1, sun: 2.2, beauty: 0.2),
        .minimumMaintenance: ModeWeights(access: 2.2, separation: 0.8, sun: 1, beauty: 0.3),
        .beautyBalanced: ModeWeights(access: 1.2, separation: 1.1, sun: 1.2, beauty: 1.8),
        .safetyFirst: ModeWeights(access: 1, separation: 2.2, sun: 1, beauty: 0.3),
    ]

    public static func placeObjects(
        plot: Plot,
        program: [Sizing.ProgramItem],
        mode: PlanningMode,
        seed: Int,
        region: RegulatoryRegion = .generic,
        policy: Constraints.SeparationPolicy = .corrected,
        packing: Packing = .roomy,
        keeping kept: [PlanObject] = []
    ) -> Result {
        let rand = RandomStream(seed: seed)
        let bounds = plot.bounds ?? Rect(minX: 0, minY: 0, width: 0, height: 0)
        let plotW = bounds.width
        let plotH = bounds.height
        let step = max(1.2, min(plotW, plotH) / 28)
        let weights = modeWeights[mode]!

        // How much slack the plot has relative to the requested program: 0
        // means the program nearly fills the plot (pack tight), higher means
        // real room to spare. The same program on a much bigger plot should
        // read as more spread out, not identically cramped.
        let plotArea = Polygon.area(plot.boundary)
        let programArea = program.reduce(0.0) { $0 + $1.size.width * $1.size.height * Double($1.count) }
        let slackRatio = plotArea > 0 ? min(1, max(0, (plotArea - programArea) / plotArea)) : 0
        let layout = LayoutParams(
            spacingPad: packing == .tight ? 1.2 : 1.2 + slackRatio * 5,
            comfortDist: 10 + slackRatio * 8,
            compactPullScale: 0.15 * (1 - slackRatio * 0.75)
        )

        // A stable sort with an explicit tie-break: JavaScript's `sort` is
        // stable and Swift's is not, and the comparator ties whenever two
        // items share a tier and an area — routine among same-type crops.
        var sorted = program.enumerated().sorted { lhs, rhs in
            let tierDiff = tier(of: lhs.element.typeId) - tier(of: rhs.element.typeId)
            if tierDiff != 0 { return tierDiff < 0 }
            let areaDiff = (rhs.element.size.width * rhs.element.size.height) - (lhs.element.size.width * lhs.element.size.height)
            if areaDiff != 0 { return areaDiff < 0 }
            return lhs.offset < rhs.offset
        }.map(\.element)
        if packing == .tight {
            // What is hardest to site, then the beds, then everything small.
            let rank = Dictionary(uniqueKeysWithValues: (["septic", "well"] as [String]).map { ($0, 1) })
            func turn(_ item: Sizing.ProgramItem) -> Int {
                let entry = ObjectLibrary[item.typeId]
                if ObjectLibrary.houseTypeIDs.contains(item.typeId) || item.typeId == "garage" { return 0 }
                return rank[item.typeId] ?? (entry?.category == .foodAnnual || entry?.category == .foodPerennial ? 2 : 3)
            }
            sorted = (0...3).flatMap { now in sorted.filter { turn($0) == now } }
        }
        if policy == .corrected {
            // What is weeded and picked every day comes before the animals and
            // the fields, which can be further off and take the near ground.
            if packing != .tight, let first = sorted.firstIndex(where: { tier(of: $0.typeId) >= 4 }) {
                let daily = sorted[first...].filter { dailyBeds.contains($0.typeId) }
                sorted = sorted[..<first] + daily + sorted[first...].filter { !dailyBeds.contains($0.typeId) }
            }
            sorted = anchored(sorted)
        }
        // The bank is what the gazebo and the bathhouse are for, and there is
        // none of it left once the beds are down.
        if policy == .corrected, plot.waterfront != nil, let after = sorted.lastIndex(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) || $0.typeId == "garage" }) {
            let ashore = sorted[(after + 1)...].filter { ["gazebo", "banya"].contains($0.typeId) }
            sorted = sorted[...after] + ashore + sorted[(after + 1)...].filter { !["gazebo", "banya"].contains($0.typeId) }
        }
        let cares: [Care] = policy == .frozen ? [.hardRules] : packing == .close ? [.norms, .hardRules]
            : packing == .tight ? [.distancesAndTies, .distances, .norms, .hardRules] : [.distancesAndTies, .tiesCloseIn, .distances, .norms, .hardRules]

        var placed: [PlanObject] = plot.existingObjects.map { existing in
            let category = ObjectLibrary[existing.type]?.category ?? .residential
            return PlanObject(
                id: existing.id,
                typeId: existing.type,
                category: category,
                transform: existing.transform,
                label: existing.label,
                locked: true,
                layerId: category,
                metadata: existing.metadata ?? [:]
            )
        } + kept
        var unplaced: [Sizing.ProgramItem] = []

        var houseCenter: Transform? = placed.first { ObjectLibrary.houseTypeIDs.contains($0.typeId) }?.transform
        let waterfrontBounds = WaterfrontModel.bounds(of: plot)

        /// Where the plan enters the plot. The same function `PathsAndFences`
        /// routes the driveway to, so the garage is pulled toward the point
        /// the drive will actually arrive from rather than a guess at it.
        func gate(_ house: Transform?) -> Point? {
            guard let house else { return nil }
            return PathsAndFences.findGatePoint(
                boundary: plot.boundary,
                houseCenter: house.center,
                waterfrontBounds: waterfrontBounds
            )
        }

        for item in sorted {
            guard let entry = ObjectLibrary[item.typeId] else { continue }
            var width = item.size.width
            var height = item.size.height

            if waterLovingTypes.contains(item.typeId), waterfrontBounds == nil {
                // A dock or micro-hydro turbine was requested but no
                // waterfront is configured — nowhere sensible to put it.
                unplaced.append(item)
                continue
            }

            // A pier runs out from the bank, not along it. The generic search
            // treats a dock like any other box: it tried both orientations,
            // scored them on access and sun like a shed, and parked a 2.5 x 6
            // pier broadside in the middle of the river with a path walking up
            // to its long edge. Where a dock goes is not a search problem — it
            // is determined by which edge the water is on.
            if item.typeId == "dock", policy == .corrected,
               let water = waterfrontBounds, let waterfront = plot.waterfront, let bounds = plot.bounds {
                let long = max(width, height)
                let narrow = min(width, height)
                let reach = min(long, (waterfront.edge == .north || waterfront.edge == .south ? water.height : water.width) * 0.9)
                let anchor = houseCenter ?? Transform(x: bounds.midX, y: bounds.midY, width: 0, height: 0)

                // Straight out from the bank `along` it from the house.
                let isAcross = waterfront.edge == .north || waterfront.edge == .south
                func pier(_ along: Double) -> Transform {
                    let x = clamp(anchor.x + along, bounds.minX + narrow / 2, bounds.maxX - narrow / 2)
                    let y = clamp(anchor.y + along, bounds.minY + narrow / 2, bounds.maxY - narrow / 2)
                    switch waterfront.edge {
                    case .north: return Transform(x: x, y: water.maxY - reach / 2, width: narrow, height: reach)
                    case .south: return Transform(x: x, y: water.minY + reach / 2, width: narrow, height: reach)
                    case .west: return Transform(x: water.maxX - reach / 2, y: y, width: reach, height: narrow)
                    case .east: return Transform(x: water.minX + reach / 2, y: y, width: reach, height: narrow)
                    }
                }
                // Opposite the house, unless something stands there already.
                let span = isAcross ? bounds.width : bounds.height
                let places: [Double] = [0] + stride(from: 1.0, through: span, by: 1).flatMap { [$0, -$0] }
                guard let transform = places.lazy.map(pier).first(where: { spot in
                    !placed.contains { !$0.isRoofMounted && spot.aabb.overlaps($0.transform.aabb, margin: 0.5) }
                }) else {
                    unplaced.append(item)
                    continue
                }

                var metadata = item.metadata
                metadata["rationaleTokens"] = .array([.string("onWater")])
                placed.append(PlanObject(
                    id: "obj-\(item.typeId)-\(placed.count)-\(Int(floor(rand.next() * 1e6)))",
                    typeId: item.typeId,
                    category: entry.category,
                    transform: transform,
                    label: entry.label,
                    locked: false,
                    layerId: entry.category,
                    metadata: metadata
                ))
                continue
            }

            if item.typeId == "solar-array", let house = houseCenter {
                // An L has its panels on the longer wing, not over the courtyard.
                let isL = policy == .corrected && placed.first { ObjectLibrary.houseTypeIDs.contains($0.typeId) }?.typeId == "house-l"
                let house = isL ? LShape.wings(of: house).main : house
                let roofArea = house.width * house.height * roofUsableFraction, wanted = width * height
                // Most of what was asked is better on the roof than all of it
                // on the ground, and on a small plot so is a part.
                let isEnough = policy == .corrected ? roofArea >= wanted * (Polygon.area(plot.boundary) < smallPlot ? 0.3 : 0.6) : wanted <= roofArea
                if isEnough {
                    let area = min(wanted, roofArea)
                    let roofH = min(height, house.height * (policy == .corrected && area < wanted ? 0.6 : 0.8))
                    let roofW = isL || area < wanted ? min(house.width * 0.9, area / roofH) : min(width, house.width * 0.8)
                    var metadata = item.metadata
                    metadata["roofMounted"] = .bool(true)
                    metadata["rationaleTokens"] = .array([.string("roofMounted")])
                    placed.append(PlanObject(
                        id: "obj-\(item.typeId)-\(placed.count)-\(Int(floor(rand.next() * 1e6)))",
                        typeId: item.typeId,
                        category: entry.category,
                        transform: Transform(
                            x: house.x + (house.width - roofW) * 0.2,
                            y: house.y - (house.height - roofH) * 0.2,
                            width: roofW,
                            height: roofH,
                            rotationDeg: house.rotationDeg
                        ),
                        label: entry.label,
                        locked: false,
                        layerId: entry.category,
                        metadata: metadata
                    ))
                    continue
                }
            }

            if item.typeId == "solar-array", policy == .corrected {
                // On the ground the rows stand apart, out of one another's shadow.
                width *= 1.38; height *= 1.38
            }

            let isWaterLoving = waterLovingTypes.contains(item.typeId)
            // Dock/micro-hydro search only the waterfront strip itself (they
            // belong on the water); everything else is hard-excluded from
            // that strip so a barn or vegetable bed never lands in the river.
            let searchBounds = isWaterLoving ? waterfrontBounds! : bounds
            let avoidBounds = isWaterLoving ? nil : waterfrontBounds

            // Every distance the plan will be judged on, if there is anywhere
            // that keeps them all; then without insisting on what should be
            // close together; then only what must be kept; then the same again for something smaller. Without the first step the
            // house stood two metres from the fence and the plan opened with a
            // warning about it.
            let approaches = policy == .corrected ? PathsAndFences.approaches(objects: placed, plot: plot) : []
            var best: Candidate?
            // The house goes first, and in the middle of a narrow plot it
            // would shut the garage up behind it.
            let leavesRoomForGarage = policy == .corrected && ObjectLibrary.houseTypeIDs.contains(entry.id) && sorted.contains { $0.typeId == "garage" }
            // Smaller rather than in front of the garage, and not at all rather
            // than there: a garage with a patio across its door is no garage.
            // Straight in from the road at any size, before turning in at full.
            let least = policy == .corrected ? entry.minimumSize : Size(width: 0, height: 0)
            search: for isStraight in policy == .corrected && entry.id == "garage" ? [true, false] : [false] {
                for shrink in [1, 0.8, 0.6, 0.45] {
                    for care in cares {
                        best = searchBestCandidate(
                            plot: plot, bounds: searchBounds, step: step,
                            width: max(width * shrink, min(width, least.width)), height: max(height * shrink, min(height, least.height)),
                            entry: entry, placed: placed, houseCenter: houseCenter, weights: weights,
                            rand: rand, layout: layout, avoidBounds: avoidBounds, region: region,
                            policy: policy, gate: gate(houseCenter), care: care, approaches: approaches,
                            leavesRoomForGarage: leavesRoomForGarage, isStraightIn: isStraight, seed: seed
                        )
                        if best != nil { break search }
                    }
                }
            }
            guard let chosen = best else {
                unplaced.append(item)
                continue
            }

            var metadata = item.metadata
            metadata["rationaleTokens"] = .array(orderedUnique(chosen.reasons).map(JSONValue.string))
            let object = PlanObject(
                id: "obj-\(item.typeId)-\(placed.count)-\(Int(floor(rand.next() * 1e6)))",
                typeId: item.typeId,
                category: entry.category,
                transform: chosen.transform,
                label: entry.label,
                locked: false,
                layerId: entry.category,
                metadata: metadata
            )
            placed.append(object)
            if ObjectLibrary.houseTypeIDs.contains(item.typeId) { houseCenter = object.transform }
        }

        return Result(objects: placed, unplaced: unplaced)
    }

    private static func orderedUnique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values where seen.insert(value).inserted { result.append(value) }
        return result
    }

    /// How hard the garage is pulled toward the gate. Swept on eight plans:
    /// 19.6 m from the gate with no pull, 13.8 m with it, and flat from a
    /// pull of 1 upward — past that the setback from the boundary and the
    /// house's own road-facing bias are what bind, not this.
    private static let garageGatePull = 2.0

    /// The free ground nearest to `point` that takes something of this size.
    ///
    /// Tries first for a spot that also keeps every required distance, and
    /// settles for one that merely overlaps nothing: the user asked for the
    /// object, and a warning about it is more use than a refusal.
    public static func freeSpot(
        for typeId: String, size: Size, near point: Point, objects: [PlanObject], plot: Plot, rotationDeg: Double = 0
    ) -> Transform? {
        guard let entry = ObjectLibrary[typeId], let bounds = plot.bounds else { return nil }
        let water = WaterfrontModel.bounds(of: plot)
        let afloat = waterLovingTypes.contains(typeId)
        if afloat, water == nil { return nil }
        let area = afloat ? water! : bounds
        let rules = Constraints.all(for: plot.regulatoryRegion ?? .generic, policy: .corrected)
            .filter { $0.hard && ($0.kind == .separation || $0.kind == .safety) }
        let ground = objects.filter { !$0.isRoofMounted }

        func keepsDistances(_ transform: Transform) -> Bool {
            !rules.contains { rule in
                guard let minimum = rule.minDistance else { return false }
                return ground.contains { other in
                    guard let otherEntry = ObjectLibrary[other.typeId] else { return false }
                    let applies = (Constraints.matches(entry, rule.subjectTypes) && Constraints.matches(otherEntry, rule.relatedTypes))
                        || (Constraints.matches(entry, rule.relatedTypes) && Constraints.matches(otherEntry, rule.subjectTypes))
                    return applies && Constraints.separation(transform, other.transform, .corrected) < minimum
                }
            }
        }

        let step = max(0.5, min(area.width, area.height) / 60)
        var nearest: (distance: Double, transform: Transform)?
        var compliant: (distance: Double, transform: Transform)?
        for rotation in size.width == size.height ? [rotationDeg] : [rotationDeg, rotationDeg + 90] {
            var y = area.minY + step / 2
            while y < area.maxY {
                var x = area.minX + step / 2
                while x < area.maxX {
                    let away = distance(Point(x: x, y: y), point)
                    let candidate = Transform(x: x, y: y, width: size.width, height: size.height, rotationDeg: rotation.truncatingRemainder(dividingBy: 360))
                    x += step
                    if let compliant, away >= compliant.distance { continue }
                    let box = candidate.aabb
                    guard box.minX >= bounds.minX, box.maxX <= bounds.maxX, box.minY >= bounds.minY, box.maxY <= bounds.maxY,
                          Polygon.contains(candidate, polygon: plot.boundary) else { continue }
                    if !afloat {
                        if let water, box.overlaps(water) { continue }
                        if let clear = Constraints.boundaryClearance(candidate, boundary: plot.boundary, .corrected), clear < boundaryMargin { continue }
                    }
                    if ground.contains(where: { box.overlaps($0.transform.aabb, margin: 1.2) }) { continue }
                    if nearest == nil || away < nearest!.distance { nearest = (away, candidate) }
                    if keepsDistances(candidate) { compliant = (away, candidate) }
                }
                y += step
            }
        }
        return compliant?.transform ?? nearest?.transform
    }

    /// Beds that came out smaller than asked spread into whatever ground is
    /// free round them, a step at a time on each side, all of them in turn.
    /// Nothing gets closer than the rules allow, or closer than a path's width.
    static func spread(_ objects: [PlanObject], program: [Sizing.ProgramItem], plot: Plot, region: RegulatoryRegion) -> [PlanObject] {
        let step = 0.5
        var objects = objects
        let water = WaterfrontModel.bounds(of: plot), kept = PathsAndFences.approaches(objects: objects, plot: plot)
        let rules = Constraints.all(for: region, policy: .corrected).filter { ($0.kind == .separation || $0.kind == .safety) && $0.minDistance != nil }
        var growing: [(index: Int, asked: Size, margin: Double)] = []
        for (index, object) in objects.enumerated() where !object.locked {
            guard let entry = ObjectLibrary[object.typeId], entry.category == .foodAnnual || entry.category == .foodPerennial,
                  let asked = program.first(where: { $0.typeId == object.typeId })?.size else { continue }
            let margin = Constraints.margin(for: entry, in: region, atLeast: boundaryMargin)
            growing.append((index, asked, margin))
        }

        func fits(_ wanted: Transform, _ index: Int, _ margin: Double) -> Bool {
            let entry = ObjectLibrary[objects[index].typeId]!, now = objects[index].transform, box = wanted.aabb
            guard Polygon.contains(wanted, polygon: plot.boundary) else { return false }
            if let water, box.overlaps(water) { return false }
            if kept.contains(where: { box.overlaps($0) }) { return false }
            if let clear = Constraints.boundaryClearance(wanted, boundary: plot.boundary, .corrected), clear < margin { return false }
            for (i, other) in objects.enumerated() where i != index && !other.isRoofMounted {
                if box.overlaps(other.transform.aabb, margin: 1.2) { return false }
                guard let otherEntry = ObjectLibrary[other.typeId] else { continue }
                let apart = Constraints.separation(wanted, other.transform, .corrected)
                for rule in rules where apart < rule.minDistance! {
                    let applies = (Constraints.matches(entry, rule.subjectTypes) && Constraints.matches(otherEntry, rule.relatedTypes))
                        || (Constraints.matches(entry, rule.relatedTypes) && Constraints.matches(otherEntry, rule.subjectTypes))
                    // Too close already is no reason not to grow the other way.
                    if applies, apart < Constraints.separation(now, other.transform, .corrected) - 1e-9 { return false }
                }
            }
            return true
        }

        var isGrowing = true
        while isGrowing {
            isGrowing = false
            for (index, asked, margin) in growing {
                let now = objects[index].transform, area = asked.width * asked.height, longest = max(asked.width, asked.height) * 1.5
                for side in 0..<4 {
                    let t = objects[index].transform
                    guard t.width * t.height < area - 1 else { break }
                    let along = side < 2, sign = side % 2 == 0 ? 1.0 : -1.0
                    guard (along ? t.width : t.height) + step <= longest else { continue }
                    // A corner in the way is stepped round: half a metre aside
                    // is often all there is to it.
                    for aside in [0, step, -step, step * 2, -step * 2] {
                        let wanted = Transform(
                            x: t.x + (along ? sign * step / 2 : aside), y: t.y + (along ? aside : sign * step / 2),
                            width: t.width + (along ? step : 0), height: t.height + (along ? 0 : step), rotationDeg: t.rotationDeg
                        )
                        if fits(wanted, index, margin) { objects[index].transform = wanted; break }
                    }
                }
                // Wedged between two corners: narrower may be a good deal
                // longer, and more ground all told.
                if objects[index].transform == now, let better = reshaped(now, upTo: area, longest: longest, fits: { fits($0, index, margin) }) {
                    objects[index].transform = better
                }
                if objects[index].transform != now { isGrowing = true }
            }
        }
        return objects
    }

    /// The same bed with a strip taken off one side and as much as there is room
    /// for added at an end, if that comes to at least a tenth more.
    private static func reshaped(_ t: Transform, upTo area: Double, longest: Double, fits: (Transform) -> Bool) -> Transform? {
        var best: Transform?, most = t.width * t.height * 1.1
        guard most < area else { return nil }
        for side in 0..<4 {
            let along = side < 2, sign = side % 2 == 0 ? 1.0 : -1.0
            for cut in stride(from: 0.5, through: 3, by: 0.5) {
                let across = (along ? t.height : t.width) - cut
                guard across >= 2 else { break }
                for from in [1.0, -1.0] {
                    var length = along ? t.width : t.height, last: Transform?
                    while length + 0.5 <= min(longest, across * 3.5) {
                        length += 0.5
                        let more = length - (along ? t.width : t.height)
                        let wanted = Transform(
                            x: t.x + (along ? sign * more / 2 : from * cut / 2), y: t.y + (along ? from * cut / 2 : sign * more / 2),
                            width: along ? length : across, height: along ? across : length, rotationDeg: t.rotationDeg
                        )
                        guard fits(wanted) else { break }
                        last = wanted
                        if length * across >= area { break }
                    }
                    if let last, last.width * last.height > most { best = last; most = last.width * last.height }
                }
            }
        }
        return best
    }

    /// What belongs beside something is placed straight after it, while there
    /// is still room there. Largest-first left the pump house looking for a
    /// place near the well once the orchard had been put round it, and the
    /// pool wherever the goats were not.
    private static func anchored(_ items: [Sizing.ProgramItem]) -> [Sizing.ProgramItem] {
        let beside: [(follower: String, anchors: Set<String>)] = [
            // Last here is nearest: the garage has first call on the road side.
            ("pool", ObjectLibrary.houseTypeIDs), ("patio", ObjectLibrary.houseTypeIDs), ("garage", ObjectLibrary.houseTypeIDs),
            ("goat-shelter", ["goat-paddock"]), ("cow-byre", ["cow-pasture"]),
            ("inverter-room", ["solar-array"]), ("battery-room", ["solar-array", "micro-hydro"]), ("pump", ["well"]), ("water-tank", ["pump"]),
        ]
        var items = items
        for (follower, anchors) in beside {
            guard let from = items.firstIndex(where: { $0.typeId == follower }) else { continue }
            let item = items.remove(at: from)
            let after = items.lastIndex { anchors.contains($0.typeId) }
            items.insert(item, at: after.map { $0 + 1 } ?? from)
        }
        return items
    }

    /// How much a place has to satisfy before it is considered at all. What
    /// is not insisted on still counts for or against it in the score.
    enum Care {
        case distancesAndTies
        /// The same, without the breathing space a roomy plot allows.
        case tiesCloseIn
        case distances
        /// What a building code asks for, comfort aside.
        case norms
        case hardRules
        var keepsTies: Bool { self == .distancesAndTies || self == .tiesCloseIn }
    }

    /// A rule, and something standing that it speaks of.
    private struct Pair {
        let constraint: Constraint
        let typeId: String
        let transform: Transform
        let isOnRoof: Bool
    }

    /// Metres kept clear inside the boundary whatever the regional rules say.
    static let boundaryMargin = 1.0

    /// Below this many square metres every half metre counts.
    static let smallPlot = 1_600.0

    private static func searchBestCandidate(
        plot: Plot,
        bounds: Rect,
        step: Double,
        width: Double,
        height: Double,
        entry: ObjectLibrary.Entry,
        placed: [PlanObject],
        houseCenter: Transform?,
        weights: ModeWeights,
        rand: RandomStream,
        layout: LayoutParams,
        avoidBounds: Rect?,
        region: RegulatoryRegion,
        policy: Constraints.SeparationPolicy,
        gate: Point?,
        care: Care,
        approaches: [Rect],
        leavesRoomForGarage: Bool = false,
        isStraightIn: Bool = false,
        seed: Int = 0
    ) -> Candidate? {
        let sun = Shade.Sun(plot)
        // Which of the rules speak of this and of something already standing is
        // the same wherever it is tried, and it is tried in thousands of places.
        let every = Constraints.all(for: region, policy: policy)
        let pairs = every.flatMap { constraint -> [Pair] in
            let asSubject = Constraints.matches(entry, constraint.subjectTypes)
            guard asSubject || Constraints.matches(entry, constraint.relatedTypes) else { return [] }
            return placed.compactMap { other in
                guard let otherEntry = ObjectLibrary[other.typeId], Constraints.matches(otherEntry, asSubject ? constraint.relatedTypes : constraint.subjectTypes) else { return nil }
                return Pair(constraint: constraint, typeId: other.typeId, transform: other.transform, isOnRoof: other.isRoofMounted)
            }
        }
        let setbacks = Constraints.boundarySetbacks(for: region).filter { Constraints.applies($0, to: entry, policy) }
        let standing = placed.map(\.transform.aabb)
        let rules = Set(every.filter {
            ($0.hard || care != .hardRules && care != .norms || care == .norms && Constraints.norms.contains($0.id)) && ($0.kind == .separation || $0.kind == .safety) && $0.minDistance != nil
        }.map(\.id))
        // Checked both ways: a pair like well/septic must not end up close
        // together regardless of which of the two gets placed first.
        let apart = pairs.filter { rules.contains($0.constraint.id) && !(policy == .corrected && $0.isOnRoof) }
        // Near enough, too: the battery room by the panels, the pump by the well.
        let ties = policy == .frozen ? [] : Constraints.ties(of: entry, among: placed, in: every)
        let margin = care != .hardRules
            ? Constraints.margin(for: entry, in: region, atLeast: boundaryMargin)
            : boundaryMargin
        // How far back from the road. For a house it depends on which road it
        // is: half of the tries keep it, and the best of them all is taken.
        let roadRules = Constraints.boundarySetbacks(for: region).filter { $0.isRoadOnly && Constraints.applies($0, to: entry, policy) }
        let roadside = policy == .frozen || care == .hardRules ? [] : roadRules.filter {
            Constraints.norms.contains($0.id) || seed.isMultiple(of: 2) && care != .norms
        }
        let orientations = width == height ? [0] : [0, 90]
        var best: Candidate?

        var columns: [Double] = [], x = bounds.minX + width / 2
        while x <= bounds.maxX - width / 2 { columns.append(x); x += step }
        // Right by the side of the plot, where on a narrow one there may be
        // the only place, and a step of the search goes past it.
        let regular = columns.count
        let isSmall = policy == .corrected && Polygon.area(plot.boundary) < smallPlot
        if policy == .corrected, isSmall || leavesRoomForGarage || entry.id == "garage" {
            for half in [width / 2, height / 2] { columns += [bounds.minX + margin + half + 0.01, bounds.maxX - margin - half - 0.01] }
        }
        var rows: [Double] = [], y = bounds.minY + height / 2
        while y <= bounds.maxY - height / 2 { rows.append(y); y += step }
        let regularRows = rows.count
        if isSmall {
            for half in [width / 2, height / 2] {
                rows += [bounds.minY + margin + half + 0.01, bounds.maxY - max(margin, roadRules.map(\.minDistanceM).max() ?? 0) - half - 0.01]
            }
        }
        for (column, x) in columns.enumerated() {
            for (row, y) in rows.enumerated() {
                for rot in orientations {
                    let w = rot == 90 ? height : width
                    let h = rot == 90 ? width : height
                    let transform = Transform(
                        x: x + (rand.next() - 0.5) * step * (column < regular ? 0.3 : 0),
                        y: y + (rand.next() - 0.5) * step * (row < regularRows ? 0.3 : 0),
                        width: w,
                        height: h,
                        rotationDeg: 0
                    )
                    let aabb = transform.aabb
                    if let avoidBounds, aabb.overlaps(avoidBounds) { continue }

                    let overlaps = standing.contains { aabb.overlaps($0, margin: care == .tiesCloseIn ? 1.5 : layout.spacingPad) }
                    if overlaps { continue }
                    guard Polygon.contains(transform, polygon: plot.boundary) else { continue }
                    // Nor in front of the garage, or between the road and the door.
                    if approaches.contains(where: { aabb.overlaps($0) }) { continue }

                    if leavesRoomForGarage, care != .hardRules, max(aabb.minX - bounds.minX, bounds.maxX - aabb.maxX) < 4.6 { continue }
                    if policy == .corrected, entry.id == "garage" {
                        let garage = PlanObject(id: "garage", typeId: entry.id, category: entry.category, transform: transform, label: "", layerId: entry.category)
                        if PathsAndFences.wayIn(to: garage, among: placed, plot: plot, isStraight: isStraightIn) == nil { continue }
                        // By a house its gate may be the house's. On its own
                        // the garage would stand in the only way in: a car's
                        // length back, and people walk past.
                        if houseCenter == nil, isStraightIn, let road = PathsAndFences.roadSide(of: plot), distance(transform.center, Polygon.project(transform.center, onto: road.0, road.1)) < transform.height / 2 + 5 { continue }
                    }

                    // Eaves, a path round the back, somewhere to stand and
                    // mend the fence: nothing is built on the property line.
                    if policy == .corrected, avoidBounds != nil || !waterLovingTypes.contains(entry.id),
                       let clearance = Constraints.boundaryClearance(transform, boundary: plot.boundary, policy),
                       clearance < margin { continue }

                    if roadside.contains(where: { rule in
                        Constraints.clearance(transform, for: rule, on: plot, policy).map { $0 < rule.minDistanceM } ?? false
                    }) { continue }

                    let hardViolation = apart.contains { Constraints.separation(transform, $0.transform, policy) < $0.constraint.minDistance! }
                    if hardViolation { continue }

                    let reaches = ties.map { (tie: $0, nearest: $0.shortest(from: transform)) }
                    if care.keepsTies, reaches.contains(where: { $0.nearest.distance > $0.tie.most }) { continue }

                    let candidate = scoreCandidate(
                        transform: transform, entry: entry, placed: placed, houseCenter: houseCenter,
                        bounds: bounds, weights: weights, boundary: plot.boundary, layout: layout, plot: plot,
                        region: region, policy: policy, gate: gate, sun: sun, reaches: reaches, setbacks: setbacks, pairs: pairs
                    )
                    if best == nil || candidate.score > best!.score {
                        best = Candidate(transform: transform, score: candidate.score, reasons: candidate.reasons)
                    }
                }
            }
        }
        return best
    }

    private static func scoreCandidate(
        transform: Transform,
        entry: ObjectLibrary.Entry,
        placed: [PlanObject],
        houseCenter: Transform?,
        bounds: Rect,
        weights: ModeWeights,
        boundary: [Point],
        layout: LayoutParams,
        plot: Plot,
        region: RegulatoryRegion,
        policy: Constraints.SeparationPolicy,
        gate: Point?,
        sun: Shade.Sun,
        reaches: [(tie: Constraints.Tie, nearest: (typeId: String, distance: Double))],
        setbacks: [BoundarySetback],
        pairs: [Pair]
    ) -> (score: Double, reasons: [String]) {
        var score = 0.0
        var reasons: [String] = []

        // You park where you come in. Left to the generic scoring the garage
        // drifted about 20 m inside the boundary on every seed, which is a
        // driveway across half the plot to reach a building whose whole job
        // is to be next to the road.
        if policy == .corrected, entry.id == "garage", let gate {
            score -= distance(transform.center, gate) * garageGatePull
            reasons.append("byTheGate")
        }

        if let house = houseCenter, !ObjectLibrary.houseTypeIDs.contains(entry.id) {
            let d = distance(transform.center, house.center)
            if entry.needsAccess {
                // Diminishing returns on closeness: within "comfortable
                // walking distance" shaving off another metre barely
                // matters, so the search doesn't fight to snap every
                // frequently-visited object flush against the house wall —
                // beyond it, distance costs more steeply. This is what lets
                // a bigger plot with the same objects read as more spread
                // out instead of identically huddled around the house.
                let penalty = d <= layout.comfortDist
                    ? d * 0.3
                    : layout.comfortDist * 0.3 + (d - layout.comfortDist) * 1.4
                score -= penalty * weights.access
                if d < layout.comfortDist { reasons.append("accessClose") }
            } else {
                // Mild preference for compactness even for low-visit zones.
                score -= d * weights.access * layout.compactPullScale
            }

            // Sector siting: the house has a road-facing front (the direct
            // approach from the gate, kept clear for entry) and a private
            // back yard opposite it, per the same south/road-facing
            // convention used for house placement and the gate.
            let relX = transform.x - house.x
            let relY = transform.y - house.y // + toward the gate/road, - away from it (back yard)

            // Layout convention, not an aesthetic-mode preference — kept
            // independent of weights.beauty so septic-behind-the-house or
            // patio-by-the-potatoes doesn't come back the moment someone
            // picks Production-Maximizing.
            let sectorWeight = 0.7 + weights.separation * 0.15

            // You carry the plates out to it: a terrace is part of the house.
            if policy == .corrected, entry.id == "patio" {
                score -= max(0, Constraints.separation(transform, house, policy) - 2.5) * 6
                // Behind the house as a rule, but not in its shadow where
                // there is a side of it the sun gets to.
                score -= Shade.share(of: transform, behind: house, height: 6, sun: sun) * 14
            }
            // One garden, not five patches in five corners: one hose, one
            // fence, one path.
            if policy == .corrected, beds.contains(entry.id) {
                let nearest = placed.lazy.filter { beds.contains($0.typeId) && !$0.isRoofMounted }.map { Constraints.separation(transform, $0.transform, policy) }.min()
                if let nearest { score -= min(30, max(0, nearest - 4)) * 1.2 }
            }
            // By the water if there is any within a stroll of the house.
            if policy == .corrected, entry.id == "gazebo" || entry.id == "banya", let shore = WaterfrontModel.shoreline(of: plot),
               Polygon.clearance(house.corners, shore) < 70 {
                score -= min(40, max(0, Polygon.clearance(transform.corners, shore) - 3)) * 1.8
            }

            if entry.category == .leisure {
                // Outdoor living space belongs in the private back yard, not
                // staged between the house and the road.
                if relY < 0 {
                    score += min(-relY, 10) * sectorWeight
                    reasons.append("backYard")
                } else {
                    score -= relY * sectorWeight * 0.8
                }
            } else if frontAvoidCategories.contains(entry.category) {
                // Keep the direct house-to-gate approach clear of clutter.
                let frontHalfWidth = house.width / 2 + 2
                if relY > 1, abs(relX) < frontHalfWidth {
                    score -= 15 * sectorWeight
                }
            }

            if sideYardCategories.contains(entry.category) {
                // Technical/utility items conventionally sit in a side yard,
                // not dead-centre behind the house.
                score += min(abs(relX), 12) * sectorWeight * 0.3
                if abs(relX) < house.width * 0.25 {
                    score -= 6 * sectorWeight
                }
            }
        } else if houseCenter == nil {
            // House placement: bias toward the "front" (larger y =
            // south/road side by convention).
            score += (transform.y - bounds.minY) * 1.5
            reasons.append("roadFacing")
        }

        for setback in setbacks {
            guard let d = Constraints.clearance(transform, for: setback, on: plot, policy) else { continue }
            if d < setback.minDistanceM {
                score -= (setback.minDistanceM - d) * weights.separation * 2
            } else {
                reasons.append("boundaryClear")
            }
        }

        // Both ways round, for whichever of the two is placed second.
        for pair in pairs {
            let constraint = pair.constraint
            let d = Constraints.separation(transform, pair.transform, policy)
            if (constraint.kind == .separation || constraint.kind == .safety),
               let minDistance = constraint.minDistance, d < minDistance {
                // Superlinear in the shortfall, so the penalty says what
                // the rule means: missing a 12 m separation by a metre is
                // a mild preference, and putting the pool against the goat
                // pen is decisive. Under `.frozen` the gain is 0 and this
                // reduces to the web app's flat penalty, where those two
                // differ only by a factor of twelve — which a single
                // strong access or sun pull outbids either way.
                let shortfall = minDistance - d
                let severity = 1 + (shortfall / minDistance) * separationShortfallGain(policy)
                score -= shortfall * weights.separation * severity
                reasons.append("apartFrom:\(pair.typeId)")
            }
            if policy == .frozen, constraint.kind == .adjacency, let maxDistance = constraint.maxDistance {
                // Adjacency is a functional requirement, not an
                // aesthetic taste — keep it meaningfully strong even in
                // modes that otherwise weight "access" low, so a plan
                // doesn't rack up avoidable adjacency warnings just
                // because the active mode deprioritizes walking
                // distance. Every mode should still try to satisfy
                // these; they should just differ in everything else.
                let adjacencyPull = max(weights.access, 1.3)
                if d > maxDistance {
                    // Superlinear, for the same reason separations are:
                    // a pump 2 m past its limit is a preference, a solar
                    // array at four times the limit is a cable run nobody
                    // would pay for. Flat, the pull loses every argument
                    // with a separation and things that belong together
                    // end up scattered — which is why every plan carried
                    // "far from the battery room" warnings it could have
                    // avoided.
                    let excess = d - maxDistance
                    let severity = 1 + (excess / maxDistance) * adjacencyExcessGain(policy)
                    score -= excess * adjacencyPull * 1.8 * severity
                } else {
                    score += (maxDistance - d) * adjacencyPull * 0.6
                    reasons.append("near:\(pair.typeId)")
                }
            }
        }

        for (tie, nearest) in reaches {
            let pull = max(weights.access, 1.3)
            if nearest.distance > tie.most {
                let excess = nearest.distance - tie.most
                score -= excess * pull * 1.8 * (1 + excess / tie.most * adjacencyExcessGain(policy))
            } else {
                score += (tie.most - nearest.distance) * pull * 0.6
                reasons.append("near:\(nearest.typeId)")
            }
        }

        if entry.id == "septic", let house = houseCenter, plot.elevation != nil {
            // Gravity drainage: a septic system should sit downhill of the
            // house so waste flows there on its own rather than needing a
            // lift pump.
            let septicElevation = ElevationModel.elevation(on: plot, at: transform.center)
            let houseElevation = ElevationModel.elevation(on: plot, at: house.center)
            if septicElevation < houseElevation - 0.05 {
                score += (houseElevation - septicElevation) * 4
                reasons.append("downhill")
            } else if septicElevation > houseElevation + 0.05 {
                score -= (septicElevation - houseElevation) * 6
            }
        }

        if policy == .corrected {
            // Out of the shadows of what stands, and not in the light of what
            // grows.
            let mine = Shade.height(entry.id, floors: 1), needsSun = entry.sunNeed == .full
            var shaded = 0.0, shading = 0.0
            if needsSun || mine > 0 {
                for other in placed where !other.isRoofMounted {
                    if needsSun { shaded += Shade.share(of: transform, behind: other.transform, height: Shade.height(other), sun: sun) }
                    if mine > 0, ObjectLibrary[other.typeId]?.sunNeed == .full {
                        shading += Shade.share(of: other.transform, behind: transform, height: mine, sun: sun)
                    }
                }
            }
            score -= (min(1, shaded) + min(1, shading)) * 60 * weights.sun
            if needsSun, shaded < 0.1 { reasons.append("sunClear") }
        } else if entry.sunNeed == .full {
            let southness = transform.y - bounds.minY
            score += southness * weights.sun * 0.6
            let shadeCastingCategories: Set<ObjectCategory> = [.residential, .foodPerennial, .storage]
            let shaded = placed.contains { other in
                guard let otherEntry = ObjectLibrary[other.typeId], shadeCastingCategories.contains(otherEntry.category) else { return false }
                let isNorthOfCandidate = other.transform.y < transform.y
                let withinShadowBand = abs(other.transform.x - transform.x) < (other.transform.width + transform.width)
                let closeEnough = transform.y - other.transform.y < other.transform.height * 2.5
                return isNorthOfCandidate && withinShadowBand && closeEnough
            }
            if shaded {
                score -= 40 * weights.sun
            } else {
                reasons.append("sunClear")
            }
        }

        if entry.noiseLevel == .loud || entry.odorLevel == .strong {
            let distToBoundary = min(
                min(transform.x - bounds.minX, bounds.maxX - transform.x),
                min(transform.y - bounds.minY, bounds.maxY - transform.y)
            )
            score += distToBoundary * weights.separation * 0.3
        }

        if weights.beauty > 1 {
            let alignsWithExisting = placed.contains {
                abs($0.transform.x - transform.x) < 1.5 || abs($0.transform.y - transform.y) < 1.5
            }
            if alignsWithExisting {
                score += 12 * weights.beauty
                reasons.append("aligned")
            }
        }

        return (score, reasons)
    }
}

/// Wraps `Mulberry32`'s value semantics in a reference so a single stream can
/// be threaded through the placement search's many function calls exactly as
/// the shared closure in `placement.ts` is — every call site advances the
/// same stream, in the same order, rather than a copy of it.
public final class RandomStream {
    private var generator: Mulberry32
    public init(seed: Int) { generator = Mulberry32(seed: seed) }
    public func next() -> Double { generator.next() }
}
