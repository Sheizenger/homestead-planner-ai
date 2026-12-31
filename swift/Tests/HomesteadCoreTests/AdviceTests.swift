import Testing
import HomesteadEngine
@testable import HomesteadCore

struct AdviceTests {
    private let region = CostData.region(id: "de-national")

    private func plan(_ width: Double, _ depth: Double, _ change: (inout StructuredInputs) -> Void) throws -> (ProjectModel, Variant.ID) {
        let model = ProjectModel(document: .blank(name: "", widthM: width, heightM: depth))
        model.updateStructuredInputs { $0.householdSize = 4; change(&$0) }
        return (model, model.generateVariant(mode: .beautyBalanced, seed: 2))
    }

    /// Taking a piece of advice does what it said, near enough.
    @Test func whatIsPromisedIsWhatComes() throws {
        let (model, before) = try plan(50, 60) { $0.heating = .electric; $0.crops = ["berries"] }
        let advice = model.advice(for: before, region: region)
        #expect(advice.count >= 3)
        let heating = try #require(advice.first { if case .heating = $0.change { true } else { false } })
        guard case let .dollarsAYear(saved) = heating.gain else { Issue.record("not in money"); return }
        let was = try #require(model.utilities(for: before, region: region)).billUsd
        model.take(heating)
        #expect(!model.isStale(before), "what it is heated with is not the plan's business")
        #expect(abs(was - (try #require(model.utilities(for: before, region: region)).billUsd) - saved) < 1)
        #expect(!model.advice(for: before, region: region).contains(heating))

        let power = try #require(advice.first { $0.change == .system("solar") })
        guard case let .power(from, to) = power.gain else { Issue.record("not in power"); return }
        #expect(from == 0 && to > 0.1)
        model.take(power)
        #expect(model.isStale(before))
        let after = model.generateVariant(mode: .beautyBalanced, seed: 2)
        #expect(try #require(model.statistics(for: after)).energy.independence > to * 0.9)
    }

    @Test func aCrampedGardenIsOfferedASecondStorey() throws {
        let (model, id) = try plan(20, 30) { $0.crops = ["vegetable", "orchard", "berries", "potato"]; $0.infrastructure = ["septic", "well", "banya"] }
        #expect(model.advice(for: id, region: region).contains { $0.change == .secondStorey })
        model.updateStructuredInputs { $0.houseFloors = 2 }
        let next = model.generateVariant(mode: .beautyBalanced, seed: 2)
        #expect(!model.advice(for: next, region: region).contains { $0.change == .secondStorey })
    }

    @Test func nothingIsSuggestedForAnEmptyPlot() {
        let model = ProjectModel(document: .blank(name: "", widthM: 40, heightM: 40))
        #expect(model.advice(for: model.appendAsItStands(mode: .beautyBalanced, titled: ""), region: region).isEmpty)
    }
}
