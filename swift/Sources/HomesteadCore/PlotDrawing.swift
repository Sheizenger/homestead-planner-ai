import Foundation
import HomesteadEngine

/// A plot being drawn: its corners in metres, x east and y south, from
/// wherever the drawing was begun.
public struct PlotDrawing: Equatable, Sendable {
    public var corners: [Point] = []
    /// The side the road is on, as the corner it starts from. `nil` leaves it
    /// to be worked out.
    public var road: Int?

    public init(corners: [Point] = [], road: Int? = nil) { self.corners = corners; self.road = road }

    public static let smallest = 100.0, largest = 1_000_000.0, longest = 1_500.0

    public enum Problem: Equatable, Sendable { case unfinished, crossing, tooSmall, tooLarge, tooNarrow }

    public var problem: Problem? {
        guard corners.count > 2 else { return .unfinished }
        if crosses { return .crossing }
        if area < Self.smallest { return .tooSmall }
        guard let bounds = Rect(bounding: corners) else { return .unfinished }
        if area > Self.largest || max(bounds.width, bounds.height) > Self.longest { return .tooLarge }
        return narrowest < 6 ? .tooNarrow : nil
    }

    public var area: Double { corners.count > 2 ? Polygon.area(corners) : 0 }
    public var perimeter: Double { corners.count > 2 ? corners.indices.reduce(0) { $0 + length(ofSide: $1) } : 0 }

    /// Nothing long where there is no such side: a list of them on screen asks
    /// once more for the ones just taken away before it lets them go.
    public func side(_ i: Int) -> (Point, Point) {
        guard corners.indices.contains(i) else { return (Point(x: 0, y: 0), Point(x: 0, y: 0)) }
        return (corners[i], corners[(i + 1) % corners.count])
    }
    public func length(ofSide i: Int) -> Double { let s = side(i); return distance(s.0, s.1) }

    /// A new corner on a side, where it was clicked.
    @discardableResult
    public mutating func insert(at p: Point, onSide i: Int) -> Int {
        guard corners.indices.contains(i) else { return i }
        corners.insert(p, at: i + 1)
        if let road, road > i { self.road = road + 1 }
        return i + 1
    }

    public mutating func remove(_ i: Int) {
        guard corners.indices.contains(i) else { return }
        corners.remove(at: i)
        if let road { self.road = road == i || road >= corners.count ? nil : road > i ? road - 1 : road }
    }

    /// Makes a side as long as the papers say, moving its far corner.
    public mutating func setLength(_ metres: Double, ofSide i: Int) {
        let (a, b) = side(i), now = distance(a, b)
        guard now > 0.01, metres >= 1 else { return }
        corners[(i + 1) % corners.count] = Point(x: a.x + (b.x - a.x) * metres / now, y: a.y + (b.y - a.y) * metres / now)
    }

    /// The same shape at the size the papers say.
    public mutating func setArea(_ m2: Double) {
        guard area > 1, m2 >= 1, let b = Rect(bounding: corners) else { return }
        let k = (m2 / area).squareRoot()
        corners = corners.map { Point(x: b.midX + ($0.x - b.midX) * k, y: b.midY + ($0.y - b.midY) * k) }
    }

    /// Square to the side before it, or straight on, when nearly so.
    public func snapped(_ p: Point, moving i: Int, within reach: Double) -> Point {
        guard corners.count > 1 else { return p }
        let n = corners.count
        // The line nearest to `p` off either neighbour; where both are near, the
        // corner they make.
        var lines: [(at: Point, along: Point, away: Double)] = []
        // The two neighbours, each with the side beyond it to be square to.
        for (hinge, beyond) in [((i + n - 1) % n, (i + n - 2) % n), ((i + 1) % n, (i + 2) % n)] where hinge != i && beyond != i && beyond != hinge {
            let h = corners[hinge], b = corners[beyond], l = distance(h, b)
            guard l > 0.1 else { continue }
            let d = Point(x: (h.x - b.x) / l, y: (h.y - b.y) / l)
            var best: (at: Point, along: Point, away: Double)?
            for along in [d, Point(x: -d.y, y: d.x)] {
                let t = (p.x - h.x) * along.x + (p.y - h.y) * along.y, q = Point(x: h.x + along.x * t, y: h.y + along.y * t)
                if distance(p, q) < min(reach, best?.away ?? .infinity) { best = (q, along, distance(p, q)) }
            }
            if let best { lines.append(best) }
        }
        guard lines.count == 2 else { return lines.first?.at ?? p }
        let (a, b) = (lines[0], lines[1]), det = a.along.x * b.along.y - a.along.y * b.along.x
        if abs(det) > 0.3 {
            let t = ((b.at.x - a.at.x) * b.along.y - (b.at.y - a.at.y) * b.along.x) / det
            let q = Point(x: a.at.x + a.along.x * t, y: a.at.y + a.along.y * t)
            if distance(p, q) < reach * 1.5 { return q }
        }
        return a.away < b.away ? a.at : b.at
    }

