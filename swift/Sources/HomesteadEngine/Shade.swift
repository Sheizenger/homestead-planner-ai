import Foundation

/// Where shadows fall: away from the noon sun, as long as the thing is tall.
///
/// The web app has this back to front, and takes a bed south of the house for
/// one in its shadow. It is reproduced there and put right here.
enum Shade {
    /// Metres to the ridge or the crown. What is left out casts nothing worth
    /// planning round.
    static func height(_ object: PlanObject) -> Double { height(object.typeId, floors: object.floors) }

    static func height(_ typeId: String, floors: Int) -> Double {
        switch typeId {
        case "house", "house-l": return floors > 1 ? 8.5 : 6
        case "barn": return 6.5
        case "garage", "workshop", "goat-shelter", "cow-byre", "banya": return 4
        case "orchard-trees": return 3.5
        case "shed", "woodshed", "cellar", "battery-room", "poultry-coop", "rabbit-hutches", "pigsty": return 2.8
        default: return 0
        }
    }

    struct Sun: Sendable {
        /// Towards the noon sun on the page.
        let towards: Point
        /// Metres of shadow to a metre of height, at noon in spring and autumn:
        /// longer than that at midsummer, and shorter than that at either end
        /// of a summer's day.
        let reach: Double

        init(_ plot: Plot) {
            let usual: [ClimateZone: Double] = [.cold: 62, .continental: 52, .temperate: 48, .mediterranean: 40, .arid: 32, .subtropical: 28]
            let latitude = plot.site?.latitude ?? usual[plot.climateZone] ?? 48
            let turn = plot.northAngleDeg * .pi / 180, side = latitude < 0 ? -1.0 : 1.0
            // North is `turn` clockwise from straight up, and up is minus y.
            towards = Point(x: -sin(turn) * side, y: cos(turn) * side)
            reach = 1 / tan(max(15, 90 - abs(latitude)) * .pi / 180)
        }
    }

    /// How much of `ground` lies in the shadow of something `height` tall.
    static func share(of ground: Transform, behind thing: Transform, height: Double, sun: Sun) -> Double {
        let length = height * sun.reach
        guard length > 0.2 else { return 0 }
        // Seen along the light: `v` across it, `u` away from the sun.
        func box(_ t: Transform) -> Rect {
            Rect(bounding: t.corners.map { Point(x: $0.x * sun.towards.y - $0.y * sun.towards.x, y: -($0.x * sun.towards.x + $0.y * sun.towards.y)) })!
        }
        let a = box(ground), b = box(thing)
        let across = min(a.maxX, b.maxX) - max(a.minX, b.minX), along = min(a.maxY, b.maxY + length) - max(a.minY, b.minY)
        guard across > 0, along > 0 else { return 0 }
        return min(1, across * along / max(1e-9, a.width * a.height))
    }
}
