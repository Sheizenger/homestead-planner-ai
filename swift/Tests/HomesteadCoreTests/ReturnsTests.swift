import Foundation
import Testing
@testable import HomesteadCore
@testable import HomesteadEngine

/// What a plan costs and what it gives back.
@MainActor struct ReturnsTests {
    private let germany = CostData.region(id: "de-national"), america = CostData.region(id: "us-national"), russia = CostData.region(id: "ru-national")

    private func model(_ town: String, _ change: @escaping (inout StructuredInputs) -> Void) throws -> (ProjectModel, UUID) {
        let model = ProjectModel(document: .blank(name: "", widthM: 40, heightM: 60)), place = try #require(Place.all.first { $0.name == town })
        model.updateSite(place.site, climate: place.climate, rules: place.rules)
        model.updateStructuredInputs { $0.householdSize = 4; change(&$0) }
        return (model, model.generateVariant(mode: .beautyBalanced, seed: 2))
    }
    private func panels(_ w: Double, _ h: Double, onRoof: Bool) -> PlanObject {
        PlanObject(id: "s", typeId: "solar-array", category: .energy, transform: Transform(x: 10, y: 10, width: w, height: h), label: "", layerId: .energy, metadata: onRoof ? ["roofMounted": .bool(true)] : [:])
    }

    /// A kilowatt costs what it does, whatever ground it takes up.
    @Test func panelsAreSoldByTheKilowatt() throws {
        for region in CostData.costRegions {
            let roof = panels(10, 4, onRoof: true), ground = panels(10, 7.6, onRoof: false)
            #expect(abs(Statistics.peakKilowatts(of: roof) - Statistics.peakKilowatts(of: ground)) < 1e-9)
            let a = try #require(Costs.price(of: roof, region: region)).install, b = try #require(Costs.price(of: ground, region: region)).install
            #expect(abs(b / a - 1.1) < 1e-9, Comment(rawValue: region.id))
        }
        let perKilowatt = try #require(Costs.price(of: panels(10, 4, onRoof: true), region: america)).install / Statistics.peakKilowatts(of: panels(10, 4, onRoof: true))
        #expect((2_000...2_700).contains(perKilowatt))
    }

    @Test func aGardenGivesFoodAndTheSumsAddUp() throws {
        let (model, id) = try model("Berlin") { $0.crops = ["vegetable", "potato", "orchard", "berries"]; $0.infrastructure = ["solar", "well"] }
        let returns = try #require(model.returns(for: id, region: germany)), cost = try #require(model.costEstimate(for: id, region: germany))
        #expect(returns.foodUsd > 500 && returns.foodUsd < 12_000, Comment(rawValue: "\(returns.foodUsd)"))
        #expect(returns.upkeepUsd < cost.annualMaintenanceTotalUsd, "the house is kept up without a garden too")
        #expect(abs(returns.netUsd - returns.foodUsd - returns.savedUsd + returns.upkeepUsd) < 1e-9)
        let power = try #require(returns.power), years = try #require(power.years, "Germany has the dearest power there is")
        #expect((5...30).contains(years) && power.costUsd > 5_000)
    }

    /// Twice the plums are not twice the saving: they are sold, or rot.
    @Test func whatNobodyEatsSavesNothing() {
        func value(_ kilograms: Double) -> Double {
            let crops = [PlanStatistics.Crop(typeId: "orchard-trees", label: "Fruit", kilograms: kilograms, kilocalories: kilograms * 500)]
            let food = PlanStatistics.Food(crops: crops, kilocalories: kilograms * 500, eatenKilocalories: 0, neededKilocalories: 1, people: 2, feedKilograms: 0, hayKilograms: 0, hayEaten: 0)
            let cost = Costs.estimate(objects: [], paths: [], fences: [], totalAreaM2: 1, region: america)
            return Returns(food: food, cost: cost, savedUsd: 0, power: nil, region: america).foodUsd
        }
        #expect(abs(value(200) - 600) < 1e-6 && abs(value(400) - 1_200) < 1e-6)
        #expect(abs(value(4_000) - value(400)) < 1e-6)
    }

    /// Power is cheap there: panels are for when it goes off.
    @Test func cheapPowerDoesNotPayForPanels() throws {
        let (model, id) = try model("Moscow") { $0.infrastructure = ["solar"] }
        let power = try #require(model.returns(for: id, region: russia)?.power)
        #expect(power.years == nil || power.years! > 15)
    }

    /// A house that stands is not built again, but its roof still leaks.
    @Test func whatStandsIsStillKeptUp() {
        let house = PlanObject(id: "h", typeId: "house", category: .residential, transform: Transform(x: 10, y: 10, width: 12, height: 10), label: "", layerId: .residential)
        let new = Costs.estimate(objects: [house], paths: [], fences: [], totalAreaM2: 1, region: america), old = Costs.estimate(objects: [house], paths: [], fences: [], totalAreaM2: 1, region: america, existing: ["h"])
        #expect(old.constructionTotalUsd == 0 && old.annualMaintenanceTotalUsd == new.annualMaintenanceTotalUsd && new.annualMaintenanceTotalUsd > 0)
    }

    @Test func thickWallsAreNotFree() throws {
        let (model, id) = try model("Berlin") { $0.crops = ["potato"] }
        let was = try #require(model.costEstimate(for: id, region: germany)).constructionTotalUsd, stages = model.stages(for: id, region: germany).reduce(0) { $0 + $1.costUsd }
        #expect(abs(was - stages) < 1)
        model.updateStructuredInputs { $0.insulation = .thick }
        #expect(!model.isStale(id))
        let now = try #require(model.costEstimate(for: id, region: germany)).constructionTotalUsd
        #expect(now > was * 1.04 && abs(now - model.stages(for: id, region: germany).reduce(0) { $0 + $1.costUsd }) < 1)
    }

    @Test func everythingGrownHasAPrice() {
        #expect(Set(Statistics.crops.keys).union(Livestock.pastures).subtracting(Returns.shelf.keys).subtracting(["hay-meadow", "woodlot"]).isEmpty)
        for region in CostData.costRegions { #expect((0.3...1.2).contains(Returns.shops(region))) }
    }
}
