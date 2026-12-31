import Foundation

/// Rough planning guideline for a self-sufficient homestead (living space +
/// garden + some animals) — not a legal minimum, just a sanity check so a
/// large household isn't planned onto a plot that can't realistically fit
/// its program. Real sanitary-minimum norms (~15 m²/person) are for urban
/// housing and don't apply here.
public let RECOMMENDED_M2_PER_PERSON = 250

private let cropClimateNotes: [(crop: String, questionableZones: Set<ClimateZone>, severity: WarningSeverity, message: String)] = [
    ("vineyard", [.cold], .caution, "Grapevines usually need a longer, warmer growing season than a cold climate zone provides — consider cold-hardy cultivars or a greenhouse."),
    ("grain", [.arid], .info, "Grain in an arid zone will likely need irrigation to reach reasonable yields."),
    ("orchard", [.arid], .caution, "Most fruit trees need more consistent moisture than an arid climate provides without irrigation."),
    ("berries", [.arid, .subtropical], .caution, "Most berry brambles prefer cooler, moister conditions than this climate zone typically offers."),
    ("potato", [.subtropical, .arid], .info, "Potatoes generally yield better in cooler climates — expect lower yields or a need for irrigation here."),
]

/// Ported from `src/engine/warnings.ts`. Every warning-producing pass below
/// appends to a single array in the same order the original does — the final
/// sort is by severity only, and ties (routine, since most warnings are
/// `caution`) fall back to that insertion order. Swift's `sort` isn't stable,
/// so the sort carries an explicit index tie-break; get the insertion order
/// wrong anywhere upstream and this file's fixture comparisons fail even
/// though every individual warning it produces is individually correct.
public enum Warnings {
    public static func hydroFeasibilityWarnings(plot: Plot, objects: [PlanObject]) -> [Warning] {
        guard let turbine = objects.first(where: { $0.typeId == "micro-hydro" }), !WaterfrontModel.isHydroFeasible(plot) else { return [] }
        return [
            Warning(
                id: "warn-hydro-infeasible",
                severity: .caution,
                message: "The configured waterfront doesn't have enough flow speed or elevation drop for a micro-hydro turbine to generate meaningful power — consider a stronger site or reconsidering this feature.",
                messageKey: "warning.hydroInfeasible",
                ruleId: "hydro-infeasible",
                objectIds: [turbine.id]
            ),
        ]
    }

