import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

/// A new plan knows the winter of where the computer most likely is, and gives
/// way to whatever is chosen.
@Test func aGuessedTownGivesWayToAChosenOne() throws {
    let model = ProjectModel(document: .blank(name: "", widthM: 30, heightM: 40))
    let nowhere = Services.frostDepth(of: model.document.plot)
    model.suppose(Place.likely(timeZone: "Europe/Moscow"))
    #expect(model.document.plot.site?.isGuess == true)
    #expect(model.document.plot.regulatoryRegion == .ruSanPiN)
    #expect(Services.frostDepth(of: model.document.plot) > nowhere + 0.5)

    let sochi = try #require(Place.all.first { $0.name == "Sochi" })
    model.updateSite(sochi.site, climate: sochi.climate, rules: sochi.rules)
    #expect(model.document.plot.site?.isGuess == nil)
    model.suppose(Place.likely(timeZone: "Europe/Moscow"))
    #expect(model.document.plot.site?.name == "Sochi")
}

/// Held to what they go for: see `CostData.local`.
@Test func pricesInRussiaAreThoseInRussia() throws {
    func roubles(_ type: String, _ w: Double, _ h: Double, _ region: String) throws -> Double {
        let entry = try #require(ObjectLibrary[type])
        let object = PlanObject(id: "a", typeId: type, category: entry.category, transform: Transform(x: 0, y: 0, width: w, height: h, rotationDeg: 0), label: "", layerId: entry.category)
        return Currency.convert(fromUsd: try #require(Costs.price(of: object, region: CostData.region(id: region))).install, to: .rub)
    }
    #expect((125_000...155_000).contains(try roubles("septic", 4, 5, "ru-national")))
    #expect((700_000...1_040_000).contains(try roubles("banya", 6, 4, "ru-national")))
    #expect((1_000_000...1_500_000).contains(try roubles("banya", 6, 4, "ru-moscow-region")))
}
