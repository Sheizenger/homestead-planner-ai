import Testing
import Foundation
@testable import HomesteadEngine

struct ServicesTests {
    private static func plans() -> [(name: String, plot: Plot, layout: Layout)] {
        var plans: [(String, Plot, Layout)] = []
        for (name, climate, high) in [("flat", ClimateZone.temperate, nil), ("cold hill", .cold, PlotEdge.north), ("other way", .continental, .south)] as [(String, ClimateZone, PlotEdge?)] {
            for seed in [1, 4, 9] {
                var plot = Plot(boundary: PlotShape.rectangle(width: 80, height: 65), climateZone: climate)
                plot.elevation = high.map { PlotElevation(highEdge: $0, dropM: 3) }
                var inputs = StructuredInputs(
                    householdSize: 4, animals: [AnimalRequest(type: "goats", count: 4), AnimalRequest(type: "poultry", count: 12)],
                    crops: ["vegetable", "berries", "orchard", "greenhouse", "potato"],
                    infrastructure: ["garage", "barn", "well", "pump", "septic", "solar", "generator", "water-tank", "rainwater-cistern", "banya", "workshop"]
                )
                inputs.climateZone = climate
                plans.append(("\(name)/\(seed)", plot, Generate.variant(plot: plot, brief: Brief(structuredInputs: inputs), mode: .beautyBalanced, seed: seed)))
            }
        }
        return plans
    }
    private static let cases = plans().map { ($0.name, $0.plot, $0.layout, Services.lines(objects: $0.layout.objects, plot: $0.plot)) }

    @Test func everythingThatNeedsOneIsConnected() {
        for (name, _, layout, lines) in Self.cases {
            func reached(_ kind: ServiceKind) -> Set<String> {
                let ids = Set(lines.filter { $0.kind == kind }.flatMap { [$0.from, $0.to].compactMap { $0 } })
                return Set(layout.objects.filter { ids.contains($0.id) }.map(\.typeId))
            }
            let present = Set(layout.objects.map(\.typeId))
            #expect(reached(.water).isSuperset(of: present.intersection(["well", "pump", "water-tank", "house", "banya", "goat-paddock", "poultry-coop"])), Comment(rawValue: name))
            #expect(reached(.garden).isSuperset(of: present.intersection(["rainwater-cistern", "greenhouse", "vegetable-area", "orchard-trees", "berry-rows"])), Comment(rawValue: name))
            #expect(reached(.sewer) == present.intersection(["house", "banya", "septic"]), Comment(rawValue: name))
            #expect(reached(.power).isSuperset(of: present.intersection(["house", "garage", "barn", "workshop", "generator", "pump"])), Comment(rawValue: name))
            #expect(lines.contains { $0.kind == .power && $0.from == nil }, "\(name): no supply from the street")
        }
    }

    /// Each branch starts at an object or on a pipe that is already there.
    @Test func everyNetworkIsInOnePiece() {
        for (name, _, _, lines) in Self.cases {
            for line in lines where !(line.risesAtStart && line.risesAtEnd) {
                let tee = line.risesAtStart ? line.points.last! : line.points.first!
                let joined = lines.contains { other in
                    other.kind == line.kind && other.id != line.id && zip(other.points, other.points.dropFirst()).contains { a, b in
                        let p = Point(x: tee.x, y: tee.y), q = Polygon.project(p, onto: Point(x: a.x, y: a.y), Point(x: b.x, y: b.y))
                        guard distance(p, q) < 0.03 else { return false }
                        // And at the same depth there, not only in plan.
                        let l = distance(Point(x: a.x, y: a.y), Point(x: b.x, y: b.y)), t = l > 0 ? distance(Point(x: a.x, y: a.y), q) / l : 0
                        return abs(a.depth + (b.depth - a.depth) * t - tee.depth) < 0.02
                    }
                }
                #expect(joined, "\(name): \(line.id) joins nothing")
            }
        }
    }

