//
//  HomesteadApp.swift
//  Homestead
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

@main
struct HomesteadApp: App {
    @State private var workspace = Workspace()
    @Environment(\.scenePhase) private var phase
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID
    @AppStorage("currency") private var currency = CostChoice.currency
    @AppStorage("showsSidebar") private var showsSidebar = true

    var body: some Scene {
        Window(L("Homestead"), id: "main") {
            ContentView(workspace: workspace)
                .tint(Theme.accent)
                .onOpenURL { workspace.open(file: $0) }
                .sheet(isPresented: $workspace.showsVersions) { VersionsSheet(workspace: workspace) }
        }
        .defaultSize(width: 1_440, height: 900)
        .windowToolbarStyle(.unified)
        .onChange(of: phase) { if phase != .active { workspace.store.writeDraft() } }
        .commands { commands }

        Window(L("What’s New"), id: WhatsNewView.id) { WhatsNewView() }
            .windowResizability(.contentSize)
            .restorationBehavior(.disabled)
            .defaultLaunchBehavior(.suppressed)
            .commandsRemoved()

        Window(L("Keys and Gestures"), id: GuideView.id) { GuideView() }
            .windowResizability(.contentSize)
            .restorationBehavior(.disabled)
            .defaultLaunchBehavior(.suppressed)
            .commandsRemoved()
    }

    @CommandsBuilder private var commands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(L("New Plan")) { workspace.newPlan() }.keyboardShortcut("n")
            Button(L("Open…")) { workspace.openPlan() }.keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) {
            Button(L("Save")) { workspace.savePlan(asking: false) }.keyboardShortcut("s")
            Button(L("Save As…")) { workspace.savePlan(asking: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
            Button(L("Rename Homestead…")) { workspace.isRenamingDocument = true }.disabled(workspace.variant == nil)
            Button(L("Earlier Versions…")) { workspace.showsVersions = true }.disabled(workspace.variant == nil)
            Divider()
            Button(L("Export Picture…")) { workspace.exportPicture() }.keyboardShortcut("e").disabled(workspace.variant == nil)
            Button(L("Export Report…")) {
                workspace.exportReport(region: CostChoice.region(costRegion), currency: CurrencyCode(rawValue: currency) ?? .usd)
            }
            .keyboardShortcut("p").disabled(workspace.variant == nil)
            Button(L("Export 3D Page…")) { workspace.exportPage(region: CostChoice.region(costRegion), currency: CurrencyCode(rawValue: currency) ?? .usd) }.disabled(workspace.variant == nil)
            Button(L("Export Spreadsheet…")) { workspace.exportSpreadsheet(region: CostChoice.region(costRegion), currency: CurrencyCode(rawValue: currency) ?? .usd) }.disabled(workspace.variant == nil)
            Button(L("Export Drawing (DXF)…")) { workspace.exportDrawing() }.disabled(workspace.variant == nil)
            Button(L("Export Calendar…")) { workspace.exportCalendar(region: CostChoice.region(costRegion)) }.disabled(workspace.variant == nil)
        }
        CommandGroup(replacing: .help) {
            HelpButton(title: L("Keys and Gestures"), window: GuideView.id).keyboardShortcut("/")
            HelpButton(title: L("What’s New"), window: WhatsNewView.id)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(L("Undo")) { workspace.undo() }.keyboardShortcut("z").disabled(!workspace.store.canUndo || workspace.landGround != nil)
            Button(L("Redo")) { workspace.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!workspace.store.canRedo || workspace.landGround != nil)
        }
        CommandGroup(before: .toolbar) {
            Toggle(L("Wishes"), isOn: $showsSidebar).keyboardShortcut("s", modifiers: [.command, .control])
            Toggle(L("Figures"), isOn: $workspace.showsInspector).keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
        }
        CommandMenu(L("Plan")) {
            Button(L("Generate")) { workspace.generate() }.keyboardShortcut("g").disabled(workspace.isGenerating)
            Button(L("Compare plans…")) { workspace.comparesPlans = true }.keyboardShortcut("k").disabled(workspace.variant == nil)
            Button(L("Add…")) { workspace.showsPalette = true }.keyboardShortcut("a", modifiers: [.command, .shift]).disabled(workspace.variant == nil)
            Divider()
            Group {
                Button(L("Rotate")) { workspace.rotateSelected() }.keyboardShortcut("r")
                Button(L("Duplicate")) { workspace.duplicateSelected() }.keyboardShortcut("d")
                Button(L("Lock or Unlock")) { workspace.toggleLock() }.keyboardShortcut("l")
                Button(L("Delete")) { workspace.deleteByKey() }.keyboardShortcut(.delete)
            }
            .disabled(workspace.selectedObject == nil)
            Divider()
            Button(L("Fit the plot")) { workspace.scene.fit() }.keyboardShortcut("0").disabled(workspace.variant == nil)
            Button(L("From above")) { workspace.scene.toggleTop() }.keyboardShortcut("t").disabled(workspace.variant == nil)
            Button(L("Under the ground")) { workspace.scene.toggleUnderground() }.keyboardShortcut("u").disabled(workspace.variant == nil)
            Button(L("Measure")) { workspace.scene.toggleTape() }.keyboardShortcut("m", modifiers: [.command, .option]).disabled(workspace.variant == nil)
            Divider()
            Button(L("Find a real plot…")) { workspace.chooseLand(on: .map) }.keyboardShortcut("m", modifiers: [.command, .shift])
            Button(L("Draw any shape…")) { workspace.chooseLand(on: .paper) }
        }
    }
}

private struct HelpButton: View {
    let title: String
    let window: String
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button(title) { openWindow(id: window) } }
}
