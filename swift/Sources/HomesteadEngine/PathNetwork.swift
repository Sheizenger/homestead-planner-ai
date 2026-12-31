import Foundation

/// The corrected way of laying paths: one network that grows outward from the
/// house, instead of a separate line from the house to every object.
///
/// The frozen router draws a single elbow per object and takes whichever bend
/// crosses fewer footprints — so it walks straight through the paddock, the
/// berry rows and the grain when both bends do, and lays eight gravel strips
/// side by side out of the same door. Here every path goes round what is
/// already standing, and starts where the existing network comes nearest,
/// so the gravel is laid once and the area charged for is the area there is.
enum PathNetwork {
    /// Going through something is not forbidden, only so expensive that it is
    /// a last resort: on a plot packed solid a path through the vines is still
    /// better than an outbuilding nobody can reach.
    private static let throughSomething: Float = 90
    private static let throughWater: Float = 400
    private static let alongPath: Float = 0.3
    private static let perTurn: Float = 2.4
    /// Side doors and back doors exist, but the front one is preferred.
    private static let byAnotherDoor: Float = 4

    /// One way of arriving at an object: the point on its edge, and the
    /// direction straight out of that edge.
    struct Door: Equatable {
        var at: Point
        var out: Point
        var cost: Float = 0
    }

    static func doors(of object: PlanObject) -> [Door] {
        let t = object.transform
        let r = t.rotationDeg * .pi / 180
        func door(_ x: Double, _ y: Double, _ nx: Double, _ ny: Double, _ cost: Float = 0) -> Door {
            Door(
                at: Point(x: t.x + x * cos(r) - y * sin(r), y: t.y + x * sin(r) + y * cos(r)),
                out: Point(x: nx * cos(r) - ny * sin(r), y: nx * sin(r) + ny * cos(r)),
                cost: cost
            )
        }
        let w = t.width / 2, h = t.height / 2
        if object.typeId == "house-l" {
            // Into the courtyard, which is where the front door is.
            let wing = LShape.wingDepth(of: t)
            return [door(wing / 2, h, 0, 1), door(w, wing / 2, 1, 0)]
        }
        return [door(0, h, 0, 1), door(0, -h, 0, -1), door(w, 0, 1, 0), door(-w, 0, -1, 0)]
    }

