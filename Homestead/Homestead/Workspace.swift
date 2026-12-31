//
//  Workspace.swift
//  Homestead
//
//  What the window is doing: which object is selected, which panel is open,
//  and every action a button, a menu or the 3D view can ask for. Views and
//  menus call these; nothing else changes the plan.
//

import SwiftUI
import AppKit
import Accessibility
import UniformTypeIdentifiers
import HomesteadEngine
import HomesteadCore

@Observable
final class Workspace {
    enum Panel: String, CaseIterable, Identifiable {
        case overview, issues, utilities, costs
        var id: String { rawValue }
    }

    struct Notice: Equatable {
        var text: String
        var symbol = "info.circle"
        let id = UUID()
    }

    let store: PlanStore
    let scene = SceneController()

    var selectedObjectID: String? {
        didSet {
            guard selectedObjectID != oldValue else { return }
            // What is not built yet cannot be pointed at.
            if let id = selectedObjectID, let standing, !standing.contains(id) { shownStage = nil }
            scene.select(selectedObjectID)
        }
    }
    var selectedWarningID: String?
    /// What is being written on the start screen, for either of its buttons.
    var words = ""
    /// The list of how this plan was before is open.
    var showsVersions = false
    var mode: PlanningMode = .beautyBalanced
    var panel: Panel = .overview
    var showsInspector = true
    var showsPalette = false
    var comparesPlans = false
    var isRenamingDocument = false
    /// How far along building the plan is shown. All of it, when there is none.
    var shownStage: BuildStage.Kind? {
        didSet { if let id = selectedObjectID, let standing, !standing.contains(id) { selectedObjectID = nil } }
    }
    /// The sheet a plot is chosen in, when it is open.
    var landGround: LandEditor.Ground?
    private(set) var isGenerating = false
    @ObservationIgnored private var work: Task<Void, Never>?
    private(set) var isExporting = false
    private(set) var notice: Notice?

    var model: ProjectModel { store.model }
    var variant: Variant? { model.activeVariant }
    /// Of a plan shown part way through being built, what stands.
    var standing: Set<String>? {
        guard let shownStage, let variant else { return nil }
        return model.standing(after: shownStage, in: variant.id)
    }
    var selectedObject: PlanObject? { variant?.objects.first { $0.id == selectedObjectID } }

