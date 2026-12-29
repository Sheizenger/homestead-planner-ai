import Foundation

/// A number a release goes by: major, minor, patch. A missing part is zero, so
/// that 1.0 and 1.0.0 are the same release.
public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int, minor: Int, patch: Int

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...3).contains(parts.count), parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        major = parts[0]!
        minor = parts.count > 1 ? parts[1]! : 0
        patch = parts.count > 2 ? parts[2]! : 0
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (a: AppVersion, b: AppVersion) -> Bool { (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch) }
}

/// What changed from one version to the next, as the app tells it. The file it
/// is read from is the only place versions are written down by hand:
/// `scripts/release.py` makes the project's version and CHANGELOG.md from it.
public struct Changelog: Decodable, Equatable, Sendable {
    public struct Wording: Decodable, Equatable, Sendable {
        public let en: String
        public let ru: String
        public func text(in language: String) -> String { language.hasPrefix("ru") ? ru : en }
    }

    public struct Release: Decodable, Equatable, Sendable, Identifiable {
        public let version: String
        public let date: String
        public let title: Wording
        public let added: [Wording]?
        public let changed: [Wording]?
        public let fixed: [Wording]?
        public var id: String { version }
    }

    /// Newest first.
    public let releases: [Release]

    public init(data: Data) throws { self = try JSONDecoder().decode(Changelog.self, from: data) }

    /// What somebody who last used `seen` has not been told yet, up to the
    /// version they have now.
    public func news(since seen: String, upTo current: String) -> [Release] {
        guard let seen = AppVersion(seen), let current = AppVersion(current) else { return [] }
        return releases.filter { AppVersion($0.version).map { $0 > seen && $0 <= current } ?? false }
    }
}
