import Foundation
import Observation
import HomesteadEngine

/// The running state of one open project. Owns a `PlanDocument` and exposes
/// every mutation as a plain, undoable-by-the-caller method — see AGENTS.md
/// on why undo itself is not this class's job.
///
/// Analytics and warnings are deliberately absent as stored properties:
/// `analytics(for:)`/`warnings(for:)` recompute from the variant's current
/// `objects`/`zones` and the document's current `plot`/`brief` on every call.
/// A brief edit or an object drag can never leave them stale, because there
/// is nothing cached to go stale.
@Observable
public final class ProjectModel {
    public private(set) var document: PlanDocument

    public init(document: PlanDocument) {
        self.document = document
    }

    // MARK: - Reading

    public var activeVariant: Variant? {
        guard let id = document.activeVariantID else { return nil }
        return variant(id)
    }

    public func variant(_ id: Variant.ID) -> Variant? {
        document.variants.first { $0.id == id }
    }

    public func analytics(for variantID: Variant.ID) -> AnalyticsSnapshot? {
        guard let variant = variant(variantID) else { return nil }
        return Analytics.compute(objects: variant.objects, zones: variant.zones, plot: document.plot)
    }

    public func warnings(for variantID: Variant.ID) -> [Warning] {
        guard let variant = variant(variantID), let analytics = analytics(for: variantID) else { return [] }
        let inputs = effectiveInputs
        let present = Set(variant.objects.map(\.typeId))
        // Adding the thing by hand answers the complaint.
        let missing = (variant.unplaced ?? []).filter { !present.contains($0) }
            .map { Warnings.unplaced($0, on: document.plot) }
        return missing + Warnings.compute(
            objects: variant.objects,
            fences: variant.fences,
            analytics: analytics,
            plot: document.plot,
            householdSize: inputs.householdSize,
            climateZone: inputs.climateZone,
            crops: inputs.crops,
            region: document.plot.regulatoryRegion ?? .generic,
            paths: variant.paths
        )
    }

    /// The brief as the generator reads it: the form, plus whatever the free
    /// text adds to it.
    public var effectiveInputs: StructuredInputs {
        TextParser.merge(document.brief.structuredInputs, with: TextParser.parse(document.brief.freeText))
    }

    /// The prices of where the plot is, for whoever has not chosen others.
    public var homeRegion: CostRegion {
        let code = document.plot.site?.country?.lowercased() ?? ""
        return CostData.costRegions.first { $0.id == (code == "gb" ? "uk" : code) + "-national" } ?? CostData.region(id: "custom")
    }

    /// `region` says what the house is heated with, if nobody has.
    public func statistics(for variantID: Variant.ID, region: CostRegion? = nil) -> PlanStatistics? {
        guard let variant = variant(variantID) else { return nil }
        let inputs = effectiveInputs
        return Statistics.compute(
            objects: variant.objects, paths: variant.paths, plot: document.plot,
            household: inputs.householdSize, climate: inputs.climateZone, soil: inputs.soilType, fences: variant.fences,
            region: region ?? homeRegion, heating: inputs.heating, insulation: inputs.insulation
        )
    }

    /// The pipes and cables under a plan.
    public func services(for variantID: Variant.ID) -> [ServiceLine] {
        variant(variantID).map { Services.lines(objects: $0.objects, plot: document.plot) } ?? []
    }

    public func utilities(for variantID: Variant.ID, region: CostRegion) -> UtilityFigures? {
        guard let variant = variant(variantID), let statistics = statistics(for: variantID, region: region) else { return nil }
        return Utilities.figures(
            objects: variant.objects, plot: document.plot, services: services(for: variantID),
            statistics: statistics, household: effectiveInputs.householdSize, region: region
        )
    }

    /// The work of a year on this plan. Whether there is firewood to cut
    /// depends on what heats best at the prices of `region`.
    public func jobs(for variantID: Variant.ID, region: CostRegion? = nil) -> [Year.Job] {
        let heating = document.brief.structuredInputs.heating ?? region.flatMap { utilities(for: variantID, region: $0)?.heat?.chosen.source }
        return variant(variantID).map { Year.jobs(objects: $0.objects, plot: document.plot, heating: heating) } ?? []
    }

    public func costEstimate(for variantID: Variant.ID, region: CostRegion) -> CostEstimate? {
        guard let variant = variant(variantID), let analytics = analytics(for: variantID) else { return nil }
        return Costs.estimate(objects: variant.objects, paths: variant.paths, fences: variant.fences, services: services(for: variantID), totalAreaM2: analytics.totalAreaM2, region: region, existing: standingIDs, prices: document.prices, homeHay: statistics(for: variantID)?.food.hayEaten ?? 0, insulation: effectiveInputs.insulation)
    }

