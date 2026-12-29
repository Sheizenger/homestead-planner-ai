//
//  Building.swift
//  Homestead
//
//  A homestead is built a piece at a time: in what order, for how much, when
//  the money will be there, and what the place looks like meanwhile.
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

/// Over the 3D view while it shows the plan part way through being built.
struct StageBar: View {
    let workspace: Workspace
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID

    var body: some View {
        if let variant = workspace.variant, let shown = workspace.shownStage {
            let kinds = workspace.model.stages(for: variant.id, region: CostChoice.region(costRegion)).map(\.kind)
            let place = kinds.firstIndex(of: shown) ?? 0
            HStack(spacing: 10) {
                step("chevron.left", L("The stage before"), kinds.indices.contains(place - 1) ? kinds[place - 1] : nil)
                VStack(spacing: 1) {
                    Text(L(shown.title)).fontWeight(.semibold)
                    Text(L("Stage %lld of %lld", place + 1, max(1, kinds.count))).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(minWidth: 110, maxWidth: 220)
                step("chevron.right", L("The next stage"), kinds.indices.contains(place + 1) ? kinds[place + 1] : nil)
                Button { workspace.shownStage = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 18, height: 22).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .help(L("Show it all"))
                    .accessibilityLabel(L("Show it all"))
            }
            .font(.callout)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.regularMaterial, in: .capsule)
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }

    private func step(_ symbol: String, _ title: String, _ kind: BuildStage.Kind?) -> some View {
        Button { workspace.shownStage = kind } label: { Image(systemName: symbol).frame(width: 18, height: 22).contentShape(.rect) }
            .buttonStyle(.plain)
            .disabled(kind == nil)
            .opacity(kind == nil ? 0.3 : 1)
            .help(title)
            .accessibilityLabel(title)
    }
}

/// What each stage costs and when there will be money for it.
struct StagesCard: View {
    let workspace: Workspace
    let variant: Variant
    let region: CostRegion
    let currency: CurrencyCode
    @State private var open: Set<BuildStage.Kind> = []

    private var model: ProjectModel { workspace.model }
    private var budget: Budget { model.document.budget ?? Budget() }