    static func synthesize(objects: [PlanObject], plot: Plot) -> [PathEntity] {
        // Everything hangs off the house, or off the gate where there is none.
        let house = objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) })
        guard let bounds = plot.bounds, bounds.width > 1, bounds.height > 1 else { return [] }
        let water = WaterfrontModel.bounds(of: plot)
        guard let ways = PathsAndFences.entrances(objects: objects, plot: plot) else { return [] }
        let gate = ways.drive
        let inwards = inward(at: gate, plot: plot)
        let ground = objects.filter { $0.metadata["roofMounted"]?.boolValue != true }
        var field = Field(bounds: bounds, plot: plot, water: water)
        var paths: [PathEntity] = []

        func lay(_ id: String, from starts: [Door], to ends: [Door], width: Double, surface: PathSurface, category: PathCategory, clearing ids: Set<String>, apron: Double, margin: Double) {
            // Up to its own destination's walls, and never through them.
            let own = ground.filter { ids.contains($0.id) }.flatMap { object -> [Rect] in
                guard object.typeId == "house-l" else { return [object.transform.aabb] }
                let wings = LShape.wings(of: object.transform)
                return [wings.main.aabb, wings.cross.aabb]
            }
            field.block(ground.filter { !ids.contains($0.id) }.map(\.transform.aabb), margin: margin, walls: own)
            guard let points = field.route(from: starts, to: ends, apron: apron), points.count > 1 else { return }
            paths.append(PathEntity(id: id, points: points, widthM: width, surfaceType: surface, category: category))
            field.lay(points)
        }

        // Into the plot from the gate, square to the boundary there.
        let entry = [Door(at: gate, out: inwards)]

        if let garage = ground.first(where: { $0.typeId == "garage" }) {
            let ahead = doors(of: garage).first {
                abs($0.out.x * inwards.x + $0.out.y * inwards.y + 1) < 1e-6
                    && abs(($0.at.x - gate.x) * inwards.y - ($0.at.y - gate.y) * inwards.x) < 0.01
            }
            if let ahead, PathsAndFences.isGateOpposite(garage, gate: gate) {
                // Straight in.
                paths.append(PathEntity(id: "path-driveway", points: [gate, ahead.at], widthM: 3, surfaceType: .paved, category: .service))
                field.lay([gate, ahead.at])
            } else {
            // Room to swing a car round the corner, and a straight run at the
            // door rather than a scrape along the wall beside it.
            lay("path-driveway", from: entry, to: doors(of: garage), width: 3, surface: .paved, category: .service,
                clearing: [garage.id], apron: 3.2, margin: 1.6)
            }
        }
        // The walk to the front door belongs on the side that faces the road.
        if let house {
            let front = doors(of: house).map { door -> Door in
                var door = door
                door.cost = Float(1 + inwards.x * door.out.x + inwards.y * door.out.y) * 12
                return door
            }
            if let walk = ways.walk, let door = ways.door {
                // In at its own gate and straight up to the door.
                paths.append(PathEntity(id: "path-entrance", points: [walk, door.at], widthM: 1.4, surfaceType: .paved, category: .access))
                field.lay([walk, door.at])
                paths.append(PathEntity(id: "path-link", points: ways.link, widthM: 1.2, surfaceType: .paved, category: .access))
                field.lay(ways.link)
            } else {
                lay("path-entrance", from: entry, to: front, width: 1.4, surface: .paved, category: .access,
                    clearing: [house.id], apron: 1.2, margin: 0.8)
            }
        }

        // Everything else hangs off the house. Nearest first, so the trunks are
        // there before the far corners need them.
        let entranceEnd = paths.last { $0.id == "path-entrance" }?.points.last
        let exits = house.map(doors(of:))?.map { door -> Door in
            var door = door
            door.cost = entranceEnd.map { distance($0, door.at) < 0.8 } == true ? 0 : byAnotherDoor
            return door
        } ?? entry
        let hub = house?.transform.center ?? gate
        let served = ground.enumerated().filter { _, object in
            !ObjectLibrary.houseTypeIDs.contains(object.typeId) && object.typeId != "garage"
                && ObjectLibrary[object.typeId]?.needsAccess == true
        }.sorted { a, b in
            let l = distance(a.element.transform.center, hub), r = distance(b.element.transform.center, hub)
            return l != r ? l < r : a.offset < b.offset
        }.map(\.element)
        for object in served {
            lay("path-\(object.id)", from: exits, to: doors(of: object), width: 1.1, surface: .gravel, category: .access,
                clearing: [object.id], apron: 0.9, margin: 0.75)
        }
        return paths
    }

    static func inward(at gate: Point, plot: Plot) -> Point {
        var best = (distance: Double.infinity, normal: Point(x: 0, y: -1))
        for i in plot.boundary.indices {
            let a = plot.boundary[i], b = plot.boundary[(i + 1) % plot.boundary.count]
            let d = distance(Polygon.project(gate, onto: a, b), gate), length = distance(a, b)
            guard d < best.distance, length > 1e-9 else { continue }
            var n = Point(x: -(b.y - a.y) / length, y: (b.x - a.x) / length)
            if !Polygon.contains(Point(x: gate.x + n.x * 0.4, y: gate.y + n.y * 0.4), polygon: plot.boundary) { n = Point(x: -n.x, y: -n.y) }
            best = (d, n)
        }
        return best.normal
    }

    // MARK: - The grid

    /// Walking cost over the plot, and the cheapest way across it.
    struct Field {
        let origin: Point
        let cell: Double
        let columns: Int
        let rows: Int
        /// What the ground itself costs: water, and off the property.
        private var base: [Float]
        private var cost: [Float]
        private var laid: [Bool]
        /// The laid network as drawn, so a branch can start exactly on it.
        private var lines: [[Point]] = []

        init(bounds: Rect, plot: Plot, water: Rect?) {
            cell = max(0.75, max(bounds.width, bounds.height) / 90)
            origin = Point(x: bounds.minX, y: bounds.minY)
            columns = max(2, Int((bounds.width / cell).rounded(.up)))
            rows = max(2, Int((bounds.height / cell).rounded(.up)))
            base = Array(repeating: 1, count: columns * rows)
            laid = Array(repeating: false, count: columns * rows)
            for r in 0..<rows {
                for c in 0..<columns {
                    let p = Point(x: origin.x + (Double(c) + 0.5) * cell, y: origin.y + (Double(r) + 0.5) * cell)
                    if !Polygon.contains(p, polygon: plot.boundary) { base[r * columns + c] = PathNetwork.throughWater; continue }
                    // Not along the fence: room for the posts, and for a mower.
                    // Closer than half a path's width it would be under the
                    // fence itself: only the way in from the gate goes there.
                    let edge = Polygon.distanceToBoundary(p, polygon: plot.boundary) ?? 0
                    if edge < 2.6 { base[r * columns + c] = edge < 0.75 ? 40 : edge < 1.6 ? 5 : 2.5 }
                    if let water, p.x > water.minX, p.x < water.maxX, p.y > water.minY, p.y < water.maxY {
                        base[r * columns + c] = PathNetwork.throughWater
                    }
                }
            }
            cost = base
        }

        private func index(_ p: Point) -> Int {
            let c = min(columns - 1, max(0, Int(((p.x - origin.x) / cell).rounded(.down))))
            let r = min(rows - 1, max(0, Int(((p.y - origin.y) / cell).rounded(.down))))
            return r * columns + c
        }

        private func centre(_ i: Int) -> Point {
            Point(x: origin.x + (Double(i % columns) + 0.5) * cell, y: origin.y + (Double(i / columns) + 0.5) * cell)
        }

        mutating func block(_ boxes: [Rect], margin: Double, walls: [Rect]) {
            cost = base
            for (box, rings) in boxes.map({ ($0, [(margin + cell, Float(1.6)), (margin, Float(12)), (0.15, PathNetwork.throughSomething)]) })
                + walls.map({ ($0, [(0.05, PathNetwork.throughSomething)]) }) {
                for (grow, price) in rings {
                    let c0 = Int(((box.minX - grow - origin.x) / cell - 0.5).rounded(.up)), c1 = Int(((box.maxX + grow - origin.x) / cell - 0.5).rounded(.down))
                    let r0 = Int(((box.minY - grow - origin.y) / cell - 0.5).rounded(.up)), r1 = Int(((box.maxY + grow - origin.y) / cell - 0.5).rounded(.down))
                    // Nothing of it may be on the plot: things stay where they
                    // were when the plot is changed under them.
                    guard max(0, c0) <= min(columns - 1, c1), max(0, r0) <= min(rows - 1, r1) else { continue }
                    for r in max(0, r0)...min(rows - 1, r1) {
                        for c in max(0, c0)...min(columns - 1, c1) {
                            cost[r * columns + c] = max(cost[r * columns + c], price)
                        }
                    }
                }
            }
            for i in laid.indices where laid[i] && cost[i] < PathNetwork.throughSomething { cost[i] = PathNetwork.alongPath }
        }

        /// Somebody else's trench: cross it if need be, but not along it.
        mutating func shun(_ points: [Point], within reach: Double) {
            let r = Int((reach / cell).rounded(.up))
            for (a, b) in zip(points, points.dropFirst()) {
                let n = max(1, Int((distance(a, b) / cell).rounded(.up)))
                for k in 0...n {
                    let t = Double(k) / Double(n), i = index(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                    for dy in -r...r {
                        for dx in -r...r {
                            let c = i % columns + dx, row = i / columns + dy
                            if c >= 0, c < columns, row >= 0, row < rows { base[row * columns + c] = max(base[row * columns + c], 4) }
                        }
                    }
                }
            }
        }

        mutating func lay(_ points: [Point]) {
            lines.append(points)
            for (a, b) in zip(points, points.dropFirst()) {
                let n = max(1, Int((distance(a, b) / (cell * 0.4)).rounded(.up)))
                for k in 0...n {
                    let t = Double(k) / Double(n)
                    laid[index(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))] = true
                }
            }
        }

        /// Dijkstra over cells *and* the way they were entered, so that a turn
        /// has a price and the result is a path rather than a staircase.
        func route(from starts: [Door], to ends: [Door], apron: Double) -> [Point]? {
            let states = columns * rows * 4
            var best = [Float](repeating: .infinity, count: states)
            var parent = [Int32](repeating: -1, count: states)
            var heap = Heap()
            // Straight out of the door for as far as there is room to.
            func stand(_ door: Door) -> Int {
                var spot = 0
                for reach in [apron, apron * 0.7, apron * 0.45, 0.6] {
                    spot = index(Point(x: door.at.x + door.out.x * reach, y: door.at.y + door.out.y * reach))
                    if cost[spot] < PathNetwork.throughSomething { break }
                }
                return spot
            }
            // 0 east, 1 south, 2 west, 3 north.
            func heading(_ v: Point) -> Int { abs(v.x) > abs(v.y) ? (v.x > 0 ? 0 : 2) : (v.y > 0 ? 1 : 3) }

            for door in starts {
                let s = stand(door) * 4 + heading(door.out)
                if door.cost < best[s] { best[s] = door.cost; heap.push(door.cost, Int32(s)) }
            }
            // Coming to a door means walking against the way it faces.
            var goals: [Int: [(heading: Int, door: Door)]] = [:]
            for door in ends { goals[stand(door), default: []].append(((heading(door.out) + 2) % 4, door)) }
            let cheapest = ends.map(\.cost).min() ?? 0

            let step = [1, columns, -1, -columns]
            var arrived: (state: Int, door: Door, total: Float)?
            while let (d, packed) = heap.pop() {
                let s = Int(packed)
                if d > best[s] { continue }
                if let arrived, d + cheapest >= arrived.total { break }
                let here = s / 4, facing = s % 4
                for goal in goals[here] ?? [] {
                    let total = d + goal.door.cost + (goal.heading == facing ? 0 : PathNetwork.perTurn)
                    if arrived == nil || total < arrived!.total { arrived = (s, goal.door, total) }
                }
                let c = here % columns, r = here / columns
                for turn in [0, 1, 3] {
                    let way = (facing + turn) % 4
                    if (way == 0 && c == columns - 1) || (way == 2 && c == 0) || (way == 1 && r == rows - 1) || (way == 3 && r == 0) { continue }
                    let next = here + step[way]
                    let nd = d + cost[next] * Float(cell) + (turn == 0 ? 0 : PathNetwork.perTurn)
                    let ns = next * 4 + way
                    if nd < best[ns] { best[ns] = nd; parent[ns] = Int32(s); heap.push(nd, Int32(ns)) }
                }
            }
            guard let arrived else { return nil }

            var cells: [Int] = []
            var s = arrived.state
            while s >= 0 { cells.append(s / 4); s = Int(parent[s]) }
            cells.reverse()

            // Whatever of it already exists does not need laying twice.
            var origin: Point?
            if let last = cells.lastIndex(where: { laid[$0] }) {
                origin = nearestOnNetwork(to: centre(cells[last]))
                cells.removeFirst(last)
            }
            var points = simplify(cells.map(centre))
            if let origin {
                points = attach(points, start: origin)
            } else if let door = starts.min(by: { distance($0.at, points[0]) < distance($1.at, points[0]) }) {
                points = attach(points, to: door, atStart: true)
            }
            return simplify(attach(points, to: arrived.door, atStart: false))
        }

        private func nearestOnNetwork(to p: Point) -> Point? {
            var best: (Double, Point)?
            for line in lines {
                for (a, b) in zip(line, line.dropFirst()) {
                    let q = Polygon.project(p, onto: a, b), d = distance(p, q)
                    if best == nil || d < best!.0 { best = (d, q) }
                }
            }
            return best?.1
        }

        /// Slides the first leg onto the exact spot it leaves the network.
        private func attach(_ points: [Point], start: Point) -> [Point] {
            guard points.count > 1 else { return [start] + points }
            var points = points
            let isVertical = abs(points[0].x - points[1].x) < 1e-9
            guard points.count > 2 else {
                // One leg, and its far end is spoken for: step across to it.
                points[0] = isVertical ? Point(x: points[0].x, y: start.y) : Point(x: start.x, y: points[0].y)
                return [start] + points
            }
            if isVertical { points[1].x = start.x } else { points[1].y = start.y }
            points[0] = start
            return points
        }

        /// Ends a polyline square on a door. The grid knows cells; a door is
        /// wherever the middle of the wall is, and the last leg is slid
        /// sideways to line up with it instead of finishing on a jog.
        private func attach(_ points: [Point], to door: Door, atStart: Bool) -> [Point] {
            var points = atStart ? Array(points.reversed()) : points
            let last = points.count - 1
            let upDown = abs(door.out.y) > abs(door.out.x)
            guard abs(abs(door.out.x) + abs(door.out.y) - 1) < 1e-6 else { return finish(points + [door.at]) }
            func aligned(_ p: Point) -> Point { upDown ? Point(x: door.at.x, y: p.y) : Point(x: p.x, y: door.at.y) }
            let square = last > 0 && (upDown ? abs(points[last].x - points[last - 1].x) < 1e-9 : abs(points[last].y - points[last - 1].y) < 1e-9)
            points[last] = aligned(points[last])
            if square {
                if last - 1 > 0 { points[last - 1] = aligned(points[last - 1]) } else { points.insert(aligned(points[0]), at: 1) }
            }
            return finish(points + [door.at])

            func finish(_ points: [Point]) -> [Point] { atStart ? points.reversed() : points }
        }

        private func simplify(_ points: [Point]) -> [Point] {
            var out: [Point] = []
            for p in points {
                if let l = out.last, distance(l, p) < 1e-6 { continue }
                if out.count > 1 {
                    let a = out[out.count - 2], b = out[out.count - 1]
                    if abs((b.x - a.x) * (p.y - b.y) - (b.y - a.y) * (p.x - b.x)) < 1e-9 { out[out.count - 1] = p; continue }
                }
                out.append(p)
            }
            return out
        }
    }

    private struct Heap {
        private var items: [(key: Float, value: Int32)] = []
        mutating func push(_ key: Float, _ value: Int32) {
            items.append((key, value))
            var i = items.count - 1
            while i > 0 {
                let up = (i - 1) / 2
                guard items[i].key < items[up].key else { break }
                items.swapAt(i, up); i = up
            }
        }
        mutating func pop() -> (Float, Int32)? {
            guard let top = items.first else { return nil }
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var i = 0
                while true {
                    var least = i
                    for child in [2 * i + 1, 2 * i + 2] where child < items.count && items[child].key < items[least].key { least = child }
                    if least == i { break }
                    items.swapAt(i, least); i = least
                }
            }
            return (top.key, top.value)
        }
    }
}
