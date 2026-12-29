import Testing
import Foundation
@testable import HomesteadCore

struct NumberTextTests {
    @Test(arguments: [
        ("15,000", 15_000), ("1,250,000", 1_250_000), ("1,234.5", 1234.5), ("1,5", 1.5), ("1.5", 1.5), ("12.250", 12.25), ("0,125", 0.125), ("1500", 1500), (".5", 0.5), ("7.", 7), ("1.234,5", 1234.5), ("-3,5", -3.5),
    ] as [(String, Double)]) func american(_ typed: String, _ meant: Double) { #expect(NumberText.read(typed, decimalMark: ".") == meant) }

    @Test(arguments: [
        ("15 000", 15_000), ("15\u{a0}000", 15_000), ("15.000", 15_000), ("1.250.000", 1_250_000), ("1,5", 1.5), ("1.5", 1.5), ("1,250", 1.25), ("1.234,5", 1234.5), ("0.125", 0.125), ("1,234.5", 1234.5),
    ] as [(String, Double)]) func european(_ typed: String, _ meant: Double) { #expect(NumberText.read(typed, decimalMark: ",") == meant) }

    @Test(arguments: ["", " ", "много", "12м", "1.2.3", ",", "1,23,456", "--5", "1e5"]) func notANumber(_ typed: String) {
        #expect(NumberText.read(typed, decimalMark: ",") == nil && NumberText.read(typed, decimalMark: ".") == nil)
    }
}

struct JoinedStepsTests {
    @Test func aRunOfSmallChangesIsOneStep() {
        let start = Date(timeIntervalSince1970: 0)
        var history = EditHistory<Int>()
        for value in 0..<20 { history.record("slide", before: value, at: start + Double(value) * 0.1, joining: true) }
        history.record("other", before: 20, at: start + 2)
        // Too long after, and then not a run at all.
        history.record("slide", before: 21, at: start + 2.1, joining: true)
        history.record("slide", before: 22, at: start + 9, joining: true)
        #expect(history.steps.map(\.name) == ["slide", "other", "slide", "slide"])
        #expect(Set(history.steps.map(\.id)).count == 4)
        #expect(history.undo(from: 23) == 22 && history.undo(from: 22) == 21 && history.undo(from: 21) == 20 && history.undo(from: 20) == 0)
        #expect(!(history.redo(from: 0) == nil))
    }
}