    /// What the land brings in a year, and what its own power is worth.
    public func returns(for variantID: Variant.ID, region: CostRegion) -> Returns? {
        guard let variant = variant(variantID), let figures = statistics(for: variantID, region: region), let bills = utilities(for: variantID, region: region),
              let cost = costEstimate(for: variantID, region: region) else { return nil }
        let inputs = effectiveInputs, plant = variant.objects.filter { Returns.powerPlant.contains($0.typeId) }, rest = variant.objects.filter { !Returns.powerPlant.contains($0.typeId) }
        var power: Returns.Power?
        if figures.energy.produced > 0 {
            let without = Statistics.compute(
                objects: rest, paths: variant.paths, plot: document.plot, household: inputs.householdSize, climate: inputs.climateZone, soil: inputs.soilType,
                fences: variant.fences, region: region, heating: inputs.heating, insulation: inputs.insulation
            )
            let bought = Utilities.figures(objects: rest, plot: document.plot, services: [], statistics: without, household: inputs.householdSize, region: region).electricityUsd
            let prices = plant.compactMap { object in Costs.price(of: object, region: region, prices: document.prices).map { (standingIDs.contains(object.id) ? 0 : $0.install, $0.annual) } }
            power = .init(costUsd: prices.reduce(0) { $0 + $1.0 }, savesUsd: bought - bills.electricityUsd - prices.reduce(0) { $0 + $1.1 })
        }
        return Returns(food: figures.food, cost: cost, savedUsd: bills.savedUsd, power: power, region: region)
    }

    /// What is there already, and so on no bill.
    private var standingIDs: Set<String> { Set(document.plot.existingObjects.map(\.id)) }

    /// The plan taken apart into the order it is built in.
    public func stages(for variantID: Variant.ID, region: CostRegion) -> [BuildStage] {
        guard let variant = variant(variantID) else { return [] }
        return Stages.compute(
            objects: variant.objects, paths: variant.paths, fences: variant.fences, services: services(for: variantID),
            region: region, prices: document.prices, existing: standingIDs, hasGrid: document.plot.gridPower, insulation: effectiveInputs.insulation
        )
    }

    /// What stands once a stage is done.
    public func standing(after stage: BuildStage.Kind, in variantID: Variant.ID) -> Set<String> {
        variant(variantID).map { Stages.standing(after: stage, objects: $0.objects, existing: standingIDs, hasGrid: document.plot.gridPower) } ?? []
    }

    /// `nil` puts it back where it usually goes.
    public func setStage(_ stage: BuildStage.Kind?, of objectID: String, in variantID: Variant.ID) {
        withVariant(variantID, markEdited: false) { variant in
            guard let index = variant.objects.firstIndex(where: { $0.id == objectID }) else { return }
            variant.objects[index].metadata["stage"] = stage.map { .number(Double($0.rawValue)) }
        }
    }

    /// `nil` goes back to the typical price.
    public func setPrice(_ price: Money?, for key: String) {
        var prices = document.prices ?? PriceBook()
        prices.each[key] = price
        document.prices = prices.isEmpty ? nil : prices
        touch()
    }

    public func setLandPrice(perM2 price: Money?) {
        var prices = document.prices ?? PriceBook()
        prices.landPerM2 = price
        document.prices = prices.isEmpty ? nil : prices
        touch()
    }

    /// What the tables say a thing on the plan costs, whatever its owner does.
    public func typicalPrice(for key: String, in variantID: Variant.ID, region: CostRegion) -> Double {
        guard let variant = variant(variantID) else { return 0 }
        switch key {
        case Stages.pathsKey, Stages.fenceKey, Stages.servicesKey:
            return Stages.compute(objects: variant.objects, paths: variant.paths, fences: variant.fences, services: services(for: variantID), region: region)
                .flatMap(\.items).filter { $0.key == key }.reduce(0) { $0 + $1.costUsd }
        default:
            return variant.objects.first { $0.typeId == key }.flatMap { Costs.price(of: $0, region: region, insulation: effectiveInputs.insulation) }?.install ?? 0
        }
    }

    public func setBudget(_ budget: Budget?) {
        document.budget = budget.flatMap { $0.isEmpty ? nil : $0 }
        touch()
    }

    public func materialsTakeoff(for variantID: Variant.ID) -> MaterialsTakeoff? {
        guard let variant = variant(variantID) else { return nil }
        return Materials.takeoff(objects: variant.objects, paths: variant.paths, fences: variant.fences)
    }

