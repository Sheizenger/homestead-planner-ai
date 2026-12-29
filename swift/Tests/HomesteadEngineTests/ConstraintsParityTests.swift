import Testing
import Foundation
@testable import HomesteadEngine

private struct ReferenceConstraint: Decodable {
    let id: String
    let kind: ConstraintKind
    let subjectTypes: [String]
    let relatedTypes: [String]
    let minDistance: Double?
    let maxDistance: Double?
    let hard: Bool
    let severity: WarningSeverity
    let message: String
}

private struct ReferenceSetback: Decodable {
    let id: String
    let appliesTo: [String]
    let minDistanceM: Double
    let severity: WarningSeverity
    let message: String
}

private struct ReferenceData: Decodable {
    let constraints: [ReferenceConstraint]
    let boundarySetbacks: [ReferenceSetback]
}

/// 23 constraints and 6 setbacks generated from the TypeScript source rather
/// than retyped, held against it field by field — the same discipline as the
/// object catalog, and for the same reason: a wrong distance here changes
/// what the placement search accepts without looking wrong on screen.
@Test func constraintsMatchTheTypeScriptTableEntryForEntry() throws {
    let reference = try Fixtures.decode(ReferenceData.self, from: "constraints.json")

    #expect(reference.constraints.count == Constraints.all.count)
    for (expected, actual) in zip(reference.constraints, Constraints.all) {
        let where_ = Comment(rawValue: expected.id)
        #expect(actual.id == expected.id, where_)
        #expect(actual.kind == expected.kind, where_)
        #expect(actual.subjectTypes == expected.subjectTypes, where_)
        #expect(actual.relatedTypes == expected.relatedTypes, where_)
        #expect(actual.minDistance == expected.minDistance, where_)
        #expect(actual.maxDistance == expected.maxDistance, where_)
        #expect(actual.hard == expected.hard, where_)
        #expect(actual.severity == expected.severity, where_)
        #expect(actual.message == expected.message, where_)
    }

    #expect(reference.boundarySetbacks.count == Constraints.boundarySetbacks.count)
    for (expected, actual) in zip(reference.boundarySetbacks, Constraints.boundarySetbacks) {
        let where_ = Comment(rawValue: expected.id)
        #expect(actual.id == expected.id, where_)
        #expect(actual.appliesTo == expected.appliesTo, where_)
        #expect(actual.minDistanceM == expected.minDistanceM, where_)
        #expect(actual.severity == expected.severity, where_)
        #expect(actual.message == expected.message, where_)
    }
}

@Test func matchesChecksIdOrCategory() {
    let well = ObjectLibrary["well"]!
    #expect(Constraints.matches(well, ["well"]))
    #expect(Constraints.matches(well, ["water"]))
    #expect(!Constraints.matches(well, ["septic"]))
}

/// `.generic` overrides and adds nothing (see `RegulatoryRegion`'s doc
/// comment) — it must reproduce `all`/`boundarySetbacks` exactly, since
/// those are what the golden fixtures are pinned against. This is the
/// regression guard for the region-aware accessors introduced alongside
/// per-region placement/warnings.
@Test func genericRegionReproducesTheBaselineExactly() {
    // `.frozen`, because this is the *port parity* claim: the baseline is
    // what the TypeScript has, and the corrected rulebook deliberately adds
    // to it (`Constraints.correctedAdditions`).
    #expect(Constraints.all(for: .generic, policy: .frozen) == Constraints.all)
    #expect(Constraints.boundarySetbacks(for: .generic) == Constraints.boundarySetbacks)
}

/// On one plot SP 4.13130 sets no fire distance between the house and the
/// sheds: the 6-15 m of its table are for the neighbour's buildings. Asked for
/// here, they left a 20 m wide plot with nowhere to grow anything.
@Test func russianRulesAskOnlyForSanitaryDistancesWithinThePlot() {
    let rules = Constraints.all(for: .ruSanPiN)
    #expect(!rules.contains { $0.id.contains("fire-house-outbuilding") || $0.id.contains("outbuilding-mutual") })
    #expect(rules.first { $0.id == "ru-banya-house" }?.minDistance == 8)
    #expect(rules.first { $0.id == "ru-animals-house" }?.minDistance == 10)
    let shed = ObjectLibrary["shed"]!, goats = ObjectLibrary["goat-shelter"]!
    func setback(_ entry: ObjectLibrary.Entry) -> Double {
        Constraints.boundarySetbacks(for: .ruSanPiN).filter { !$0.isRoadOnly && Constraints.matches(entry, $0.appliesTo) }.map(\.minDistanceM).max() ?? 0
    }
    #expect(setback(shed) == 1)
    #expect(setback(goats) == 4)
}