    public static func rectangle(area: Double, about c: Point) -> PlotDrawing {
        let depth = (area / 1.3).squareRoot(), width = area / depth
        return PlotDrawing(corners: [
            Point(x: c.x - width / 2, y: c.y - depth / 2), Point(x: c.x + width / 2, y: c.y - depth / 2),
            Point(x: c.x + width / 2, y: c.y + depth / 2), Point(x: c.x - width / 2, y: c.y + depth / 2),
        ])
    }

    // MARK: - Into a plan

    /// The outline as the planner wants it: the road along the bottom, the
    /// corner at zero, clockwise; and how it was turned to get there.
    ///
    /// The planner knows one front, the bottom, and sets buildings square to
    /// the page. Turning the page to the road is what makes both true of a
    /// plot lying at any angle.
    public func plan(at origin: Coordinate? = nil) -> (boundary: [Point], frame: LandFrame)? {
        guard problem == nil else { return nil }
        var shape = corners
        var front = road ?? likelyFront
        if signedArea < 0 { shape.reverse(); front = (2 * corners.count - 2 - front) % corners.count }
        let a = shape[front], b = shape[(front + 1) % shape.count]
        // Clockwise on the page, the bottom side runs from right to left.
        var turn = 180 - atan2(b.y - a.y, b.x - a.x) * 180 / .pi
        turn = (turn + 540).truncatingRemainder(dividingBy: 360) - 180
        if abs(turn) < 0.05 { turn = 0 }
        let turned = shape.map { LandFrame.turned($0, by: turn) }
        guard let box = Rect(bounding: turned) else { return nil }
        func round(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        let boundary = turned.map { Point(x: round($0.x - box.minX), y: round($0.y - box.minY)) }
        return (boundary, LandFrame(origin: origin ?? Coordinate(latitude: 0, longitude: 0), turnDeg: turn, shift: Point(x: -box.minX, y: -box.minY)))
    }

    /// Without a road to go by, the side furthest south, as on a new plan.
    public var likelyFront: Int {
        corners.indices.max { a, b in
            let l = side(a), r = side(b), ly = (l.0.y + l.1.y) / 2, ry = (r.0.y + r.1.y) / 2
            return abs(ly - ry) > 0.5 ? ly < ry : length(ofSide: a) < length(ofSide: b)
        } ?? 0
    }

    // MARK: - Geometry

    private var signedArea: Double {
        corners.indices.reduce(0) { let s = side($1); return $0 + s.0.x * s.1.y - s.1.x * s.0.y } / 2
    }

    private var crosses: Bool {
        let n = corners.count
        guard n > 3 else { return false }
        for i in 0..<n {
            for j in (i + 1)..<n where j != i + 1 && (j + 1) % n != i {
                if Self.meet(side(i), side(j)) { return true }
            }
        }
        return false
    }

    static func meet(_ s: (Point, Point), _ t: (Point, Point)) -> Bool {
        func turn(_ a: Point, _ b: Point, _ c: Point) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        return turn(s.0, s.1, t.0) * turn(s.0, s.1, t.1) <= 0 && turn(t.0, t.1, s.0) * turn(t.0, t.1, s.1) <= 0
    }

    /// The least width across any of its sides.
    private var narrowest: Double {
        corners.indices.map { i in
            let (a, b) = side(i), l = max(0.01, distance(a, b))
            let across = corners.map { ((b.x - a.x) * ($0.y - a.y) - (b.y - a.y) * ($0.x - a.x)) / l }
            return across.max()! - across.min()!
        }.min() ?? 0
    }
}