    init() {
        let isDemo = UserDefaults.standard.bool(forKey: "demo")
        store = isDemo ? PlanStore(example: Self.exampleLibrary(), starting: Self.blank()) : PlanStore(keptIn: Self.place(), starting: Self.blank())
        scene.onSelect = { [weak self] id in self?.selectedObjectID = id; self?.selectedWarningID = nil }
        scene.onMove = { [weak self] id, point in self?.move(id, to: point) }
        scene.onResize = { [weak self] id, middle, size in self?.pull(id, to: size, at: middle) }
        scene.onDrop = { [weak self] type, point in self?.add(type, at: point) }
        scene.onKey = { [weak self] key in self?.press(key) }
        // Quitting does not always come with a change of phase.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak store = self.store] _ in
            MainActor.assumeIsolated { _ = store?.writeDraft() }
        }
        if store.isRepaired { Task { say(L("The last plan could not be read. This is how it was a little earlier."), symbol: "exclamationmark.triangle") } }
        if isDemo {
            let name = UserDefaults.standard.string(forKey: "template") ?? ""
            if name != "none" { start(from: PlanTemplate(rawValue: name) ?? .riverside) }
            if let stage = BuildStage.Kind(rawValue: UserDefaults.standard.integer(forKey: "stage")) {
                Task {
                    while isGenerating || variant == nil { try? await Task.sleep(for: .seconds(0.2)) }
                    shownStage = stage
                }
            }
            if UserDefaults.standard.bool(forKey: "compare") { Task { await compareAims() } }
            if let panel = UserDefaults.standard.string(forKey: "panel").flatMap(Panel.init) { self.panel = panel }
            if let ground = UserDefaults.standard.string(forKey: "sheet").flatMap(LandEditor.Ground.init) { landGround = ground }
            if UserDefaults.standard.bool(forKey: "underground") { scene.showUnderground() }
            if let place = UserDefaults.standard.string(forKey: "place") { settle(at: place) }
            if UserDefaults.standard.bool(forKey: "report") { Task { await tellReport() } }
            let seconds = UserDefaults.standard.integer(forKey: "look")
            if seconds > 0 { Task { await tellWhatIsSeen(after: seconds) } }
        }
    }

    private static func blank() -> PlanDocument { supposing(.blank(name: L("My homestead"), widthM: 60, heightM: 45)) }

    /// With the climate and the rules of where this computer most likely is.
    /// A demonstration has to look the same everywhere, and says where it is.
    private static func supposing(_ document: PlanDocument) -> PlanDocument {
        let zone = UserDefaults.standard.bool(forKey: "demo") ? UserDefaults.standard.string(forKey: "zone") ?? "" : TimeZone.current.identifier
        let model = ProjectModel(document: document)
        model.suppose(Place.likely(timeZone: zone))
        return model.document
    }

    /// The town whose winters, rules and prices to go by.
    func choose(_ town: Place) {
        store.edit(L("Change the place")) { model.updateSite(town.site, climate: town.climate, rules: town.rules) }
        usePrices(of: town.country)
    }

    private static func place() -> PlanStore.Shelf? {
        (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            .map { PlanStore.Shelf(folder: $0, defaults: .standard) }
    }

    /// A few plans to show on the start screen of a demonstration.
    private static func exampleLibrary() -> PlanLibrary? {
        guard UserDefaults.standard.string(forKey: "template") == "none" else { return nil }
        let library = PlanLibrary(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Example-\(ProcessInfo.processInfo.processIdentifier)"))
        for template in PlanTemplate.allCases {
            let model = ProjectModel(document: template.document(named: L(template.title)))
            model.setActiveVariant(model.generateVariant(mode: template.mode, seed: template.seed))
            try? library?.save(model.document)
        }
        return library
    }

    /// Writes the report on the standard output and quits, for a look at it
    /// where nobody can click a save panel.
    private func tellReport() async {
        while isGenerating || variant == nil { try? await Task.sleep(for: .seconds(0.3)) }
        guard let variant, let facts = Report.Facts(model: model, variant: variant, title: title(of: variant), region: CostChoice.region("ru-national"), currency: .rub, picture: nil),
              let data = Report.pdf(facts) else { return NSApp.terminate(nil) }
        FileHandle.standardOutput.write(Data("report \(data.base64EncodedString())\n".utf8))
        NSApp.terminate(nil)
    }

    /// Says on the standard output what the 3D view shows, for a machine whose
    /// own screen leaves it blank: the Macs that build this do.
    private func tellWhatIsSeen(after seconds: Int) async {
        try? await Task.sleep(for: .seconds(seconds))
        let seen = await scene.snapshot()?.base64EncodedString() ?? ""
        FileHandle.standardOutput.write(Data("view \(seen)\n".utf8))
    }

    func say(_ text: String, symbol: String = "info.circle") {
        let next = Notice(text: text, symbol: symbol)
        withAnimation(.snappy) { notice = next }
        AccessibilityNotification.Announcement(text).post()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(4, Double(text.count) / 14)))
            guard self?.notice == next else { return }
            withAnimation(.snappy) { self?.notice = nil }
        }
    }

    // MARK: - Plans

    /// Several starts, and the best of them: placement is greedy, so where the
    /// house lands decides whether the last few things fit.
    ///
    /// What is pinned in the plan on screen stays where it is, unless the plan
    /// is for other land.
    func generate(seeds: [Int]? = nil, onNewLand: Bool = false) {
        guard !isGenerating else { return }
        isGenerating = true
        let kept = onNewLand ? [] : model.pinned
        let plot = model.document.plot, brief = model.document.brief, mode = mode
        let seeds = seeds ?? (0..<Generate.tries(for: plot)).map { _ in Int.random(in: 0..<1_000_000) }
        work = Task {
            let layout = await Self.best(plot: plot, brief: brief, mode: mode, seeds: seeds, keeping: kept)
            guard !Task.isCancelled else { return }
            isGenerating = false
            // The plot was changed meanwhile: this one is for land that is gone.
            guard plot == model.document.plot else { return generate(onNewLand: onNewLand) }
            guard let layout else { return }
            store.edit(L("Generate plan")) {
                model.setActiveVariant(model.append(layout, plot: plot, brief: brief))
            }
            selectedObjectID = nil
            selectedWarningID = nil
            shownStage = nil
            if !kept.isEmpty { say(L("What was locked stayed where it was: %lld.", kept.count), symbol: "lock.fill") }
        }
    }

    /// Drops the plan being made: it is for wishes, land or a document that
    /// something else has just taken the place of.
    private func abandonWork() {
        work?.cancel()
        work = nil
        isGenerating = false
    }

    /// A plan for every aim there is, side by side. What is pinned stays.
    func compareAims() async {
        while isGenerating { try? await Task.sleep(for: .seconds(0.2)) }
        guard variant != nil else { return }
        isGenerating = true
        let making = Task { await makeMissingAims() }
        work = making
        await making.value
    }

    private func makeMissingAims() async {
        let kept = model.pinned, plot = model.document.plot, brief = model.document.brief
        var layouts: [HomesteadEngine.Layout] = []
        // Those there is a plan for already are not made again.
        let missing = PlanningMode.allCases.filter { mode in !model.document.variants.contains { $0.mode == mode && !model.isStale($0.id) } }
        for mode in missing {
            let seeds = (0..<Generate.tries(for: plot)).map { _ in Int.random(in: 0..<1_000_000) }
            if let layout = await Self.best(plot: plot, brief: brief, mode: mode, seeds: seeds, keeping: kept) { layouts.append(layout) }
        }
        guard !Task.isCancelled else { return }
        isGenerating = false
        guard plot == model.document.plot else { return }
        store.edit(L("Compare plans")) { for layout in layouts { model.append(layout, plot: plot, brief: brief) } }
        comparesPlans = true
    }

    private nonisolated static func best(plot: Plot, brief: Brief, mode: PlanningMode, seeds: [Int], keeping kept: [PlanObject]) async -> HomesteadEngine.Layout? {
        await withTaskGroup(of: (Int, HomesteadEngine.Layout)?.self) { group in
            for (index, seed) in seeds.enumerated() {
                group.addTask(priority: .userInitiated) {
                    Task.isCancelled ? nil : (index, Generate.variant(plot: plot, brief: brief, mode: mode, seed: seed, keeping: kept))
                }
            }
            var layouts: [(Int, HomesteadEngine.Layout)] = []
            for await result in group { if let result { layouts.append(result) } }
            return Generate.best(of: layouts.sorted { $0.0 < $1.0 }.map(\.1))
        }
    }

    func start(from template: PlanTemplate) {
        guard putAway() else { return }
        let made = template.document(named: L(template.title)), document = Self.supposing(made)
        store.replace(with: document)
        mode = template.mode
        // The seed was picked for the general rules; others ask for a search.
        generate(seeds: document.plot == made.plot ? [template.seed] : [template.seed] + (1..<Generate.tries(for: document.plot)).map { _ in Int.random(in: 0..<1_000_000) })
    }

    /// The first plan, from what was written if anything was and from the form
    /// if not.
    func begin() {
        if words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { generate() } else { start(from: words) }
    }

    func start(from description: String) {
        // A plot already chosen stays; it is what the plan is for.
        if model.document.plot.boundary == Self.blank().plot.boundary {
            guard putAway() else { return }
            // Nor is the town chosen for it forgotten.
            let plot = model.document.plot, climate = model.document.brief.structuredInputs.climateZone
            store.replace(with: Self.blank())
            if let site = plot.site { model.updateSite(site, climate: climate, rules: plot.regulatoryRegion) }
        }
        // A plan of nothing at all is no answer to words nobody understood.
        guard fillIn(from: description) else { return }
        words = ""
        generate()
    }

    /// Reads a description into the form, and says so if there was nothing in
    /// it to go on.
    @discardableResult
    func fillIn(from description: String) -> Bool {
        var reading = BriefText.Reading()
        store.edit(L("Describe")) { reading = model.fillIn(from: description, metresPerUnit: 1 / Format.lengthFactor) }
        usePrices(of: reading.land.town?.country)
        if let wanted = reading.mode { mode = wanted }
        if reading.isEmpty { say(L("Nothing in that was recognised. Name what you want: a greenhouse, goats, a sauna…"), symbol: "questionmark.circle") }
        return !reading.isEmpty
    }

    /// What was said about the plan on screen: done to it where it can be, and
    /// put in the form where it is about something else.
    /// `false` when nothing in it was understood.
    func follow(_ words: String) -> Bool {
        guard let variant else { return fillIn(from: words) }
        let read = PlanCommands.read(words)
        guard !read.commands.isEmpty else { return fillIn(from: words) }
        var outcome = PlanCommands.Outcome()
        shownStage = nil
        store.edit(L("Do as told")) {
            outcome = model.carryOut(read.commands, in: variant.id)
            if !read.rest.isEmpty {
                let reading = model.fillIn(from: read.rest, metresPerUnit: 1 / Format.lengthFactor)
                if let wanted = reading.mode { mode = wanted }
            }
        }
        func names(_ types: [String]) -> String { types.map { L(ObjectLibrary[$0]?.label ?? $0) }.formatted(.list(type: .and)) }
        let parts: [(String, [String])] = [
            (L("Added: %@."), outcome.added), (L("Taken away: %@."), outcome.removed), (L("Moved: %@."), outcome.moved), (L("Changed: %@."), outcome.changed), (L("Already on the plan: %@."), outcome.present),
            (L("No room for: %@."), outcome.noRoom), (L("Locked, so left alone: %@."), outcome.locked), (L("Not on this plan: %@."), outcome.absent),
        ]
        let told = parts.filter { !$0.1.isEmpty }.map { $0.0.replacingOccurrences(of: "%@", with: names($0.1)) }
        say(told.joined(separator: " "), symbol: outcome.didSomething ? "checkmark.circle" : "exclamationmark.triangle")
        if let type = (outcome.moved + outcome.added + outcome.changed).first, let object = model.variant(variant.id)?.objects.last(where: { $0.typeId == type }) { selectedObjectID = object.id }
        return true
    }

    /// Two plans of the same kind are told apart by number.
    func title(of variant: Variant) -> String {
        let custom = !PlanningMode.allCases.contains { Generate.label(for: $0) == variant.strategyLabel }
        if custom { return variant.strategyLabel }
        let same = model.document.variants.filter { $0.mode == variant.mode && $0.strategyLabel == variant.strategyLabel }
        guard same.count > 1, let index = same.firstIndex(where: { $0.id == variant.id }) else { return variant.mode.title }
        return "\(variant.mode.title) \(index + 1)"
    }

    func show(_ id: Variant.ID) {
        model.setActiveVariant(id)
        shownStage = nil
        selectedObjectID = nil
        selectedWarningID = nil
    }

    func deleteVariant(_ id: Variant.ID) {
        store.edit(L("Delete plan")) { model.deleteVariant(id) }
        selectedObjectID = nil
    }

    func rename(_ id: Variant.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.edit(L("Rename plan")) { model.renameVariant(id, to: trimmed) }
    }

    // MARK: - The plot

    func chooseLand(on ground: LandEditor.Ground) { landGround = ground }

    func use(_ land: LandChoice) {
        store.edit(L("Choose the plot")) { model.updateLand(land) }
        usePrices(of: land.survey.site.country)
        if !land.survey.missing.isEmpty {
            let names = land.survey.missing.map { source -> String in
                switch source {
                case .heights: return L("the hills")
                case .map: return L("the roads and houses")
                case .climate: return L("the weather")
                case .soil: return L("the soil")
                }
            }
            say(L("Some of it couldn’t be read just now: %@. Choose the plot again later to add it.", names.formatted(.list(type: .and))), symbol: "wifi.exclamationmark")
        }
        abandonWork()
        generate(onNewLand: true)
        if !land.standing.isEmpty, land.survey.missing.isEmpty {
            say(L("The map shows buildings on the plot, and they are on the plan: %lld. Select one to say what it is, or that it isn’t there.", land.standing.count), symbol: "building.2")
        }
    }

    func useDrawing(_ drawing: PlotDrawing, town: Place?) {
        guard let plan = drawing.plan() else { return }
        store.edit(L("Draw the plot")) {
            model.updateDrawing(plan.boundary, turnDeg: plan.frame.turnDeg)
            if let town { model.updateSite(town.site, climate: town.climate, rules: town.rules) }
        }
        if let town { usePrices(of: town.country) }
        abandonWork()
        generate(onNewLand: true)
    }

    /// Prices and tariffs of the country the plot is in.
    func usePrices(of country: String?) {
        guard let country else { return }
        let region = CostChoice.regionID(inCountry: country)
        guard region != "custom" else { return }
        UserDefaults.standard.set(region, forKey: "costRegion")
    }

    /// `-place "55.9, 37.1"`: straight to a plan on a real plot, for the
    /// screenshots the build takes of itself.
    private func settle(at text: String) {
        Task {
            let editor = LandEditor(ground: .map, service: .live)
            await editor.find(text)
            if let land = await editor.survey() { use(land) } else { say(L("That place couldn’t be found."), symbol: "mappin.slash") }
        }
    }

    // MARK: - Objects

    /// The keys that act on the plan mean something else to whoever is
    /// writing: ⌘⌫ takes away the line, not the house that is selected.
    private var writing: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }

    func undo() {
        if let undoing = writing?.undoManager, undoing.canUndo { undoing.undo() } else { store.undo() }
    }

    func redo() {
        if let undoing = writing?.undoManager, undoing.canRedo { undoing.redo() } else { store.redo() }
    }

    func deleteByKey() {
        if let writing { writing.deleteToBeginningOfLine(nil) } else { deleteSelected() }
    }

    private func press(_ key: String) {
        switch key {
        case "delete": deleteSelected()
        case "rotate": rotateSelected()
        case "lock": toggleLock()
        case "escape": selectedObjectID = nil
        default: break
        }
    }

    private func move(_ id: String, to point: Point) {
        guard let variant, let object = variant.objects.first(where: { $0.id == id }) else { return }
        var transform = object.transform
        transform.x = point.x
        transform.y = point.y
        store.edit(L("Move")) { model.moveObject(id, in: variant.id, to: transform) }
        // A locked or impossible move leaves the plan as it was, and the view
        // has already drawn it moved.
        if model.variant(variant.id)?.objects.first(where: { $0.id == id })?.transform != transform { scene.redraw() }
    }

    /// One of its corners was pulled in the 3D view.
    private func pull(_ id: String, to size: Size, at middle: Point) {
        guard let variant, let object = variant.objects.first(where: { $0.id == id }) else { return }
        let least = ObjectLibrary[object.typeId]?.minimumSize ?? Size(width: 1, height: 1)
        var transform = object.transform
        transform.x = middle.x; transform.y = middle.y
        transform.width = min(200, max(least.width, size.width)); transform.height = min(200, max(least.height, size.height))
        store.edit(L("Resize")) { model.resizeObject(id, in: variant.id, to: transform) }
        if model.variant(variant.id)?.objects.first(where: { $0.id == id })?.transform != transform { scene.redraw() }
    }

    /// By name and not by what is selected: a width typed for one thing takes
    /// effect on leaving the field, which clicking on another thing does.
    func resize(_ id: String, width: Double? = nil, depth: Double? = nil) {
        guard let variant, let object = variant.objects.first(where: { $0.id == id }) else { return }
        let least = ObjectLibrary[object.typeId]?.minimumSize
        var transform = object.transform
        if let width { transform.width = min(200, max(least?.width ?? 1, width)) }
        if let depth { transform.height = min(200, max(least?.height ?? 1, depth)) }
        store.edit(L("Resize")) { model.resizeObject(object.id, in: variant.id, to: transform) }
    }

    func rotateSelected() {
        guard let variant, let object = selectedObject else { return }
        if object.locked { return say(L("Unlock it first."), symbol: "lock") }
        store.edit(L("Rotate")) { model.rotateObject90(object.id, in: variant.id) }
    }

    func toggleLock() {
        guard let variant, let object = selectedObject else { return }
        store.edit(object.locked ? L("Unlock") : L("Lock")) { model.toggleLock(object.id, in: variant.id) }
    }

    func duplicateSelected() {
        guard let variant, let object = selectedObject else { return }
        var made: [String] = []
        store.edit(L("Duplicate")) { made = model.duplicateObjects([object.id], in: variant.id) }
        if let id = made.first { selectedObjectID = id }
    }

    func deleteSelected() {
        guard let variant, let object = selectedObject else { return }
        if object.locked { return say(L("Unlock it first."), symbol: "lock") }
        store.edit(L("Delete")) { _ = model.deleteObjects([object.id], in: variant.id) }
        selectedObjectID = nil
    }

    /// `point` is where it was let go; without one it goes wherever there is room.
    func add(_ typeId: String, at point: Point? = nil) {
        guard let variant else { return }
        let near = selectedObject?.transform.center
        var id: String?
        store.edit(L("Add")) {
            id = if let point { model.addObject(typeId: typeId, droppedAt: point, in: variant.id) } else { model.addObject(typeId: typeId, near: near, in: variant.id) }
        }
        guard let id else {
            let isDry = Placement.waterLovingTypes.contains(typeId) && model.document.plot.waterfront == nil
            return say(isDry ? L("That needs a waterfront. Set one under Water.") : L("There is no free ground left for that."), symbol: "exclamationmark.triangle")
        }
        showsPalette = false
        selectedObjectID = id
        scene.takeKeys()
    }

    // MARK: - What is there already

    /// An empty plan to set out what stands on the plot, before planning the
    /// rest round it.
    func setOutWhatStands() {
        store.edit(L("Set out what’s there")) {
            model.setActiveVariant(model.appendAsItStands(mode: mode, titled: L("As it is now")))
        }
        selectedObjectID = nil
        say(L("Add what already stands, put each thing where it is, and switch on “Already there”. Then make a plan round it."), symbol: "building.2")
    }

    func setExisting(_ exists: Bool) {
        guard let variant, let object = selectedObject else { return }
        store.edit(exists ? L("Already there") : L("Not there yet")) { model.setExisting(exists, object.id, in: variant.id) }
    }

    func retypeSelected(to typeId: String) {
        guard let variant, let object = selectedObject else { return }
        store.edit(L("Change what it is")) { model.retype(object.id, to: typeId, in: variant.id) }
    }

    func setStage(_ stage: BuildStage.Kind) {
        guard let variant, let object = selectedObject else { return }
        store.edit(L("Change the stage")) {
            model.setStage(stage == Stages.usual(for: object.typeId, hasGrid: model.document.plot.gridPower) ? nil : stage, of: object.id, in: variant.id)
        }
    }

    func setFloors(_ floors: Int) {
        guard let variant, let object = selectedObject else { return }
        store.edit(L("Storeys")) { model.setFloors(floors, of: object.id, in: variant.id) }
    }

    func take(_ advice: Advice) {
        store.edit(L("Take the advice")) { model.take(advice) }
        if case .heating = advice.change { return }
        abandonWork()
        generate()
    }

    // MARK: - Issues

    func look(at warning: Warning) {
        selectedWarningID = warning.id
        guard let id = warning.objectIds.first else { return }
        selectedObjectID = id
        scene.focus(id)
    }

    func fix(_ warning: Warning) {
        guard let variant else { return }
        var fix: Resolve.Fix?
        store.edit(L("Fix")) { fix = model.applyFix(for: warning, in: variant.id) }
        if let fix {
            selectedObjectID = fix.objectId
        } else {
            say(L("No small move fixes that. Try another plan, or a bigger plot."), symbol: "arrow.trianglehead.2.clockwise")
        }
    }

    // MARK: - Files

    /// Whether what is on screen may give way to something else. It may when
    /// it is kept; when it cannot be, only if its owner says so.
    private func putAway() -> Bool {
        if !store.writeDraft(), variant != nil {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = L("“%@” could not be kept", model.document.name)
            alert.informativeText = L("Save it to a file, or it will be lost.")
            alert.addButton(withTitle: L("Save As…"))
            alert.addButton(withTitle: L("Cancel"))
            alert.addButton(withTitle: L("Lose it")).hasDestructiveAction = true
            switch alert.runModal() {
            case .alertFirstButtonReturn: guard savePlan(asking: true) else { return false }
            case .alertThirdButtonReturn: break
            default: return false
            }
        }
        abandonWork()
        return true
    }

    /// Another document is on screen now.
    private func settleIn() {
        selectedObjectID = nil
        selectedWarningID = nil
        shownStage = nil
        if let variant { mode = variant.mode }
    }

    func newPlan() {
        guard putAway() else { return }
        store.replace(with: Self.blank())
        words = ""
        settleIn()
    }

    /// One of the plans kept here.
    func open(_ id: UUID) {
        guard putAway() else { return }
        guard store.open(id) else { return alert(L("Couldn’t open that plan"), "") }
        settleIn()
    }

    /// To be had back for a month, so nothing is asked.
    func forget(_ entry: PlanLibrary.Entry) {
        do {
            try store.library?.delete(entry.id)
            say(L("“%@” is deleted. It can be put back for a month.", entry.name), symbol: "trash")
        } catch { alert(L("Couldn’t delete that plan"), error.localizedDescription) }
    }

    func putBack(_ entry: PlanLibrary.Entry) {
        do { try store.library?.restore(entry.id) } catch { alert(L("Couldn’t put that plan back"), error.localizedDescription) }
    }

    func goBack(to version: PlanLibrary.Version) {
        guard store.goBack(to: version, naming: L("Go back to an earlier version")) else { return alert(L("Couldn’t open that plan"), "") }
        settleIn()
    }

    func renameDocument(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.edit(L("Rename")) { model.renameDocument(to: trimmed) }
    }

    func openPlan() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.homestead, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(file: url)
    }

    /// Chosen in the panel, or double-clicked in the Finder.
    func open(file url: URL) {
        guard url.isFileURL, putAway() else { return }
        do {
            try store.open(from: url)
            words = ""
            settleIn()
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch is PlanDocumentCodec.NewerVersion {
            alert(L("Couldn’t open that plan"), L("A newer version of Homestead made it. Update the app to open it."))
        } catch {
            alert(L("Couldn’t open that plan"), L("It is not a homestead plan, or the file is damaged."))
        }
    }

    @discardableResult
    func savePlan(asking: Bool) -> Bool {
        var destination = asking ? nil : store.fileURL
        if destination == nil { destination = chooseFile(named: model.document.name + ".homestead", type: .homestead) }
        guard let destination else { return false }
        do { try store.save(to: destination) } catch { alert(L("Couldn’t save"), error.localizedDescription); return false }
        return true
    }

    func exportPicture() {
        guard variant != nil, let url = chooseFile(named: model.document.name + ".png", type: .png) else { return }
        isExporting = true
        Task {
            defer { isExporting = false }
            guard let data = await scene.picture(width: 3_200) else { return alert(L("Couldn’t export"), L("The 3D view isn’t ready yet.")) }
            write(data, to: url)
        }
    }

    func exportReport(region: CostRegion, currency: CurrencyCode) {
        guard let variant, let url = chooseFile(named: model.document.name + ".pdf", type: .pdf) else { return }
        isExporting = true
        Task {
            defer { isExporting = false }
            let picture = await scene.picture(width: 2_000).flatMap(NSImage.init(data:))
            guard let facts = Report.Facts(model: model, variant: variant, title: title(of: variant), region: region, currency: currency, picture: picture),
                  let data = Report.pdf(facts) else { return alert(L("Couldn’t export"), "") }
            write(data, to: url)
        }
    }

    /// For a surveyor's or an architect's program.
    func exportDrawing() {
        guard let variant, let type = UTType(filenameExtension: "dxf"), let url = chooseFile(named: model.document.name + ".dxf", type: type) else { return }
        write(Data(DXF.text(plot: model.document.plot, variant: variant, label: { L($0) }).utf8), to: url)
    }

    /// To look at in any browser, for whoever has no Homestead.
    func exportPage(region: CostRegion, currency: CurrencyCode) {
        guard let variant, let shown = scene.shown, let figures = model.statistics(for: variant.id, region: region), let cost = model.costEstimate(for: variant.id, region: region),
              let viewer = Bundle.main.url(forResource: "SceneViewer", withExtension: "html").flatMap({ try? String(contentsOf: $0, encoding: .utf8) }),
              let url = chooseFile(named: model.document.name + ".html", type: .html) else { return }
        let about = PlanPage.About(title: model.document.name, facts: [
            [L("Plot"), Format.acreage(Polygon.area(model.document.plot.boundary))],
            [L("To build"), Format.money(cost.constructionTotalUsd, in: currency)],
            [L("Food"), Format.percent(figures.food.coverage)],
            [L("Work"), L("%@ h", Format.number(figures.labour.hoursPerWeek)) + " " + L("a week")],
        ], note: L("Turn it, come nearer, look under the ground. A guide, not a permit."))
        guard let page = PlanPage.html(viewer: viewer, plan: shown, options: SceneController.options(editable: false), about: about, language: Release.language) else { return alert(L("Couldn’t export"), "") }
        write(Data(page.utf8), to: url)
    }

    func exportSpreadsheet(region: CostRegion, currency: CurrencyCode) {
        guard let variant, let type = UTType(filenameExtension: "xlsx"), let url = chooseFile(named: model.document.name + ".xlsx", type: type) else { return }
        let style = PlanTables.Style(
            word: { L($0) }, length: (Format.lengthFactor, Format.lengthUnit), area: (Format.areaFactor, Format.areaUnit), currency: currency,
            fence: { MaterialNames.fence($0) }, path: { MaterialNames.path($0.group) }, months: Calendar.current.standaloneMonthSymbols
        )
        guard let data = PlanTables.spreadsheet(of: model, plan: variant.id, region: region, style: style) else { return alert(L("Couldn’t export"), "") }
        write(data, to: url)
    }

    /// When to sow, prune and mow, for the calendar on the telephone.
    func exportCalendar(region: CostRegion) {
        guard let variant, let type = UTType(filenameExtension: "ics") else { return }
        let jobs = model.jobs(for: variant.id, region: region), months = Calendar.current.monthSymbols
        guard !jobs.isEmpty else { return alert(L("Nothing to put in a calendar"), L("Nothing on this plan has a season.")) }
        guard let url = chooseFile(named: model.document.name + ".ics", type: type) else { return }
        write(Data(Calendars.file(jobs: jobs, plan: model.document.id, title: { L($0.title) }, until: { L("Until %@ %@", "\($1)", months[$0]) }).utf8), to: url)
    }

    private func write(_ data: Data, to url: URL) {
        do {
            try data.write(to: url, options: .atomic)
            say(L("Saved %@", url.lastPathComponent), symbol: "checkmark.circle")
        } catch {
            alert(L("Couldn’t save"), error.localizedDescription)
        }
    }

    private func chooseFile(named name: String, type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = name
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func alert(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }
}

extension UTType {
    /// A plan in a file of its own.
    static let homestead = UTType(exportedAs: "io.github.sheizenger.homestead.plan", conformingTo: .json)
}
