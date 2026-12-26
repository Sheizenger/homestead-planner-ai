import Foundation
import HomesteadEngine

/// Somewhere to start that is not a blank form.
public enum PlanTemplate: String, CaseIterable, Identifiable, Sendable {
    case family, riverside, farm

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .family: return "Family plot"
        case .riverside: return "By the river"
        case .farm: return "Self-sufficient farm"
        }
    }

    public var summary: String {
        switch self {
        case .family: return "A house, a garden and a few hens"
        case .riverside: return "Dock, sauna and an orchard on the water"
        case .farm: return "Goats, grain, solar power and a barn"
        }
    }

    public var mode: PlanningMode { self == .farm ? .productionMax : .beautyBalanced }

    /// Chosen so that the first plan anyone sees is a good one; held to that
    /// by a test.
    public var seed: Int {
        switch self {
        case .family: return 7
        case .riverside: return 7
        case .farm: return 7
        }
    }

    public func document(named name: String) -> PlanDocument {
        var document: PlanDocument
        switch self {
        case .family:
            document = .blank(name: name, widthM: 50, heightM: 40)
            document.plot.enclosure = Enclosure(style: .boards, street: .hedge)
            document.brief.structuredInputs = StructuredInputs(
                householdSize: 4,
                animals: [AnimalRequest(type: "poultry", count: 8)],
                crops: ["vegetable", "berries", "greenhouse"],
                infrastructure: ["garage", "well", "septic", "gazebo", "solar"]
            )
        case .riverside:
            document = .blank(name: name, widthM: 72, heightM: 58)
            document.plot.waterfront = Waterfront(type: .river, edge: .north, widthM: 11, flowSpeedMps: 1.2)
            document.brief.structuredInputs = StructuredInputs(
                householdSize: 4,
                animals: [],
                crops: ["vegetable", "berries", "orchard", "greenhouse"],
                infrastructure: ["garage", "well", "septic", "dock", "banya", "gazebo", "woodshed", "solar"]
            )
            document.brief.structuredInputs.houseShape = .lshape
            document.plot.enclosure = Enclosure(style: .picket)
        case .farm:
            document = .blank(name: name, widthM: 105, heightM: 80)
            document.brief.structuredInputs = StructuredInputs(
                householdSize: 5,
                animals: [AnimalRequest(type: "goats", count: 5), AnimalRequest(type: "poultry", count: 20)],
                crops: ["potato", "grain", "vegetable", "orchard", "berries", "greenhouse"],
                infrastructure: ["barn", "garage", "well", "septic", "solar", "water-tank", "compost", "cellar", "workshop", "apiary", "rainwater-cistern"]
            )
        }
        return document
    }
}