    /// True once the brief or the plot boundary has moved on since this
    /// variant was generated — the trigger for the "re-generate with the
    /// current brief" banner. A variant that no longer exists reads as not
    /// stale; there's nothing to prompt about.
    public func isStale(_ variantID: Variant.ID) -> Bool {
        guard let variant = variant(variantID) else { return false }
        // What keeps it warm changes the bills and not the plan.
        var brief = variant.generatedFromBrief
        brief.structuredInputs.heating = document.brief.structuredInputs.heating
        brief.structuredInputs.insulation = document.brief.structuredInputs.insulation
        if brief != document.brief { return true }
        if var plot = variant.generatedFromPlot {
            // How deep it freezes moves the pipes, and the fence only itself.
            plot.enclosure = document.plot.enclosure
            // Marking what is on the plan as already there does not date it.
            let shown = Set(variant.objects.map(\.id))
            if document.plot.existingObjects.allSatisfy({ shown.contains($0.id) }) { plot.existingObjects = document.plot.existingObjects }
            plot.site = document.plot.site; plot.frostDepthM = document.plot.frostDepthM; plot.terrain = document.plot.terrain
            return plot != document.plot
        }
        return variant.generatedFromPlotBoundary != document.plot.boundary
    }

    // MARK: - Whole-document replacement

    /// Swaps the entire document. Two callers need this and neither is an
    /// edit in its own right: opening a saved plan, and undo.
    ///
    /// Undo is snapshot-based on purpose. Inverse operations are the usual
    /// alternative, but several mutators here aren't cleanly invertible —
    /// `deleteObjects` also strips the fences and utility nodes that
    /// referenced what it removed, and `addObject` mints a fresh id, so an
    /// "undo delete" built from inverses would restore a different object
    /// than the one taken away. A document is a value type of a few hundred
    /// small structs; snapshotting it is cheap and always exact.
    public func restore(_ document: PlanDocument) {
        self.document = document
    }

    // MARK: - Brief and plot

    public func updateFreeText(_ text: String) {
        document.brief.freeText = text
        touch()
    }

    /// Fills the form in from a description in the user's own words, and says
    /// what it understood. The text is an instruction here — "a family of
    /// five" sets five — unlike at generation, where it only ever adds.
    @discardableResult
    public func fillIn(from text: String, metresPerUnit: Double = 1) -> BriefText.Reading {
        let reading = BriefText.read(text, metresPerUnit: metresPerUnit)
        updateStructuredInputs { reading.apply(to: &$0) }
        if let town = reading.land.town { updateSite(town.site, climate: town.climate, rules: town.rules) }
        // A real plot is as large as it is, and has the water it has.
        if document.frame == nil {
            if let boundary = reading.land.boundary(from: document.plot.boundary) { updatePlotBoundary(boundary) }
            if let type = reading.land.water, document.plot.waterfront?.type != type {
                var water = document.plot.waterfront ?? Waterfront(type: type, edge: .north, widthM: 10)
                water.type = type
                water.flowSpeedMps = type == .river ? water.flowSpeedMps ?? 1 : nil
                water.widthM = min(water.widthM, max(1, (mostWater(from: water.edge) * 0.4).rounded()))
                updateWaterfront(water)
            }
            // Down to the water, or to the road where there is none.
            if let slope = reading.land.slope, document.plot.elevation == nil || slope == .flat, let depth = document.plot.bounds?.height {
                let fall = (depth * (slope == .steep ? 0.15 : 0.06) * 2).rounded() / 2
                updateElevation(slope == .flat ? nil : PlotElevation(highEdge: document.plot.waterfront?.edge == .north ? .south : .north, dropM: min(40, max(0.5, fall))))
            }
        }
        if reading.fence != nil || reading.street != nil {
            var enclosure = document.plot.enclosure ?? Enclosure()
            if let fence = reading.fence { enclosure.style = fence; enclosure.street = nil }
            if let street = reading.street { enclosure.street = street }
            updateEnclosure(enclosure)
        }
        return reading
    }

    public func updateStructuredInputs(_ mutate: (inout StructuredInputs) -> Void) {
        // Generation adds what a text asks for to what the form does, so a text
        // that is already in the form would bring back whatever was unticked.
        document.brief.structuredInputs = effectiveInputs
        document.brief.freeText = ""
        let before = document.brief.structuredInputs
        mutate(&document.brief.structuredInputs)
        document.brief.structuredInputs.forget(since: before)
        // Asked once, under Site, and read in two places.
        let inputs = document.brief.structuredInputs
        document.plot.climateZone = inputs.climateZone
        document.plot.soilType = inputs.soilType
        document.plot.terrainSlope = inputs.terrainSlope
        document.plot.gridPower = inputs.gridPower
        touch()
    }

    public func updatePlotBoundary(_ boundary: [Point]) {
        document.plot.boundary = boundary
        document.plot.existingObjects.removeAll { !Polygon.contains($0.transform.center, polygon: boundary) }
        plotChanged()
    }

