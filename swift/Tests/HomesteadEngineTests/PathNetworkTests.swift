import Foundation
import Testing
@testable import HomesteadEngine

/// The corrected paths and fences, over a spread of plots and seeds.
struct PathNetworkTests {
    struct Case {
        let name: String
        let layout: Layout
        let plot: Plot
    }

    static func brief(full: Bool, house: HouseShape = .rect) -> Brief {
        var inputs = StructuredInputs()
        inputs.householdSize = 4
        inputs.houseShape = house
        inputs.crops = full ? ["potato", "vegetable", "grain", "berries", "orchard", "vineyard", "greenhouse", "raised-beds"] : ["vegetable", "berries"]
        inputs.animals = [AnimalRequest(type: "goats", count: full ? 6 : 2), AnimalRequest(type: "poultry", count: 12)]
        inputs.infrastructure = full
            ? ["solar", "well", "septic", "water-tank", "compost", "cellar", "woodshed", "garage", "barn", "pool", "gazebo", "apiary", "workshop", "dock"]
            : ["garage", "well", "septic", "pool"]
        return Brief(structuredInputs: inputs)
    }

    static let cases: [Case] = {
        var cases: [Case] = []
        let river = Waterfront(type: .river, edge: .north, widthM: 11, flowSpeedMps: 1.2)
        let lake = Waterfront(type: .lake, edge: .west, widthM: 14)
        for seed in [1, 7, 23] {
            for (name, boundary, water, full, house) in [
                ("dry", PlotShape.rectangle(width: 60, height: 45), nil, false, HouseShape.rect),
                ("river", PlotShape.rectangle(width: 95, height: 72), river, true, .rect),
                ("lake", PlotShape.rectangle(width: 90, height: 80), lake, true, .lshape),
                ("notched", PlotShape.lShape(width: 80, height: 60, notchWidth: 25, notchHeight: 20, corner: .ne), nil, false, .rect),
            ] as [(String, [Point], Waterfront?, Bool, HouseShape)] {
                let plot = Plot(boundary: boundary, waterfront: water)
                let layout = Generate.variant(plot: plot, brief: brief(full: full, house: house), mode: .beautyBalanced, seed: seed)
                cases.append(Case(name: "\(name)/\(seed)", layout: layout, plot: plot))
            }
        }
        return cases
    }()

    private func samples(_ points: [Point]) -> [Point] {
        zip(points, points.dropFirst()).flatMap { a, b -> [Point] in
            let n = max(1, Int(distance(a, b) / 0.2))
            return (0...n).map { Point(x: a.x + (b.x - a.x) * Double($0) / Double(n), y: a.y + (b.y - a.y) * Double($0) / Double(n)) }
        }
    }

    private func inside(_ p: Point, _ box: Rect, by margin: Double) -> Bool {
        p.x > box.minX + margin && p.x < box.maxX - margin && p.y > box.minY + margin && p.y < box.maxY - margin
    }

    /// The complaint: gravel through the paddock and across the berry rows.
    @Test func noPathWalksThroughAnything() {
        for item in Self.cases {
            for path in item.layout.paths {
                let points = samples(path.points)
                for object in item.layout.objects where !object.isRoofMounted {
                    let crossed = points.contains { point in
                        guard inside(point, object.transform.aabb, by: 0.25) else { return false }
                        // The courtyard of an L-shaped house is outdoors.
                        guard object.typeId == "house-l" else { return true }
                        return Polygon.contains(point, polygon: LShape.footprint(of: object.transform))
                    }
                    #expect(!crossed, Comment(rawValue: "\(item.name): \(path.id) crosses \(object.id)"))
                }
            }
        }
    }

