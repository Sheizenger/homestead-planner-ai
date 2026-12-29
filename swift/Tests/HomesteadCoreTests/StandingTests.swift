import Testing
import Foundation
import HomesteadEngine
@testable import HomesteadCore

/// What is on the plot already, and what was pinned: the next plan goes round
/// them.
struct StandingTests {
    private func model(_ width: Double = 40, _ depth: Double = 50) -> ProjectModel {
        let model = ProjectModel(document: .blank(name: "", widthM: width, heightM: depth))
        model.updateStructuredInputs { $0.householdSize = 4; $0.crops = ["vegetable", "berries", "greenhouse"]; $0.infrastructure = ["garage", "septic", "well", "banya"] }
        return model
    }

    @Test func thePinnedStayWhereTheyWerePut() throws {
        let model = model(), first = model.generateVariant(mode: .beautyBalanced, seed: 3)
        let shed = try #require(model.variant(first)?.objects.first { $0.typeId == "shed" })
        var corner = shed.transform
        corner.x = 5; corner.y = 5
        model.moveObject(shed.id, in: first, to: corner)
        model.toggleLock(shed.id, in: first)
        for seed in 4..<8 {
            let plan = try #require(model.variant(model.generateVariant(mode: .productionMax, seed: seed)))
            let sheds = plan.objects.filter { $0.typeId == "shed" }
            #expect(sheds.map(\.transform) == [corner], "there is one shed, and it is where it was")
            for other in plan.objects where other.typeId != "shed" { #expect(!other.transform.aabb.overlaps(corner.aabb), "\(other.typeId) is on it") }
        }
    }

    @Test func aHouseThatStandsIsPlannedRoundAndNotPaidFor() throws {
        let model = model()
        model.updateDrawing(PlotShape.rectangle(width: 40, height: 50), turnDeg: 0)
        let empty = model.appendAsItStands(mode: .beautyBalanced, titled: "As it is")
        #expect(model.variant(empty)?.objects.isEmpty == true)
        let id = try #require(model.addObject(typeId: "house", transform: Transform(x: 12, y: 14, width: 9, height: 8, rotationDeg: 12), in: empty))
        model.setExisting(true, id, in: empty)
        #expect(model.isExisting(id) && !model.isStale(empty))
        let next = model.generateVariant(mode: .beautyBalanced, seed: 1)
        let plan = try #require(model.variant(next))
        let houses = plan.objects.filter { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        #expect(houses.map(\.id) == [id])
        #expect(houses.first?.transform == Transform(x: 12, y: 14, width: 9, height: 8, rotationDeg: 12))
        #expect(plan.paths.contains { $0.id == "path-entrance" })
        let cost = try #require(model.costEstimate(for: next, region: CostData.region(id: "us-national")))
        #expect(cost.constructionTotalUsd < 100_000, "the house is not on the bill: \(cost.constructionTotalUsd)")
        #expect(model.utilities(for: next, region: CostData.region(id: "us-national"))?.heat != nil, "but it is heated")

        // Taken back, it can be moved, and gone it is gone for good.
        model.setExisting(false, id, in: next)
        #expect(model.deleteObjects([id], in: next) == [id])
        #expect(model.document.plot.existingObjects.isEmpty)
    }

    @Test func movingWhatStandsMovesItForEveryPlanToCome() throws {
        let model = model(), plan = model.appendAsItStands(mode: .beautyBalanced, titled: "")
        let id = try #require(model.addObject(typeId: "barn", transform: Transform(x: 12, y: 14, width: 9, height: 8), in: plan))
        model.setExisting(true, id, in: plan)
        model.toggleLock(id, in: plan)
        model.moveObject(id, in: plan, to: Transform(x: 20, y: 30, width: 9, height: 8))
        #expect(model.document.plot.existingObjects.first?.transform.x == 20)
    }

    @Test func aTightBoxLiesAlongTheWalls() throws {
        let angle = 0.4, c = cos(angle), s = sin(angle)
        let house = [Point(x: -6, y: -4), Point(x: 6, y: -4), Point(x: 6, y: 4), Point(x: -6, y: 4)].map { Point(x: 30 + $0.x * c - $0.y * s, y: 20 + $0.x * s + $0.y * c) }
        let box = try #require(Standing.tightBox(round: house))
        #expect(abs(box.width * box.height - 96) < 0.01)
        #expect(abs(box.x - 30) < 1e-6 && abs(box.y - 20) < 1e-6)
        for (corner, found) in zip(house, box.corners) { #expect(box.corners.contains { distance($0, corner) < 0.01 }, "\(found)") }
    }

    /// The biggest is taken for the house; what is over the fence is not ours.
    @Test func theMapSaysWhatStands() {
        let frame = LandFrame(origin: Coordinate(latitude: 55, longitude: 37)), boundary = PlotShape.rectangle(width: 40, height: 40)
        func building(_ x: Double, _ y: Double, _ w: Double, _ d: Double, _ height: Double) -> MapFeature {
            MapFeature(kind: .building(height: height), points: [Point(x: x, y: y), Point(x: x + w, y: y), Point(x: x + w, y: y + d), Point(x: x, y: y + d)].map(frame.coordinate))
        }
        let found = Standing.objects(features: [building(5, 5, 3, 4, 3), building(15, 15, 10, 9, 7), building(60, 5, 12, 12, 5), building(1, 30, 1.5, 1.5, 3)], frame: frame, boundary: boundary)
        #expect(found.map(\.type) == ["house", "shed"])
        #expect(found.first?.metadata?["floors"]?.doubleValue == 2)
        #expect(abs((found.first?.transform.width ?? 0) - 10) < 0.05)
    }
}

extension StandingTests {
    /// The map took the garage for the house, and the house has an upstairs.
    @Test func theOwnerPutsTheGuessRight() throws {
        let model = ProjectModel(document: .blank(name: "", widthM: 40, heightM: 50))
        let first = model.appendAsItStands(mode: .beautyBalanced, titled: "")
        let id = try #require(model.addObject(typeId: "barn", transform: Transform(x: 12, y: 14, width: 9, height: 8), in: first))
        model.setExisting(true, id, in: first)
        model.retype(id, to: "house", in: first)
        model.setFloors(2, of: id, in: first)
        #expect(model.variant(first)?.objects.first?.floors == 2)
        let next = try #require(model.variant(model.generateVariant(mode: .beautyBalanced, seed: 1)))
        #expect(next.objects.first { $0.id == id }?.typeId == "house")
        #expect(next.objects.first { $0.id == id }?.floors == 2)
        #expect(next.objects.filter { ObjectLibrary.houseTypeIDs.contains($0.typeId) }.count == 1)
    }

    @Test func thePanelsAreOnTheRoofOfAnL() throws {
        let model = ProjectModel(document: .blank(name: "", widthM: 60, heightM: 50))
        model.updateStructuredInputs { $0.houseShape = .lshape; $0.infrastructure = ["solar"] }
        for seed in 1..<5 {
            let plan = try #require(model.variant(model.generateVariant(mode: .beautyBalanced, seed: seed)))
            let house = try #require(plan.objects.first { $0.typeId == "house-l" }), outline = LShape.footprint(of: house.transform)
            for panels in plan.objects where panels.isRoofMounted {
                #expect(panels.transform.corners.allSatisfy { Polygon.contains($0, polygon: outline) })
            }
        }
    }
}

extension StandingTests {
    /// Houses do not stand square to the road, least of all old ones.
    @Test(arguments: [7.0, 18, 45, 120, -30]) func nothingIsBuiltIntoAHouseThatStandsAskew(_ angle: Double) throws {
        let model = model(), first = model.appendAsItStands(mode: .beautyBalanced, titled: "")
        model.setActiveVariant(first)
        for (type, place) in [("house", Transform(x: 15, y: 32, width: 12, height: 7, rotationDeg: angle)), ("barn", Transform(x: 30, y: 14, width: 9, height: 6, rotationDeg: -angle))] {
            let id = try #require(model.addObject(typeId: type, transform: place, in: first))
            model.setExisting(true, id, in: first)
        }
        for seed in 0..<4 {
            let id = model.generateVariant(mode: .beautyBalanced, seed: seed), objects = try #require(model.variant(id)).objects.filter { !$0.isRoofMounted }
            for (i, a) in objects.enumerated() {
                for b in objects.dropFirst(i + 1) { #expect(Polygon.clearance(a.transform.corners, b.transform.corners) > 0.5, "\(a.typeId) and \(b.typeId) at \(angle)") }
            }
            #expect(!model.warnings(for: id).contains { $0.ruleId == "object-overlap" })
        }
    }

    @Test func twoThingsAskewSideBySideDoNotOverlap() throws {
        let model = model(), id = model.appendAsItStands(mode: .beautyBalanced, titled: "")
        for y in [10.0, 16] { _ = model.addObject(typeId: "shed", transform: Transform(x: 15 + (y - 10) * 0.5, y: y, width: 12, height: 3, rotationDeg: 30), in: id) }
        #expect(!model.warnings(for: id).contains { $0.ruleId == "object-overlap" })
        _ = model.addObject(typeId: "shed", transform: Transform(x: 15, y: 11, width: 5, height: 3, rotationDeg: 80), in: id)
        #expect(model.warnings(for: id).contains { $0.ruleId == "object-overlap" })
    }
}

extension StandingTests {
    /// The goats that are there go on giving milk.
    @Test func animalsThatAreThereStay() throws {
        let model = model(), first = model.appendAsItStands(mode: .beautyBalanced, titled: "")
        model.setActiveVariant(first)
        let id = try #require(model.addObject(typeId: "goat-paddock", transform: Transform(x: 12, y: 14, width: 9, height: 8), in: first))
        model.setExisting(true, id, in: first)
        let next = model.generateVariant(mode: .beautyBalanced, seed: 1)
        let now = try #require(model.variant(first)?.objects.first { $0.id == id }), then = try #require(model.variant(next)?.objects.first { $0.id == id })
        #expect((now.metadata["animalCount"]?.doubleValue ?? 0) > 0)
        #expect(now.metadata["animalCount"] == then.metadata["animalCount"])
    }

    /// A saved plan comes back with all of it.
    @Test func whatStandsIsKeptInTheFile() throws {
        let model = model(), first = model.appendAsItStands(mode: .beautyBalanced, titled: "")
        let id = try #require(model.addObject(typeId: "house", transform: Transform(x: 12, y: 14, width: 9, height: 8), in: first))
        model.setExisting(true, id, in: first)
        model.setFloors(2, of: id, in: first)
        let read = try PlanDocumentCodec.decode(PlanDocumentCodec.encode(model.document))
        #expect(read.plot == model.document.plot && read.plot.existingObjects.first?.metadata?["floors"] == .number(2))
        #expect(read.variants.first?.objects == model.document.variants.first?.objects)
    }

    /// The figures are worked out while the window waits.
    @Test func adviceIsQuick() throws {
        let model = ProjectModel(document: PlanTemplate.farm.document(named: "")), id = model.generateVariant(mode: .productionMax, seed: 1)
        let time = ContinuousClock().measure { for _ in 0..<5 { _ = model.advice(for: id, region: CostData.region(id: "de-national")) } }
        #expect(time / 5 < .milliseconds(400))
    }
}

extension StandingTests {
    /// A great house across most of a real plot. Whatever is left out, the way
    /// into the garage is not built over, and nobody is told off for a compost
    /// heap they never mentioned.
    @Test func theGarageKeepsItsDoor() throws {
        let model = ProjectModel(document: .blank(name: "", widthM: 39.5, heightM: 30.4)), first = model.appendAsItStands(mode: .beautyBalanced, titled: "")
        model.setActiveVariant(first)
        model.updateStructuredInputs { $0.crops = ["vegetable", "orchard"]; $0.infrastructure = ["garage", "well", "septic"] }
        let id = try #require(model.addObject(typeId: "house", transform: Transform(x: 14.2, y: 10.4, width: 16.3, height: 25, rotationDeg: -27), in: first))
        model.setExisting(true, id, in: first)
        for seed in 0..<8 {
            let made = model.generateVariant(mode: .beautyBalanced, seed: seed), plan = try #require(model.variant(made))
            for warning in model.warnings(for: made) where warning.ruleId == "capacity-overflow" {
                let isExtra = ["compost", "shed", "patio"].contains(warning.messageParams?["itemType"]?.stringValue ?? "")
                #expect(isExtra == (warning.severity == .info))
            }
            guard let garage = plan.objects.first(where: { $0.typeId == "garage" }) else { continue }
            let lane = Rect(minX: garage.transform.x - 1.5, minY: garage.transform.y, maxX: garage.transform.x + 1.5, maxY: 30.4)
            for other in plan.objects where ![garage.id, id].contains(other.id) && !other.isRoofMounted { #expect(!lane.overlaps(other.transform.aabb), "\(other.typeId) is in the way at seed \(seed)") }
        }
    }
}
