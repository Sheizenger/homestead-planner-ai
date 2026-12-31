//
//  ContentView.swift
//  Homestead
//
//  What you want on the left, the place itself in the middle, what it adds up
//  to on the right.
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

struct ContentView: View {
    @Bindable var workspace: Workspace
    @State private var renaming: Variant.ID?
    @State private var newName = ""
    @State private var showsHistory = false
    @Environment(\.openWindow) private var openWindow
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID
    @AppStorage("currency") private var currency = CostChoice.currency
    @AppStorage("showsSidebar") private var showsSidebar = true

    private var model: ProjectModel { workspace.model }

    /// Everything the 3D view depends on, so that it is redrawn when one of
    /// them changes and not otherwise.
    private struct Shown: Equatable {
        var plot: Plot
        var variant: Variant?
        var surroundings: UUID?
        /// Of a plan shown part way through being built, what stands.
        var standing: Set<String>?
    }

    var body: some View {
        columns
            .toolbar { toolbar }
            .navigationTitle(model.document.name)
            .navigationSubtitle(subtitle)
            .onChange(of: Shown(plot: model.document.plot, variant: workspace.variant, surroundings: model.document.surroundings?.id, standing: workspace.standing), initial: true) { _, now in
                workspace.scene.show(now.variant.map { viewerPlan(plot: now.plot, variant: $0, standing: now.standing) })
            }
            .onChange(of: warnedIDs, initial: true) { _, ids in workspace.scene.warn(ids) }
            .onAppear {
                let isDemo = UserDefaults.standard.bool(forKey: "demo")
                if isDemo ? UserDefaults.standard.bool(forKey: "news") : Release.hasNews(isNewcomer: !workspace.store.hadPlans) { openWindow(id: WhatsNewView.id) }
            }
            .sheet(item: $workspace.landGround) { LandSheet(workspace: workspace, ground: $0) }
            .sheet(isPresented: $workspace.comparesPlans) { ComparisonSheet(workspace: workspace) }
            .alert(L("Name of the homestead"), isPresented: $workspace.isRenamingDocument) {
                TextField(L("Name"), text: $newName)
                Button(L("Rename")) { workspace.renameDocument(to: newName) }
                Button(L("Cancel"), role: .cancel) {}
            }
            .onChange(of: workspace.isRenamingDocument) { if workspace.isRenamingDocument { newName = model.document.name } }
            .alert(L("Rename plan"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField(L("Name"), text: $newName)
                Button(L("Rename")) { if let renaming { workspace.rename(renaming, to: newName) } }
                Button(L("Cancel"), role: .cancel) {}
            }
    }

    /// Side by side, and no wider together than the smallest screen a Mac has:
    /// a split view asked for more than that hides the figures without a word.
    private var columns: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                SidebarView(workspace: workspace).frame(width: 310)
                Divider()
            }
            stage.frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            // Nothing to add up yet, and the start screen can use the room.
            if workspace.showsInspector, workspace.variant != nil {
                Divider()
                InspectorView(workspace: workspace).frame(width: 320)
            }
        }
        .frame(minHeight: 520)
    }

    private var subtitle: String {
        let area = Format.acreage(Polygon.area(model.document.plot.boundary))
        guard model.document.frame != nil, let place = model.document.plot.site?.name, !place.isEmpty else { return area }
        return place + " · " + area
    }

    private var warnedIDs: [String] {
        guard let variant = workspace.variant else { return [] }
        let warnings = model.warnings(for: variant.id)
        if let id = workspace.selectedWarningID, let warning = warnings.first(where: { $0.id == id }) { return warning.objectIds }
        return Array(Set(warnings.filter { $0.severity == .critical }.flatMap(\.objectIds))).sorted()
    }

    private func viewerPlan(plot: Plot, variant: Variant, standing: Set<String>?) -> ViewerPlan {
        var plan = ViewerPlan(plot: plot, variant: variant, surroundings: model.document.surroundings, standing: standing)
        for index in plan.objects.indices { plan.objects[index].label = L(plan.objects[index].label) }
        for index in plan.zones.indices { plan.zones[index].label = L(plan.zones[index].label) }
        for index in plan.services.indices {
            plan.services[index].label = L(plan.services[index].label)
            plan.services[index].from = L(plan.services[index].from)
            plan.services[index].to = L(plan.services[index].to)
        }
        return plan
    }

    // MARK: - The middle

    private var stage: some View {
        ZStack {
            SceneView(controller: workspace.scene)
                .opacity(workspace.variant == nil ? 0 : 1)
            if workspace.variant == nil {
                StartView(workspace: workspace)
                    .transition(.opacity)
            }
            if let failure = workspace.scene.failure {
                ContentUnavailableView(L("No 3D view"), systemImage: "cube.transparent", description: Text(failure))
                    .background(.background)
            }
        }
        .animation(.easeOut(duration: 0.3), value: workspace.variant == nil)
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if let trouble = workspace.store.trouble, workspace.variant != nil { troubleBanner(trouble) }
                if let variant = workspace.variant, model.isStale(variant.id) { staleBanner }
                if workspace.variant != nil, workspace.shownStage != nil { StageBar(workspace: workspace) }
            }
            .padding(.top, 14)
            // Clear of the compass and the tools, on however narrow a view.
            .padding(.horizontal, 66)
        }
        .overlay(alignment: .bottom) {
            if let notice = workspace.notice {
                Label(notice.text, systemImage: notice.symbol)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.regularMaterial, in: .rect(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 70)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if workspace.isGenerating {
                ProgressView(L("Laying out the plan…"))
                    .padding(22)
                    .background(.regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
    }

    private func troubleBanner(_ trouble: PlanStore.Trouble) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            switch trouble {
            case .noPlace: Text(L("There is nowhere to keep your plans. Save this one to a file, or it will be lost."))
            case .notWritten(let reason): Text(L("The plan isn’t being kept: %@", reason))
            }
            Button(L("Save As…")) { workspace.savePlan(asking: true) }.controlSize(.small)
        }
        .font(.callout)
        .padding(.leading, 14).padding(.trailing, 7).padding(.vertical, 6)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .padding(.horizontal, 20)
    }

    private var staleBanner: some View {
        HStack(spacing: 10) {
            Text(L("You’ve changed what you want since this plan was made."))
            Button(L("New plan")) { workspace.generate() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .font(.callout)
        .padding(.leading, 14).padding(.trailing, 7).padding(.vertical, 6)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { showsSidebar.toggle() } label: { Label(L("Wishes"), systemImage: "sidebar.leading") }
                .help(L("Show or hide what you want on the plot"))
        }
        if let current = workspace.variant {
            ToolbarItem(placement: .navigation) {
                Menu {
                    ForEach(model.document.variants) { variant in
                        Button { workspace.show(variant.id) } label: {
                            if variant.id == current.id {
                                Label(workspace.title(of: variant), systemImage: "checkmark")
                            } else {
                                Text(workspace.title(of: variant))
                            }
                        }
                    }
                    Divider()
                    Button(L("Compare plans…")) { workspace.comparesPlans = true }
                    Button(L("Rename…")) { newName = workspace.title(of: current); renaming = current.id }
                    Button(L("Delete this plan"), role: .destructive) { workspace.deleteVariant(current.id) }
                } label: {
                    Label(workspace.title(of: current), systemImage: current.mode.symbol).labelStyle(.titleAndIcon)
                }
                .help(L("Plans made so far"))
            }
        }
        ToolbarItemGroup {
            Button { workspace.store.undo() } label: { Label(L("Undo"), systemImage: "arrow.uturn.backward") }
                .help(L("Undo")).disabled(!workspace.store.canUndo)
            Button { workspace.store.redo() } label: { Label(L("Redo"), systemImage: "arrow.uturn.forward") }
                .help(L("Redo")).disabled(!workspace.store.canRedo)
            Button { showsHistory = true } label: { Label(L("History"), systemImage: "clock.arrow.circlepath") }
                .help(L("What was done, and back to any of it")).disabled(!workspace.store.canUndo && !workspace.store.canRedo)
                .popover(isPresented: $showsHistory, arrowEdge: .bottom) { HistoryView(store: workspace.store) }
        }
        ToolbarItem {
            Button { workspace.showsPalette = true } label: { Label(L("Add"), systemImage: "plus") }
                .help(L("Add something to the plan"))
                .accessibilityIdentifier("add")
                .disabled(workspace.variant == nil)
                .popover(isPresented: $workspace.showsPalette, arrowEdge: .bottom) { PaletteView(workspace: workspace) }
        }
        ToolbarItem {
            Button { workspace.scene.toggleUnderground() } label: { Label(L("Under the ground"), systemImage: "square.split.bottomrightquarter") }
                .help(L("Pipes and cables under the ground"))
                .disabled(workspace.variant == nil)
        }
        ToolbarItem {
            Menu {
                Button(L("Picture…")) { workspace.exportPicture() }
                Button(L("Report with figures…")) {
                    workspace.exportReport(region: CostChoice.region(costRegion), currency: CurrencyCode(rawValue: currency) ?? .usd)
                }
                Button(L("3D page for any browser…")) { workspace.exportPage(region: CostChoice.region(costRegion), currency: CurrencyCode(rawValue: currency) ?? .usd) }
                Button(L("Spreadsheet of figures…")) { workspace.exportSpreadsheet(region: CostChoice.region(costRegion), currency: CurrencyCode(rawValue: currency) ?? .usd) }
                Button(L("Drawing for CAD (DXF)…")) { workspace.exportDrawing() }
                Button(L("The year for a calendar…")) { workspace.exportCalendar(region: CostChoice.region(costRegion)) }
            } label: {
                Label(L("Export"), systemImage: "square.and.arrow.up")
            }
            .help(L("Export"))
            .disabled(workspace.variant == nil || workspace.isExporting)
        }
        ToolbarItem {
            Button { workspace.showsInspector.toggle() } label: { Label(L("Figures"), systemImage: "sidebar.trailing") }
                .help(L("Show or hide the figures"))
                .disabled(workspace.variant == nil)
        }
    }
}