    public func updateWaterfront(_ waterfront: Waterfront?) {
        document.plot.waterfront = waterfront
        plotChanged()
    }

    public func updateElevation(_ elevation: PlotElevation?) {
        document.plot.elevation = elevation
        touch()
    }

    /// What the boundary is made of, and whether the front door has a gate of
    /// its own.
    public func updateEnclosure(_ enclosure: Enclosure) {
        var enclosure = enclosure
        if enclosure.street == enclosure.style { enclosure.street = nil }
        document.plot.enclosure = enclosure
        plotChanged()
    }

    /// A real plot, with everything found out about the place. The road is at
    /// the bottom of the page and the page is turned to suit, so north is
    /// wherever it comes.
    public func updateLand(_ land: LandChoice) {
        // The same land outlined afresh keeps what its owner said stands on it.
        let kept = document.frame.map { old in
            document.plot.existingObjects.compactMap { object -> ExistingObject? in
                var object = object
                let middle = land.frame.point(old.coordinate(object.transform.center))
                guard Polygon.contains(middle, polygon: land.boundary) else { return nil }
                object.transform.x = middle.x; object.transform.y = middle.y
                object.transform.rotationDeg = (object.transform.rotationDeg + land.frame.turnDeg - old.turnDeg).truncatingRemainder(dividingBy: 360)
                return object
            }
        } ?? []
        document.frame = land.frame
        document.surroundings = land.surroundings
        document.plot.boundary = land.boundary
        document.plot.existingObjects = kept.isEmpty ? land.standing : kept
        document.plot.northAngleDeg = land.frame.turnDeg
        document.plot.terrain = land.surroundings.terrain
        document.plot.elevation = land.surroundings.terrain.flatMap { ElevationModel.plane(of: $0, over: land.boundary) }
        document.plot.waterfront = land.surroundings.waterfront(of: land.boundary)
        updateSite(land.survey.site, climate: land.survey.climate, rules: land.survey.rules)
        if let soil = land.survey.soil { updateStructuredInputs { $0.soilType = soil } }
        plotChanged()
    }

    /// A plot drawn on squared paper: any shape, nowhere in particular.
    public func updateDrawing(_ boundary: [Point], turnDeg: Double) {
        forgetPlace()
        document.plot.boundary = boundary
        document.plot.existingObjects.removeAll { !Polygon.contains($0.transform.center, polygon: boundary) }
        document.plot.northAngleDeg = turnDeg
        plotChanged()
    }

    /// Back to a plot of no particular place. The town chosen for the climate
    /// stays; it is only the ground and the map that no longer fit.
    public func forgetPlace() {
        guard document.frame != nil else { return }
        document.frame = nil
        document.surroundings = nil
        document.plot.terrain = nil
        document.plot.elevation = nil
        document.plot.northAngleDeg = 0
        document.plot.site?.latitude = nil
        document.plot.site?.longitude = nil
        touch()
    }

    /// Where the plot is, with the climate and the building rules of the place.
    public func updateSite(_ site: Site?, climate: ClimateZone?, rules: RegulatoryRegion?) {
        document.plot.site = site
        document.plot.frostDepthM = nil
        if let rules { document.plot.regulatoryRegion = rules }
        if let climate { updateStructuredInputs { $0.climateZone = climate } }
        touch()
    }

    /// The same for a plot nobody has placed yet. Better the winter and the
    /// rules of the right country than those of nowhere.
    public func suppose(_ town: Place?) {
        guard document.plot.site == nil, let town else { return }
        var site = town.site
        site.isGuess = true
        updateSite(site, climate: town.climate, rules: town.rules)
    }

    /// `nil` goes back to working it out.
    public func updateFrostDepth(_ metres: Double?) {
        document.plot.frostDepthM = metres.map { min(4, max(0, $0)) }
        touch()
    }

    /// Which jurisdiction's fire/sanitary/setback figures layer on top of the
    /// baseline. Optional in the document so plans written before regions
    /// existed still decode; `nil` reads as `.generic`.
    public func updateRegulatoryRegion(_ region: RegulatoryRegion?) {
        document.plot.regulatoryRegion = region
        touch()
    }

    // MARK: - Variants

    /// Appends a freshly generated variant and leaves everything else
    /// untouched — the active variant stays active, and no existing variant
    /// is ever replaced or reset. "Generation adds" per AGENTS.md: work the
    /// user already did on another variant survives every call here,
    /// including a re-roll of the same mode.
    @discardableResult
    public func generateVariant(mode: PlanningMode, seed: Int) -> Variant.ID {
        append(Generate.variant(plot: document.plot, brief: document.brief, mode: mode, seed: seed, keeping: pinned), plot: document.plot, brief: document.brief)
    }