    var body: some View {
        let stages = model.stages(for: variant.id, region: region)
        let years = budget.isEmpty ? [:] : Stages.years(of: stages, on: budget)
        Card(title: L("Stage by stage"), note: L("Click a price to put in your own. What stage a thing belongs to can be changed where the thing is selected.")) {
            VStack(spacing: 6) {
                sum(L("Money put by"), \.saved)
                sum(L("And every year"), \.yearly)
            }
            .padding(.bottom, 2)
            ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Button { if open.remove(stage.kind) == nil { open.insert(stage.kind) } } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Image(systemName: open.contains(stage.kind) ? "chevron.down" : "chevron.right").font(.caption2).foregroundStyle(.secondary).frame(width: 10)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(index + 1). " + L(stage.kind.title)).fixedSize(horizontal: false, vertical: true)
                                    if let when = Self.when(years[stage.kind]) { Text(when).font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer(minLength: 6)
                                Text(Format.money(stage.costUsd, in: currency)).monospacedDigit().foregroundStyle(.secondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Button { workspace.shownStage = workspace.shownStage == stage.kind ? nil : stage.kind } label: {
                            Image(systemName: workspace.shownStage == stage.kind ? "eye.fill" : "eye").foregroundStyle(workspace.shownStage == stage.kind ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                        }
                        .buttonStyle(.plain)
                        .help(L("See the place when this is done"))
                        .accessibilityLabel(L("See the place when this is done") + ": " + L(stage.kind.title))
                    }
                    if open.contains(stage.kind) {
                        ForEach(stage.items) { item in row(item) }.padding(.leading, 17)
                    }
                }
                .font(.callout)
            }
            if let last = stages.last, case .some(.none) = years[last.kind] {
                Label(L("The money put by ends before the plan does. Put in what you can set aside in a year to see when it would be done."), systemImage: "calendar.badge.exclamationmark")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sum(_ title: String, _ path: WritableKeyPath<Budget, Money>) -> some View {
        HStack {
            Text(title)
            Spacer()
            NumberField(value: budget[keyPath: path].amount(in: currency), unit: Format.symbol(currency), range: 0...1e10, width: 96, hasStepper: false) { amount in
                var next = budget
                next[keyPath: path] = Money(amount, currency)
                workspace.store.edit(L("Change the budget")) { model.setBudget(next) }
            }
        }
        .font(.callout)
    }

    private func row(_ item: BuildStage.Item) -> some View {
        HStack(alignment: .firstTextBaseline) {
            if item.isObject {
                Button(L(item.label)) {
                    workspace.selectedObjectID = item.id
                    workspace.scene.focus(item.id)
                }
                .buttonStyle(.plain)
            } else {
                Text(L(item.label))
            }
            Spacer(minLength: 6)
            PriceButton(workspace: workspace, variant: variant, item: item, region: region, currency: currency)
        }
        .font(.callout)
    }

    /// `nil` when nothing was said about money.
    static func when(_ years: Int??) -> String? {
        guard let paid = years else { return nil }
        guard let years = paid else { return L("No money for it yet") }
        return years == 0 ? L("There is money for it now") : L("There will be money for it in %@", String(Calendar.current.component(.year, from: .now) + years))
    }
}

/// A price, and the way to put another in its place.
struct PriceButton: View {
    let workspace: Workspace
    let variant: Variant
    let item: BuildStage.Item
    let region: CostRegion
    let currency: CurrencyCode
    @State private var isOpen = false

    private var model: ProjectModel { workspace.model }

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 4) {
                if item.isOwnPrice { Image(systemName: "pencil").font(.caption2).accessibilityLabel(L("Your price")) }
                Text(Format.money(item.costUsd, in: currency)).monospacedDigit()
            }
            .foregroundStyle(item.isOwnPrice ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(.plain)
        .help(L("Put in your own price"))
        .popover(isPresented: $isOpen, arrowEdge: .leading) {
            let typical = model.typicalPrice(for: item.key, in: variant.id, region: region)
            let own = model.document.prices?.each[item.key]
            PriceForm(title: L(item.label), note: item.isObject ? L("For one, built and paid for") : L("For all of it on the plan"),
                      amount: own?.amount(in: currency) ?? Currency.convert(fromUsd: typical, to: currency), typical: Format.money(typical, in: currency), isOwn: own != nil, currency: currency) { price in
                workspace.store.edit(L("Change a price")) { model.setPrice(price, for: item.key) }
            }
        }
    }
}

struct PriceForm: View {
    let title: String
    let note: String
    let amount: Double
    let typical: String
    let isOwn: Bool
    let currency: CurrencyCode
    let change: (Money?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            NumberField(value: amount, unit: Format.symbol(currency), range: 0...1e10, width: 120, hasStepper: false) { change(Money($0, currency)) }
            HStack {
                Text(L("Typical here: %@", typical)).font(.caption).foregroundStyle(.secondary)
                if isOwn { Button(L("Go back to it")) { change(nil) }.controlSize(.small) }
            }
        }
        .padding(14)
        .frame(minWidth: 230, alignment: .leading)
    }
}

/// What the ground itself costs: by the hundred square metres, or the acre.
struct LandPriceRow: View {
    let workspace: Workspace
    let cost: CostEstimate
    let region: CostRegion
    let currency: CurrencyCode
    @State private var isOpen = false

    private var own: Money? { workspace.model.document.prices?.landPerM2 }
    private static let unit = Format.isUS ? 4_046.86 : 100.0

    var body: some View {
        HStack {
            Text(own == nil ? L("Land at a typical price") : L("Land at your price"))
            Spacer()
            Button { isOpen = true } label: {
                Text(Format.money(cost.landCostUsd, in: currency)).monospacedDigit()
                    .foregroundStyle(own == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
            }
            .buttonStyle(.plain)
            .help(L("Put in your own price"))
            .popover(isPresented: $isOpen, arrowEdge: .leading) {
                let typical = region.landPricePerM2Usd * Self.unit
                PriceForm(title: L("Land"), note: Format.isUS ? L("For an acre") : L("For a hundred square metres"),
                          amount: own.map { $0.amount(in: currency) * Self.unit } ?? Currency.convert(fromUsd: typical, to: currency),
                          typical: Format.money(typical, in: currency), isOwn: own != nil, currency: currency) { price in
                    workspace.store.edit(L("Change a price")) { workspace.model.setLandPrice(perM2: price.map { Money($0.amount / Self.unit, $0.currency) }) }
                }
            }
        }
        .font(.callout)
    }
}
