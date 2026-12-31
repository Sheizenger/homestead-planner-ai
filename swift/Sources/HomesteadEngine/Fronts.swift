import Foundation

/// Which way a building looks.
public enum Fronts {
    /// Of its own footprint, before it is turned.
    public enum Side: String, Sendable, CaseIterable { case south = "s", east = "e", north = "n", west = "w" }

    /// A door is where the path comes; a building without one looks at the
    /// house, and the house at the gate.
    public static func face(of object: PlanObject, among objects: [PlanObject], paths: [PathEntity], gate: Point?) -> (side: Side, isReached: Bool) {
        let house = objects.first { ObjectLibrary.houseTypeIDs.contains($0.typeId) }, isHouse = object.id == house?.id
        let arrival = arrival(at: object, paths: paths, isHouse: isHouse)
        return (front(of: object.transform, towards: arrival ?? (isHouse ? gate : house?.transform.center) ?? gate), arrival != nil)
    }

    /// Where the path that serves this object reaches it, if one does.
    static func arrival(at object: PlanObject, paths: [PathEntity], isHouse: Bool) -> Point? {
        let id = isHouse ? "path-entrance" : object.typeId == "garage" ? "path-driveway" : "path-\(object.id)"
        return paths.first { $0.id == id }?.points.last
    }

    /// The side of the footprint a point is on. A door goes where the path
    /// arrives; a garage door goes where the drive does.
    static func front(of transform: Transform, towards target: Point?) -> Side {
        guard let target else { return .south }
        let radians = -transform.rotationDeg * .pi / 180
        let dx = target.x - transform.x, dy = target.y - transform.y
        // Measured against the half-extents, so a point off the long side of a
        // long building is off its long side.
        let across = (dx * cos(radians) - dy * sin(radians)) / max(transform.width / 2, 1e-9)
        let along = (dx * sin(radians) + dy * cos(radians)) / max(transform.height / 2, 1e-9)
        if abs(across) > abs(along) { return across > 0 ? .east : .west }
        return along >= 0 ? .south : .north
    }

    /// The house a sun array lies on.
    public static func host(of object: PlanObject, among objects: [PlanObject]) -> PlanObject? {
        let centre = object.transform.center
        return objects.first {
            guard $0.id != object.id, ObjectLibrary.houseTypeIDs.contains($0.typeId) else { return false }
            let box = $0.transform.aabb
            return centre.x >= box.minX && centre.x <= box.maxX && centre.y >= box.minY && centre.y <= box.maxY
        }
    }

    /// Degrees between the noon sun and the sunnier slope of a roof: 0 to 90.
    /// Roofs slope to the front and to the back, those of an L across its long
    /// wing, and the panels are drawn on the same slope.
    static func offNoon(_ house: PlanObject, side: Side, northAngleDeg: Double) -> Double {
        let quarter = house.typeId == "house-l" ? 0 : Double(Side.allCases.firstIndex(of: side)!)
        let turned = (-house.transform.rotationDeg + quarter * 90 + northAngleDeg) * .pi / 180
        return acos(min(1, abs(cos(turned)))) * 180 / .pi
    }
}
