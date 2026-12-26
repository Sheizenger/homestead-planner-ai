import Foundation
import Testing
import HomesteadEngine
@testable import HomesteadCore

/// The first plan anyone sees has everything it was asked for and nothing
/// wrong with it.
@Test(arguments: PlanTemplate.allCases) func aTemplateOpensOnAGoodPlan(_ template: PlanTemplate) {
    let model = ProjectModel(document: template.document(named: "Test"))
    let id = model.generateVariant(mode: template.mode, seed: template.seed)
    let warnings = model.warnings(for: id).filter { $0.severity != .info }
    #expect(warnings.isEmpty, Comment(rawValue: warnings.map(\.message).joined(separator: "\n")))
    // And not by picking the one seed that works: a planner that breaks its
    // own rules on every other try is what this is here to catch.
    let faulty = (0..<10).filter { seed in
        let id = model.generateVariant(mode: template.mode, seed: seed)
        return model.warnings(for: id).contains { $0.severity != .info }
    }
    #expect(faulty.count <= 1, "seeds \(faulty)")
}