    public static func drainageWarnings(plot: Plot, objects: [PlanObject]) -> [Warning] {
        guard let elevation = plot.elevation, elevation.dropM > 0 else { return [] }
        guard let house = objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }),
              let septic = objects.first(where: { $0.typeId == "septic" })
        else { return [] }
        let houseElevation = ElevationModel.elevation(on: plot, at: house.transform.center)
        let septicElevation = ElevationModel.elevation(on: plot, at: septic.transform.center)
        guard septicElevation > houseElevation + 0.05 else { return [] }
        let drop = NumberFormatting.toFixed(septicElevation - houseElevation, 1)
        return [
            Warning(
                id: "warn-septic-uphill",
                severity: .caution,
                message: "The septic system sits about \(drop) m uphill of the house on the configured slope — waste won't drain there by gravity and would need a lift pump.",
                messageKey: "warning.septicUphill",
                messageParams: ["drop": .string(drop)],
                ruleId: "septic-uphill",
                objectIds: [house.id, septic.id]
            ),
        ]
    }

    public static func householdAreaWarning(totalAreaM2: Double, householdSize: Int, policy: Constraints.SeparationPolicy = .corrected) -> Warning? {
        let recommended = householdSize * RECOMMENDED_M2_PER_PERSON
        guard totalAreaM2 < Double(recommended) else { return nil }
        let shortfall = Int((Double(recommended) - totalAreaM2).rounded(.up))
        // Nearly every garden plot is too small to live off, and hardly anybody
        // means to: worth knowing, and not a fault of the plan.
        let severity: WarningSeverity = policy == .corrected ? .info : totalAreaM2 < Double(recommended) * 0.6 ? .critical : .caution
        let recommendedText = NumberFormatting.usGrouped(recommended)
        let shortfallText = NumberFormatting.usGrouped(shortfall)
        return Warning(
            id: "warn-household-area-norm",
            severity: severity,
            message: "For \(householdSize) resident\(householdSize == 1 ? "" : "s"), a self-sufficient homestead typically needs around \(recommendedText) m² (~\(RECOMMENDED_M2_PER_PERSON) m²/person); this plot is short by about \(shortfallText) m². Consider a larger plot or a smaller household program.",
            messageKey: "warning.householdArea",
            messageParams: [
                "household": .number(Double(householdSize)),
                "recommended": .string(recommendedText),
                "perPerson": .number(Double(RECOMMENDED_M2_PER_PERSON)),
                "shortfall": .string(shortfallText),
            ],
            ruleId: "household-area-norm",
            objectIds: []
        )
    }

    public static func climateCropWarnings(climateZone: ClimateZone, crops: [String]) -> [Warning] {
        var warnings: [Warning] = []
        let cropSet = Set(crops)
        for note in cropClimateNotes {
            guard cropSet.contains(note.crop), note.questionableZones.contains(climateZone) else { continue }
            let capitalized = note.crop.prefix(1).uppercased() + note.crop.dropFirst()
            warnings.append(Warning(
                id: "warn-climate-\(note.crop)",
                severity: note.severity,
                message: "\(capitalized) in a \(climateZone.rawValue) climate: \(note.message)",
                messageKey: "warning.climateCropFit",
                messageParams: ["crop": .string(note.crop), "zone": .string(climateZone.rawValue)],
                ruleId: "climate-crop-fit",
                objectIds: []
            ))
        }
        return warnings
    }

    /// What is planted here and will hardly bear, by the warmth of the place
    /// itself: Murmansk and Novosibirsk have one climate and not one orchard.
    static func ripeningWarnings(plot: Plot, objects: [PlanObject]) -> [Warning] {
        let warmth = Year.warmth(of: plot)
        return ["vineyard", "orchard-trees", "grain-field"].compactMap { type in
            let planted = objects.filter { $0.typeId == type }, share = Weather.ripens(type, warmth)
            guard !planted.isEmpty, share < 0.55 else { return nil }
            let name = ObjectLibrary[type]?.label ?? type
            return Warning(
                id: "warn-ripening-\(type)", severity: .caution,
                message: share < 0.1 ? "\(name): it will not ripen here." : "\(name): it seldom ripens here, count on about \(Int((share * 100).rounded()))% of a crop.",
                messageKey: "warning.ripening",
                messageParams: ["itemType": .string(type), "percent": .number((share * 20).rounded() * 5)],
                ruleId: "climate-crop-fit", objectIds: planted.map(\.id)
            )
        }
    }

    /// What wants the sun and stands behind something tall.
    static func shadeWarnings(plot: Plot, objects: [PlanObject]) -> [Warning] {
        let sun = Shade.Sun(plot)
        return objects.compactMap { object in
            let share = Shade.share(on: object, among: objects, sun: sun)
            guard share > 0.3 else { return nil }
            let percent = (share * 20).rounded() * 5
            return Warning(
                id: "warn-shade-\(object.id)", severity: share > 0.6 ? .caution : .info,
                message: "\(ObjectLibrary[object.typeId]?.label ?? object.typeId): about \(Int(percent))% of it is in shadow at noon in spring and autumn.",
                messageKey: "warning.shade", messageParams: ["itemType": .string(object.typeId), "percent": .number(percent)],
                ruleId: "shade", objectIds: [object.id]
            )
        }
    }

    /// What soaks into the ground goes downhill, and so does the way to a well.
    static func wellWarnings(plot: Plot, objects: [PlanObject]) -> [Warning] {
        guard let elevation = plot.elevation, elevation.dropM > 0, let well = objects.first(where: { $0.typeId == "well" }) else { return [] }
        let low = ElevationModel.elevation(on: plot, at: well.transform.center)
        return objects.compactMap { object in
            guard Self.soaking.contains(object.typeId), Constraints.separation(object.transform, well.transform, .corrected) < 30 else { return nil }
            let above = ElevationModel.elevation(on: plot, at: object.transform.center) - low
            guard above > 0.3 else { return nil }
            let drop = NumberFormatting.toFixed(above, 1)
            return Warning(
                id: "warn-above-well-\(object.id)", severity: object.typeId == "septic" ? .caution : .info,
                message: "\(ObjectLibrary[object.typeId]?.label ?? object.typeId) is \(drop) m uphill of the well and near it: what soaks in there runs towards the water you drink.",
                messageKey: "warning.aboveWell", messageParams: ["itemType": .string(object.typeId), "drop": .string(drop)],
                ruleId: "above-well", objectIds: [object.id, well.id]
            )
        }
    }
    static let soaking: Set<String> = ["septic", "compost", "goat-paddock", "cow-pasture", "goat-shelter", "poultry-coop", "pigsty", "cow-byre", "rabbit-hutches"]

    /// Something the brief asked for that is not on the plan, and the real
    /// reason: a dock is not missing because the plot is small.
    public static func unplaced(_ typeId: String, on plot: Plot) -> Warning {
        let label = ObjectLibrary[typeId]?.label ?? typeId
        let dry = Placement.waterLovingTypes.contains(typeId) && plot.waterfront == nil
        return Warning(
            id: "warn-unplaced-\(typeId)",
            // Every plan has these if there is room, and nobody asked by name.
            severity: ["patio", "shed", "compost"].contains(typeId) ? .info : .critical,
            message: dry
                ? "\(label) needs a waterfront, and this plot has none. Set one under Plot, or leave it out."
                : "\(label) didn’t fit: there is no spot left that keeps the required distances. Try a larger plot, or ask for less.",
            messageKey: dry ? "warning.unplacedDry" : "warning.unplaced",
            messageParams: ["itemType": .string(typeId)],
            ruleId: "capacity-overflow",
            objectIds: []
        )
    }

    public static func compute(
        objects: [PlanObject],
        fences: [Fence],
        analytics: AnalyticsSnapshot,
        plot: Plot,
        householdSize: Int,
        climateZone: ClimateZone,
        crops: [String],
        region: RegulatoryRegion = .generic,
        paths: [PathEntity] = [],
        policy: Constraints.SeparationPolicy = .corrected
    ) -> [Warning] {
        var warnings: [Warning] = []

        if let household = householdAreaWarning(totalAreaM2: analytics.totalAreaM2, householdSize: householdSize, policy: policy) {
            warnings.append(household)
        }
        warnings.append(contentsOf: climateCropWarnings(climateZone: climateZone, crops: crops).filter { policy == .frozen || $0.id != "warn-climate-vineyard" })
        if policy == .corrected {
            warnings += ripeningWarnings(plot: plot, objects: objects) + shadeWarnings(plot: plot, objects: objects) + wellWarnings(plot: plot, objects: objects)
        }
        warnings.append(contentsOf: hydroFeasibilityWarnings(plot: plot, objects: objects))
        warnings.append(contentsOf: drainageWarnings(plot: plot, objects: objects))

        // subjectTypes/relatedTypes can be the same list (e.g. "any two
        // outbuildings"), which would otherwise match a pair in both
        // directions and report it twice — dedupe on the unordered pair
        // regardless of which side matched "subject" vs "related".
        var reportedPairs = Set<String>()

        for constraint in Constraints.all(for: region, policy: policy) {
            for subject in objects {
                guard let subjectEntry = ObjectLibrary[subject.typeId],
                      Constraints.matches(subjectEntry, constraint.subjectTypes)
                else { continue }
                // Of what it should be near, the nearest is what it is near.
                var candidates = objects
                if policy == .corrected, constraint.kind == .adjacency {
                    candidates = objects.filter { other in
                        other.id != subject.id && ObjectLibrary[other.typeId].map { Constraints.matches($0, constraint.relatedTypes) } == true
                    }.min { Constraints.separation(subject.transform, $0.transform, policy) < Constraints.separation(subject.transform, $1.transform, policy) }.map { [$0] } ?? []
                }
                for related in candidates {
                    guard related.id != subject.id else { continue }
                    guard let relatedEntry = ObjectLibrary[related.typeId],
                          Constraints.matches(relatedEntry, constraint.relatedTypes)
                    else { continue }
                    // Roof-mounted equipment isn't a ground-level obstacle —
                    // skip ground clearance/separation checks (adjacency,
                    // e.g. cable-run distance, still applies).
                    if (constraint.kind == .separation || constraint.kind == .safety),
                       subject.metadata["roofMounted"]?.boolValue == true || related.metadata["roofMounted"]?.boolValue == true {
                        continue
                    }
                    let pairKey = "\(constraint.id):\([subject.id, related.id].sorted().joined(separator: "|"))"
                    guard !reportedPairs.contains(pairKey) else { continue }
                    let d = Constraints.separation(subject.transform, related.transform, policy)
                    if (constraint.kind == .separation || constraint.kind == .safety),
                       let minDistance = constraint.minDistance, d < minDistance {
                        reportedPairs.insert(pairKey)
                        warnings.append(Warning(
                            id: "warn-\(constraint.id)-\(subject.id)-\(related.id)",
                            severity: constraint.severity,
                            message: "\(subject.label) and \(related.label): \(constraint.message)",
                            messageKey: "warning.pair",
                            messageParams: ["ruleId": .string(constraint.id), "subjectType": .string(subject.typeId), "relatedType": .string(related.typeId)],
                            ruleId: constraint.id,
                            objectIds: [subject.id, related.id],
                            suggestedFix: SuggestedFix(label: "Move apart", action: "increase-separation")
                        ))
                    }
                    if constraint.kind == .adjacency, let maxDistance = constraint.maxDistance, d > maxDistance {
                        reportedPairs.insert(pairKey)
                        warnings.append(Warning(
                            id: "warn-\(constraint.id)-\(subject.id)-\(related.id)",
                            severity: constraint.severity,
                            message: "\(subject.label) and \(related.label): \(constraint.message)",
                            messageKey: "warning.pair",
                            messageParams: ["ruleId": .string(constraint.id), "subjectType": .string(subject.typeId), "relatedType": .string(related.typeId)],
                            ruleId: constraint.id,
                            objectIds: [subject.id, related.id],
                            suggestedFix: SuggestedFix(label: "Move closer", action: "decrease-separation")
                        ))
                    }
                }
            }
        }

        for object in objects {
            guard PathsAndFences.needsFence(object.typeId, policy: policy) else { continue }
            let hasFence = fences.contains { $0.id == "fence-\(object.id)" }
            if !hasFence {
                warnings.append(Warning(
                    id: "warn-unfenced-\(object.id)",
                    severity: .caution,
                    message: "\(object.label) normally requires containment fencing but none is present.",
                    messageKey: "warning.containmentRequired",
                    messageParams: ["subjectType": .string(object.typeId)],
                    ruleId: "containment-required",
                    objectIds: [object.id]
                ))
            }
        }

        for object in objects {
            guard let entry = ObjectLibrary[object.typeId] else { continue }
            for setback in Constraints.boundarySetbacks(for: region) {
                guard Constraints.applies(setback, to: entry, policy) else { continue }
                guard let d = Constraints.clearance(object.transform, for: setback, on: plot, policy) else { continue }
                if d < setback.minDistanceM {
                    warnings.append(Warning(
                        id: "warn-\(setback.id)-\(object.id)",
                        severity: setback.severity,
                        message: "\(object.label) \(setback.message)",
                        messageKey: "warning.single",
                        messageParams: ["ruleId": .string(setback.id), "subjectType": .string(object.typeId)],
                        ruleId: setback.id,
                        objectIds: [object.id],
                        suggestedFix: SuggestedFix(label: "Move away from boundary", action: "increase-separation")
                    ))
                }
            }
        }

        for i in objects.indices {
            for j in (i + 1)..<objects.count {
                let a = objects[i]
                let b = objects[j]
                if a.metadata["roofMounted"]?.boolValue == true || b.metadata["roofMounted"]?.boolValue == true { continue }
                // The boxes first, being cheap, and then the things themselves.
                if a.transform.aabb.overlaps(b.transform.aabb), Polygon.clearance(a.transform.corners, b.transform.corners) <= 0 {
                    warnings.append(Warning(
                        id: "warn-overlap-\(a.id)-\(b.id)",
                        severity: .critical,
                        message: "\(a.label) and \(b.label) overlap on the plan.",
                        messageKey: "warning.overlap",
                        messageParams: ["subjectType": .string(a.typeId), "relatedType": .string(b.typeId)],
                        ruleId: "object-overlap",
                        objectIds: [a.id, b.id],
                        suggestedFix: SuggestedFix(label: "Move apart", action: "increase-separation")
                    ))
                }
            }
        }

        if analytics.allocatedAreaM2 > analytics.totalAreaM2 {
            let overPercent = Int(jsRound((analytics.allocatedAreaM2 - analytics.totalAreaM2) / analytics.totalAreaM2 * 100))
            warnings.append(Warning(
                id: "warn-overallocated",
                severity: .critical,
                message: "Plan exceeds the available plot area by \(overPercent)%. Reduce zone sizes or the plot's program.",
                messageKey: "warning.overallocated",
                messageParams: ["percent": .number(Double(overPercent))],
                ruleId: "capacity-overflow",
                objectIds: []
            ))
        } else if analytics.allocatedAreaM2 > analytics.totalAreaM2 * 0.9 {
            warnings.append(Warning(
                id: "warn-near-capacity",
                severity: .caution,
                message: "Plan uses over 90% of the plot, leaving little room for adjustment or future changes.",
                messageKey: "warning.nearCapacity",
                ruleId: "capacity-near-limit",
                objectIds: []
            ))
        }

        if let most = Constraints.builtShare(for: region), analytics.totalAreaM2 > 0 {
            let built = objects.filter { ObjectLibrary.roofed.contains($0.typeId) }.reduce(0) { $0 + $1.transform.width * $1.transform.height }
            let percent = (built / analytics.totalAreaM2 * 100).rounded()
            if percent > most * 100 {
                warnings.append(Warning(
                    id: "warn-built-share",
                    severity: .caution,
                    message: "Buildings take up \(Int(percent))% of the plot. SP 53.13330 advises no more than \(Int(most * 100))%.",
                    messageKey: "warning.builtShare",
                    messageParams: ["percent": .number(percent), "most": .number(most * 100)],
                    ruleId: "built-share",
                    objectIds: []
                ))
            }
        }

        if let most = Constraints.hardShare(for: region), analytics.totalAreaM2 > 0 {
            let covered = objects.filter { ObjectLibrary.roofed.contains($0.typeId) || $0.typeId == "patio" }.reduce(0) { $0 + $1.transform.width * $1.transform.height }
            let paved = paths.filter { $0.surfaceType == .paved }.reduce(0) { $0 + Materials.polylineLength($1.points) * $1.widthM }
            let percent = ((covered + paved) / analytics.totalAreaM2 * 100).rounded()
            if percent > most * 100 {
                warnings.append(Warning(
                    id: "warn-hard-share",
                    severity: .caution,
                    message: "Buildings and paving together take up \(Int(percent))% of the plot. SP 53.13330 advises no more than \(Int(most * 100))%.",
                    messageKey: "warning.hardShare",
                    messageParams: ["percent": .number(percent), "most": .number(most * 100)],
                    ruleId: "hard-share",
                    objectIds: []
                ))
            }
        }

        let severityRank: [WarningSeverity: Int] = [.critical: 0, .caution: 1, .info: 2]
        return warnings.enumerated()
            .sorted { lhs, rhs in
                let l = severityRank[lhs.element.severity]!
                let r = severityRank[rhs.element.severity]!
                if l != r { return l < r }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}
