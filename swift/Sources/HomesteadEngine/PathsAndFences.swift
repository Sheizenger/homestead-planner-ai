import Foundation

/// Ported from `src/engine/pathsAndFences.ts`. Pure and non-random: paths and
/// fences are derived entirely from where objects already landed, so this can
/// be verified directly against the 48 golden fixtures' recorded `paths` and
/// `fences` — no separate isolated fixture needed, unlike `Placement`.
extension Fence {
    /// Metres of actual fence. A pen closes on itself; a boundary with a river
    /// taken out of it does not, and closing it anyway charged for a fence
    /// along the water.
    public var lengthM: Double {
        guard points.count > 1 else { return 0 }
        let run = zip(points, points.dropFirst()).reduce(0.0) { $0 + distance($1.0, $1.1) }
        return open != true ? run + distance(points[points.count - 1], points[0]) : run
    }
}

public enum PathsAndFences {
    /// The "gate" is where the plot boundary is crossed to reach the house:
    /// the boundary edge with the largest average y (the south/road-facing
    /// convention `Placement`'s house-siting bias also uses), at the point on
    /// it closest to the house. A waterfront edge is skipped even if it would
    /// otherwise win — a driveway can't cross a river or lake.
    public static func findGatePoint(boundary: [Point], houseCenter: Point, waterfrontBounds: Rect?) -> Point {
        var bestEdge: (Point, Point)?
        var bestY = -Double.infinity
        for i in boundary.indices {
            let a = boundary[i]
            let b = boundary[(i + 1) % boundary.count]
            let mid = Point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            if let waterfrontBounds, pointInWaterfront(mid, waterfrontBounds) { continue }
            if mid.y > bestY {
                bestY = mid.y
                bestEdge = (a, b)
            }
        }
        guard let bestEdge else { return houseCenter }
        return Polygon.project(houseCenter, onto: bestEdge.0, bestEdge.1)
    }

    /// The side of the plot the road is on.
    static func roadSide(of plot: Plot) -> (Point, Point)? {
        let boundary = plot.boundary, water = WaterfrontModel.bounds(of: plot)
        guard boundary.count > 2 else { return nil }
        var road: (Point, Point)?, furthest = -Double.infinity
        for (index, a) in boundary.enumerated() {
            let b = boundary[(index + 1) % boundary.count], middle = Point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            if let water, pointInWaterfront(middle, water) { continue }
            if middle.y > furthest { furthest = middle.y; road = (a, b) }
        }
        return road
    }

