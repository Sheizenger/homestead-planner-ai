import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

/// On a plot as wide as most dachas have, a car gets straight into the garage
/// from the road, whatever the house: with the house in the middle of 20 m,
/// the garage used to end up behind it with its door to the wall.
struct DriveInTests {
    struct Place: CustomTestStringConvertible, Sendable {
        let width: Double, depth: Double, floors: Int, house: HouseSizePreset
        var testDescription: String { "\(Int(width))×\(Int(depth)), \(floors), \(house)" }
    }
    static let places = [(18.0, 30.0), (20, 30), (20, 40), (24, 25), (25, 40)].flatMap { size in
        [Place(width: size.0, depth: size.1, floors: 1, house: .medium), Place(width: size.0, depth: size.1, floors: 2, house: .small)]
    }

    @Test(arguments: places) func theCarGetsIn(_ place: Place) throws {
        let model = ProjectModel(document: .blank(name: "", widthM: place.width, heightM: place.depth))
        model.updateRegulatoryRegion(.ruSanPiN)
        model.fillIn(from: "Дом, баня, теплица, грядки, скважина, септик, гараж")
        model.updateStructuredInputs { $0.houseFloors = place.floors; $0.houseSizePreset = place.house }
        let plot = model.document.plot
        let plan = try #require(Generate.best(of: (1...Generate.tries(for: plot)).map { Generate.variant(plot: plot, brief: model.document.brief, mode: .beautyBalanced, seed: $0) }))
        let garage = try #require(plan.objects.first { $0.typeId == "garage" })
        #expect(PathsAndFences.wayIn(to: garage, among: plan.objects, plot: plot, isStraight: true) != nil)
        #expect(garage.transform.width >= 3.5 && garage.transform.height >= 5)
        #expect(!plan.warnings.contains { $0.ruleId == "capacity-overflow" })
    }
}

/// Twelve ares take all of this with every Russian norm kept, the house
/// five metres from the road among them.
@Test(arguments: PlanningMode.allCases) func twelveAresHoldAHomesteadByRussianRules(_ mode: PlanningMode) throws {
    var plot = Plot(boundary: PlotShape.rectangle(width: 30, height: 40))
    plot.regulatoryRegion = .ruSanPiN
    let brief = Brief(structuredInputs: StructuredInputs(householdSize: 4), freeText: "House, sauna, greenhouse, raised beds, well, septic, garage, chickens")
    let plan = try #require(Generate.best(of: (1...Generate.tries(for: plot)).map { Generate.variant(plot: plot, brief: brief, mode: mode, seed: $0) }))
    #expect(plan.warnings.filter { (warning: Warning) in warning.severity != .info }.map { $0.ruleId } == [])
    #expect(!plan.warnings.contains { $0.ruleId == "ru-setback-street-house" })
}
