//
//  Plans.swift
//  Homestead
//
//  Plans seen small: the ones kept from before, and those made for this plot
//  side by side.
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

/// A plan from above, no bigger than it needs to be told from another.
struct PlanThumbnail: View {
    let plot: Plot
    let variant: Variant

    var body: some View {
        Canvas { context, size in
            guard let box = plot.bounds, box.width > 0, box.height > 0 else { return }
            let scale = min((size.width - 12) / box.width, (size.height - 12) / box.height)
            func at(_ p: Point) -> CGPoint {
                CGPoint(x: size.width / 2 + (p.x - box.midX) * scale, y: size.height / 2 + (p.y - box.midY) * scale)
            }
            func shape(_ points: [Point], closed: Bool = true) -> SwiftUI.Path {
                SwiftUI.Path { path in
                    path.addLines(points.map(at))
                    if closed { path.closeSubpath() }
                }
            }
            let ground = shape(plot.boundary)
            context.fill(ground, with: .color(Color(hex: 0x9cbf73)))
            var inside = context
            inside.clip(to: ground)
            if let water = WaterfrontModel.shoreline(of: plot), water.count > 2 { inside.fill(shape(water), with: .color(Color(hex: 0x5ba3cf))) }
            for path in variant.paths where path.points.count > 1 {
                inside.stroke(shape(path.points, closed: false), with: .color(Color(hex: 0xe2d5bd)), style: StrokeStyle(lineWidth: max(1, path.widthM * scale), lineCap: .round, lineJoin: .round))
            }
            for object in variant.objects where !object.isRoofMounted {
                let outline = object.typeId == "house-l" ? LShape.footprint(of: object.transform) : object.transform.corners
                inside.fill(shape(outline), with: .color(Self.colour(of: object)))
            }
            context.stroke(ground, with: .color(Color(hex: 0x6f5a3e)), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    private static func colour(of object: PlanObject) -> Color {
        if ObjectLibrary.houseTypeIDs.contains(object.typeId) { return Color(hex: 0xb5533c) }
        if Livestock.pastures.contains(object.typeId) { return Color(hex: 0xb8c46a) }
        switch object.category {
        case .foodAnnual: return Color(hex: 0x7a5a3c)
        case .foodPerennial: return Color(hex: 0x4f8a45)
        case .greenhouse: return Color(hex: 0xd6ebf0)
        case .water: return Color(hex: 0x5ba3cf)
        case .energy: return Color(hex: 0x3d4f73)
        case .leisure: return object.typeId == "pool" ? Color(hex: 0x49b6d9) : Color(hex: 0xc99a62)
        case .animal: return Color(hex: 0x9a5b34)
        default: return Color(hex: 0x8d8478)
        }
    }
}

/// The plans kept here, on the start screen.
struct KeptPlans: View {
    nonisolated struct Contents: Sendable {
        var entries: [PlanLibrary.Entry] = []
        var deleted: [PlanLibrary.Entry] = []
        var unreadable: [URL] = []
        var isEmpty: Bool { entries.isEmpty && deleted.isEmpty && unreadable.isEmpty }
    }

    let workspace: Workspace
    @Binding var contents: Contents
    @State private var showsAll = false
    @State private var showsDeleted = false

    private static let few = 6
    private static let columns = [GridItem(.adaptive(minimum: 170), spacing: 12)]

    var body: some View {
        let entries = contents.entries
        VStack(alignment: .leading, spacing: 10) {
            if !entries.isEmpty {
                HStack {
                    Text(L("Your plans")).font(.headline)
                    Spacer()
                    if entries.count > Self.few { Button(showsAll ? L("Fewer") : L("All (%lld)", entries.count)) { showsAll.toggle() }.buttonStyle(.link) }
                }
                LazyVGrid(columns: Self.columns, spacing: 12) {
                    ForEach(showsAll ? entries : Array(entries.prefix(Self.few))) { entry in
                        Button { workspace.open(entry.id) } label: { card(entry) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(L("Open")) { workspace.open(entry.id) }
                                Button(L("Delete"), role: .destructive) { workspace.forget(entry); again() }
                            }
                    }
                }
            }
            if !contents.unreadable.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Label(L("Plans here that can’t be read: %lld. They are left as they are; a newer version may have made them.", contents.unreadable.count), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(contents.unreadable) }.buttonStyle(.link)
                }
                .font(.callout)
            }
            if !contents.deleted.isEmpty {
                Button { showsDeleted.toggle() } label: {
                    Label(L("Recently deleted (%lld)", contents.deleted.count), systemImage: showsDeleted ? "chevron.down" : "chevron.right")
                }
                .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
                if showsDeleted {
                    LazyVGrid(columns: Self.columns, spacing: 12) {
                        ForEach(contents.deleted) { entry in
                            Button { workspace.putBack(entry); again() } label: {
                                card(entry).opacity(0.6).overlay(alignment: .topTrailing) {
                                    Label(L("Put back"), systemImage: "arrow.uturn.backward").font(.caption).padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(.regularMaterial, in: .capsule).padding(14)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func again() {
        guard let library = workspace.store.library else { return }
        Task { contents = await Self.read(library) }
    }

    nonisolated static func read(_ library: PlanLibrary) async -> Contents {
        await Task.detached(priority: .userInitiated) {
            library.repair()
            return Contents(entries: library.entries(), deleted: library.deleted(), unreadable: library.unreadable())
        }.value
    }

    private func card(_ entry: PlanLibrary.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PlanThumbnail(plot: entry.plot, variant: entry.variant)
                .frame(height: 108)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 8))
            Text(entry.name).font(.headline).lineLimit(1).padding(.top, 2)
            Text(Format.acreage(Polygon.area(entry.plot.boundary)) + " · " + entry.changed.formatted(.relative(presentation: .named)))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(10)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator) }
        .contentShape(.rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// How the plan on screen was before, each to go back to.
struct VersionsSheet: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var versions: [Seen]?

    nonisolated private struct Seen: Identifiable, Sendable {
        let version: PlanLibrary.Version
        let plot: Plot
        let variant: Variant
        var id: URL { version.id }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Earlier versions")).font(.title2).fontWeight(.semibold)
                    Text(L("How this plan was after each sitting. Going back is a step you can undo.")).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(18)
            Divider()
            if let versions, !versions.isEmpty {
                List(versions) { seen in
                    HStack(spacing: 14) {
                        PlanThumbnail(plot: seen.plot, variant: seen.variant).frame(width: 110, height: 78).background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(seen.version.date, format: .dateTime.day().month(.wide).hour().minute()).font(.headline)
                            Text(L("%@ objects", Format.number(Double(seen.variant.objects.count))) + " · " + Format.acreage(Polygon.area(seen.plot.boundary))).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("Take this version")) { workspace.goBack(to: seen.version); dismiss() }
                    }
                    .padding(.vertical, 4)
                }
            } else if versions != nil {
                ContentUnavailableView(L("No earlier versions yet"), systemImage: "clock.arrow.circlepath", description: Text(L("One is put by whenever you come back to a plan after a break, and every hour while you work.")))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 620, height: 520)
        .task {
            let kept = workspace.store.earlierVersions, library = workspace.store.library
            versions = await Task.detached(priority: .userInitiated) {
                kept.compactMap { version in
                    guard let document = library?.document(version), let variant = document.variants.first(where: { $0.id == document.activeVariantID }) ?? document.variants.first else { return nil }
                    return Seen(version: version, plot: document.plot, variant: variant)
                }
            }.value
        }
    }
}

/// The plans for this plot next to each other, drawn and in figures, with the
/// best of each figure marked.
struct ComparisonSheet: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID
    @AppStorage("currency") private var currencyCode = CostChoice.currency

    private var model: ProjectModel { workspace.model }

    /// One figure across the plans.
    private struct Line: Identifiable {
        let title: String
        let values: [String]
        /// Which of them is best, where one can be said to be.
        let best: Set<Int>
        var id: String { title }
    }

    var body: some View {
        let variants = model.document.variants
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Plans compared")).font(.title2).fontWeight(.semibold)
                    Text(L("The best of each figure is marked.")).foregroundStyle(.secondary)
                }
                Spacer()
                if workspace.isGenerating { ProgressView().controlSize(.small) }
                Button(L("Add a plan for every aim")) { Task { await workspace.compareAims() } }
                    .disabled(workspace.isGenerating || hasEveryAim(variants))
                    .help(L("Biggest harvest, least work, balanced and safety first, for the same wishes"))
                Button(L("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(18)
            Divider()
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 9) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        ForEach(variants) { header($0) }
                    }
                    ForEach(lines(variants)) { line in
                        Divider().gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            Text(line.title).foregroundStyle(.secondary)
                            ForEach(Array(line.values.enumerated()), id: \.offset) { index, value in
                                HStack(spacing: 5) {
                                    Text(value).monospacedDigit().fontWeight(line.best.contains(index) ? .semibold : .regular)
                                    if line.best.contains(index) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityLabel(L("the best")) }
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .frame(minWidth: 860, idealWidth: 980, minHeight: 480, idealHeight: 620)
    }

    private func hasEveryAim(_ variants: [Variant]) -> Bool {
        PlanningMode.allCases.allSatisfy { mode in variants.contains { $0.mode == mode && !model.isStale($0.id) } }
    }

    private func header(_ variant: Variant) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PlanThumbnail(plot: model.document.plot, variant: variant)
                .frame(width: 156, height: 116)
                .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 10))
            Label(workspace.title(of: variant), systemImage: variant.mode.symbol).font(.headline).lineLimit(1)
            Button(variant.id == workspace.variant?.id ? L("On screen now") : L("Take this one")) {
                workspace.show(variant.id)
                dismiss()
            }
            .disabled(variant.id == workspace.variant?.id)
        }
        .frame(width: 156, alignment: .leading)
    }

    private func lines(_ variants: [Variant]) -> [Line] {
        let region = CostChoice.region(costRegion), currency = CurrencyCode(rawValue: currencyCode) ?? .usd
        let figures = variants.compactMap { model.statistics(for: $0.id, region: region) }
        let costs = variants.compactMap { model.costEstimate(for: $0.id, region: region) }
        let bills = variants.compactMap { model.utilities(for: $0.id, region: region) }
        let returns = variants.compactMap { model.returns(for: $0.id, region: region) }
        guard figures.count == variants.count, returns.count == variants.count, costs.count == variants.count, bills.count == variants.count else { return [] }

        /// The best only where they differ by enough to be seen.
        func line(_ title: String, _ amounts: [Double], isMoreBetter: Bool?, _ text: (Double) -> String) -> Line {
            let written = amounts.map(text)
            var best: Set<Int> = []
            if let isMoreBetter, Set(written).count > 1, let top = isMoreBetter ? amounts.max() : amounts.min(), let index = amounts.firstIndex(of: top) {
                best = Set(written.indices.filter { written[$0] == written[index] })
            }
            return Line(title: title, values: written, best: best)
        }
        return [
            line(L("Food for the year"), figures.map(\.food.coverage), isMoreBetter: true) { Format.percent($0) },
            line(L("Work in a week"), figures.map(\.labour.hoursPerWeek), isMoreBetter: false) { L("%@ h", Format.number($0)) },
            line(L("To build"), costs.map(\.constructionTotalUsd), isMoreBetter: false) { Format.money($0, in: currency) },
            line(L("To keep, a year"), costs.map(\.annualMaintenanceTotalUsd), isMoreBetter: false) { Format.money($0, in: currency) },
            line(L("Bills, a year"), bills.map(\.billUsd), isMoreBetter: false) { Format.money($0, in: currency) },
            line(L("Gives back, less its upkeep"), returns.map(\.netUsd), isMoreBetter: true) { Format.money($0, in: currency) },
            line(L("Own power"), figures.map(\.energy.independence), isMoreBetter: true) { Format.percent($0) },
            line(L("Beds, fields and trees"), figures.map(\.land.growing), isMoreBetter: nil) { Format.area($0) },
            line(L("Open ground"), figures.map(\.land.open), isMoreBetter: nil) { Format.area($0) },
            line(L("Issues to look at"), variants.map { Double(model.warnings(for: $0.id).filter { $0.severity != .info }.count) }, isMoreBetter: false) { Format.number($0) },
        ]
    }
}
