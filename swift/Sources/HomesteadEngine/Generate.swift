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
    /// several things standing a little close together, and so does a garden
    /// cut to a flower bed.
    public static func faults(in layout: Layout) -> Int {
        layout.warnings.reduce(Int((shortfall(in: layout) * 40).rounded())) { sum, warning in
            switch warning.severity {
            case .critical: return sum + 100
            case .caution: return sum + (Constraints.norms.contains(warning.ruleId) ? 25 : 10)
            // A shed left out is worth a mention and a better try.
            case .info: return sum + (warning.ruleId == "capacity-overflow" ? 60 : warning.objectIds.isEmpty ? 0 : 1)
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

    /// How many starts a plan is worth. On a small plot the pieces only just go
    /// together, and one try there costs next to nothing.
    public static func tries(for plot: Plot) -> Int { Polygon.area(plot.boundary) < Settling.largest ? 14 : 8 }

    /// `measurement` defaults to the corrected `.footprints` reading of every
    /// separation and setback rule. The golden fixtures pass `.centers` to pin
    /// the frozen web app's behaviour — see `Constraints.SeparationPolicy`.
    public static func variant(
        plot: Plot,
        brief: Brief,
        mode: PlanningMode,
        seed: Int,
        policy: Constraints.SeparationPolicy = .corrected,
        keeping kept: [PlanObject] = []
    ) -> Layout {
        let region = plot.regulatoryRegion ?? .generic
        let extraction = TextParser.parse(brief.freeText)
        let mergedInputs = TextParser.merge(brief.structuredInputs, with: extraction)
        // What already stands, or was pinned where it is, is not built again.
        let standing = Set(plot.existingObjects.map(\.type) + kept.map(\.typeId)), isHoused = !standing.isDisjoint(with: ObjectLibrary.houseTypeIDs)
        let asked = Sizing.buildProgram(mergedInputs, mode: mode)
        let program = policy == .frozen ? asked : Sizing.tuned(asked, for: mergedInputs, on: plot).filter {
            !(standing.contains($0.typeId) || isHoused && ObjectLibrary.houseTypeIDs.contains($0.typeId))
        }
        func layout(_ program: [Sizing.ProgramItem], _ packing: Placement.Packing, settling: Bool = false) -> Layout {
            // The land that can be built on: a river is not.
            let taken = plot.existingObjects.map(\.transform) + kept.map(\.transform)
            let ground = Polygon.area(plot.boundary) - (WaterfrontModel.bounds(of: plot).map { $0.width * $0.height } ?? 0)
                - taken.reduce(0) { $0 + $1.width * $1.height }
            let items = packing == .tight ? Sizing.fitted(program, to: ground) : program
            var placed = Placement.placeObjects(plot: plot, program: items, mode: mode, seed: seed, region: region, policy: policy, packing: packing, keeping: kept)
            if settling {
                let missing = placed.unplaced.enumerated().compactMap { index, item in
                    ObjectLibrary[item.typeId].map { entry in
                        PlanObject(
                            id: "obj-\(item.typeId)-late-\(index)", typeId: item.typeId, category: entry.category,
                            transform: Transform(x: 0, y: 0, width: item.size.width, height: item.size.height),
                            label: entry.label, layerId: entry.category, metadata: item.metadata
                        )
                    }
                }
                let settled = Settling.settle(placed.objects, missing: missing, plot: plot, region: region)
                placed.objects = settled.objects
                placed.unplaced = placed.unplaced.enumerated().filter { index, item in settled.missing.contains("obj-\(item.typeId)-late-\(index)") || ObjectLibrary[item.typeId] == nil }.map(\.element)
            }
            if policy == .corrected {
                placed.objects = noting(program, in: Placement.spread(placed.objects, program: program, plot: plot, region: region))
            }
            return assemble(placed, plot: plot, inputs: mergedInputs, mode: mode, seed: seed, region: region, policy: policy)
        }
        /// Gone over once more where that could help, and kept if it did.
        func settled(_ packing: Placement.Packing, _ program: [Sizing.ProgramItem]) -> Layout {
            let first = layout(program, packing)
            guard policy == .corrected, Polygon.area(plot.boundary) < Settling.largest, first.warnings.contains(where: { !$0.objectIds.isEmpty || $0.ruleId == "capacity-overflow" }) else { return first }
            return best(of: [first, layout(program, packing, settling: true)]) ?? first
        }
        let roomy = settled(.roomy, program)
        guard policy == .corrected, roomy.warnings.contains(where: { $0.ruleId == "capacity-overflow" }) || shortfall(in: roomy) > 0.5 else { return roomy }
        // Keeping every distance spreads things out. On a small plot that
        // costs something its place or the garden its ground, and that is a
        // worse answer than standing the gazebo a little near the hens.
        let whole = [roomy, settled(.close, program), settled(.tight, program)]
        guard let nearest = best(of: whole), nearest.warnings.contains(where: { $0.ruleId == "capacity-overflow" && $0.severity == .critical }) else { return best(of: whole) ?? roomy }
        // Something asked for has no place, and a patio nobody asked for has:
        // what comes of itself goes first, the shed last of it.
        func without(_ extras: [String]) -> [Sizing.ProgramItem]? {
            let fewer = program.filter { !extras.contains($0.typeId) || mergedInputs.infrastructure.contains($0.typeId) }
            return fewer.count < program.count ? fewer : nil
        }
        var tried = [nearest]
        for extras in [["patio", "compost"], ["patio", "compost", "shed"]] {
            guard let fewer = without(extras) else { continue }
            tried += [settled(.close, fewer), settled(.tight, fewer)]
            if let leaner = best(of: tried), !leaner.warnings.contains(where: { $0.ruleId == "capacity-overflow" && $0.severity == .critical }) { break }
        }
        return best(of: tried) ?? nearest
    }

    /// The plot with nothing on it but what is there already.
    public static func asItStands(plot: Plot, brief: Brief, mode: PlanningMode) -> Layout {
        let region = plot.regulatoryRegion ?? .generic
        let placed = Placement.placeObjects(plot: plot, program: [], mode: mode, seed: 0, region: region)
        return assemble(placed, plot: plot, inputs: TextParser.merge(brief.structuredInputs, with: TextParser.parse(brief.freeText)), mode: mode, seed: 0, region: region, policy: .corrected)
    }

    /// How many beds' worth of what was asked for there was no ground for.
    static func shortfall(in layout: Layout) -> Double {
        layout.objects.reduce(0) { sum, object in
            guard let asked = object.metadata["askedArea"]?.doubleValue, asked > 0 else { return sum }
            return sum + max(0, 1 - object.transform.width * object.transform.height / asked)
        }
    }

    /// Writes on every bed that came out smaller what was asked for.
    private static func noting(_ program: [Sizing.ProgramItem], in objects: [PlanObject]) -> [PlanObject] {
        objects.map { object in
            guard object.category == .foodAnnual || object.category == .foodPerennial,
                  let asked = program.first(where: { $0.typeId == object.typeId }).map({ $0.size.width * $0.size.height }),
                  object.transform.width * object.transform.height < asked * 0.95 else { return object }
            var object = object
            object.metadata["askedArea"] = .number(asked.rounded())
            return object
        }
    }

    private static func assemble(
        _ placed: Placement.Result, plot: Plot, inputs mergedInputs: StructuredInputs, mode: PlanningMode, seed: Int,
        region: RegulatoryRegion, policy: Constraints.SeparationPolicy
    ) -> Layout {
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
            paths: paths,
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
