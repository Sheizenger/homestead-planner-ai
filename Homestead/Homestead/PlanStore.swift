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
    private(set) var savedDocument: PlanDocument
    private var history = EditHistory<PlanDocument>()
    @ObservationIgnored private var draftTask: Task<Void, Never>?
    /// Off for the example shown by `-demo YES`, which must not replace what
    /// someone was working on.
    @ObservationIgnored let keepsDraft: Bool

    init(keepsDraft: Bool = true) {
        self.keepsDraft = keepsDraft
        let document = (keepsDraft ? Self.readDraft() : nil) ?? Self.blank()
        model = ProjectModel(document: document)
        savedDocument = document.variants.isEmpty ? document : Self.blank()
        hadDraft = !document.variants.isEmpty
    }

    /// Somebody was here before.
    @ObservationIgnored private(set) var hadDraft = false

    static func blank() -> PlanDocument { .blank(name: L("My homestead"), widthM: 60, heightM: 45) }

    var hasUnsavedChanges: Bool { !model.document.variants.isEmpty && model.document != savedDocument }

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

    /// Starts over with `document`. Deliberately not undoable: the
    /// confirmation prompt is the safeguard, and an undo stack pointing into a
    /// discarded document would be a way to half-resurrect it.
    func replace(with document: PlanDocument, savedAt url: URL? = nil) {
        model.restore(document)
        savedDocument = document
        fileURL = url
        history.clear()
        keepDraft()
    }

    // MARK: - Files

    func open(from url: URL) throws {
        replace(with: try PlanDocumentCodec.decode(Data(contentsOf: url)), savedAt: url)
    }

    func save(to url: URL) throws {
        let document = model.document
        try PlanDocumentCodec.encode(document).write(to: url, options: .atomic)
        savedDocument = document
        fileURL = url
    }

    // MARK: - The draft

    /// Work in progress is written down as it happens, so that quitting — or
    /// a crash — costs nothing. It is not the user's file: saving is still
    /// theirs to do.
    private static var draftURL: URL? {
        guard let folder = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return folder.appendingPathComponent("Draft.homestead.json")
    }

    private static func readDraft() -> PlanDocument? {
        guard let url = draftURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? PlanDocumentCodec.decode(data)
    }

    private func keepDraft() {
        guard keepsDraft else { return }
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            self?.writeDraft()
        }
    }

    func writeDraft() {
        guard keepsDraft, let url = Self.draftURL else { return }
        try? PlanDocumentCodec.encode(model.document).write(to: url, options: .atomic)
    }
}
