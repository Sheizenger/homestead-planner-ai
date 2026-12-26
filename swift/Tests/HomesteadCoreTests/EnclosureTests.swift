import Foundation
import Testing
import HomesteadEngine
@testable import HomesteadCore

/// Fences, gates, and the way in to the front door.
@MainActor @Suite struct EnclosureTests {
    private func plan(_ template: PlanTemplate, seed: Int = 7, _ enclosure: Enclosure? = nil) throws -> (ProjectModel, Variant) {
        let model = ProjectModel(document: template.document(named: ""))
        if let enclosure { model.updateEnclosure(enclosure) }
        let id = model.generateVariant(mode: template.mode, seed: seed)
        return (model, try #require(model.variant(id)))
    }

    /// The complaint: the only gate led to the garage.
    @Test func theFrontDoorHasAWayInOfItsOwn() throws {
        var own = 0, all = 0
        for template in PlanTemplate.allCases {
            for seed in 1...12 {
                let (model, variant) = try plan(template, seed: seed), plot = model.document.plot
                guard let ways = PathsAndFences.entrances(objects: variant.objects, plot: plot) else { continue }
                let walk = try #require(variant.paths.first { $0.id == "path-entrance" }), drive = try #require(variant.paths.first { $0.id == "path-driveway" })
                all += 1
                guard let wicket = ways.walk else {
                    #expect(distance(walk.points[0], ways.drive) < 0.05 || distance(walk.points[0], drive.points[0]) < 60)
                    continue
                }
                own += 1
                #expect(walk.points.first == wicket)
                #expect(walk.points.count == 2, "straight up to the door")
                #expect(distance(wicket, ways.drive) > 4.4)
                #expect(ViewerPlan(plot: plot, variant: variant).wicket == wicket)
                // From the car to the door without going out into the road.
                let link = try #require(variant.paths.first { $0.id == "path-link" }).points
                for (end, path) in [(link[0], walk), (link[1], drive)] {
                    #expect(distance(Polygon.project(end, onto: path.points[0], path.points[1]), end) < 1e-6)
                }
            }
        }
        print("front doors with a gate of their own:", own, "of", all)
        #expect(own * 2 > all, "\(own) of \(all)")
    }

    @Test func theGateOfItsOwnCanBeDoneWithout() throws {
        for template in PlanTemplate.allCases {
            let (model, variant) = try plan(template, Enclosure(hasWicket: false))
            #expect(PathsAndFences.entrances(objects: variant.objects, plot: model.document.plot)?.walk == nil)
            #expect(!variant.paths.contains { $0.id == "path-link" })
            #expect(variant.paths.contains { $0.id == "path-entrance" })
        }
    }

    @Test(arguments: PlanTemplate.allCases)
    func theRoadSideCanBeOfSomethingElse(template: PlanTemplate) throws {
        let (_, plain) = try plan(template), whole = plain.fences.filter { $0.fenceType == .perimeter }.reduce(0) { $0 + $1.lengthM }
        let (model, variant) = try plan(template, Enclosure(style: .metal, street: .hedge))
        let parts = variant.fences.filter { $0.fenceType == .perimeter }
        #expect(abs(parts.reduce(0) { $0 + $1.lengthM } - whole) < 1e-6)
        let street = try #require(parts.first { $0.style == .hedge }), gate = try #require(PathsAndFences.gate(objects: variant.objects, plot: model.document.plot))
        #expect(parts.filter { $0.style == .hedge }.count == 1)
        #expect(zip(street.points, street.points.dropFirst()).contains { distance(Polygon.project(gate, onto: $0, $1), gate) < 1e-6 })
        #expect(Set(variant.fences.map(\.id)).count == variant.fences.count)
        let list = try #require(model.materialsTakeoff(for: variant.id))
        #expect(Set(list.fences.compactMap(\.style)) == [.metal, .hedge])
        #expect(Set(list.fences.map(\.id)).count == list.fences.count)
    }

    @Test func aFenceCanBeLeftOut() throws {
        let (_, open) = try plan(.farm, Enclosure(style: .none))
        #expect(!open.fences.contains { $0.fenceType == .perimeter })
        #expect(open.fences.contains { $0.fenceType == .paddock }, "the goats still need one")
        let (_, front) = try plan(.farm, Enclosure(style: .none, street: .picket))
        #expect(front.fences.filter { $0.fenceType == .perimeter }.map(\.style) == [.picket])
    }

    /// Changing the fence is not a reason to lay the plan out again, and it
    /// shows in the bill and in the hours at once.
    @Test func theFenceChangesTheBillAndNotThePlan() throws {
        let (model, before) = try plan(.farm)
        let region = CostData.costRegions[0]
        func bill() throws -> (Double, Double) {
            (try #require(model.costEstimate(for: before.id, region: region)).constructionTotalUsd, try #require(model.statistics(for: before.id)).labour.hoursPerWeek)
        }
        let rails = try bill()
        model.updateEnclosure(Enclosure(style: .hedge, street: .hedge))
        #expect(model.document.plot.enclosure?.street == nil)
        let hedge = try bill(), after = try #require(model.variant(before.id))
        #expect(after.objects == before.objects)
        #expect(!model.isStale(before.id))
        #expect(hedge.0 > rails.0 && hedge.1 > rails.1)
        #expect(try #require(model.statistics(for: before.id)).labour.tasks.contains { $0.label == "Cutting the hedge" })
        model.updateEnclosure(Enclosure(style: .none))
        #expect(try bill().0 < rails.0)
    }

    @Test func aPlanSavedBeforeThereWasAChoiceStillOpens() throws {
        let (model, _) = try plan(.farm)
        let data = try PlanDocumentCodec.encode(model.document)
        #expect(!String(decoding: data, as: UTF8.self).contains("enclosure"))
        #expect(try PlanDocumentCodec.decode(data).plot.enclosure == nil)
        model.updateEnclosure(Enclosure(style: .boards, street: .stone, hasWicket: false))
        #expect(try PlanDocumentCodec.decode(PlanDocumentCodec.encode(model.document)).plot.enclosure == model.document.plot.enclosure)
    }

    @Test(arguments: [
        ("Дом, гараж, живая изгородь", FenceStyle.hedge, nil), ("вокруг забор из профлиста, вдоль улицы штакетник", .metal, .picket),
        ("изгородь из жердей", .rails, nil), ("глухой забор", .boards, nil), ("без забора", FenceStyle.none, nil),
        ("a hedge along the road", nil, .hedge), ("stone wall, no pool", .stone, nil), ("no fence", FenceStyle.none, nil),
        ("каменный дом и сад", nil, nil), ("солнечные батареи на металлической крыше", nil, nil),
    ] as [(String, FenceStyle?, FenceStyle?)])
    func readsTheFence(text: String, fence: FenceStyle?, street: FenceStyle?) {
        let reading = BriefText.read(text)
        #expect(reading.fence == fence)
        #expect(reading.street == street)
    }
}
