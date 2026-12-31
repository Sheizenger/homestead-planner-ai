import Foundation

/// Ported from `src/engine/costs.ts`. A real bill-of-quantities view turned
/// straight into money — as opposed to `Materials`, which exposes the raw
/// quantities a contractor would actually order against.
public struct CostRow: Equatable, Codable, Sendable {
    public let label: String
    public let category: ZoneCategory?
    public let special: SpecialRow?
    public let installUsd: Double
    public let annualUsd: Double
}

public enum SpecialRow: String, Codable, Sendable {
    case paths, fencing, services
}

public struct CostEstimate: Equatable, Codable, Sendable {
    public let region: CostRegion
    public let landAreaM2: Double
    public let landCostUsd: Double
    public let rows: [CostRow]
    public let constructionTotalUsd: Double
    public let annualMaintenanceTotalUsd: Double
    public let totalUpfrontUsd: Double
}

public enum Costs {
    private static func polylineLength(_ points: [Point]) -> Double {
        var length = 0.0
        for i in 0..<max(0, points.count - 1) { length += distance(points[i], points[i + 1]) }
        return length
    }

    /// Digging costs by the depth, the pipe by the metre.
    static func install(_ services: [ServiceLine], region: CostRegion) -> Double {
        services.reduce(0.0) { sum, line in
            sum + line.lengthM * (CostData.trenchPerM2 * line.deepestM + CostData.serviceCostPerM[line.kind]!)
        } * region.buildIndex
    }

    /// What one thing costs to build and to keep a year, or `nil` when there
    /// is nothing to pay for.
    public static func price(of object: PlanObject, region: CostRegion, prices: PriceBook? = nil, insulation: Insulation? = nil, policy: Constraints.SeparationPolicy = .corrected) -> (install: Double, annual: Double)? {
        guard object.category.zoneCategory != nil, let entry = CostData.objectCostTable[object.typeId] ?? CostData.objectCategoryFallbackCost[object.category] else { return nil }
        // An upper storey needs no roof and no ground works of its own.
        let areaM2 = object.areaM2(policy) * (policy == .corrected ? 1 + 0.85 * Double(object.floors - 1) : 1)
        let animalCount = object.metadata["animalCount"]?.doubleValue ?? 0
        let local = policy == .corrected ? CostData.local(object.typeId, region) : nil
        var install = local.map { ($0.installPerM2 ?? 0) * areaM2 + ($0.installFixed ?? 0) }
            ?? ((entry.installPerM2 ?? 0) * areaM2 + (entry.installFixed ?? 0)) * region.buildIndex
        if policy == .corrected, object.typeId == "solar-array" {
            install = Statistics.peakKilowatts(of: object) * CostData.solarPerKilowatt(region, onRoof: object.isRoofMounted)
        }
        // Walls to the passive-house standard put five to fifteen per cent on
        // a house. Thin ones are what stands already: nobody may build them.
        if insulation == .thick, ObjectLibrary.houseTypeIDs.contains(object.typeId) { install *= 1.1 }
        return (
            prices?.each[object.typeId]?.usd ?? install,
            ((entry.annualPerM2 ?? 0) * areaM2 + (entry.annualFixed ?? 0) + (entry.annualPerAnimal ?? 0) * animalCount) * region.maintenanceIndex
        )
    }

    static func price(of path: PathEntity, region: CostRegion) -> (install: Double, annual: Double) {
        let cost = CostData.pathCostPerM2[path.surfaceType] ?? CostData.pathCostPerM2[.gravel]!, areaM2 = polylineLength(path.points) * path.widthM
        return (cost.install * areaM2 * region.buildIndex, cost.annual * areaM2 * region.maintenanceIndex)
    }

    static func price(of fence: Fence, region: CostRegion, policy: Constraints.SeparationPolicy = .corrected) -> (install: Double, annual: Double) {
        let cost = fence.style?.costPerM ?? CostData.fenceCostPerM[fence.fenceType] ?? CostData.fenceCostPerM[.garden]!
        guard let first = fence.points.first else { return (0, 0) }
        let lengthM = policy == .corrected ? fence.lengthM : polylineLength(fence.points + [first])
        return (cost.install * lengthM * region.buildIndex, cost.annual * lengthM * region.maintenanceIndex)
    }