    /// Where the gate actually goes.
    ///
    /// Opposite the garage, when nothing stands between it and the road: you
    /// drive in at the gate and straight on through the garage door. Otherwise
    /// opposite the house, which is where it always used to be — with the car
    /// then having to turn along the front of the house to reach its door.
    ///
    /// Land without a house has a way in all the same, half way along the road.
    public static func gate(objects: [PlanObject], plot: Plot) -> Point? {
        guard plot.boundary.count > 2, !objects.isEmpty else { return nil }
        let water = WaterfrontModel.bounds(of: plot), house = objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) })
        guard let middle = house?.transform.center ?? roadSide(of: plot).map({ Point(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2) }) else { return nil }
        let opposite = house == nil ? middle : findGatePoint(boundary: plot.boundary, houseCenter: middle, waterfrontBounds: water)
        guard let garage = objects.first(where: { $0.typeId == "garage" }), let road = side(at: opposite, of: plot.boundary) else { return opposite }
        let centre = garage.transform.center
        let ahead = Polygon.project(centre, onto: road.0, road.1)
        // Square on to the road, so the car goes straight in.
        let dx = ahead.x - centre.x, dy = ahead.y - centre.y
        guard min(abs(dx), abs(dy)) < 0.01, distance(ahead, road.0) > 2.5, distance(ahead, road.1) > 2.5 else { return opposite }
        let lane = Rect(minX: min(centre.x, ahead.x), minY: min(centre.y, ahead.y), maxX: max(centre.x, ahead.x), maxY: max(centre.y, ahead.y))
        let isClear = objects.allSatisfy { $0.id == garage.id || $0.isRoofMounted || !lane.overlaps($0.transform.aabb, margin: 1.7) }
        return isClear ? ahead : opposite
    }

    /// The ground a car needs to get into a garage: a straight run in from
    /// the road or, failing that, enough before one of its doors to turn in.
    /// `nil` when there is neither, and what stands there is no garage.
    static func wayIn(to garage: PlanObject, among objects: [PlanObject], plot: Plot, isStraight: Bool = false) -> Rect? {
        let others = objects.filter { $0.id != garage.id && !$0.isRoofMounted }.map(\.transform.aabb), water = WaterfrontModel.bounds(of: plot)
        func isFree(_ lane: Rect) -> Bool { !others.contains { lane.overlaps($0) } && !(water.map { lane.overlaps($0) } ?? false) }
        func lane(from a: Point, to b: Point) -> Rect {
            let isAlong = abs(a.x - b.x) > abs(a.y - b.y), side = 1.6
            return Rect(
                minX: min(a.x, b.x) - (isAlong ? 0 : side), minY: min(a.y, b.y) - (isAlong ? side : 0),
                maxX: max(a.x, b.x) + (isAlong ? 0 : side), maxY: max(a.y, b.y) + (isAlong ? side : 0)
            )
        }
        let centre = garage.transform.center
        if let road = roadSide(of: plot) {
            let ahead = Polygon.project(centre, onto: road.0, road.1)
            if min(abs(ahead.x - centre.x), abs(ahead.y - centre.y)) < 0.01, distance(ahead, road.0) > 2, distance(ahead, road.1) > 2 {
                let run = lane(from: centre, to: ahead), box = garage.transform.aabb
                // In at the end, not at the side: a car is five metres long.
                let isEndOn = (abs(ahead.x - centre.x) > abs(ahead.y - centre.y) ? box.width : box.height) >= 4.9
                if isFree(run), isEndOn || !isStraight { return run }
            }
        }
        if isStraight { return nil }
        return PathNetwork.doors(of: garage).lazy
            .map { door in lane(from: door.at, to: Point(x: door.at.x + door.out.x * 6, y: door.at.y + door.out.y * 6)) }
            .first { apron in
                isFree(apron) && [Point(x: apron.minX, y: apron.minY), Point(x: apron.maxX, y: apron.minY), Point(x: apron.maxX, y: apron.maxY), Point(x: apron.minX, y: apron.maxY)]
                    .allSatisfy { Polygon.contains($0, polygon: plot.boundary) }
            }
    }

    /// The ground between the road and the garage, and between the road and
    /// the front door, to be built on by nothing.
    static func approaches(objects: [PlanObject], plot: Plot) -> [Rect] {
        guard plot.boundary.count > 2 else { return [] }
        guard let house = objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }) else {
            // In at the gate and a few steps on, whatever comes to stand there.
            guard let road = roadSide(of: plot) else { return [] }
            let gate = Point(x: (road.0.x + road.1.x) / 2, y: (road.0.y + road.1.y) / 2), inwards = PathNetwork.inward(at: gate, plot: plot)
            let to = Point(x: gate.x + inwards.x * 4, y: gate.y + inwards.y * 4)
            let garage = objects.first { $0.typeId == "garage" }.flatMap { wayIn(to: $0, among: objects, plot: plot) }
            return [Rect(minX: min(gate.x, to.x) - 1.2, minY: min(gate.y, to.y) - 1.2, maxX: max(gate.x, to.x) + 1.2, maxY: max(gate.y, to.y) + 1.2), garage].compactMap { $0 }
        }
        let gate = findGatePoint(boundary: plot.boundary, houseCenter: house.transform.center, waterfrontBounds: WaterfrontModel.bounds(of: plot))
        guard let road = side(at: gate, of: plot.boundary) else { return [] }
        func strip(_ from: Point, _ margin: Double) -> Rect? {
            let to = Polygon.project(from, onto: road.0, road.1)
            guard min(abs(to.x - from.x), abs(to.y - from.y)) < 0.01 else { return nil }
            return Rect(minX: min(from.x, to.x) - margin, minY: min(from.y, to.y) - margin, maxX: max(from.x, to.x) + margin, maxY: max(from.y, to.y) + margin)
        }
        let inwards = PathNetwork.inward(at: gate, plot: plot)
        let door = PathNetwork.doors(of: house).first { $0.out.x * inwards.x + $0.out.y * inwards.y < -0.999 }
        let garage = objects.first { $0.typeId == "garage" }
        return [garage.flatMap { wayIn(to: $0, among: objects, plot: plot) ?? strip($0.transform.center, 1.75) }, door.flatMap { strip($0.at, 0.95) }].compactMap { $0 }
    }

    /// Every way in. The gate for the car goes opposite the garage; when that
    /// is not where the front door is, the door gets a gate of its own, with
    /// a straight walk up to it — as long as nothing stands in the way of it,
    /// or of the step across to the drive.
    public static func entrances(objects: [PlanObject], plot: Plot) -> Entrances? {
        guard let drive = gate(objects: objects, plot: plot) else { return nil }
        var ways = Entrances(drive: drive)
        guard plot.enclosure?.hasWicket != false,
              let house = objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }),
              let garage = objects.first(where: { $0.typeId == "garage" }), isGateOpposite(garage, gate: drive),
              let road = side(at: drive, of: plot.boundary) else { return ways }
        let inwards = PathNetwork.inward(at: drive, plot: plot)
        func facesRoad(_ door: PathNetwork.Door) -> Bool { door.out.x * inwards.x + door.out.y * inwards.y < -0.999 }
        guard let door = PathNetwork.doors(of: house).first(where: facesRoad),
              let bay = PathNetwork.doors(of: garage).first(where: facesRoad) else { return ways }
        let walk = Polygon.project(door.at, onto: road.0, road.1)
        // How far in from the road something is.
        func depth(_ p: Point) -> Double { (p.x - drive.x) * inwards.x + (p.y - drive.y) * inwards.y }
        // Square to the door, clear of the corners, and not a second hole
        // beside the first.
        guard abs((walk.x - door.at.x) * inwards.y - (walk.y - door.at.y) * inwards.x) < 0.01, depth(door.at) > 1.2,
              distance(walk, drive) > 4.4, distance(walk, road.0) > 1.4, distance(walk, road.1) > 1.4 else { return ways }

        let others = objects.filter { $0.id != house.id && $0.id != garage.id && !$0.isRoofMounted }.map(\.transform.aabb)
        func isClear(_ a: Point, _ b: Point, _ margin: Double, with more: [Rect] = []) -> Bool {
            let strip = Rect(minX: min(a.x, b.x), minY: min(a.y, b.y), maxX: max(a.x, b.x), maxY: max(a.y, b.y))
            return (others + more).allSatisfy { !strip.overlaps($0, margin: margin) }
        }
        guard isClear(walk, door.at, 0.9, with: [garage.transform.aabb]) else { return ways }

        // As close under the walls as leaves room to walk past them.
        let front = min(depth(door.at), depth(bay.at))
        for back in [1.6, 2.4, 3.2, 1.2, front / 2] where front - back > 0.8 {
            let d = front - back
            let from = Point(x: walk.x + inwards.x * d, y: walk.y + inwards.y * d), to = Point(x: drive.x + inwards.x * d, y: drive.y + inwards.y * d)
            if isClear(from, to, 0.6) {
                ways.walk = walk
                ways.door = door
                ways.link = [from, to]
                break
            }
        }
        return ways
    }

    /// Whether the gate was put where it is for this garage's sake.
    static func isGateOpposite(_ garage: PlanObject, gate: Point) -> Bool {
        min(abs(garage.transform.x - gate.x), abs(garage.transform.y - gate.y)) < 0.01
    }

    /// The side of the boundary a point lies on.
    static func side(at point: Point, of boundary: [Point]) -> (Point, Point)? {
        boundary.indices.map { (boundary[$0], boundary[($0 + 1) % boundary.count]) }
            .min { distance(Polygon.project(point, onto: $0.0, $0.1), point) < distance(Polygon.project(point, onto: $1.0, $1.1), point) }
    }

    /// Both boxes are axis-aligned rects in the same plot coordinate system,
    /// so a plain inclusive bounds check is exact — no need for general
    /// point-in-polygon, which is flaky for a point sitting exactly on a
    /// shared edge, as this one deliberately does.
    private static func pointInWaterfront(_ p: Point, _ b: Rect) -> Bool {
        let eps = 1e-6
        return p.x >= b.minX - eps && p.x <= b.maxX + eps && p.y >= b.minY - eps && p.y <= b.maxY + eps
    }

    /// Nearest point on an object's own footprint to an external point —
    /// paths anchor to a building's edge, not its centre, so a stroke doesn't
    /// visually run into the middle of a house or a large field.
    private static func edgePoint(_ transform: Transform, toward: Point) -> Point {
        transform.aabb.nearestPoint(to: toward)
    }

    /// `p1`–`p2` is always axis-aligned here (one leg of an L-shaped route),
    /// so "does this leg cut through that box" reduces to a 1D overlap check
    /// instead of a general segment/rect intersection.
    private static func legHitsBox(_ p1: Point, _ p2: Point, _ box: Rect) -> Bool {
        if abs(p1.y - p2.y) < 1e-6 {
            if p1.y <= box.minY || p1.y >= box.maxY { return false }
            let xMin = min(p1.x, p2.x)
            let xMax = max(p1.x, p2.x)
            return xMax > box.minX && xMin < box.maxX
        }
        if p1.x <= box.minX || p1.x >= box.maxX { return false }
        let yMin = min(p1.y, p2.y)
        let yMax = max(p1.y, p2.y)
        return yMax > box.minY && yMin < box.maxY
    }

    /// Two-segment orthogonal route from `a` to `b`, elbowed at whichever of
    /// the two possible corners crosses fewer other objects' footprints —
    /// real garden paths bend around zones instead of cutting a straight
    /// diagonal across the whole plot. A lightweight stand-in for real
    /// pathfinding (MVP simplification, per PRD §13), but a large
    /// improvement over one raw segment.
    private static func routeAround(_ a: Point, _ b: Point, obstacles: [Rect]) -> [Point] {
        if abs(a.x - b.x) < 0.3 || abs(a.y - b.y) < 0.3 { return [a, b] }
        let elbowViaB = Point(x: b.x, y: a.y)
        let elbowViaA = Point(x: a.x, y: b.y)
        func crossings(_ elbow: Point) -> Int {
            obstacles.reduce(0) { count, box in
                count + (legHitsBox(a, elbow, box) ? 1 : 0) + (legHitsBox(elbow, b, box) ? 1 : 0)
            }
        }
        let elbow = crossings(elbowViaB) <= crossings(elbowViaA) ? elbowViaB : elbowViaA
        return [a, elbow, b]
    }

    /// MVP simplification: paths route around obstacles with a single elbow,
    /// not a full pathfinder — acceptable per PRD §13. The driveway (gate →
    /// garage, wide/paved) and entrance walk (gate → house, narrower) are
    /// distinguished from the narrower garden paths to other
    /// frequently-visited zones.
    public static func synthesizePaths(
        objects: [PlanObject],
        plot: Plot,
        policy: Constraints.SeparationPolicy = .corrected
    ) -> [PathEntity] {
        if policy == .corrected { return PathNetwork.synthesize(objects: objects, plot: plot) }
        guard let house = objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }) else { return [] }
        let houseCenter = house.transform.center
        let gate = findGatePoint(boundary: plot.boundary, houseCenter: houseCenter, waterfrontBounds: WaterfrontModel.bounds(of: plot))
        let garage = objects.first { $0.typeId == "garage" }
        var paths: [PathEntity] = []

        func boxesExcept(_ ids: Set<String>) -> [Rect] {
            objects.filter { !ids.contains($0.id) }.map(\.transform.aabb)
        }

        if let garage, distance(gate, houseCenter) > 0.5 {
            let garageEdge = edgePoint(garage.transform, toward: gate)
            paths.append(PathEntity(
                id: "path-driveway",
                points: routeAround(gate, garageEdge, obstacles: boxesExcept([garage.id])),
                widthM: 3,
                surfaceType: .paved,
                category: .service
            ))
        }

        let houseGateEdge = edgePoint(house.transform, toward: gate)
        paths.append(PathEntity(
            id: "path-entrance",
            points: routeAround(gate, houseGateEdge, obstacles: boxesExcept([house.id])),
            widthM: 1.4,
            surfaceType: .paved,
            category: .access
        ))

        for object in objects {
            if ObjectLibrary.houseTypeIDs.contains(object.typeId) || object.typeId == "garage" { continue }
            guard let entry = ObjectLibrary[object.typeId], entry.needsAccess else { continue }
            if object.metadata["roofMounted"]?.boolValue == true { continue }
            let objectEdge = edgePoint(object.transform, toward: houseCenter)
            let houseEdge = edgePoint(house.transform, toward: objectEdge)
            paths.append(PathEntity(
                id: "path-\(object.id)",
                points: routeAround(houseEdge, objectEdge, obstacles: boxesExcept([house.id, object.id])),
                widthM: 1.1,
                surfaceType: .gravel,
                category: .access
            ))
        }
        return paths
    }

    /// The boundary fence, minus any run along the water.
    ///
    /// The perimeter used to be the boundary polygon verbatim, so on a
    /// riverside plot it marched straight out across the water — two of its
    /// four corners sat inside the waterfront strip. You do not fence a river;
    /// the water is the boundary. Under `.frozen` it stays the whole polygon,
    /// which is what the golden fixtures record.
    static func perimeter(of plot: Plot, policy: Constraints.SeparationPolicy) -> [Fence] {
        let whole = [Fence(id: "fence-perimeter", points: plot.boundary, fenceType: .perimeter, gated: true)]
        guard policy == .corrected,
              // Half a metre up the bank: a post at the water's edge is a post
              // in the water by spring.
              let water = WaterfrontModel.bounds(of: plot).map({
                  Rect(minX: $0.minX - 0.5, minY: $0.minY - 0.5, maxX: $0.maxX + 0.5, maxY: $0.maxY + 0.5)
              }),
              plot.boundary.count > 2
        else { return whole }

        // Each side of the boundary, less whatever part of it is in the water:
        // a side that runs down to the river is fenced as far as the bank.
        var runs: [[Point]] = []
        for i in plot.boundary.indices {
            let a = plot.boundary[i], b = plot.boundary[(i + 1) % plot.boundary.count]
            for (from, to) in dryParts(of: a, b, water: water) {
                if let last = runs.last?.last, distance(last, from) < 1e-6 {
                    runs[runs.count - 1].append(to)
                } else {
                    runs.append([from, to])
                }
            }
        }
        // The walk started somewhere arbitrary; join its two ends if they meet.
        if runs.count > 1, let first = runs.first?.first, let last = runs.last?.last, distance(first, last) < 1e-6 {
            runs[0] = runs.removeLast() + runs[0].dropFirst()
        }
        return runs.enumerated().map { index, points in
            Fence(
                id: runs.count == 1 ? "fence-perimeter" : "fence-perimeter-\(index)",
                points: points,
                fenceType: .perimeter,
                // The gate is on one run; the others are plain fence.
                gated: index == 0,
                open: true
            )
        }
    }

    /// The boundary in what it is to be made of. Where the road side is to be
    /// different, the run is cut at that side's corners.
    static func dressed(_ fences: [Fence], objects: [PlanObject], plot: Plot) -> [Fence] {
        guard let enclosure = plot.enclosure else { return fences }
        let style = enclosure.style, street = enclosure.street ?? style
        func made(_ fence: Fence, _ style: FenceStyle) -> Fence { var fence = fence; fence.style = style; return fence }
        guard street != style, let gate = gate(objects: objects, plot: plot), let road = side(at: gate, of: plot.boundary) else {
            return style == .none ? [] : fences.map { made($0, style) }
        }
        func isOnRoad(_ a: Point, _ b: Point) -> Bool {
            [a, b].allSatisfy { distance(Polygon.project($0, onto: road.0, road.1), $0) < 1e-6 }
        }
        var parts: [(points: [Point], isRoad: Bool)] = []
        for fence in fences {
            let points = fence.open == true ? fence.points : fence.points + fence.points.prefix(1)
            let first = parts.count
            for (a, b) in zip(points, points.dropFirst()) {
                let isRoad = isOnRoad(a, b)
                if parts.count > first, parts[parts.count - 1].isRoad == isRoad { parts[parts.count - 1].points.append(b) } else { parts.append(([a, b], isRoad)) }
            }
            // A closed boundary may have started half-way along one of them.
            if fence.open != true, parts.count > first + 1, parts[first].isRoad == parts[parts.count - 1].isRoad {
                parts[first].points = parts.removeLast().points + parts[first].points.dropFirst()
            }
        }
        return parts.enumerated().compactMap { index, part in
            let style = part.isRoad ? street : style
            return style == .none ? nil : Fence(
                id: part.isRoad ? "fence-street" : "fence-perimeter-\(index)", points: part.points, fenceType: .perimeter,
                gated: part.isRoad, open: true, style: style
            )
        }
    }

    /// The parts of a segment outside a rectangle, including its edges.
    private static func dryParts(of a: Point, _ b: Point, water: Rect) -> [(Point, Point)] {
        let dx = b.x - a.x, dy = b.y - a.y
        var enter = 0.0, leave = 1.0
        for (p, d, low, high) in [(a.x, dx, water.minX, water.maxX), (a.y, dy, water.minY, water.maxY)] {
            if abs(d) < 1e-12 {
                if p < low - 1e-6 || p > high + 1e-6 { return [(a, b)] }
            } else {
                let t0 = (low - p) / d, t1 = (high - p) / d
                enter = max(enter, min(t0, t1)); leave = min(leave, max(t0, t1))
            }
        }
        let length = distance(a, b)
        guard leave > enter, (leave - enter) * length > 1e-6 else { return length > 1e-6 ? [(a, b)] : [] }
        func at(_ t: Double) -> Point { Point(x: a.x + dx * t, y: a.y + dy * t) }
        var parts: [(Point, Point)] = []
        if enter * length > 0.5 { parts.append((a, at(enter))) }
        if (1 - leave) * length > 0.5 { parts.append((at(leave), b)) }
        return parts
    }

    /// Whether an object gets a fence of its own.
    ///
    /// The catalog says yes to anything with water or animals in it, and the
    /// frozen app put pickets round a steel tank, a second fence round a hen
    /// run that is a fence already, and four panels in the river round a water
    /// wheel. What actually needs one is what something can wander out of or
    /// a child can fall into; a tank and a well have lids.
    public static func needsFence(_ typeId: String, policy: Constraints.SeparationPolicy) -> Bool {
        guard ObjectLibrary[typeId]?.requiresFence == true else { return false }
        return policy == .frozen || Livestock.pastures.contains(typeId) || typeId == "pool"
    }

    public static func synthesizeFences(
        objects: [PlanObject],
        plot: Plot,
        policy: Constraints.SeparationPolicy = .corrected
    ) -> [Fence] {
        var fences: [Fence] = perimeter(of: plot, policy: policy)
        if policy == .corrected { fences = dressed(fences, objects: objects, plot: plot) }
        for object in objects {
            guard let entry = ObjectLibrary[object.typeId], needsFence(object.typeId, policy: policy) else { continue }
            var aabb = object.transform.aabb
            // A paddock is its fence: what it encloses is what was asked for.
            let pad = policy == .corrected && Livestock.pastures.contains(object.typeId) ? 0 : 0.6
            if policy == .corrected, let bounds = plot.bounds {
                // Inside the boundary, not across it.
                let inset = pad + 0.25
                aabb = Rect(
                    minX: max(aabb.minX, bounds.minX + inset), minY: max(aabb.minY, bounds.minY + inset),
                    maxX: min(aabb.maxX, bounds.maxX - inset), maxY: min(aabb.maxY, bounds.maxY - inset)
                )
            }
            let fenceType: FenceType = entry.category == .animal ? .paddock : entry.category == .water ? .decorative : .garden
            fences.append(Fence(
                id: "fence-\(object.id)",
                points: [
                    Point(x: aabb.minX - pad, y: aabb.minY - pad),
                    Point(x: aabb.maxX + pad, y: aabb.minY - pad),
                    Point(x: aabb.maxX + pad, y: aabb.maxY + pad),
                    Point(x: aabb.minX - pad, y: aabb.maxY + pad),
                ],
                fenceType: fenceType,
                gated: false
            ))
        }
        return fences
    }
}