    /// In at the gate and into the garage, without a tour of the house.
    @Test func theDriveIsShort() {
        for item in Self.cases {
            guard let drive = item.layout.paths.first(where: { $0.id == "path-driveway" }) else { continue }
            let length = zip(drive.points, drive.points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
            #expect(length < 25, Comment(rawValue: "\(item.name): \(length) m"))
        }
    }

    /// Straight in at the gate and into the garage, however full the plot: a
    /// shed in front of it used to send the car round the house.
    @Test func nothingStandsBetweenTheRoadAndTheGarage() throws {
        for item in Self.cases {
            guard let garage = item.layout.objects.first(where: { $0.typeId == "garage" }) else { continue }
            let gate = try #require(PathsAndFences.gate(objects: item.layout.objects, plot: item.plot))
            #expect(PathsAndFences.isGateOpposite(garage, gate: gate), Comment(rawValue: item.name))
        }
    }

    @Test func everythingThatNeedsAPathHasOneThatArrives() {
        for item in Self.cases {
            for object in item.layout.objects where ObjectLibrary[object.typeId]?.needsAccess == true && !object.isRoofMounted {
                let id = object.typeId == "garage" ? "path-driveway"
                    : ObjectLibrary.houseTypeIDs.contains(object.typeId) ? "path-entrance" : "path-\(object.id)"
                guard let end = item.layout.paths.first(where: { $0.id == id })?.points.last else {
                    Issue.record("\(item.name): nothing leads to \(object.id)")
                    continue
                }
                let arrives = PathNetwork.doors(of: object).contains { distance($0.at, end) < 1e-6 }
                #expect(arrives, Comment(rawValue: "\(item.name): \(id) stops at \(end)"))
            }
        }
    }

    /// Every path is joined on to another, back to the gate: no gravel that
    /// starts in the middle of the lawn.
    @Test func theNetworkIsInOnePiece() {
        for item in Self.cases {
            for (index, path) in item.layout.paths.enumerated() where index > 0 {
                let start = path.points[0]
                let house = item.layout.objects.first { ObjectLibrary.houseTypeIDs.contains($0.typeId) }!
                let atADoor = PathNetwork.doors(of: house).contains { distance($0.at, start) < 1e-6 }
                let onAPath = item.layout.paths[..<index].contains { other in
                    zip(other.points, other.points.dropFirst()).contains { distance(Polygon.project(start, onto: $0, $1), start) < 0.05 }
                }
                let atTheGate = distance(start, item.layout.paths[0].points[0]) < 0.05
                // The front door's own gate, joined to the drive by a step across.
                let atItsOwn = path.id == "path-entrance" && PathsAndFences.entrances(objects: item.layout.objects, plot: item.plot)?.walk == start
                    && item.layout.paths.contains { $0.id == "path-link" }
                #expect(atADoor || onAPath || atTheGate || atItsOwn, Comment(rawValue: "\(item.name): \(path.id) starts nowhere, at \(start)"))
            }
        }
    }

    @Test func pathsKeepOutOfTheWaterAndOnTheProperty() {
        for item in Self.cases {
            let water = WaterfrontModel.bounds(of: item.plot)
            for path in item.layout.paths where !path.id.contains("dock") {
                for point in samples(path.points) {
                    if let water { #expect(!inside(point, water, by: 0.1), Comment(rawValue: "\(item.name): \(path.id)")) }
                    let bounds = item.plot.bounds!
                    #expect(point.x >= bounds.minX - 1e-6 && point.x <= bounds.maxX + 1e-6 && point.y >= bounds.minY - 1e-6 && point.y <= bounds.maxY + 1e-6)
                }
            }
        }
    }

    // MARK: - Fences

    /// Three sides of a riverside plot are fenced, not one: the sides that run
    /// down to the water used to be dropped whole.
    @Test func theBoundaryIsFencedAsFarAsTheBank() {
        for item in Self.cases {
            let perimeter = item.layout.fences.filter { $0.fenceType == .perimeter }.reduce(0) { $0 + $1.lengthM }
            let whole = zip(item.plot.boundary, item.plot.boundary.dropFirst() + [item.plot.boundary[0]]).reduce(0) { $0 + distance($1.0, $1.1) }
            guard let water = item.plot.waterfront else {
                #expect(abs(perimeter - whole) < 1e-6, Comment(rawValue: item.name))
                continue
            }
            let bounds = item.plot.bounds!
            let front = water.edge == .north || water.edge == .south ? bounds.width : bounds.height
            let expected = whole - front - 2 * (water.widthM + 0.5)
            #expect(abs(perimeter - expected) < 0.01, Comment(rawValue: "\(item.name): \(perimeter) m of \(expected)"))
        }
    }

    @Test func noFenceCrossesTheBoundaryOrGoesRoundATank() {
        for item in Self.cases {
            let bounds = item.plot.bounds!
            for fence in item.layout.fences {
                for p in fence.points {
                    #expect(p.x >= bounds.minX && p.x <= bounds.maxX && p.y >= bounds.minY && p.y <= bounds.maxY, Comment(rawValue: "\(item.name): \(fence.id) at \(p)"))
                }
                for type in ["water-tank", "rainwater-cistern", "poultry-coop", "goat-shelter", "micro-hydro", "well"] {
                    #expect(!fence.id.hasPrefix("fence-obj-\(type)-"), Comment(rawValue: fence.id))
                }
            }
        }
    }

    @Test func nothingIsBuiltOnThePropertyLine() {
        for item in Self.cases {
            let bounds = item.plot.bounds!
            for object in item.layout.objects where !Placement.waterLovingTypes.contains(object.typeId) && !object.isRoofMounted {
                let box = object.transform.aabb
                let gap = min(box.minX - bounds.minX, bounds.maxX - box.maxX, box.minY - bounds.minY, bounds.maxY - box.maxY)
                #expect(gap >= Placement.boundaryMargin - 1e-6, Comment(rawValue: "\(item.name): \(object.id) is \(gap) m from the edge"))
            }
        }
    }
}