/// SP 53.13330, 6.6 and 6.11: outbuildings 5 m back from the road, the garage
/// free to stand at the fence, and no more than 30% of the plot built over.
@Test func russianRulesKeepOutbuildingsOffTheRoadAndAPlotFromBeingBuiltUp() {
    let plot = Plot(boundary: PlotShape.rectangle(width: 30, height: 30))
    func thing(_ type: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> PlanObject {
        PlanObject(id: type, typeId: type, category: ObjectLibrary[type]!.category, transform: Transform(x: x, y: y, width: w, height: h, rotationDeg: 0), label: type, layerId: ObjectLibrary[type]!.category)
    }
    func rules(_ objects: [PlanObject], _ region: RegulatoryRegion = .ruSanPiN, paths: [PathEntity] = []) -> Set<String> {
        let analytics = Analytics.compute(objects: objects, zones: [], plot: plot)
        return Set(Warnings.compute(objects: objects, fences: [], analytics: analytics, plot: plot, householdSize: 2, climateZone: .temperate, crops: [], region: region, paths: paths).map(\.ruleId))
    }
    // The road is at the bottom, where y is largest.
    #expect(rules([thing("shed", 15, 26, 3, 3)]).contains("ru-setback-road"))
    #expect(!rules([thing("shed", 15, 3, 3, 3)]).contains("ru-setback-road"))
    #expect(!rules([thing("garage", 15, 26, 4, 6)]).contains("ru-setback-road"))
    #expect(!rules([thing("shed", 15, 26, 3, 3)], .generic).contains("ru-setback-road"))
    #expect(rules([thing("house", 15, 15, 18, 16)]).contains("built-share"))
    #expect(!rules([thing("house", 15, 15, 12, 12)]).contains("built-share"))
    // 256 m² of house and 210 of yard are over half of 900; gravel is not hard.
    func yard(_ surface: PathSurface) -> [PathEntity] { [PathEntity(id: "yard", points: [Point(x: 0, y: 2), Point(x: 30, y: 2)], widthM: 7, surfaceType: surface, category: .service)] }
    #expect(rules([thing("house", 15, 15, 16, 16)], paths: yard(.paved)).contains("hard-share"))
    #expect(!rules([thing("house", 15, 15, 16, 16)], paths: yard(.gravel)).contains("hard-share"))
    #expect(!rules([thing("house", 15, 15, 16, 16)], .generic, paths: yard(.paved)).contains("hard-share"))
    // The house at 4 m: fine beside a drive, worth knowing beside a street.
    #expect(rules([thing("house", 15, 21, 10, 10)]).contains("ru-setback-street-house"))
    #expect(!rules([thing("house", 15, 19, 10, 10)]).contains("ru-setback-street-house"))
}

@Test func americanRulesGoByTheCommonCountyFigures() {
    let rules = Constraints.all(for: .usGeneric)
    #expect(rules.first { $0.id == "us-well-drainfield" }?.minDistance == 30)
    // The flat minimum stays a filter: 30 m is asked for, 15 m insisted on.
    #expect(rules.contains { $0.id == "well-septic-separation" && $0.hard })
}

/// No rule may exist twice under two names in one country.
@Test(arguments: RegulatoryRegion.allCases) func everyRuleIsThereOnce(_ region: RegulatoryRegion) {
    let ids = Constraints.all(for: region).map(\.id) + Constraints.boundarySetbacks(for: region).map(\.id)
    #expect(Set(ids).count == ids.count)
}

/// Germany and Spain both override the generic house boundary setback
/// (same relationship, a different legal basis) rather than duplicate it.
@Test func euRegionsOverrideTheGenericHouseSetback() {
    for (region, id) in [(RegulatoryRegion.deGeneric, "de-setback-house"), (RegulatoryRegion.esGeneric, "es-setback-house")] {
        let setbacks = Constraints.boundarySetbacks(for: region)
        #expect(!setbacks.contains { $0.id == "setback-house" }, Comment(rawValue: region.rawValue))
        #expect(setbacks.contains { $0.id == id }, Comment(rawValue: region.rawValue))
        #expect(setbacks.count == Constraints.boundarySetbacks.count, Comment(rawValue: region.rawValue))
    }
}
