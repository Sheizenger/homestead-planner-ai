import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

/// The app's string catalog against everything that ends up on screen: the
/// `L("…")` literals in the app target, read as text because Linux cannot
/// build it, and every label and rule the engine can hand it.
struct LocalisationTests {
    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Homestead/Homestead")

    private struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Localisation: Decodable {
                struct Unit: Decodable { let value: String }
                let stringUnit: Unit
            }
            let localizations: [String: Localisation]
        }
        let strings: [String: Entry]
    }

    private static func russian() throws -> [String: String] {
        let data = try Data(contentsOf: app.appendingPathComponent("Localizable.xcstrings"))
        return try JSONDecoder().decode(Catalog.self, from: data).strings.compactMapValues { $0.localizations["ru"]?.stringUnit.value }
    }

    private static func literals() throws -> Set<String> {
        let literal = /\bL\("((?:\\.|[^"\\])*)"/
        var found: Set<String> = []
        for file in try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            for match in try String(contentsOf: file, encoding: .utf8).matches(of: literal) { found.insert(String(match.1)) }
        }
        return found
    }

    private static var fromTheEngine: Set<String> {
        var all = Set(ObjectLibrary.all.map(\.label))
        all.formUnion(Statistics.produce.values)
        all.formUnion(Livestock.all.flatMap { [$0.label, $0.keep?.produce].compactMap { $0 } } + BuildStage.Kind.allCases.map(\.title) + ["Drive"])
        all.formUnion(Statistics.waterUse.values)
        all.formUnion(Statistics.powerUse.values)
        all.formUnion(Statistics.Dish.allCases.map(\.label))
        all.formUnion(CategoryStyles.label.values)
        all.formUnion(["Household", "Mowing", "Cutting the hedge", "Fence upkeep", "Paths", "Fencing", "Future Expansion"])
        all.formUnion(CostData.costRegions.flatMap { [$0.country, $0.region].compactMap { $0 } })
        all.formUnion(PlanTemplate.allCases.flatMap { [$0.title, $0.summary] })
        all.formUnion(ClimateZone.allCases.map(\.rawValue.capitalized))
        all.formUnion(SoilType.allCases.map(\.rawValue.capitalized))
        all.formUnion(Compass.names)
        all.formUnion(Year.titles + HeatSource.allCases.map(\.label) + ["Heating"])
        all.formUnion(ServiceKind.allCases.map(\.label) + ["Pipes & cables", "Street"])
        all.formUnion(Place.all.map(\.name))
        all.formUnion(PlanTables.Word.allCases.map(\.rawValue))
        for region in RegulatoryRegion.allCases {
            all.formUnion(Constraints.all(for: region).map(\.message))
            all.formUnion(Constraints.boundarySetbacks(for: region).map(\.message))
        }
        return all
    }

    @Test func everythingOnScreenHasRussian() throws {
        let russian = try Self.russian()
        let literals = try Self.literals()
        #expect(literals.count > 150, "the app’s own strings were not found")
        #expect(literals.union(Self.fromTheEngine).subtracting(russian.keys).sorted() == [])
    }

    /// `%@` where the code passes a number, or two of three arguments, is a
    /// crash in one language only.
    @Test func translationsTakeTheSameArguments() throws {
        func slots(_ text: String) -> [String] {
            text.matches(of: /%(?:%|@|lld)/).map { String($0.0) }.filter { $0 != "%%" }
        }
        for (key, value) in try Self.russian() {
            let wanted = slots(key), given = slots(value)
            #expect(wanted == given, Comment(rawValue: key))
            #expect(!value.isEmpty)
        }
    }

    @Test func nothingIsTranslatedThatIsNeverShown() throws {
        let crops = try String(contentsOf: Self.app.appendingPathComponent("Localisation.swift"), encoding: .utf8)
        let unused = Set(try Self.russian().keys).subtracting(try Self.literals()).subtracting(Self.fromTheEngine).filter { !crops.contains($0) }
        #expect(unused.sorted() == [])
    }
}
