import Foundation
import HomesteadEngine

/// The buildings the map shows inside the boundary: what is there already.
///
/// The map gives an outline and little else, so what each one is, is a guess
/// by its size, and the owner puts it right. Left out, the plan would build on
/// top of a house somebody lives in.
enum Standing {
    static func objects(features: [MapFeature], frame: LandFrame, boundary: [Point]) -> [ExistingObject] {
        let plot = Polygon.area(boundary)
        let boxes = features.compactMap { feature -> (box: Transform, height: Double)? in
            guard case let .building(height) = feature.kind else { return nil }
            let points = feature.points.map(frame.point)
            guard let box = tightBox(round: points), Polygon.contains(box.center, polygon: boundary) else { return nil }
            let area = box.width * box.height
            // A smudge, or something the plot is a part of rather than the
            // other way round.
            guard area >= 5, area < plot * 0.5 else { return nil }
            return (box, height)
        }.sorted { $0.box.width * $0.box.height > $1.box.width * $1.box.height }

        var hasHouse = false
        return boxes.prefix(12).enumerated().map { index, found in
            let area = found.box.width * found.box.height, type: String
            if !hasHouse, area >= 28 { type = "house"; hasHouse = true } else { type = area >= 45 ? "barn" : area >= 16 ? "workshop" : "shed" }
            return ExistingObject(
                id: "standing-\(index + 1)", type: type, transform: found.box, label: ObjectLibrary[type]!.label,
                metadata: type == "house" && found.height >= 6.5 ? ["floors": .number(2)] : nil
            )
        }
    }

    /// The smallest rectangle round a shape: it lies along one of its sides.
    static func tightBox(round points: [Point]) -> Transform? {
        guard points.count > 2 else { return nil }
        var best: Transform?
        for (a, b) in zip(points, points.dropFirst() + [points[0]]) where distance(a, b) > 0.5 {
            // To within a quarter turn, so that a house lies along the page.
            var angle = atan2(b.y - a.y, b.x - a.x).truncatingRemainder(dividingBy: .pi / 2)
            if angle > .pi / 4 { angle -= .pi / 2 } else if angle < -.pi / 4 { angle += .pi / 2 }
            if abs(angle) < 0.035 { angle = 0 }
            let c = cos(angle), s = sin(angle)
            let turned = points.map { Point(x: $0.x * c + $0.y * s, y: -$0.x * s + $0.y * c) }
            guard let box = Rect(bounding: turned) else { continue }
            if best == nil || box.width * box.height < best!.width * best!.height - 0.01 {
                best = Transform(x: box.midX * c - box.midY * s, y: box.midX * s + box.midY * c, width: box.width, height: box.height, rotationDeg: angle * 180 / .pi)
            }
        }
        return best
    }
}
