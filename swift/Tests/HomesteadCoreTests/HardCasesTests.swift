import Testing
import Foundation
import HomesteadEngine
@testable import HomesteadCore

/// Every kind of plot the form can describe, at both ends of every control.
/// Whatever is asked for, a plan stands on its own land, on dry ground, with
/// nothing inside anything else, and its figures are figures.
struct HardCasesTests {
    struct Case: CustomTestStringConvertible, Sendable {
        var name: String
        var boundary: [Point]
        var water: Waterfront?
        var people = 4, goats = 4, hens = 10
        var everything = true
        var testDescription: String { name }
    }

    static let cases: [Case] = {
        func river(_ edge: PlotEdge, _ width: Double) -> Waterfront { Waterfront(type: .river, edge: edge, widthM: width, flowSpeedMps: 1) }
        var all = [
            Case(name: "smallest", boundary: PlotShape.rectangle(width: 10, height: 10)),
            Case(name: "sliver", boundary: PlotShape.rectangle(width: 10, height: 200)),
            Case(name: "allotment", boundary: PlotShape.rectangle(width: 20, height: 30)),
            Case(name: "wide and shallow", boundary: PlotShape.rectangle(width: 150, height: 16)),
            Case(name: "estate", boundary: PlotShape.rectangle(width: 400, height: 300), people: 20, goats: 200, hens: 200),
            Case(name: "largest", boundary: PlotShape.rectangle(width: 1_000, height: 1_000)),
            Case(name: "all water", boundary: PlotShape.rectangle(width: 30, height: 30), water: Waterfront(type: .lake, edge: .north, widthM: 100)),
            Case(name: "nothing asked", boundary: PlotShape.rectangle(width: 40, height: 40), goats: 0, hens: 0, everything: false),
        ]
        for corner in [PlotCorner.nw, .ne, .sw, .se] {
            all.append(Case(name: "L \(corner)", boundary: PlotShape.lShape(width: 70, height: 60, notchWidth: 30, notchHeight: 25, corner: corner)))
            all.append(Case(name: "L \(corner), river south", boundary: PlotShape.lShape(width: 70, height: 60, notchWidth: 30, notchHeight: 25, corner: corner), water: river(.south, 9)))
        }
        for edge in PlotEdge.allCases {
            all.append(Case(name: "river \(edge)", boundary: PlotShape.rectangle(width: 70, height: 60), water: river(edge, 12)))
            all.append(Case(name: "pond \(edge)", boundary: PlotShape.rectangle(width: 50, height: 50), water: Waterfront(type: .pond, edge: edge, widthM: 15)))
        }
        // Whatever a hand can draw: any number of corners, dents and all.
        var state: UInt64 = 20_26
        func roll(_ low: Double, _ high: Double) -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return low + (high - low) * Double(state >> 40) / Double(1 << 24)
        }
        let count = Int(ProcessInfo.processInfo.environment["DRAWN"] ?? "") ?? 24
        for i in 0..<count {
            let sides = 3 + i % 7, reach = roll(18, 60), stretch = roll(0.55, 1.5), turn = roll(0, 1)
            let corners = (0..<sides).map { k -> Point in
                let angle = (Double(k) + turn + roll(-0.25, 0.25)) / Double(sides) * 2 * .pi, far = reach * roll(0.55, 1)
                return Point(x: cos(angle) * far * stretch, y: sin(angle) * far)
            }
            var drawing = PlotDrawing(corners: corners)
            drawing.road = i % 3 == 0 ? i % sides : nil
            guard drawing.problem == nil, let plan = drawing.plan() else { continue }
            all.append(Case(name: "drawn \(i)", boundary: plan.boundary, water: i % 4 == 1 ? river(PlotEdge.allCases[i / 4 % 4], 8) : nil, everything: i % 2 == 0))
        }
        return all
    }()

    @Test(arguments: cases) func aPlanHoldsTogether(_ given: Case) throws {
        var plot = Plot(boundary: given.boundary)
        plot.waterfront = given.water
        var document = PlanDocument.blank(name: "Hard case", widthM: 10, heightM: 10)
        document.plot = plot
        document.brief.structuredInputs.householdSize = given.people
        document.brief.structuredInputs.animals = [AnimalRequest(type: "goats", count: given.goats), AnimalRequest(type: "poultry", count: given.hens)].filter { $0.count > 0 }
        document.brief.structuredInputs.crops = given.everything ? Sizing.cropVocabulary.map(\.key) : []
        document.brief.structuredInputs.infrastructure = given.everything ? Sizing.infrastructureVocabulary.map(\.key) : []
        let model = ProjectModel(document: document)

        for (mode, shape) in [(PlanningMode.productionMax, HouseShape.lshape), (.beautyBalanced, .rect)] {
            model.updateStructuredInputs { $0.houseShape = shape }
            let id = model.generateVariant(mode: mode, seed: 3)
            let variant = try #require(model.variant(id)), objects = variant.objects
            let shore = WaterfrontModel.shoreline(of: plot)

            for object in objects where !object.isRoofMounted {
                let corners = object.transform.corners
                if !Placement.waterLovingTypes.contains(object.typeId) {
                    #expect(corners.allSatisfy { corner in Polygon.contains(corner, polygon: plot.boundary) || (Polygon.distanceToBoundary(corner, polygon: plot.boundary) ?? 1) < 0.01 }, "\(object.label) is off the plot")
                    if let shore { #expect(Polygon.clearance(corners, shore) > 0, "\(object.label) is in the water") }
                }
            }
            let standing = objects.filter { !$0.isRoofMounted }
            for (i, a) in standing.enumerated() {
                for b in standing[(i + 1)...] {
                    #expect(Polygon.clearance(a.transform.corners, b.transform.corners) > 0, "\(a.label) and \(b.label) overlap")
                }
            }

            // Somebody has to be able to live there and get in.
            if Polygon.area(plot.boundary) > 600, given.water == nil { #expect(objects.contains { $0.category == .residential && $0.typeId.hasPrefix("house") }, "no house") }
            for path in variant.paths {
                for p in path.points { #expect(Polygon.contains(p, polygon: plot.boundary) || (Polygon.distanceToBoundary(p, polygon: plot.boundary) ?? 9) < 0.6, "\(path.id) leaves the plot") }
            }
            for line in Services.lines(objects: objects, plot: plot) {
                #expect(line.points.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "\(line.id)")
            }

            let figures = try #require(model.statistics(for: id)), cost = try #require(model.costEstimate(for: id, region: CostData.costRegions[0]))
            for number in [figures.food.coverage, figures.energy.coverage, figures.water.demand, figures.water.peakDay, figures.labour.hoursPerWeek,
                           cost.constructionTotalUsd, cost.annualMaintenanceTotalUsd, cost.landCostUsd] {
                #expect(number.isFinite && number >= 0)
            }
            let land = figures.land
            #expect(abs(land.buildings + land.growing + land.animals + land.paved + land.water + land.open - land.total) < land.total * 0.02 + 0.5, "\(land)")
            let json = try ViewerPlan(plot: plot, variant: variant).json()
            // For looking at: DUMP=folder writes every case as the viewer takes it.
            if let folder = ProcessInfo.processInfo.environment["DUMP"], mode == .productionMax {
                try json.write(toFile: "\(folder)/\(given.name.replacingOccurrences(of: " ", with: "-")).json", atomically: true, encoding: .utf8)
            }
        }
    }
}
