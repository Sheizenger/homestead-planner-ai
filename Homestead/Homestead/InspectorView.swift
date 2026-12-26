//
//  InspectorView.swift
//  Homestead
//
//  What the plan adds up to, and whatever is selected in it.
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

struct InspectorView: View {
    @Bindable var workspace: Workspace

    var body: some View {
        if let variant = workspace.variant {
            VStack(spacing: 0) {
                if let object = workspace.selectedObject {
                    ObjectEditor(workspace: workspace, object: object)
                        .padding(14)
                    Divider()
                }
                tabs(issues: workspace.model.warnings(for: variant.id).filter { $0.severity != .info }.count)
                ScrollView {
                    Group {
                        switch workspace.panel {
                        case .overview: OverviewPanel(workspace: workspace, variant: variant)
                        case .issues: IssuesPanel(workspace: workspace, variant: variant)
                        case .costs: CostsPanel(workspace: workspace, variant: variant)
                        case .materials: MaterialsPanel(workspace: workspace, variant: variant)
                        }
                    }
                    .padding(14)
                }
            }
        } else {
            ContentUnavailableView(L("Figures appear here"), systemImage: "chart.bar.xaxis", description: Text(L("Harvest, water, power, cost and what to watch out for.")))
        }
    }

    private func tabs(issues: Int) -> some View {
        Picker(L("Panel"), selection: $workspace.panel) {
            Text(L("Overview")).tag(Workspace.Panel.overview)
            Text(issues > 0 ? L("Issues (%lld)", issues) : L("Issues")).tag(Workspace.Panel.issues)
            Text(L("Cost")).tag(Workspace.Panel.costs)
            Text(L("Materials")).tag(Workspace.Panel.materials)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - The selected object

struct ObjectEditor: View {
    let workspace: Workspace
    let object: PlanObject

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(object.title, systemImage: ObjectSymbols.name(forType: object.typeId))
                    .font(.headline)
                Spacer()
                Button { workspace.selectedObjectID = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain)
                    .help(L("Deselect"))
            }
            HStack(spacing: 8) {
                NumberField(value: object.transform.width, unit: "×", range: least(\.width)...200, step: 0.5, digits: 1) { workspace.resizeSelected(width: $0) }
                NumberField(value: object.transform.height, unit: L("m"), range: least(\.height)...200, step: 0.5, digits: 1) { workspace.resizeSelected(depth: $0) }
            }
            .disabled(object.locked)
            HStack(spacing: 6) {
                action(L("Rotate"), "rotate.right", workspace.rotateSelected).disabled(object.locked)
                action(L("Duplicate"), "plus.square.on.square", workspace.duplicateSelected)
                action(object.locked ? L("Unlock") : L("Lock in place"), object.locked ? "lock.fill" : "lock.open", workspace.toggleLock)
                action(L("Look closer"), "viewfinder") { workspace.scene.focus(object.id) }
                Spacer()
                action(L("Delete"), "trash", workspace.deleteSelected).disabled(object.locked)
            }
            let reasons = Reasons.sentences(for: object)
            if !reasons.isEmpty {
                Text(L("Why here") + ": " + reasons.prefix(3).joined(separator: "; ") + ".")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func least(_ side: KeyPath<Size, Double>) -> Double { ObjectLibrary[object.typeId]?.minimumSize[keyPath: side] ?? 1 }

    private func action(_ title: String, _ symbol: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Image(systemName: symbol).frame(width: 20, height: 18) }
            .help(title)
            .accessibilityLabel(title)
    }
}

// MARK: - Overview

struct OverviewPanel: View {
    let workspace: Workspace
    let variant: Variant

    var body: some View {
        if let figures = workspace.model.statistics(for: variant.id) {
            VStack(alignment: .leading, spacing: 22) {
                tiles(figures)
                if workspace.model.document.variants.count > 1 { ComparisonCard(workspace: workspace) }
                Card(title: L("Land")) { LandUse(land: figures.land) }
                food(figures.food)
                energy(figures.energy)
                water(figures.water)
                work(figures.labour)
                Text(L("Planning averages for a mature garden in an ordinary year. A real one can fall a third either side."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tiles(_ figures: PlanStatistics) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
            Tile(title: L("Food"), value: Format.percent(figures.food.coverage), note: L("of a year’s calories"), symbol: "fork.knife")
            Tile(title: L("Power"), value: figures.energy.produced > 0 ? Format.percent(figures.energy.coverage) : "—",
                 note: figures.energy.produced > 0 ? L("of what it uses in a year") : L("all from the grid"), symbol: "bolt.fill")
            Tile(title: L("Work"), value: L("%@ h", Format.number(figures.labour.hoursPerWeek)), note: L("a week, over the year"), symbol: "clock")
            Tile(title: L("Water"), value: L("%@ m³", Format.rough(figures.water.demand)), note: L("a year"), symbol: "drop.fill")
        }
    }

    @ViewBuilder private func food(_ food: PlanStatistics.Food) -> some View {
        Card(title: L("Harvest"), note: food.feedKilograms > 0 ? L("The animals also eat about %@ kg of feed a year.", Format.rough(food.feedKilograms)) : nil) {
            if food.crops.isEmpty {
                Text(L("Nothing to eat grows here yet.")).foregroundStyle(.secondary)
            } else {
                Meter(share: food.coverage, caption: L("Feeds about %@ of %lld people all year", Format.number(food.coverage * Double(people), digits: 1), people))
                RankedBars(rows: food.crops.map {
                    .init(id: $0.typeId, name: L($0.label), amount: $0.kilocalories, figure: L("%@ kg", Format.rough($0.kilograms)))
                })
                Text(L("Bars compare calories.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var people: Int { workspace.model.effectiveInputs.householdSize }

    @ViewBuilder private func energy(_ energy: PlanStatistics.Energy) -> some View {
        Card(title: L("Power"), note: L("Without electric heating.")) {
            if energy.produced > 0 {
                Meter(share: energy.coverage, caption: L("Makes %@ of the %@ kWh used in a year", Format.rough(energy.produced), Format.rough(energy.used)))
                facts([
                    (L("Solar peak"), energy.peakKilowatts > 0 ? L("%@ kW", Format.number(energy.peakKilowatts, digits: 1)) : nil),
                    (L("Battery lasts"), energy.batteryDays > 0 ? L("%@ days", Format.number(energy.batteryDays, digits: 1)) : nil),
                ])
            } else {
                Text(L("Uses about %@ kWh a year, all of it from the grid.", Format.rough(energy.used))).font(.callout)
            }
        }
    }

    @ViewBuilder private func water(_ water: PlanStatistics.Water) -> some View {
        Card(title: L("Water")) {
            RankedBars(rows: water.uses.sorted { $0.amount > $1.amount }.map {
                .init(id: $0.key, name: L($0.label), amount: $0.amount, figure: L("%@ m³", Format.rough($0.amount)))
            })
            facts([
                (L("Busiest summer day"), L("%@ m³", Format.number(water.peakDay, digits: 1))),
                (water.isRoofCatchStored ? L("Rain off the roofs, stored") : L("Rain off the roofs, not stored"), L("%@ m³", Format.rough(water.roofCatch))),
            ])
        }
    }

    @ViewBuilder private func work(_ labour: PlanStatistics.Labour) -> some View {
        Card(title: L("Where the hours go")) {
            RankedBars(rows: labour.tasks.prefix(7).map {
                .init(id: $0.key, name: L($0.label), amount: $0.amount, figure: L("%@ h a year", Format.rough($0.amount)))
            })
        }
    }

    private func facts(_ rows: [(String, String?)]) -> some View {
        VStack(spacing: 5) {
            ForEach(rows.filter { $0.1 != nil }, id: \.0) { row in
                HStack { Text(row.0); Spacer(); Text(row.1 ?? "").monospacedDigit().foregroundStyle(.secondary) }.font(.callout)
            }
        }
    }
}

/// The plans side by side, so that choosing between them is not a matter of
/// remembering the last one.
struct ComparisonCard: View {
    let workspace: Workspace
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID
    @AppStorage("currency") private var currency = CostChoice.currency

    var body: some View {
        Card(title: L("Plans compared")) {
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text(L("Plan")).gridColumnAlignment(.leading)
                    Text(L("Food")); Text(L("Work")); Text(L("Cost"))
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(workspace.model.document.variants) { variant in
                    if let figures = workspace.model.statistics(for: variant.id),
                       let cost = workspace.model.costEstimate(for: variant.id, region: CostChoice.region(costRegion)) {
                        GridRow {
                            Button(workspace.title(of: variant)) { workspace.show(variant.id) }
                                .buttonStyle(.link)
                                .fontWeight(variant.id == workspace.variant?.id ? .semibold : .regular)
                                .lineLimit(1)
                            Text(Format.percent(figures.food.coverage))
                            Text(L("%@ h", Format.number(figures.labour.hoursPerWeek)))
                            Text(Format.money(cost.constructionTotalUsd, in: CurrencyCode(rawValue: currency) ?? .usd))
                        }
                        .font(.callout).monospacedDigit()
                    }
                }
            }
        }
    }
}

// MARK: - Issues

struct IssuesPanel: View {
    let workspace: Workspace
    let variant: Variant

    var body: some View {
        let warnings = workspace.model.warnings(for: variant.id)
        VStack(alignment: .leading, spacing: 10) {
            if warnings.isEmpty {
                Label(L("Nothing to worry about in this plan."), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.accent)
            }
            ForEach(warnings, id: \.id) { row($0) }
            Text(L("A guide, not a permit: check every distance against your local rules before building."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ warning: Warning) -> some View {
        let isChosen = warning.id == workspace.selectedWarningID
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: warning.severity.symbol)
                .foregroundStyle(warning.severity.colour)
                .accessibilityLabel(warning.severity.title)
            VStack(alignment: .leading, spacing: 6) {
                Text(warning.localisedMessage)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if warning.suggestedFix != nil {
                    Button(L("Fix it")) { workspace.fix(warning) }.controlSize(.small)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(isChosen ? Theme.accent.opacity(0.14) : Color.primary.opacity(0.045), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .onTapGesture { workspace.look(at: warning) }
        .help(warning.objectIds.isEmpty ? "" : L("Click to see it"))
    }
}

// MARK: - Cost

/// Where prices come from and what they are shown in, remembered between
/// plans. The first guess is the system's own region.
enum CostChoice {
    static var regionID: String {
        switch Locale.current.region?.identifier {
        case "RU": return "ru-national"
        case "US": return "us-national"
        case "DE": return "de-national"
        case "UA": return "ua-national"
        case "KZ": return "kz-national"
        case "GB": return "uk-national"
        case "FR": return "fr-national"
        case "ES": return "es-national"
        case "CA": return "ca-national"
        case "PL": return "pl-national"
        default: return "custom"
        }
    }

    static var currency: String {
        switch Locale.current.region?.identifier {
        case "RU": return CurrencyCode.rub.rawValue
        case "DE", "FR", "ES": return CurrencyCode.eur.rawValue
        default: return CurrencyCode.usd.rawValue
        }
    }

    static func region(_ id: String) -> CostRegion { CostData.costRegions.first { $0.id == id } ?? CostData.costRegions[0] }

    static func title(_ region: CostRegion) -> String {
        guard let part = region.region else { return L(region.country) }
        return L(region.country) + " · " + L(part)
    }
}

struct CostsPanel: View {
    let workspace: Workspace
    let variant: Variant
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID
    @AppStorage("currency") private var currencyCode = CostChoice.currency

    private var currency: CurrencyCode { CurrencyCode(rawValue: currencyCode) ?? .usd }

    var body: some View {
        if let cost = workspace.model.costEstimate(for: variant.id, region: CostChoice.region(costRegion)) {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 8) {
                    Picker(L("Prices in"), selection: $costRegion) {
                        ForEach(CostData.costRegions, id: \.id) { Text(CostChoice.title($0)).tag($0.id) }
                    }
                    Picker(L("Shown in"), selection: $currencyCode) {
                        ForEach(CurrencyCode.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                    Tile(title: L("To build"), value: money(cost.constructionTotalUsd), note: L("without the land"), symbol: "hammer.fill")
                    Tile(title: L("To keep"), value: money(cost.annualMaintenanceTotalUsd), note: L("a year"), symbol: "wrench.adjustable.fill")
                }
                Card(title: L("Where it goes")) {
                    RankedBars(rows: cost.rows.filter { $0.installUsd > 0 }.sorted { $0.installUsd > $1.installUsd }.map {
                        .init(id: $0.label, name: L($0.label), amount: $0.installUsd, figure: money($0.installUsd))
                    })
                }
                HStack {
                    Text(L("Land at a typical price"))
                    Spacer()
                    Text(money(cost.landCostUsd)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                Text(L("Rough planning figures from typical prices and a fixed exchange rate, not a quote."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func money(_ usd: Double) -> String { Format.money(usd, in: currency) }
}

// MARK: - Materials

struct MaterialsPanel: View {
    let workspace: Workspace
    let variant: Variant

    var body: some View {
        if let list = workspace.model.materialsTakeoff(for: variant.id) {
            VStack(alignment: .leading, spacing: 22) {
                Card(title: L("Fencing")) {
                    ForEach(list.fences, id: \.fenceType) { fence in
                        row(MaterialNames.fence(fence.fenceType), Format.metres(fence.lengthM))
                    }
                }
                Card(title: L("Paths")) {
                    ForEach(list.paths, id: \.group) { path in
                        row(MaterialNames.path(path.group), Format.metres(path.lengthM) + " · " + Format.area(path.areaM2))
                    }
                }
                Card(title: L("Footprints")) {
                    ForEach(Array(list.structures.enumerated()), id: \.offset) { _, item in
                        row(L(item.label), "\(Format.number(item.widthM, digits: 1)) × \(Format.number(item.heightM, digits: 1)) · \(Format.area(item.areaM2))")
                    }
                }
            }
        }
    }

    private func row(_ name: String, _ figure: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer(minLength: 8)
            Text(figure).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
        .textSelection(.enabled)
    }
}

enum MaterialNames {
    static func fence(_ type: FenceType) -> String {
        switch type {
        case .perimeter: return L("Boundary fence")
        case .paddock: return L("Paddock fence")
        case .garden: return L("Garden fence")
        case .decorative: return L("Pool fence")
        }
    }

    static func path(_ group: PathGroup) -> String {
        switch group {
        case .driveway: return L("Paved drive")
        case .walkway: return L("Paved walk to the door")
        case .gardenPath: return L("Gravel paths")
        }
    }
}
