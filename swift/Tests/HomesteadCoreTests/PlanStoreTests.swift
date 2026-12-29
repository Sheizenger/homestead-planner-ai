import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

/// Nothing anybody did is lost: by quitting, by opening something else, or by
/// a disk that will not take it.
@MainActor struct PlanStoreTests {
    let place: PlanStore.Shelf
    let blank = PlanDocument.blank(name: "Blank", widthM: 60, heightM: 45)

    init() throws {
        let name = "store-\(UUID().uuidString)"
        place = PlanStore.Shelf(folder: FileManager.default.temporaryDirectory.appendingPathComponent(name), defaults: try #require(UserDefaults(suiteName: name)))
        try FileManager.default.createDirectory(at: place.folder, withIntermediateDirectories: true)
    }

    private func store() -> PlanStore { PlanStore(keptIn: place, starting: blank) }
    private func plan(_ store: PlanStore, _ name: String) {
        store.edit("plan") {
            store.model.renameDocument(to: name)
            store.model.setActiveVariant(store.model.generateVariant(mode: .beautyBalanced, seed: 1))
        }
    }
    private func cleanUp() { try? FileManager.default.removeItem(at: place.folder) }

    @Test func whatWasOpenOpensAgain() {
        defer { cleanUp() }
        let first = store()
        #expect(!first.hadPlans)
        plan(first, "Mine")
        #expect(first.writeDraft())
        let second = store()
        #expect(second.hadPlans && second.trouble == nil)
        #expect(second.model.document.name == "Mine" && second.model.activeVariant != nil)
    }

    @Test func aPlotWithNothingOnItIsKeptToo() {
        defer { cleanUp() }
        let first = store()
        first.edit("name") { first.model.renameDocument(to: "Just a plot") }
        #expect(first.writeDraft())
        #expect(store().model.document.name == "Just a plot")
    }

    @Test func startingAnotherLosesNothing() throws {
        defer { cleanUp() }
        let store = store()
        plan(store, "First")
        let id = store.model.document.id
        store.replace(with: .blank(name: "Second", widthM: 20, heightM: 30))
        #expect(!store.canUndo)
        #expect(store.library?.entries().map(\.name) == ["First"])
        #expect(store.open(id) && store.model.document.name == "First")
    }

    @Test func openingThePlanOnScreenKeepsTheLastEdit() {
        defer { cleanUp() }
        let store = store()
        plan(store, "Before")
        store.writeDraft()
        store.edit("name") { store.model.renameDocument(to: "After") }
        #expect(store.open(store.model.document.id))
        #expect(store.model.document.name == "After" && store.canUndo)
    }

    @Test func aDiskThatWillNotTakeItIsSpokenOf() throws {
        defer { cleanUp() }
        let store = store()
        plan(store, "Mine")
        #expect(store.writeDraft() && store.trouble == nil)
        let plans = place.folder.appendingPathComponent("Plans")
        try FileManager.default.removeItem(at: plans)
        #expect(!store.writeDraft())
        guard case .notWritten = store.trouble else { Issue.record("said nothing"); return }
        // And it is over when it is over.
        try FileManager.default.createDirectory(at: plans, withIntermediateDirectories: true)
        #expect(store.writeDraft() && store.trouble == nil)
    }

    @Test func nowhereToKeepPlansIsSaidAtOnce() throws {
        defer { cleanUp() }
        // A file where the folder of plans should be.
        try Data().write(to: place.folder.appendingPathComponent("Plans"))
        for store in [store(), PlanStore(keptIn: nil, starting: blank)] {
            #expect(store.trouble == .noPlace)
            plan(store, "Mine")
            #expect(!store.writeDraft() && store.trouble == .noPlace)
        }
        // An example is not kept, and that is as it should be.
        let example = PlanStore(example: nil, starting: blank)
        #expect(example.writeDraft() && example.trouble == nil)
    }

    @Test func aPlanInTheDraftOfAnOlderVersionMovesToTheOthers() throws {
        defer { cleanUp() }
        let model = ProjectModel(document: .blank(name: "Old", widthM: 30, heightM: 40))
        model.setActiveVariant(model.generateVariant(mode: .beautyBalanced, seed: 1))
        try PlanDocumentCodec.encode(model.document).write(to: place.sketch)
        let store = store()
        #expect(store.model.document.name == "Old" && store.library?.entries().map(\.name) == ["Old"])
        #expect(!FileManager.default.fileExists(atPath: place.sketch.path))
    }
}
