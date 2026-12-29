import Testing
import Foundation
@testable import HomesteadCore

struct ChangelogTests {
    private func changelog() throws -> Changelog {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Homestead/Homestead/Changelog.json")
        return try Changelog(data: Data(contentsOf: file))
    }

    @Test func versionsAreInOrder() throws {
        let releases = try changelog().releases
        let versions = releases.compactMap { AppVersion($0.version) }
        #expect(versions.count == releases.count && !versions.isEmpty)
        #expect(zip(versions, versions.dropFirst()).allSatisfy { $0 > $1 })
        #expect(zip(releases, releases.dropFirst()).allSatisfy { $0.date >= $1.date })
        for release in releases {
            let texts = [release.title] + (release.added ?? []) + (release.changed ?? []) + (release.fixed ?? [])
            #expect(texts.count > 1 && texts.allSatisfy { !$0.en.isEmpty && !$0.ru.isEmpty })
        }
    }

    @Test func oneIsToldOnlyWhatIsNew() throws {
        let changelog = try changelog(), newest = try #require(changelog.releases.first)
        #expect(changelog.news(since: "0.9", upTo: newest.version).count == changelog.releases.count)
        #expect(changelog.news(since: newest.version, upTo: newest.version).isEmpty)
        #expect(changelog.news(since: "1.0", upTo: "1.0.0").isEmpty)
        #expect(changelog.news(since: "nonsense", upTo: newest.version).isEmpty)
    }

    @Test func versionsAreNumbers() {
        #expect(AppVersion("1.10")! > AppVersion("1.9.9")!)
        #expect(AppVersion("1") == AppVersion("1.0.0"))
        for bad in ["", "1.", "a", "1.2.3.4", "-1"] { #expect(AppVersion(bad) == nil) }
    }

    @Test func theHistoryGoesBothWays() {
        var history = EditHistory<Int>(), now = 0
        for value in 1...5 { history.record("to \(value)", before: now); now = value }
        now = history.undo(from: now)!
        #expect(now == 4 && history.undone.map(\.name) == ["to 5"])
        now = history.redo(from: now)!
        #expect(now == 5 && history.undone.isEmpty)
        let second = history.steps[1].id, fourth = history.steps[3].id
        now = history.go(to: second, from: now)!
        #expect(now == 2 && history.steps.count == 2 && history.undone.map(\.name) == ["to 3", "to 4", "to 5"])
        now = history.go(to: fourth, from: now)!
        #expect(now == 4)
        #expect(history.go(to: fourth, from: now) == nil)
        #expect(history.go(to: 99, from: now) == nil)
        history.record("elsewhere", before: now); now = 9
        #expect(history.undone.isEmpty && history.redo(from: now) == nil)
        #expect(history.undo(from: now) == 4)
    }

    @Test func aLongHistoryEnds() {
        var history = EditHistory<Int>(limit: 3)
        for value in 1...10 { history.record("", before: value) }
        #expect(history.steps.count == 3)
        #expect(history.undo(from: 11) == 10)
    }
}