    /// What something that stands there really is: the map can only guess.
    public func retype(_ objectID: String, to typeId: String, in variantID: Variant.ID) {
        guard let entry = ObjectLibrary[typeId], let index = document.plot.existingObjects.firstIndex(where: { $0.id == objectID }) else { return }
        document.plot.existingObjects[index].type = typeId
        document.plot.existingObjects[index].label = entry.label
        let isHouse = ObjectLibrary.houseTypeIDs.contains(typeId), was = document.plot.existingObjects[index].metadata ?? [:]
        let metadata = isHouse ? was.filter { $0.key == "floors" } : startingMetadata(for: typeId)
        document.plot.existingObjects[index].metadata = metadata
        withVariant(variantID) { variant in
            guard let index = variant.objects.firstIndex(where: { $0.id == objectID }) else { return }
            let old = variant.objects[index]
            variant.objects[index] = PlanObject(
                id: old.id, typeId: typeId, category: entry.category, transform: old.transform, label: entry.label,
                locked: old.locked, layerId: entry.category, metadata: metadata
            )
            Self.dropLoosePanels(&variant)
        }
        refreshDerived(variantID)
        touch()
    }

    public func setFloors(_ floors: Int, of objectID: String, in variantID: Variant.ID) {
        let storeys: JSONValue? = floors > 1 ? .number(Double(floors)) : nil
        if let index = document.plot.existingObjects.firstIndex(where: { $0.id == objectID }) {
            var metadata = document.plot.existingObjects[index].metadata ?? [:]
            metadata["floors"] = storeys
            document.plot.existingObjects[index].metadata = metadata
        }
        withVariant(variantID) { variant in
            guard let index = variant.objects.firstIndex(where: { $0.id == objectID && ObjectLibrary.houseTypeIDs.contains($0.typeId) }) else { return }
            variant.objects[index].metadata["floors"] = storeys
        }
        touch()
    }

    /// A plan with nothing on it but what is there already, to put the rest of
    /// what stands on it by hand before planning round it.
    @discardableResult
    public func appendAsItStands(mode: PlanningMode, titled title: String) -> Variant.ID {
        var layout = Generate.asItStands(plot: document.plot, brief: document.brief, mode: mode)
        layout.strategyLabel = title
        return append(layout, plot: document.plot, brief: document.brief)
    }

    /// What the next plan leaves where it is: everything pinned in the plan
    /// being looked at. What already stands is the plot's own business, and
    /// so is not in here.
    public var pinned: [PlanObject] {
        let standing = Set(document.plot.existingObjects.map(\.id))
        return (activeVariant?.objects ?? []).filter { object in
            object.locked && !standing.contains(object.id) && !object.isRoofMounted && Polygon.contains(object.transform.center, polygon: document.plot.boundary)
        }
    }

    public func isExisting(_ objectID: String) -> Bool { document.plot.existingObjects.contains { $0.id == objectID } }

    /// Marks something as standing there already, or takes that back. It is
    /// then on every plan made from now on, in its place, and on no bill.
    public func setExisting(_ exists: Bool, _ objectID: String, in variantID: Variant.ID) {
        guard let object = variant(variantID)?.objects.first(where: { $0.id == objectID }), exists != isExisting(objectID) else { return }
        if exists {
            document.plot.existingObjects.append(ExistingObject(id: object.id, type: object.typeId, transform: object.transform, label: object.label, metadata: object.metadata.filter { ["floors", "animalCount", "animalType", "stage"].contains($0.key) }))
        } else {
            document.plot.existingObjects.removeAll { $0.id == objectID }
        }
        withVariant(variantID) { variant in
            if let index = variant.objects.firstIndex(where: { $0.id == objectID }) { variant.objects[index].locked = exists }
        }
        touch()
    }

    /// The second half of `generateVariant`, for a caller that ran the
    /// generator somewhere other than the main thread. `plot` and `brief` are
    /// what it was given, which by now may not be what the document holds.
    @discardableResult
    public func append(_ layout: Layout, plot: Plot, brief: Brief) -> Variant.ID {
        let variant = Variant(generated: layout, plot: plot, brief: brief)
        document.variants.append(variant)
        if document.activeVariantID == nil { document.activeVariantID = variant.id }
        touch()
        return variant.id
    }

    public func setActiveVariant(_ id: Variant.ID) {
        guard variant(id) != nil else { return }
        document.activeVariantID = id
    }

    public func renameDocument(to name: String) {
        document.name = name
        touch()
    }

    public func renameVariant(_ id: Variant.ID, to label: String) {
        withVariant(id, markEdited: false) { $0.strategyLabel = label }
    }

    public func deleteVariant(_ id: Variant.ID) {
        document.variants.removeAll { $0.id == id }
        if document.activeVariantID == id {
            document.activeVariantID = document.variants.first?.id
        }
        touch()
    }

