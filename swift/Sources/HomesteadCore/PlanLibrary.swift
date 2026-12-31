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

    /// A plan with nothing on it is not kept. What was there from an earlier
    /// sitting is put by first.
    public func save(_ document: PlanDocument, now: Date = Date()) throws {
        guard !document.variants.isEmpty else { return }
        putBy(document.id, begun: document.createdAt, now: now)
        try PlanDocumentCodec.encode(document).write(to: url(document.id), options: .atomic)
    }

    public func document(_ id: UUID) -> PlanDocument? {
        (try? Data(contentsOf: url(id))).flatMap { try? PlanDocumentCodec.decode($0) }
    }

    // MARK: - Earlier versions

    /// A plan as it was when it was last left alone.
    public struct Version: Identifiable, Equatable, Sendable {
        public let id: URL
        public let date: Date
    }

    static let sitting: TimeInterval = 30 * 60, hour: TimeInterval = 3_600, day: TimeInterval = 86_400
    static let mostVersions = 30

    private var earlier: URL { folder.appendingPathComponent("Earlier", isDirectory: true) }
    private var bin: URL { folder.appendingPathComponent("Deleted", isDirectory: true) }
    private func versionsFolder(_ id: UUID) -> URL { earlier.appendingPathComponent(id.uuidString, isDirectory: true) }

    private static func date(of file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    /// Saving happens every second or so while somebody works; a version is
    /// worth keeping after a break, and once an hour without one.
    private func putBy(_ id: UUID, begun: Date, now: Date) {
        let files = FileManager.default, file = url(id)
        guard let left = Self.date(of: file) else { return }
        let kept = versions(of: id)
        guard kept.first.map({ left.timeIntervalSince($0.date) >= 1 }) ?? true else { return }
        let isBreak = now.timeIntervalSince(left) >= Self.sitting
        let isLong = now.timeIntervalSince(kept.first?.date ?? begun) >= Self.hour
        guard isBreak || isLong else { return }
        let place = versionsFolder(id)
        try? files.createDirectory(at: place, withIntermediateDirectories: true)
        try? files.copyItem(at: file, to: place.appendingPathComponent("\(Int(left.timeIntervalSince1970))" + Self.suffix))
        // Of a day that is over, how it ended is enough.
        var days: Set<Int> = []
        for (index, version) in versions(of: id).enumerated() where now.timeIntervalSince(version.date) > Self.day {
            if !days.insert(Int(version.date.timeIntervalSince1970 / Self.day)).inserted || index >= Self.mostVersions { try? files.removeItem(at: version.id) }
        }
    }

    /// The latest first.
    public func versions(of id: UUID) -> [Version] {
        let files = (try? FileManager.default.contentsOfDirectory(at: versionsFolder(id), includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            Double(file.lastPathComponent.replacingOccurrences(of: Self.suffix, with: "")).map { Version(id: file, date: Date(timeIntervalSince1970: $0)) }
        }.sorted { $0.date > $1.date }
    }

    public func document(_ version: Version) -> PlanDocument? {
        (try? Data(contentsOf: version.id)).flatMap { try? PlanDocumentCodec.decode($0) }
    }

    /// Plans whose file is spoilt go back to their last good version, and the
    /// spoilt file is kept beside them. One from a later version of the app is
    /// not spoilt.
    @discardableResult
    public func repair() -> [UUID] {
        let files = FileManager.default
        return unreadable().compactMap { file -> UUID? in
            guard let id = UUID(uuidString: file.lastPathComponent.replacingOccurrences(of: Self.suffix, with: "")), let data = try? Data(contentsOf: file) else { return nil }
            do { _ = try PlanDocumentCodec.decode(data); return nil } catch is PlanDocumentCodec.NewerVersion { return nil } catch {}
            guard let good = versions(of: id).first(where: { document($0) != nil }) else { return nil }
            let aside = folder.appendingPathComponent(id.uuidString + ".damaged")
            try? files.removeItem(at: aside)
            guard (try? files.moveItem(at: file, to: aside)) != nil, (try? files.copyItem(at: good.id, to: file)) != nil else { return nil }
            return id
        }
    }

    /// The files here that nothing can be made of.
    public func unreadable() -> [URL] {
        plans(in: folder).filter { file in (try? Data(contentsOf: file)).flatMap { try? PlanDocumentCodec.decode($0) } == nil }
    }

    // MARK: - Deleted

    /// Out of the way, and to be had back for a month.
    public func delete(_ id: UUID, now: Date = Date()) throws {
        let files = FileManager.default, place = bin.appendingPathComponent(id.uuidString + Self.suffix)
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        try? files.removeItem(at: place)
        try files.moveItem(at: url(id), to: place)
        try? files.setAttributes([.modificationDate: now], ofItemAtPath: place.path)
        for old in plans(in: bin) where now.timeIntervalSince(Self.date(of: old) ?? now) > 30 * Self.day {
            try? files.removeItem(at: old)
            if let gone = UUID(uuidString: old.lastPathComponent.replacingOccurrences(of: Self.suffix, with: "")) { try? files.removeItem(at: versionsFolder(gone)) }
        }
    }

    public func deleted() -> [Entry] { entries(in: bin) }

    public func restore(_ id: UUID) throws {
        try FileManager.default.moveItem(at: bin.appendingPathComponent(id.uuidString + Self.suffix), to: url(id))
    }

    private func plans(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasSuffix(Self.suffix) }
    }

    /// The last worked on first. One that cannot be read is passed over, and
    /// left where it is.
    public func entries() -> [Entry] { entries(in: folder) }

    private func entries(in folder: URL) -> [Entry] {
        plans(in: folder).compactMap { file -> Entry? in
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
