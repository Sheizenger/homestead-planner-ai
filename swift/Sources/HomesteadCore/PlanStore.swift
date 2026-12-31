import Foundation
import Observation
import HomesteadEngine

/// Owns the document, the history of what was done to it, and its file.
///
/// Work in progress is written down as it happens, so that quitting, a crash
/// or starting something else costs nothing. When it cannot be, `trouble`
/// says why, and nothing on screen may be put away without asking.
@MainActor @Observable
public final class PlanStore {
    /// Where work is kept from one day to the next.
    public struct Shelf {
        public var folder: URL
        public var defaults: UserDefaults
        public init(folder: URL, defaults: UserDefaults) { self.folder = folder; self.defaults = defaults }

        /// A plot chosen and nothing planned on it yet.
        var sketch: URL { folder.appendingPathComponent("Draft.homestead.json") }
    }

    public enum Trouble: Equatable, Sendable {
        /// There is nowhere to keep plans at all.
        case noPlace
        /// The last try failed, in the words of the system.
        case notWritten(String)
    }

    public let model: ProjectModel
    public private(set) var fileURL: URL?
    public private(set) var trouble: Trouble?
    /// The plan open last could not be read, and is back as it was before.
    @ObservationIgnored public private(set) var isRepaired = false
    private var history = EditHistory<PlanDocument>()
    /// `nil` when nothing is to be kept, as with an example.
    @ObservationIgnored private let place: Shelf?
    @ObservationIgnored public let library: PlanLibrary?
    /// Somebody was here before.
    @ObservationIgnored public let hadPlans: Bool
    @ObservationIgnored private var draftTask: Task<Void, Never>?

    static let openKey = "openPlan"

    /// An example, or a set of them, of which nothing is kept.
    public init(example library: PlanLibrary?, starting blank: PlanDocument) {
        place = nil
        self.library = library
        hadPlans = false
        model = ProjectModel(document: blank)
    }

    /// The user's own plans, at the one that was open last. `place` is `nil`
    /// where the system gives none, which is said and not passed over.
    public init(keptIn place: Shelf?, starting blank: PlanDocument) {
        self.place = place
        library = place.flatMap { PlanLibrary(folder: $0.folder.appendingPathComponent("Plans", isDirectory: true)) }
        var document: PlanDocument?
        if let place {
            document = (try? Data(contentsOf: place.sketch)).flatMap { try? PlanDocumentCodec.decode($0) }
            // Only an older version left a whole plan there.
            if let old = document, !old.variants.isEmpty {
                if let library, (try? library.save(old)) != nil { try? FileManager.default.removeItem(at: place.sketch) }
            } else if let id = place.defaults.string(forKey: Self.openKey).flatMap(UUID.init(uuidString:)), let library {
                // A spoilt file is not an empty plan.
                if library.document(id) == nil, library.repair().contains(id) { isRepaired = true }
                if let last = library.document(id) { document = last }
            }
        }
        hadPlans = document != nil
        model = ProjectModel(document: document ?? blank)
        if library == nil { trouble = .noPlace }
    }

    // MARK: - What was done

    public var steps: [EditStep] { history.steps }
    public var undone: [EditStep] { history.undone }
    public var canUndo: Bool { !history.steps.isEmpty }
    public var canRedo: Bool { !history.undone.isEmpty }

    /// Runs `edit`, having first recorded the document as it was. Every
    /// mutating action in the UI goes through here, which is what makes undo
    /// uniform: the snapshot is taken at the same point for all of them, and
    /// nothing has to describe its own inverse.
    public func edit(_ name: String, joining: Bool = false, _ edit: () -> Void) {
        let before = model.document
        edit()
        guard model.document != before else { return }
        history.record(name, before: before, joining: joining)
        keepDraft()
    }

    public func undo() { restore(history.undo(from: model.document)) }
    public func redo() { restore(history.redo(from: model.document)) }
    public func go(to step: EditStep.ID) { restore(history.go(to: step, from: model.document)) }

    private func restore(_ document: PlanDocument?) {
        guard let document else { return }
        model.restore(document)
        keepDraft()
    }

    /// Puts `document` on screen in place of the one there. Not undoable,
    /// because the one there is kept; ask `writeDraft` first whether it is.
    public func replace(with document: PlanDocument, savedAt url: URL? = nil) {
        writeDraft()
        model.restore(document)
        fileURL = url
        history.clear()
        keepDraft()
    }

    // MARK: - Files

    /// One of the plans kept here. The one on screen already stays as it is:
    /// what is on disk may be a moment behind it.
    public func open(_ id: UUID) -> Bool {
        if id == model.document.id, !model.document.variants.isEmpty { return true }
        guard let document = library?.document(id) else { return false }
        replace(with: document)
        return true
    }

    /// Back to how the plan on screen was, as a step like any other.
    public func goBack(to version: PlanLibrary.Version, naming step: String) -> Bool {
        guard var earlier = library?.document(version), earlier.id == model.document.id else { return false }
        earlier.updatedAt = Date()
        edit(step) { model.restore(earlier) }
        return true
    }

    public var earlierVersions: [PlanLibrary.Version] { library?.versions(of: model.document.id) ?? [] }

    public func open(from url: URL) throws {
        let document = try PlanDocumentCodec.decode(Data(contentsOf: url))
        // What is on screen may be a newer state of the same plan.
        writeDraft()
        replace(with: library?.adopt(document) ?? document, savedAt: url)
    }

    public func save(to url: URL) throws {
        try PlanDocumentCodec.encode(model.document).write(to: url, options: .atomic)
        fileURL = url
    }

    // MARK: - Keeping it

    private func keepDraft() {
        guard place != nil else { return }
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            self?.writeDraft()
        }
    }

    /// Writes down what is on screen. `false` when it would be lost if it
    /// were put away now.
    @discardableResult
    public func writeDraft() -> Bool {
        guard let place else { return trouble == nil }
        draftTask?.cancel()
        let document = model.document
        do {
            if document.variants.isEmpty {
                try PlanDocumentCodec.encode(document).write(to: place.sketch, options: .atomic)
                place.defaults.removeObject(forKey: Self.openKey)
            } else {
                guard let library else { trouble = .noPlace; return false }
                try library.save(document)
                place.defaults.set(document.id.uuidString, forKey: Self.openKey)
            }
            if library != nil { trouble = nil }
            return true
        } catch {
            trouble = .notWritten(error.localizedDescription)
            return false
        }
    }
}
