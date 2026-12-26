import Foundation

public struct ContourLine: Equatable, Sendable {
    public var elevationM: Double
    public var a: Point
    public var b: Point
}

/// A linear-grade elevation model, ported from `src/engine/elevation.ts`:
/// 0 m at the boundary edge opposite `highEdge`, rising to `dropM` at
/// `highEdge` itself, interpolated linearly between. A coarse stand-in for a
/// survey, not GIS-grade terrain — see AGENTS.md.
public enum ElevationModel {
    public static func elevation(on plot: Plot, at point: Point) -> Double {
        if let terrain = plot.terrain { return terrain.height(at: point) }
        guard let el = plot.elevation, el.dropM > 0, let b = plot.bounds else { return 0 }
        let spanY = max(1e-6, b.height)
        let spanX = max(1e-6, b.width)
        switch el.highEdge {
        case .north: return el.dropM * ((b.maxY - point.y) / spanY)
        case .south: return el.dropM * ((point.y - b.minY) / spanY)
        case .west: return el.dropM * ((b.maxX - point.x) / spanX)
        case .east: return el.dropM * ((point.x - b.minX) / spanX)
        }
    }

    /// The slope, in the engine's terms, that comes nearest to real ground:
    /// the side it rises towards most, and by how much from side to side.
    /// Nothing under half a metre, which nobody would call a slope.
    public static func plane(of terrain: Terrain, over boundary: [Point]) -> PlotElevation? {
        guard let b = Rect(bounding: boundary), b.width > 0, b.height > 0 else { return nil }
        var points: [(x: Double, y: Double, h: Double)] = []
        for i in 0...10 {
            for j in 0...10 {
                let p = Point(x: b.minX + b.width * Double(i) / 10, y: b.minY + b.height * Double(j) / 10)
                if Polygon.contains(p, polygon: boundary) { points.append((p.x - b.midX, p.y - b.midY, terrain.height(at: p))) }
            }
        }
        guard points.count > 3 else { return nil }
        let n = Double(points.count)
        let mx = points.reduce(0) { $0 + $1.x } / n, my = points.reduce(0) { $0 + $1.y } / n, mh = points.reduce(0) { $0 + $1.h } / n
        var xx = 0.0, xy = 0.0, yy = 0.0, xh = 0.0, yh = 0.0
        for p in points {
            let x = p.x - mx, y = p.y - my, h = p.h - mh
            xx += x * x; xy += x * y; yy += y * y; xh += x * h; yh += y * h
        }
        let det = xx * yy - xy * xy
        guard det > 1e-6 else { return nil }
        let east = (xh * yy - yh * xy) / det * b.width, south = (yh * xx - xh * xy) / det * b.height
        let edge: PlotEdge = abs(east) > abs(south) ? (east > 0 ? .east : .west) : (south > 0 ? .south : .north)
        let drop = (max(abs(east), abs(south)) * 10).rounded() / 10
        return drop < 0.5 ? nil : PlotElevation(highEdge: edge, dropM: drop)
    }

    /// Rounds a raw interval up to a "nice" number (1/2/5 × a power of ten)
    /// so contour labels read "2 m", "5 m", "10 m" rather than "3.7 m".
    private static func niceInterval(_ raw: Double) -> Double {
        guard raw > 0 else { return 1 }
        let magnitude = pow(10, floor(log10(raw)))
        let normalized = raw / magnitude
        let nice: Double = normalized < 1.5 ? 1 : normalized < 3 ? 2 : normalized < 7 ? 5 : 10
        return nice * magnitude
    }

    /// Straight lines parallel to the low/high edges, evenly spaced by
    /// elevation and clipped to the plot's bounding box — a fine visual
    /// approximation even on a concave polygon, the same tradeoff already
    /// accepted for the grid lines.
    public static func contourLines(on plot: Plot, targetCount: Int = 5) -> [ContourLine] {
        guard let el = plot.elevation, el.dropM > 0, let bounds = plot.bounds else { return [] }
        let interval = niceInterval(el.dropM / Double(targetCount))
        var lines: [ContourLine] = []
        var level = interval
        while level < el.dropM - 1e-6 {
            let t = level / el.dropM
            let a: Point
            let b: Point
            switch el.highEdge {
            case .north:
                let y = bounds.maxY - t * bounds.height
                a = Point(x: bounds.minX, y: y)
                b = Point(x: bounds.maxX, y: y)
            case .south:
                let y = bounds.minY + t * bounds.height
                a = Point(x: bounds.minX, y: y)
                b = Point(x: bounds.maxX, y: y)
            case .west:
                let x = bounds.maxX - t * bounds.width
                a = Point(x: x, y: bounds.minY)
                b = Point(x: x, y: bounds.maxY)
            case .east:
                let x = bounds.minX + t * bounds.width
                a = Point(x: x, y: bounds.minY)
                b = Point(x: x, y: bounds.maxY)
            }
            lines.append(ContourLine(elevationM: level, a: a, b: b))
            level += interval
        }
        return lines
    }
}
