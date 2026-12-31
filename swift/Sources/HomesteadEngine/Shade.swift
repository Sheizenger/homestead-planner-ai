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
        case "woodlot": return 9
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
            let latitude = Sunshine.latitude(of: plot)
            let turn = plot.northAngleDeg * .pi / 180, side = latitude < 0 ? -1.0 : 1.0
            // North is `turn` clockwise from straight up, and up is minus y.
            towards = Point(x: -sin(turn) * side, y: cos(turn) * side)
            reach = 1 / tan(max(15, 90 - abs(latitude)) * .pi / 180)
        }
    }

    /// How much of it all the others together keep the sun from, 0 to 1.
    static func share(on object: PlanObject, among objects: [PlanObject], sun: Sun) -> Double {
        guard !object.isRoofMounted, ObjectLibrary[object.typeId]?.sunNeed == .full else { return 0 }
        return min(1, objects.reduce(0) { sum, other in
            guard other.id != object.id, !other.isRoofMounted else { return sum }
            return sum + share(of: object.transform, behind: other.transform, height: height(other), sun: sun)
        })
    }

    /// What is left of a harvest there. The noon shadow of spring and autumn
    /// is the worst of the day's: midsummer is brighter, and mornings and
    /// evenings light most of it. Half of full sun is what the leaf crops
    /// need to give anything, and what fruit gives nothing with.
    static func bears(_ share: Double) -> Double { 1 - 0.5 * share }
    /// Panels lose by the string: a third in shadow takes more than a third.
    static func generates(_ share: Double) -> Double { max(0.2, 1 - 1.2 * share) }

    /// How much of `ground` lies in the shadow of something `height` tall.
    static func share(of ground: Transform, behind thing: Transform, height: Double, sun: Sun) -> Double {
        share(of: seen(ground, sun), behind: seen(thing, sun), length: height * sun.reach)
    }

    /// The box round something as the light sees it: across it, and away from
    /// the sun.
    static func seen(_ t: Transform, _ sun: Sun) -> Rect {
        let turn = t.isSquareOn && t.rotationDeg.truncatingRemainder(dividingBy: 180) == 0 ? 0 : t.rotationDeg * .pi / 180
        let c = turn == 0 ? 1 : cos(turn), s = turn == 0 ? 0 : sin(turn), towards = sun.towards
        func half(_ dx: Double, _ dy: Double) -> Double { abs(dx * c + dy * s) * t.width / 2 + abs(dy * c - dx * s) * t.height / 2 }
        let x = t.x * towards.y - t.y * towards.x, y = -(t.x * towards.x + t.y * towards.y)
        let across = half(towards.y, -towards.x), along = half(towards.x, towards.y)
        return Rect(minX: x - across, minY: y - along, maxX: x + across, maxY: y + along)
    }

    /// The same for two already seen that way, and a shadow of that length.
    static func share(of a: Rect, behind b: Rect, length: Double) -> Double {
        guard length > 0.2 else { return 0 }
        let across = min(a.maxX, b.maxX) - max(a.minX, b.minX), along = min(a.maxY, b.maxY + length) - max(a.minY, b.minY)
        guard across > 0, along > 0 else { return 0 }
        return min(1, across * along / max(1e-9, a.width * a.height))
    }
}