    public static func estimate(objects: [PlanObject], paths: [PathEntity], fences: [Fence], services: [ServiceLine] = [], totalAreaM2: Double, region: CostRegion, existing: Set<String> = [], prices: PriceBook? = nil, homeHay: Double = 0, insulation: Insulation? = nil, policy: Constraints.SeparationPolicy = .corrected) -> CostEstimate {
        let landAreaM2 = totalAreaM2
        let landCostUsd = landAreaM2 * (prices?.landPerM2?.usd ?? region.landPricePerM2Usd)

        // A JavaScript Map accumulates in first-insertion order; the two
        // running sums below (construction/annual totals) read from this in
        // ZONE_CATEGORY_ORDER, not insertion order, so — unlike Analytics —
        // no tie to the object array's order survives into the output here.
        var byCategory: [ZoneCategory: (install: Double, annual: Double)] = [:]
        func add(_ category: ZoneCategory, install: Double, annual: Double) {
            var entry = byCategory[category] ?? (0, 0)
            entry.install += install
            entry.annual += annual
            byCategory[category] = entry
        }

        for object in objects {
            // What already stands isn't a new expense. The frozen app reads
            // that off `locked`, which the user also sets to pin something in
            // place — and pinning the house took it off the bill.
            // It is kept up like the rest, though.
            if policy == .frozen, object.locked { continue }
            guard let category = object.category.zoneCategory, let price = price(of: object, region: region, prices: prices, insulation: insulation, policy: policy) else { continue }
            add(category, install: policy == .corrected && existing.contains(object.id) ? 0 : price.install, annual: price.annual)
        }

        // Animals are priced with all their hay bought.
        if homeHay > 0 { add(.animal, install: 0, annual: -homeHay * CostData.hayPerKilogram * region.maintenanceIndex) }

        var pathInstall = 0.0, pathAnnual = 0.0
        for path in paths {
            let cost = price(of: path, region: region)
            pathInstall += cost.install
            pathAnnual += cost.annual
        }

        var fenceInstall = 0.0, fenceAnnual = 0.0
        for fence in fences {
            let cost = price(of: fence, region: region, policy: policy)
            fenceInstall += cost.install
            fenceAnnual += cost.annual
        }
        if pathInstall > 0, let own = prices?.each[Stages.pathsKey]?.usd { pathInstall = own }
        if fenceInstall > 0, let own = prices?.each[Stages.fenceKey]?.usd { fenceInstall = own }

        var rows: [CostRow] = ZONE_CATEGORY_ORDER.compactMap { category -> CostRow? in
            guard let entry = byCategory[category] else { return nil }
            return CostRow(label: CategoryStyles.label[category]!, category: category, special: nil, installUsd: entry.install, annualUsd: entry.annual)
        }
        if pathInstall > 0 || pathAnnual > 0 {
            rows.append(CostRow(label: "Paths", category: nil, special: .paths, installUsd: pathInstall, annualUsd: pathAnnual))
        }
        if fenceInstall > 0 || fenceAnnual > 0 {
            rows.append(CostRow(label: "Fencing", category: nil, special: .fencing, installUsd: fenceInstall, annualUsd: fenceAnnual))
        }

        if !services.isEmpty {
            rows.append(CostRow(label: "Pipes & cables", category: nil, special: .services, installUsd: prices?.each[Stages.servicesKey]?.usd ?? install(services, region: region), annualUsd: 0))
        }

        let constructionTotalUsd = rows.reduce(0.0) { $0 + $1.installUsd }
        let annualMaintenanceTotalUsd = rows.reduce(0.0) { $0 + $1.annualUsd }

        return CostEstimate(
            region: region,
            landAreaM2: landAreaM2,
            landCostUsd: landCostUsd,
            rows: rows,
            constructionTotalUsd: constructionTotalUsd,
            annualMaintenanceTotalUsd: annualMaintenanceTotalUsd,
            totalUpfrontUsd: landCostUsd + constructionTotalUsd
        )
    }
}

/// The category display label `Costs` borrows from
/// `src/domain/categories.ts`'s `CATEGORY_STYLES[category].label` — the rest
/// of that table (colours) is a view concern with no engine role.
enum CategoryStyles {
    static let label: [ZoneCategory: String] = [
        .residential: "Residential", .access: "Access & Paths", .foodAnnual: "Annual Crops",
        .foodPerennial: "Orchard & Berries", .greenhouse: "Greenhouse", .animal: "Animals",
        .utility: "Utilities", .water: "Water", .energy: "Energy", .storage: "Storage",
        .leisure: "Leisure", .futureExpansion: "Future Expansion",
    ]
}
