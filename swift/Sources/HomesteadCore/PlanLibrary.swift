import Foundation
import HomesteadEngine

/// Every plan that was worked on, kept as it goes: starting a new one, or a
/// crash, costs nothing. A file saved by the user is a copy of one of these.
public struct PlanLibrary: Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let name: String
        public let changed: Date
        public let plot: Plot
        /// The plan that was on screen.
        public let variant: Variant
        public let plans: Int
    }

    private static let suffix = ".homestead.json"
    public let folder: URL

    /// `nil` where the folder cannot be made.
    public init?(folder: URL) {
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        self.folder = folder
    }

    private func url(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + Self.suffix) }

    /// A plan with nothing on it is not kept.
    public func save(_ document: PlanDocument) throws {
        guard !document.variants.isEmpty else { return }
        try PlanDocumentCodec.encode(document).write(to: url(document.id), options: .atomic)
    }

    public func document(_ id: UUID) -> PlanDocument? {
        (try? Data(contentsOf: url(id))).flatMap { try? PlanDocumentCodec.decode($0) }
    }

    public func delete(_ id: UUID) throws { try FileManager.default.removeItem(at: url(id)) }

    /// The last worked on first. One that cannot be read is passed over, and
    /// left where it is.
    public func entries() -> [Entry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasSuffix(Self.suffix) }.compactMap { file -> Entry? in
            guard let data = try? Data(contentsOf: file), let document = try? PlanDocumentCodec.decode(data),
                  let variant = document.variants.first(where: { $0.id == document.activeVariantID }) ?? document.variants.first else { return nil }
            return Entry(id: document.id, name: document.name, changed: document.updatedAt, plot: document.plot, variant: variant, plans: document.variants.count)
        }.sorted { $0.changed != $1.changed ? $0.changed > $1.changed : $0.id.uuidString < $1.id.uuidString }
    }

    /// A document from outside, fit to be worked on here. A copy that differs
    /// from the plan kept under the same name is another plan: opening an old
    /// file must not undo what was done since.
    public func adopt(_ document: PlanDocument) -> PlanDocument {
        guard let kept = self.document(document.id), kept != document else { return document }
        var other = document
        other.id = UUID()
        return other
    }
}
