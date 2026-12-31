import Foundation
import HomesteadEngine
import Testing
@testable import HomesteadCore

/// From a few words to a whole plan: what was asked for is on it, at the size
/// it was asked for, and what was not wanted is not.
struct AskedForTests {
    private func plan(_ text: String, seed: Int = 3) -> (model: ProjectModel, id: Variant.ID, objects: [PlanObject]) {
        let model = ProjectModel(document: .blank(name: "", widthM: 60, heightM: 45))
        let reading = model.fillIn(from: text)
        let id = model.generateVariant(mode: reading.mode ?? .productionMax, seed: seed)
        return (model, id, model.document.variants.first { $0.id == id }?.objects ?? [])
    }
    private func sides(_ type: String, _ objects: [PlanObject]) -> [Double] {
        objects.first { $0.typeId == type }.map { [$0.transform.width, $0.transform.height].sorted() } ?? []
    }

    @Test func atTheSizeThatWasSaid() {
        let (_, _, objects) = plan("Участок 15 соток, дом 8х10, баня 4 на 6, теплица 3х8, огород 2 сотки, парковка, терраса")
        #expect(sides("house", objects) == [8, 10] && sides("banya", objects) == [4, 6] && sides("greenhouse", objects) == [3, 8])
        #expect(abs(sides("vegetable-area", objects).reduce(1, *) - 200) < 1)
        #expect(!sides("garage", objects).isEmpty && !sides("patio", objects).isEmpty)
        // All the floors of a house make its area, and feet are feet.
        #expect(abs(sides("house", plan("двухэтажный дом 160 м2, 20 соток").objects).reduce(1, *) - 80) < 1)
        let american = sides("house", plan("a 30x40 ft house on half an acre").objects)
        #expect(zip(american, [9.144, 12.192]).allSatisfy { abs($0 - $1) < 0.01 } && american.count == 2)
    }

    @Test(arguments: ["без дома, 6 соток, картошка 3 сотки", "огород, теплица, 8 соток, дом не нужен", "no house, 2 acres, orchard, 20 hens", "дом уже есть, 12 соток, баня и сад", "без дома, 20 соток, парковка, баня, сад, пасека, 15 кур, бассейн"]) func withoutAHouse(_ text: String) throws {
        let (model, id, objects) = plan(text)
        #expect(!objects.isEmpty && !objects.contains { ObjectLibrary.houseTypeIDs.contains($0.typeId) || $0.typeId == "patio" }, Comment(rawValue: text))
        #expect(!model.warnings(for: id).contains { $0.severity == .critical })
        let figures = try #require(model.statistics(for: id))
        let isKnown = figures.food.crops.allSatisfy { $0.kilograms.isFinite }
        #expect(isKnown)
        // And still a way in, with everything on the end of a path from it.
        let plot = model.document.plot, gate = try #require(PathsAndFences.gate(objects: objects, plot: plot))
        #expect(abs(gate.y - plot.bounds!.maxY) < 1e-6, "the gate is on the road")
        #expect(objects.allSatisfy { let box = $0.transform.aabb; return max(box.minX - gate.x, gate.x - box.maxX, gate.y - box.maxY) > 1 }, "something stands in the gate")
        let paths = model.document.variants.first { $0.id == id }!.paths, served = objects.filter { ObjectLibrary[$0.typeId]!.needsAccess && $0.typeId != "garage" }
        #expect(served.allSatisfy { object in paths.contains { $0.id == "path-" + object.id } }, Comment(rawValue: text))
        #expect(paths.contains { path in path.points.contains { distance($0, gate) < 0.6 } } || served.isEmpty)
        #expect(!model.services(for: id).contains { $0.kind == .sewer })
        // A house is spoken of again, and it is back.
        model.fillIn(from: "дом 100 м²")
        #expect(model.document.brief.structuredInputs.without == nil)
    }

    @Test(arguments: ["без сарая, дом и огород, 10 соток", "a house and a vegetable garden, no shed, quarter acre"]) func withoutAShed(_ text: String) {
        let objects = plan(text).objects
        #expect(!objects.contains { $0.typeId == "shed" } && objects.contains { $0.typeId == "house" }, Comment(rawValue: text))
    }

    @Test func theseAreHouses() {
        for text in ["дом без гаража", "небольшой дом", "не хочу большой дом", "дом без подвала, баня", "house without a garage"] {
            #expect(!BriefText.read(text).excluded.contains("house"), Comment(rawValue: text))
        }
    }

    /// Where there is no room for all, what nobody asked for gives way.
    @Test func theAskedForComesFirst() {
        for seed in 1...6 {
            let (model, id, objects) = plan("только огород и теплица, 3 сотки, без дома", seed: seed)
            #expect(["greenhouse", "vegetable-area"].allSatisfy { type in objects.contains { $0.typeId == type } })
            #expect(!model.warnings(for: id).contains { $0.severity == .critical })
            let tight = plan("3 сотки, маленький дом, огород, теплица, баня", seed: seed)
            let types = Set(tight.objects.map(\.typeId))
            let isShort = tight.model.warnings(for: tight.id).contains { $0.ruleId == "capacity-overflow" && $0.severity == .critical }
            #expect(!isShort || types.isDisjoint(with: ["patio", "compost"]), Comment(rawValue: "\(types)"))
        }
    }

    /// A gazebo of a metre by a metre is no gazebo: better to say it is not there.
    @Test func nothingIsAToy() {
        for seed in 1...4 {
            for object in plan("4 сотки, дом, гараж, баня, бассейн, беседка, теплица, сад, огород, 10 кур, колодец, септик", seed: seed).objects {
                let least = ObjectLibrary[object.typeId]!.minimumSize, has = [object.transform.width, object.transform.height].sorted(), needs = [least.width, least.height].sorted()
                #expect(has[0] >= needs[0] - 0.01 && has[1] >= needs[1] - 0.01, Comment(rawValue: "\(object.typeId) \(has)"))
            }
        }
    }

    /// The form has the last word on what the description said.
    @Test func theFormTakesASizeBack() throws {
        let (model, _, _) = plan("дом 8х10, баня 4 на 6, без сарая")
        var inputs: StructuredInputs { model.document.brief.structuredInputs }
        #expect(inputs.sizes == ["house": [8, 10], "banya": [4, 6]] && inputs.without == ["shed"])
        model.updateStructuredInputs { $0.houseSizePreset = $0.houseSizePreset == .large ? .small : .large }
        #expect(inputs.sizes == ["banya": [4, 6]])
        model.updateStructuredInputs { $0.infrastructure.removeAll { $0 == "banya" } }
        #expect(inputs.sizes == nil)
        // And a plan kept on disk remembers it.
        model.fillIn(from: "теплица 3х8")
        let again = try PlanDocumentCodec.decode(PlanDocumentCodec.encode(model.document))
        #expect(again.brief.structuredInputs.sizes == ["greenhouse": [3, 8]] && again.brief.structuredInputs.without == ["shed"])
    }

    /// Taking the shed off the plan is not wanting one on the next.
    @Test func whatIsTakenOffStaysOff() throws {
        let (model, id, objects) = plan("дом, баня, 12 соток")
        let shed = try #require(objects.first { $0.typeId == "shed" })
        model.deleteObjects([shed.id], in: id)
        #expect(model.document.brief.structuredInputs.without == ["shed"])
        let next = model.generateVariant(mode: .productionMax, seed: 9)
        #expect(!model.document.variants.first { $0.id == next }!.objects.contains { $0.typeId == "shed" })
        model.addObject(typeId: "shed", in: id)
        #expect(model.document.brief.structuredInputs.without == nil)
    }
}
