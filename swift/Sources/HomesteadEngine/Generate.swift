import Foundation

/// The top-level assembly, ported from `src/engine/generate.ts`. Takes a
/// plot and a brief rather than a full `Project` — identity (a variant's id,
/// its undo history) belongs to the document layer, not to this pure
/// function; see AGENTS.md.
public enum Generate {
    private static let strategyLabels: [PlanningMode: String] = [
        .minimumMaintenance: "Compact & Efficient",
        .productionMax: "Production-Maximizing",
        .beautyBalanced: "Beauty-Balanced",
        .safetyFirst: "Safety-First",
    ]

    /// What a freshly generated plan of this kind is called.
    public static func label(for mode: PlanningMode) -> String { strategyLabels[mode]! }

    /// How much is wrong with a plan. Lower is better; a missing pool outweighs
    /// any number of things standing a little close together.
    public static func faults(in layout: Layout) -> Int {
        layout.warnings.reduce(0) { sum, warning in
            switch warning.severity {
            case .critical: return sum + 100
            case .caution: return sum + 10
            case .info: return sum + (warning.objectIds.isEmpty ? 0 : 1)
            }
        }
    }

    /// The best of several. Placement is greedy, so where the house happened
    /// to land decides whether the last few things fit; trying a handful of
    /// starts is cheaper than being cleverer about one. Ties go to the
    /// earliest, so the same seeds always give the same plan.
    public static func best(of layouts: [Layout]) -> Layout? {
        layouts.enumerated().min { a, b in
            let l = faults(in: a.element), r = faults(in: b.element)
            return l != r ? l < r : a.offset < b.offset
        }?.element
    }

    /// `measurement` defaults to the corrected `.footprints` reading of every
    /// separation and setback rule. The golden fixtures pass `.centers` to pin
    /// the frozen web app's behaviour — see `Constraints.SeparationPolicy`.
    public static func variant(
        plot: Plot,
        brief: Brief,
        mode: PlanningMode,
        seed: Int,
        policy: Constraints.SeparationPolicy = .corrected
    ) -> Layout {
        let region = plot.regulatoryRegion ?? .generic
        let extraction = TextParser.parse(brief.freeText)
        let mergedInputs = TextParser.merge(brief.structuredInputs, with: extraction)
        let program = Sizing.buildProgram(mergedInputs, mode: mode)
        var placed = Placement.placeObjects(plot: plot, program: program, mode: mode, seed: seed, region: region, policy: policy)
        if policy == .corrected, !placed.unplaced.isEmpty {
            // Keeping every distance spreads things out. On a small plot that
            // can cost something its place, and leaving out the gazebo is a
            // worse answer than standing it a little near the hens.
            let closer = Placement.placeObjects(plot: plot, program: program, mode: mode, seed: seed, region: region, policy: policy, keepsEveryRule: false)
            if closer.unplaced.count < placed.unplaced.count { placed = closer }
        }
        let paths = PathsAndFences.synthesizePaths(objects: placed.objects, plot: plot, policy: policy)
        let fences = PathsAndFences.synthesizeFences(objects: placed.objects, plot: plot, policy: policy)
        let zones = FutureExpansionZone.build(plot: plot, objects: placed.objects, mode: mode, policy: policy)
        let analytics = Analytics.compute(objects: placed.objects, zones: zones, plot: plot, policy: policy)
        var warnings = Warnings.compute(
            objects: placed.objects,
            fences: fences,
            analytics: analytics,
            plot: plot,
            householdSize: mergedInputs.householdSize,
            climateZone: mergedInputs.climateZone,
            crops: mergedInputs.crops,
            region: region,
            policy: policy
        )

        // `unshift`, once per unplaced item in array order: each prepend
        // pushes the *previous* prepends one step further back, so after all
        // of them the item unshifted *last* sits at the very front — i.e.
        // inserting at index 0 in `unplaced`'s own order (not reversed)
        // reproduces the sequence of prepends exactly. The random id suffix
        // TypeScript appends (a fresh uuid, not seeded) is dropped rather
        // than reproduced: it carries no information, and the golden
        // fixtures were normalized to omit it for exactly that reason.
        for item in placed.unplaced {
            warnings.insert(policy == .corrected ? Warnings.unplaced(item.typeId, on: plot) :
                Warning(
                    id: "warn-unplaced-\(item.typeId)",
                    severity: .critical,
                    message: "Could not fit \"\(item.typeId.replacingOccurrences(of: "-", with: " "))\" anywhere on the plot without violating hard constraints or overlapping existing zones. Consider a larger plot or a smaller program.",
                    messageKey: "warning.unplaced",
                    messageParams: ["itemType": .string(item.typeId)],
                    ruleId: "capacity-overflow",
                    objectIds: []
                ),
                at: 0
            )
        }

        return Layout(
            strategyLabel: strategyLabels[mode]!,
            mode: mode,
            seed: seed,
            zones: zones,
            objects: placed.objects,
            paths: paths,
            fences: fences,
            utilityNodes: UtilityConnections.computeNodes(placed.objects),
            analytics: analytics,
            warnings: warnings
        )
    }
}
