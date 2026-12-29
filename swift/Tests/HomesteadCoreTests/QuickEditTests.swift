import Testing
import Foundation
import HomesteadEngine
@testable import HomesteadCore

/// Telling the plan what to do in words, in either language.
struct QuickEditTests {
    private func model() -> (ProjectModel, Variant.ID) {
        var doc = PlanDocument.blank(name: "Family Plot", widthM: 60, heightM: 50)
        doc.plot.waterfront = Waterfront(type: .river, edge: .north, widthM: 8, flowSpeedMps: 1)
        doc.brief.structuredInputs.householdSize = 3
        doc.brief.structuredInputs.infrastructure = ["well", "banya", "pool"]
        let m = ProjectModel(document: doc)
        let id = m.generateVariant(mode: .beautyBalanced, seed: 42)
        m.setActiveVariant(id)
        return (m, id)
    }

    private func say(_ text: String, _ m: ProjectModel, _ id: Variant.ID) -> PlanCommands.Outcome { m.carryOut(PlanCommands.read(text).commands, in: id) }
    private func thing(_ type: String, _ m: ProjectModel, _ id: Variant.ID) -> PlanObject? { m.variant(id)?.objects.first { $0.typeId == type } }

    @Test(arguments: ["do something inscrutable", "", "сделай красиво", "Семья из 4 человек, огород, баня и десяток кур"])
    func whatIsNotACommandIsLeftForTheForm(_ text: String) {
        let read = PlanCommands.read(text)
        #expect(read.commands.isEmpty && read.rest == text)
    }

    @Test(arguments: ["delete the tool shed", "убери сарай", "Сарай не нужен", "no shed"]) func takesAway(_ text: String) {
        let (m, id) = model()
        #expect(say(text, m, id).removed == ["shed"])
        #expect(thing("shed", m, id) == nil)
    }

    @Test func whatIsLockedStays() throws {
        let (m, id) = model(), shed = try #require(thing("shed", m, id))
        m.toggleLock(shed.id, in: id)
        #expect(say("delete the tool shed", m, id).locked == ["shed"])
        #expect(thing("shed", m, id) != nil)
    }

    @Test func whatIsNotThereIsSaidToBeAbsent() {
        let (m, id) = model()
        #expect(say("delete the vineyard", m, id).absent == ["vineyard"])
        #expect(say("поверни теплицу", m, id).absent == ["greenhouse"])
    }

    @Test func rotates() throws {
        let (m, id) = model(), before = try #require(thing("shed", m, id)).transform.rotationDeg
        #expect(say("rotate the tool shed", m, id).changed == ["shed"])
        #expect(thing("shed", m, id)?.transform.rotationDeg == (before + 90).truncatingRemainder(dividingBy: 360))
    }

    @Test func growsAndShrinksWithinTheCataloguesBounds() throws {
        let (m, id) = model(), before = try #require(thing("shed", m, id)).transform
        _ = say("сделай сарай побольше", m, id)
        let grown = try #require(thing("shed", m, id)).transform
        #expect(grown.width > before.width)
        _ = say("shrink the tool shed", m, id)
        #expect(try #require(thing("shed", m, id)).transform.width < grown.width)
    }

    @Test func locksAndUnlocks() {
        let (m, id) = model()
        #expect(say("unlock the tool shed", m, id).locked == ["shed"])
        #expect(say("закрепи сарай", m, id).changed == ["shed"])
        #expect(thing("shed", m, id)?.locked == true)
        #expect(say("lock the tool shed", m, id).locked == ["shed"])
        #expect(say("открепи сарай", m, id).changed == ["shed"])
        #expect(thing("shed", m, id)?.locked == false)
    }

    @Test(arguments: ["move the tool shed near the well", "перенеси сарай поближе к колодцу"]) func movesNear(_ text: String) throws {
        let (m, id) = model(), well = try #require(thing("well", m, id)), shed = try #require(thing("shed", m, id))
        #expect(say(text, m, id).moved == ["shed"])
        let after = try #require(thing("shed", m, id))
        #expect(distance(after.transform.center, well.transform.center) <= distance(shed.transform.center, well.transform.center))
    }

