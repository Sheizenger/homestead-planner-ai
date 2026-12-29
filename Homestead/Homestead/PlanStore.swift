//
//  PlanStore.swift
//  Homestead
//
//  Owns the document, the history of what was done to it, and its file.
//

import Foundation
import SwiftUI
import HomesteadEngine
import HomesteadCore

@Observable
final class PlanStore {
    let model: ProjectModel
    private(set) var fileURL: URL?
    private var history = EditHistory<PlanDocument>()
    @ObservationIgnored private var draftTask: Task<Void, Never>?
    /// Where plans are kept as they are worked on. None for the example shown
    /// by `-demo YES`, which must not mix with somebody's own.
    @ObservationIgnored let library: PlanLibrary?
    /// Somebody was here before.
    @ObservationIgnored let hadPlans: Bool

    private static let openKey = "openPlan"

    init(library: PlanLibrary?) {
        self.library = library
        var document: PlanDocument?
        if library != nil, let url = Self.sketchURL, let data = try? Data(contentsOf: url), let sketch = try? PlanDocumentCodec.decode(data) {
            document = sketch
        }
        // Only an older version left a whole plan there.
        if let library, let old = document, !old.variants.isEmpty, (try? library.save(old)) != nil {
            if let url = Self.sketchURL { try? FileManager.default.removeItem(at: url) }
        } else if let library, let id = UserDefaults.standard.string(forKey: Self.openKey).flatMap(UUID.init(uuidString:)), let last = library.document(id) {
            document = last
        }
        hadPlans = document != nil
        model = ProjectModel(document: document ?? Self.blank())
    }

    /// The user's own plans, unless this is a demonstration.
    static func ownLibrary() -> PlanLibrary? { support.flatMap { PlanLibrary(folder: $0.appendingPathComponent("Plans", isDirectory: true)) } }

    static func blank() -> PlanDocument { .blank(name: L("My homestead"), widthM: 60, heightM: 45) }

    var steps: [EditStep] { history.steps }
    var undone: [EditStep] { history.undone }
    var canUndo: Bool { !history.steps.isEmpty }
    var canRedo: Bool { !history.undone.isEmpty }

    /// Runs `edit`, having first recorded the document as it was. Every
    /// mutating action in the UI goes through here, which is what makes undo
    /// uniform: the snapshot is taken at the same point for all of them, and
    /// nothing has to describe its own inverse.
    func edit(_ name: String, _ edit: () -> Void) {
        let before = model.document
        edit()
        guard model.document != before else { return }
        history.record(name, before: before)
        keepDraft()
    }

    func undo() { restore(history.undo(from: model.document)) }
    func redo() { restore(history.redo(from: model.document)) }
    func go(to step: EditStep.ID) { restore(history.go(to: step, from: model.document)) }

    private func restore(_ document: PlanDocument?) {
        guard let document else { return }
        model.restore(document)
        keepDraft()
    }

    /// Puts `document` on screen in place of the one there, which is kept in
    /// the library. Not undoable, because nothing is lost by it.
    func replace(with document: PlanDocument, savedAt url: URL? = nil) {
        writeDraft()
        model.restore(document)
        fileURL = url
        history.clear()
        keepDraft()
    }

    // MARK: - Files

    func open(from url: URL) throws {
        let document = try PlanDocumentCodec.decode(Data(contentsOf: url))
        // What is on screen may be a newer state of the same plan.
        writeDraft()
        replace(with: library?.adopt(document) ?? document, savedAt: url)
    }

    func save(to url: URL) throws {
        try PlanDocumentCodec.encode(model.document).write(to: url, options: .atomic)
        fileURL = url
    }

    // MARK: - Keeping it

    /// Work in progress is written down as it happens, so that quitting, a
    /// crash or starting something else costs nothing.
    private static let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    /// A plot chosen and nothing planned on it yet.
    private static let sketchURL = support?.appendingPathComponent("Draft.homestead.json")

    private func keepDraft() {
        guard library != nil else { return }
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            self?.writeDraft()
        }
    }

    func writeDraft() {
        guard let library else { return }
        draftTask?.cancel()
        let document = model.document
        if document.variants.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.openKey)
            if let url = Self.sketchURL { try? PlanDocumentCodec.encode(document).write(to: url, options: .atomic) }
        } else {
            UserDefaults.standard.set(document.id.uuidString, forKey: Self.openKey)
            try? library.save(document)
        }
    }
}