    @Test func drainsRunDownhillAllTheWay() {
        for (name, plot, _, lines) in Self.cases {
            for line in lines where line.kind == .sewer && !line.pumped {
                let levels = line.points.map { ElevationModel.elevation(on: plot, at: Point(x: $0.x, y: $0.y)) - $0.depth }
                for (above, below, length) in zip(zip(levels, levels.dropFirst()), zip(line.points, line.points.dropFirst())).map({ ($0.0, $0.1, distance(Point(x: $1.0.x, y: $1.0.y), Point(x: $1.1.x, y: $1.1.y))) }) {
                    #expect(abs(above - below - Services.drainFall * length) < 1e-6, Comment(rawValue: name))
                }
                #expect(line.deepestM <= Services.deepestDrain + 1e-6, Comment(rawValue: name))
            }
        }
    }

    @Test func nothingIsLaidWhereItWouldFreeze() {
        for (name, plot, _, lines) in Self.cases {
            let frost = Services.frostDepth(of: plot)
            for line in lines {
                switch line.kind {
                case .water: #expect(line.points.allSatisfy { $0.depth >= frost + 0.5 - 1e-9 }, Comment(rawValue: name))
                case .sewer: #expect(line.points.allSatisfy { $0.depth >= max(0.7, frost - 0.3) - 1e-6 }, Comment(rawValue: name))
                case .garden, .power: #expect(line.points.allSatisfy { $0.depth > 0.3 }, Comment(rawValue: name))
                }
            }
        }
    }

    @Test func trenchesGoRoundBuildings() {
        for (name, _, layout, lines) in Self.cases {
            for line in lines {
                for object in layout.objects where !object.isRoofMounted && object.id != line.from && object.id != line.to {
                    let box = object.transform.aabb
                    var inside = 0.0
                    for (a, b) in zip(line.points, line.points.dropFirst()) {
                        let steps = 40, length = distance(Point(x: a.x, y: a.y), Point(x: b.x, y: b.y))
                        for k in 0..<steps {
                            let t = (Double(k) + 0.5) / Double(steps), x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                            if x > box.minX + 0.4, x < box.maxX - 0.4, y > box.minY + 0.4, y < box.maxY - 0.4 { inside += length / Double(steps) }
                        }
                    }
                    #expect(inside < 0.5, "\(name): \(line.id) runs \(inside) m under \(object.typeId)")
                }
            }
        }
    }

    /// SP 22.13330, 5.5.3, for Moscow's 34.2 and Yakutsk's 167.
    @Test func frostGoesByPlaceAndSoil() {
        #expect(Services.frostDepth(freezing: 34.2, soil: .loam) == 1.35)
        #expect(Services.frostDepth(freezing: 34.2, soil: .sandy) == 1.75)
        #expect(Services.frostDepth(freezing: 34.2, soil: .rocky) == 2.0)
        #expect(Services.frostDepth(freezing: 0, soil: .loam) == 0)
        var plot = Plot(boundary: PlotShape.rectangle(width: 40, height: 40))
        plot.site = Site(name: "Yakutsk", freezing: 166.9)
        #expect(Services.isBeyondFormula(plot) && Services.frostDepth(of: plot) == Services.deepestFrost)
        plot.frostDepthM = 1.1
        #expect(!Services.isBeyondFormula(plot) && Services.frostDepth(of: plot) == 1.1)
    }

    @Test func withoutAWellWaterComesFromTheStreet() {
        let house = PlanObject(id: "h", typeId: "house", category: .residential, transform: Transform(x: 20, y: 25, width: 10, height: 8), label: "House", layerId: .residential)
        let lines = Services.lines(objects: [house], plot: Plot(boundary: PlotShape.rectangle(width: 40, height: 40)))
        #expect(lines.map(\.kind) == [ServiceKind.water, .power])
        #expect(lines.allSatisfy { $0.from == nil && $0.to == "h" })
    }
}