    @Test func movesToTheWaterAndAwayFromTheHouse() throws {
        let (m, id) = model(), house = try #require(thing("house", m, id)), before = try #require(thing("shed", m, id))
        #expect(say("сарай подальше от дома", m, id).moved == ["shed"])
        #expect(distance(try #require(thing("shed", m, id)).transform.center, house.transform.center) > distance(before.transform.center, house.transform.center))
        #expect(say("перенеси сарай к реке", m, id).moved == ["shed"])
        #expect(try #require(thing("shed", m, id)).transform.aabb.minY < 14)
    }

    /// Several things in one breath, and what is for the form set aside.
    @Test func severalThingsAtOnce() {
        let read = PlanCommands.read("Добавь теплицу и беседку у ворот, бассейн не нужен, нас 5 человек")
        #expect(read.commands == [
            .init(verb: .add, kinds: ["greenhouse"], mark: .gate), .init(verb: .add, kinds: ["gazebo"], mark: .gate), .init(verb: .remove, kinds: ["pool"]),
        ])
        #expect(read.rest == "нас 5 человек")
        let (m, id) = model(), outcome = m.carryOut(read.commands, in: id)
        #expect(outcome.added == ["greenhouse", "gazebo"] && outcome.removed == ["pool"])
    }

    @Test func goatsComeWithTheirShed() {
        let (m, id) = model()
        #expect(say("заведи коз", m, id).added == ["goat-paddock"])
        #expect(thing("goat-shelter", m, id) != nil)
        #expect(m.document.brief.structuredInputs.animals.map(\.type) == ["goats"])
        _ = say("убери коз", m, id)
        #expect(thing("goat-shelter", m, id) == nil && thing("goat-paddock", m, id) == nil)
        #expect(m.document.brief.structuredInputs.animals.isEmpty)
    }

    /// The next plan is for what is wanted now, and this one is still up to date.
    @Test func thePlansWishesFollowWhatIsDoneToIt() throws {
        let (m, id) = model(), pool = try #require(thing("pool", m, id))
        m.deleteObjects([pool.id], in: id)
        #expect(!m.document.brief.structuredInputs.infrastructure.contains("pool"))
        #expect(!m.isStale(id))
        #expect(m.addObject(typeId: "greenhouse", in: id) != nil)
        #expect(m.document.brief.structuredInputs.crops.contains("greenhouse"))
        #expect(!m.isStale(id))
        let next = try #require(m.variant(m.generateVariant(mode: .beautyBalanced, seed: 1)))
        #expect(!next.objects.contains { $0.typeId == "pool" } && next.objects.contains { $0.typeId == "greenhouse" })
    }

    /// Described, then unticked: the description must not bring it back.
    @Test func whatIsUntickedStaysUnticked() throws {
        let m = ProjectModel(document: .blank(name: "", widthM: 60, heightM: 50))
        m.fillIn(from: "A family of 4 with a pool and a garage")
        #expect(m.effectiveInputs.infrastructure.contains("pool"))
        m.updateStructuredInputs { $0.infrastructure.removeAll { $0 == "pool" } }
        #expect(!m.effectiveInputs.infrastructure.contains("pool"))
        #expect(!(try #require(m.variant(m.generateVariant(mode: .beautyBalanced, seed: 1)))).objects.contains { $0.typeId == "pool" })
    }
}

struct PlanLibraryTests {
    @Test func plansAreKeptAndFound() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try #require(PlanLibrary(folder: folder))
        try library.save(.blank(name: "Empty", widthM: 10, heightM: 10))
        #expect(library.entries().isEmpty)

        func plan(_ name: String, _ date: Double) throws -> PlanDocument {
            let model = ProjectModel(document: PlanTemplate.family.document(named: name))
            model.setActiveVariant(model.generateVariant(mode: .beautyBalanced, seed: 1))
            var document = model.document
            document.updatedAt = Date(timeIntervalSince1970: date)
            // Dates are written to the second.
            document = try PlanDocumentCodec.decode(PlanDocumentCodec.encode(document))
            try library.save(document)
            return document
        }
        let old = try plan("Old", 1_000), new = try plan("New", 2_000)
        try Data("not a plan".utf8).write(to: folder.appendingPathComponent("x.homestead.json"))
        #expect(library.entries().map(\.name) == ["New", "Old"])
        #expect(library.document(old.id) == old)

        // The same plan from a file is itself; one that has since changed is another.
        #expect(library.adopt(new).id == new.id)
        var stale = new
        stale.name = "Older copy"
        #expect(library.adopt(stale).id != new.id)
        try library.delete(old.id)
        #expect(library.entries().map(\.name) == ["New"])
    }
}
