import Foundation
import HomesteadEngine

/// What would make this plan better, each worked out by trying it: the same
/// sums over the same plan with one thing changed. Nothing is suggested that
/// would not show in the figures.
public struct Advice: Equatable, Sendable, Identifiable {
    public enum Change: Equatable, Sendable {
        /// Asked for in the brief and built with the next plan.
        case crop(String), system(String), secondStorey
        /// Takes effect at once.
        case heating(HeatSource)
    }

    public enum Gain: Equatable, Sendable {
        /// From one share of a year's food, or power, to another.
        case food(from: Double, to: Double), power(from: Double, to: Double)
        case dollarsAYear(Double)
        /// Square metres of beds asked for that found no room, and what a
        /// second storey gives back to the garden.
        case ground(short: Double, freed: Double)
    }

    public var id: String { "\(change)" }
    public let change: Change
    public let gain: Gain
}

extension ProjectModel {
    public func advice(for variantID: Variant.ID, region: CostRegion) -> [Advice] {
        guard let variant = variant(variantID), let now = statistics(for: variantID, region: region), let bills = utilities(for: variantID, region: region) else { return [] }
        let inputs = effectiveInputs, present = Set(variant.objects.map(\.typeId))
        guard !present.isDisjoint(with: ObjectLibrary.houseTypeIDs) else { return [] }

        let lines = services(for: variantID)
        func trying(_ typeIds: [String], heating: HeatSource? = nil) -> (statistics: PlanStatistics, bills: UtilityFigures) {
            let added = typeIds.compactMap { ObjectLibrary[$0] }.map { entry -> PlanObject in
                let size = Sizing.wanted(entry.id, for: inputs, on: document.plot) ?? entry.defaultSize
                return PlanObject(id: "try-\(entry.id)", typeId: entry.id, category: entry.category, transform: Transform(x: 0, y: 0, width: size.width, height: size.height), label: entry.label, locked: false, layerId: entry.category, metadata: entry.id == "solar-array" ? ["roofMounted": .bool(true)] : [:])
            }
            let objects = variant.objects + added
            let statistics = Statistics.compute(objects: objects, paths: variant.paths, plot: document.plot, household: inputs.householdSize, climate: inputs.climateZone, soil: inputs.soilType, fences: variant.fences, region: region, heating: heating ?? inputs.heating, insulation: inputs.insulation)
            return (statistics, Utilities.figures(objects: objects, plot: document.plot, services: lines, statistics: statistics, household: inputs.householdSize, region: region))
        }

        var found: [Advice] = []

        // Beds that found no room, in a garden the house takes a good part of.
        let short = variant.objects.reduce(0.0) { sum, object in
            guard let asked = object.metadata["askedArea"]?.doubleValue else { return sum }
            return sum + max(0, asked - object.transform.width * object.transform.height)
        }
        if short > 10, let house = variant.objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }), house.floors == 1, !isExisting(house.id) {
            found.append(Advice(change: .secondStorey, gain: .ground(short: short, freed: house.footprintAreaM2 / 2)))
        }

        // The staple that feeds most, if there is ground left for it.
        if now.food.coverage < 0.6 {
            let room = now.land.open * 0.4
            let best = ["potato", "vegetable", "orchard", "greenhouse"].compactMap { key -> Advice? in
                guard let type = Sizing.cropVocabulary.first(where: { $0.key == key })?.typeIds.first, !present.contains(type), let size = ObjectLibrary[type]?.defaultSize, size.width * size.height < room else { return nil }
                return Advice(change: .crop(key), gain: .food(from: now.food.coverage, to: trying([type]).statistics.food.coverage))
            }.max { a, b in
                guard case let .food(_, l) = a.gain, case let .food(_, r) = b.gain else { return false }
                return l < r
            }
            if let best, case let .food(from, to) = best.gain, to > from + 0.03 { found.append(best) }
        }

        if !present.contains("solar-array") {
            let tried = trying(["solar-array", "battery-room", "inverter-room"])
            if tried.statistics.energy.independence > now.energy.independence + 0.1 {
                found.append(Advice(change: .system("solar"), gain: .power(from: now.energy.independence, to: tried.statistics.energy.independence)))
            }
        }

        for (key, type) in [("well", "well"), ("rainwater-cistern", "rainwater-cistern")] where !present.contains(type) && bills.waterUsd > 0 {
            let saved = bills.waterUsd - trying([type]).bills.waterUsd
            if saved > 20 { found.append(Advice(change: .system(key), gain: .dollarsAYear(saved))); break }
        }

        // Hay is what goats and a cow cost most in, and it grows on the ground
        // that would only be mown otherwise.
        if !present.contains("hay-meadow"), let size = Sizing.wanted("hay-meadow", for: inputs, on: document.plot), size.width * size.height < now.land.open * 0.6,
           let costs = costEstimate(for: variantID, region: region)?.annualMaintenanceTotalUsd {
            let eaten = trying(["hay-meadow"]).statistics.food.hayEaten
            let meadow = PlanObject(id: "try", typeId: "hay-meadow", category: .foodPerennial, transform: Transform(x: 0, y: 0, width: size.width, height: size.height), label: "", layerId: .foodPerennial)
            let saved = eaten * CostData.hayPerKilogram * region.maintenanceIndex - (Costs.price(of: meadow, region: region)?.annual ?? 0)
            if eaten > 0, saved > max(40, costs * 0.01) { found.append(Advice(change: .crop("hay"), gain: .dollarsAYear(saved))) }
        }

        // Gas is not everywhere, so it is not for us to suggest.
        if let heat = bills.heat, let cheapest = heat.options.filter({ $0.source != .gas }).min(by: { $0.usd < $1.usd }), cheapest.usd < heat.chosen.usd * 0.8, heat.chosen.usd - cheapest.usd > 50 {
            // By the bills: panels may already pay for a part of it.
            let saved = bills.billUsd - trying([], heating: cheapest.source).bills.billUsd
            if saved > 50 { found.append(Advice(change: .heating(cheapest.source), gain: .dollarsAYear(saved))) }
        }
        return found
    }

    public func take(_ advice: Advice) {
        updateStructuredInputs { inputs in
            switch advice.change {
            case let .crop(key): if !inputs.crops.contains(key) { inputs.crops.append(key) }
            case let .system(key): if !inputs.infrastructure.contains(key) { inputs.infrastructure.append(key) }
            case .secondStorey: inputs.houseFloors = 2
            case let .heating(source): inputs.heating = source
            }
        }
    }
}
