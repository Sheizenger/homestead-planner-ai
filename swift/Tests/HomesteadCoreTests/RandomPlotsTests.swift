import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

/// Plots and wishes nobody would think to write a test for, and somebody at
/// work on the plans, doing anything in any order. The numbers come from a
/// fixed start, so a failure is the same failure next time.
struct RandomPlotsTests {
    private struct Dice {
        var state: UInt64
        mutating func roll(_ low: Double, _ high: Double) -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return low + (high - low) * Double(state >> 40) / Double(1 << 24)
        }
        mutating func pick<T>(_ choices: [T]) -> T { choices[min(choices.count - 1, Int(roll(0, Double(choices.count))))] }
        mutating func some<T>(of all: [T], _ share: Double) -> [T] { all.filter { _ in roll(0, 1) < share } }
    }

    private static func project(_ dice: inout Dice, shape: Int) -> ProjectModel {
        let w = dice.roll(16, 90), h = dice.roll(18, 80)
        let outline: [Point]
        switch shape % 3 {
        case 0: outline = PlotShape.rectangle(width: w, height: h)
        case 1: outline = [Point(x: dice.roll(0, 5), y: dice.roll(0, 6)), Point(x: w - dice.roll(0, 5), y: dice.roll(0, 6)), Point(x: w, y: h - dice.roll(0, 5)), Point(x: 0, y: h)]
        default: outline = PlotShape.lShape(width: w, height: h, notchWidth: w * dice.roll(0.15, 0.45), notchHeight: h * dice.roll(0.15, 0.45), corner: dice.pick([.nw, .ne, .sw, .se]))
        }
        let model = ProjectModel(document: .blank(name: "", widthM: w, heightM: h))
        model.updateDrawing(outline, turnDeg: dice.roll(0, 360))
        if shape % 4 == 0 {
            model.updateWaterfront(Waterfront(type: dice.pick([.river, .lake, .pond]), edge: dice.pick([.north, .east, .west, .south]), widthM: dice.roll(4, 14)))
        }
        var inputs = StructuredInputs()
        inputs.householdSize = Int(dice.roll(1, 7)); inputs.houseFloors = dice.pick([1, 2])
        inputs.houseShape = dice.pick([.rect, .lshape]); inputs.houseSizePreset = dice.pick([.small, .medium, .large])
        inputs.crops = dice.some(of: Sizing.cropVocabulary.map(\.key), 0.4); inputs.infrastructure = dice.some(of: Sizing.infrastructureVocabulary.map(\.key), 0.35)
        inputs.animals = dice.some(of: Livestock.all, 0.35).map { AnimalRequest(type: $0.key, count: Int(dice.roll(1, 9))) }
        model.updateStructuredInputs { $0 = inputs }
        model.updateRegulatoryRegion(dice.pick([.generic, .ruSanPiN, .usGeneric]))
        return model
    }

    /// Everything on the plot and nothing inside anything else, and no rule
    /// broken that the plan does not own up to.
    @Test(arguments: 0..<24) func plansAreSound(_ number: Int) throws {
        var dice = Dice(state: 77 + UInt64(number) * 1_001)
        let model = Self.project(&dice, shape: number), plot = model.document.plot
        let id = model.generateVariant(mode: dice.pick(PlanningMode.allCases), seed: number), variant = try #require(model.variant(id))
        let ground = variant.objects.filter { !$0.isRoofMounted }
        #expect(PathsAndFences.gate(objects: variant.objects, plot: plot) != nil)
        for (index, object) in ground.enumerated() {
            if !Placement.waterLovingTypes.contains(object.typeId) {
                #expect(object.transform.corners.allSatisfy { Polygon.contains($0, polygon: plot.boundary) || (Polygon.distanceToBoundary($0, polygon: plot.boundary) ?? 1) < 0.01 }, "\(object.id) off the plot")
            }
            for other in ground[..<index] { #expect(Polygon.clearance(object.transform.corners, other.transform.corners) > 0, "\(object.id) in \(other.id)") }
        }
        #expect(model.warnings(for: id).filter { $0.severity == .critical && $0.ruleId != "capacity-overflow" }.map(\.ruleId) == [])
        if let house = ground.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }), let patio = ground.first(where: { $0.typeId == "patio" }) {
            #expect(Polygon.clearance(patio.transform.corners, house.transform.corners) < 10)
        }
    }

    /// Whatever is done, what is kept beside the plan stays in step with it.
    @Test(arguments: 0..<24) func nothingComesApartInUse(_ number: Int) throws {
        var dice = Dice(state: 5_077 + UInt64(number) * 1_001)
        let model = Self.project(&dice, shape: number), id = model.generateVariant(mode: .beautyBalanced, seed: number)
        model.setActiveVariant(id)
        let types = ObjectLibrary.all.map(\.id)
        for _ in 0..<14 {
            guard let objects = model.variant(id)?.objects, !objects.isEmpty, let bounds = model.document.plot.bounds else { break }
            let object = dice.pick(objects)
            var transform = object.transform
            switch Int(dice.roll(0, 14)) {
            case 0, 1: transform.x = dice.roll(bounds.minX, bounds.maxX); transform.y = dice.roll(bounds.minY, bounds.maxY); model.moveObject(object.id, in: id, to: transform)
            case 2: transform.rotationDeg = dice.roll(-180, 180); model.moveObject(object.id, in: id, to: transform)
            case 3: transform.width *= dice.roll(0.5, 1.6); model.resizeObject(object.id, in: id, to: transform)
            case 4: model.deleteObjects([object.id], in: id)
            case 5: model.addObject(typeId: dice.pick(types), in: id)
            case 6: model.duplicateObjects([object.id], in: id)
            case 7: model.setExisting(!model.isExisting(object.id), object.id, in: id)
            case 8: if let warning = model.warnings(for: id).first { model.applyFix(for: warning, in: id) }
            case 9: model.toggleLock(object.id, in: id)
            case 10: model.retype(object.id, to: dice.pick(types), in: id)
            case 11: model.updateWaterfront(dice.roll(0, 1) < 0.5 ? nil : Waterfront(type: .river, edge: dice.pick([.north, .east, .west, .south]), widthM: dice.roll(1, 80)))
            case 12: model.setStage(dice.pick(BuildStage.Kind.allCases), of: object.id, in: id)
            default: model.setFloors(Int(dice.roll(1, 4)), of: object.id, in: id)
            }
            let variant = try #require(model.variant(id)), region = dice.pick(CostData.costRegions)
            let total = try #require(model.costEstimate(for: id, region: region)).constructionTotalUsd
            #expect(total.isFinite && total >= 0)
            #expect(abs(total - model.stages(for: id, region: region).reduce(0) { $0 + $1.costUsd }) < 1)
            #expect(Set(variant.objects.map(\.id)).count == variant.objects.count)
            #expect(variant.paths.allSatisfy { $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
            #expect(!variant.objects.contains(where: \.isRoofMounted) || variant.objects.contains { ObjectLibrary.houseTypeIDs.contains($0.typeId) }, "panels on no roof")
            for existing in model.document.plot.existingObjects {
                let shown = variant.objects.first { $0.id == existing.id }
                #expect(shown?.transform == existing.transform && shown?.typeId == existing.type)
            }
            let part = ViewerPlan(plot: model.document.plot, variant: variant, standing: model.standing(after: dice.pick(BuildStage.Kind.allCases), in: id))
            #expect(part.paths.allSatisfy { $0.points.count > 1 })
            _ = model.advice(for: id, region: region)
        }
        #expect(try PlanDocumentCodec.decode(PlanDocumentCodec.encode(model.document)).plot.existingObjects.count == model.document.plot.existingObjects.count)
        let next = try #require(model.variant(model.generateVariant(mode: .beautyBalanced, seed: number)))
        for existing in model.document.plot.existingObjects { #expect(next.objects.contains { $0.id == existing.id }, "what stands was lost") }
    }
}