    // MARK: - Objects

    /// Refuses on a locked object, matching `Placement`'s own locked-object
    /// handling — silently, at this layer; the UI layer is responsible for
    /// surfacing that refusal instead of it vanishing the way the web app's
    /// delete-while-locked does (see BACKLOG.md).
    public func moveObject(_ objectID: String, in variantID: Variant.ID, to transform: Transform) {
        reshape(objectID, in: variantID) { $0 = transform }
    }

    public func resizeObject(_ objectID: String, in variantID: Variant.ID, to transform: Transform) {
        reshape(objectID, in: variantID) { $0 = transform }
    }

    /// Applies the smallest move that clears `warning`, and returns what it
    /// did — `nil` when there is no small answer, so the UI can say "no
    /// automatic fix" rather than appearing to do nothing. FR-18.
    @discardableResult
    public func applyFix(for warning: Warning, in variantID: Variant.ID) -> Resolve.Fix? {
        guard let variant = variant(variantID),
              let fix = Resolve.fix(
                  for: warning,
                  objects: variant.objects,
                  plot: document.plot,
                  region: document.plot.regulatoryRegion ?? .generic
              )
        else { return nil }
        moveObject(fix.objectId, in: variantID, to: fix.transform)
        return fix
    }

    public func toggleLock(_ objectID: String, in variantID: Variant.ID) {
        withVariant(variantID) { variant in
            guard let index = variant.objects.firstIndex(where: { $0.id == objectID }) else { return }
            variant.objects[index].locked.toggle()
        }
    }

    /// Deletes every unlocked object among `objectIDs`. Returns the ids that
    /// were actually removed, so a caller can tell the user when a locked
    /// selection blocked some of it rather than staying silent.
    @discardableResult
    public func deleteObjects(_ objectIDs: Set<String>, in variantID: Variant.ID) -> Set<String> {
        var removed: Set<String> = []
        let types = Set(variant(variantID)?.objects.map(\.typeId) ?? [])
        withVariant(variantID) { variant in
            var kept: [PlanObject] = []
            kept.reserveCapacity(variant.objects.count)
            for object in variant.objects {
                if objectIDs.contains(object.id), !object.locked {
                    removed.insert(object.id)
                } else {
                    kept.append(object)
                }
            }
            variant.objects = kept
            Self.dropLoosePanels(&variant)
        }
        document.plot.existingObjects.removeAll { removed.contains($0.id) }
        if !removed.isEmpty { refreshDerived(variantID) }
        let left = Set(variant(variantID)?.objects.map(\.typeId) ?? []), gone = types.subtracting(left)
        wish(in: variantID) { inputs in
            for key in Self.wishes(for: gone) {
                inputs.crops.removeAll { $0 == key }
                inputs.infrastructure.removeAll { $0 == key }
                inputs.animals.removeAll { $0.type == key }
            }
            let unwanted = Sizing.unasked.filter { key in gone.contains(key) || key == "house" && gone.contains("house-l") && !left.contains("house") }
            if !unwanted.isEmpty { inputs.without = Set(inputs.without ?? []).union(unwanted).sorted() }
        }
        return removed
    }

    /// Panels go with the roof they are on.
    private static func dropLoosePanels(_ variant: inout Variant) {
        guard !variant.objects.contains(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }) else { return }
        variant.objects.removeAll(where: \.isRoofMounted)
    }

    /// Adds a fresh, unlocked instance of `typeId` at `transform` — the one
    /// authoring path the web app never had at all (see BACKLOG.md).
    @discardableResult
    public func addObject(typeId: String, transform: Transform, in variantID: Variant.ID) -> String? {
        guard let entry = ObjectLibrary[typeId] else { return nil }
        let id = "obj-\(typeId)-\(UUID().uuidString.prefix(8))"
        let object = PlanObject(
            id: id, typeId: typeId, category: entry.category, transform: transform,
            label: entry.label, locked: false, layerId: entry.category,
            metadata: startingMetadata(for: typeId)
        )
        withVariant(variantID) { $0.objects.append(object) }
        refreshDerived(variantID)
        let heads = Int(object.metadata["animalCount"]?.doubleValue ?? 0)
        wish(in: variantID) { inputs in
            for key in Self.wishes(for: [typeId]) {
                if Livestock.of(key) != nil {
                    if !inputs.animals.contains(where: { $0.type == key }) { inputs.animals.append(AnimalRequest(type: key, count: max(1, heads))) }
                } else if Sizing.cropVocabulary.contains(where: { $0.key == key }) {
                    if !inputs.crops.contains(key) { inputs.crops.append(key) }
                } else if !inputs.infrastructure.contains(key) {
                    inputs.infrastructure.append(key)
                }
            }
            let key = typeId == "house-l" ? "house" : typeId, without = inputs.without?.filter { $0 != key }
            inputs.without = without?.isEmpty == false ? without : nil
        }
        return id
    }

    /// Adds `typeId` at its usual size on the nearest free ground to `point`
    /// — or to the middle of the plot — keeping the required distances where
    /// anywhere does. `nil` when there is no room left at all.
    @discardableResult
    public func addObject(typeId: String, near point: Point? = nil, in variantID: Variant.ID) -> String? {
        guard let variant = variant(variantID), let entry = ObjectLibrary[typeId], let bounds = document.plot.bounds else { return nil }
        guard let spot = Placement.freeSpot(
            for: typeId, size: entry.defaultSize, near: point ?? Point(x: bounds.midX, y: bounds.midY),
            objects: variant.objects, plot: document.plot
        ) else { return nil }
        return addObject(typeId: typeId, transform: spot, in: variantID)
    }

    /// Adds `typeId` right where it was let go, if it stands on nothing there;
    /// next to that if it would.
    @discardableResult
    public func addObject(typeId: String, droppedAt point: Point, in variantID: Variant.ID) -> String? {
        guard let variant = variant(variantID), let entry = ObjectLibrary[typeId] else { return nil }
        let there = Transform(x: point.x, y: point.y, width: entry.defaultSize.width, height: entry.defaultSize.height, rotationDeg: 0)
        let water = WaterfrontModel.bounds(of: document.plot), isAfloat = Placement.waterLovingTypes.contains(typeId)
        let isWet = water.map { there.aabb.overlaps($0) } ?? false
        let isFree = Polygon.contains(there, polygon: document.plot.boundary) && isWet == isAfloat
            && !variant.objects.contains { !$0.isRoofMounted && $0.transform.aabb.overlaps(there.aabb) }
        return isFree ? addObject(typeId: typeId, transform: there, in: variantID) : addObject(typeId: typeId, near: point, in: variantID)
    }

    /// Adds up to ten more of `typeId`, as long as there is room. How many
    /// were added.
    func addObjects(_ count: Int, typeId: String, near point: Point?, in variantID: Variant.ID) -> Int {
        for done in 0..<min(10, max(0, count)) where addObject(typeId: typeId, near: point, in: variantID) == nil { return done }
        return min(10, max(0, count))
    }

    /// Keeps this many animals on `objectID`, on more ground where they need
    /// it and it is there to be had.
    public func setHeads(_ count: Int, of objectID: String, in variantID: Variant.ID) {
        guard let variant = variant(variantID), let ground = variant.objects.first(where: { $0.id == objectID }),
              let kind = Livestock.on(ground.typeId), let entry = ObjectLibrary[ground.typeId] else { return }
        let count = min(200, max(1, count)), scale = (Double(count) / Double(kind.usual)).squareRoot()
        var transform = ground.transform
        let needed = Size(width: entry.defaultSize.width * scale, height: entry.defaultSize.height * scale)
        if transform.width * transform.height < needed.width * needed.height * 0.95,
           let spot = Placement.freeSpot(for: ground.typeId, size: needed, near: transform.center, objects: variant.objects.filter { $0.id != objectID }, plot: document.plot, rotationDeg: transform.rotationDeg) {
            transform = spot
        }
        withVariant(variantID) { variant in
            guard let index = variant.objects.firstIndex(where: { $0.id == objectID }) else { return }
            variant.objects[index].metadata["animalCount"] = .number(Double(count))
            variant.objects[index].transform = transform
        }
        refreshDerived(variantID)
        wish(in: variantID) { inputs in
            inputs.animals.removeAll { $0.type == kind.key }
            inputs.animals.append(AnimalRequest(type: kind.key, count: count))
        }
    }

    /// An empty paddock is a fence round some grass. It starts with as many
    /// animals as the brief keeps, or a few.
    private func startingMetadata(for typeId: String) -> [String: JSONValue] {
        guard let kind = Livestock.on(typeId) else { return [:] }
        let asked = effectiveInputs.animals.first { $0.type == kind.key }?.count ?? 0
        return ["animalCount": .number(Double(asked > 0 ? asked : kind.usual)), "animalType": .string(kind.key)]
    }

    @discardableResult
    public func duplicateObjects(_ objectIDs: Set<String>, in variantID: Variant.ID, offset: Point = Point(x: 2, y: 2)) -> [String] {
        var newIDs: [String] = []
        // Read before the document is opened for writing, not from inside it.
        let plot = document.plot
        withVariant(variantID) { variant in
            for object in variant.objects where objectIDs.contains(object.id) {
                let newID = "obj-\(object.typeId)-\(UUID().uuidString.prefix(8))"
                var clone = object
                clone.id = newID
                clone.locked = false
                // Beside the original where there is room, rather than on it.
                let spot = Placement.freeSpot(
                    for: object.typeId, size: Size(width: object.transform.width, height: object.transform.height),
                    near: object.transform.center, objects: variant.objects, plot: plot,
                    rotationDeg: object.transform.rotationDeg
                )
                clone.transform = spot ?? {
                    var moved = object.transform
                    moved.x += offset.x
                    moved.y += offset.y
                    return moved
                }()
                clone.metadata["roofMounted"] = nil
                variant.objects.append(clone)
                newIDs.append(newID)
            }
        }
        if !newIDs.isEmpty { refreshDerived(variantID) }
        return newIDs
    }

    // MARK: - Quick-edit text commands

    public func rotateObject90(_ objectID: String, in variantID: Variant.ID) {
        reshape(objectID, in: variantID) { $0.rotationDeg = ($0.rotationDeg + 90).truncatingRemainder(dividingBy: 360) }
    }

    // MARK: - Private

    /// What a brief calls these things, going by the one each word is mostly
    /// about: a solar plant is its panels, not the shed its battery is in.
    private static func wishes(for types: Set<String>) -> [String] {
        (Sizing.cropVocabulary + Sizing.infrastructureVocabulary).filter { types.contains($0.typeIds[0]) }.map(\.key)
            + Livestock.all.filter { types.contains($0.ground) }.map(\.key)
    }

    /// Taking a pool off the plan is saying that no pool is wanted: the next
    /// plan would bring it back otherwise. The plan on screen already has it
    /// so, and is not out of date for it.
    private func wish(in variantID: Variant.ID, _ change: (inout StructuredInputs) -> Void) {
        guard variantID == document.activeVariantID else { return }
        var now = effectiveInputs
        let before = now
        change(&now)
        guard now != before else { return }
        let isCurrent = !isStale(variantID)
        document.brief.structuredInputs = now
        document.brief.freeText = ""
        if isCurrent, let index = document.variants.firstIndex(where: { $0.id == variantID }) { document.variants[index].generatedFromBrief = document.brief }
    }

    private func touch() {
        document.updatedAt = Date()
    }

    private func withVariant(_ id: Variant.ID, markEdited: Bool = true, _ mutate: (inout Variant) -> Void) {
        guard let index = document.variants.firstIndex(where: { $0.id == id }) else { return }
        mutate(&document.variants[index])
        if markEdited { document.variants[index].manuallyEdited = true }
        touch()
    }

    /// The outline or the water moved under every plan drawn on it. Their
    /// objects stay where the user has them; the fence follows the boundary.
    /// The furthest water can come into this plot from a side and leave room
    /// to live on: just over half way.
    public func mostWater(from edge: PlotEdge) -> Double {
        guard let bounds = document.plot.bounds else { return 0 }
        return ((edge == .north || edge == .south ? bounds.height : bounds.width) * 0.6).rounded(.down)
    }

    private func plotChanged() {
        if var water = document.plot.waterfront, document.plot.bounds != nil {
            water.widthM = max(1, min(water.widthM, mostWater(from: water.edge)))
            document.plot.waterfront = water
        }
        for variant in document.variants { refreshDerived(variant.id) }
        touch()
    }

    /// Paths, fences, wiring and the reserved corner all follow from where the
    /// objects are, so they are laid again whenever one of those moves.
    private func refreshDerived(_ id: Variant.ID) {
        guard let index = document.variants.firstIndex(where: { $0.id == id }) else { return }
        let variant = document.variants[index]
        let derived = Derived(objects: variant.objects, plot: document.plot, mode: variant.mode)
        document.variants[index].paths = derived.paths
        document.variants[index].fences = derived.fences
        document.variants[index].utilityNodes = derived.utilityNodes
        document.variants[index].zones = derived.zones
    }

    private func reshape(_ objectID: String, in variantID: Variant.ID, _ mutate: (inout Transform) -> Void) {
        guard let object = variant(variantID)?.objects.first(where: { $0.id == objectID }), !object.locked else { return }
        let before = object.transform
        var after = before
        mutate(&after)
        guard after != before else { return }
        withVariant(variantID) { variant in
            for index in variant.objects.indices {
                if variant.objects[index].id == objectID {
                    variant.objects[index].transform = after
                } else if ObjectLibrary.houseTypeIDs.contains(object.typeId), variant.objects[index].isRoofMounted {
                    // What is on the roof goes with the house.
                    variant.objects[index].transform = variant.objects[index].transform.carried(from: before, to: after)
                }
            }
        }
        if let index = document.plot.existingObjects.firstIndex(where: { $0.id == objectID }) { document.plot.existingObjects[index].transform = after }
        refreshDerived(variantID)
    }
}
