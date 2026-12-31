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
                        .id(object.id)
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
                        case .utilities: UtilitiesPanel(workspace: workspace, variant: variant)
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
            Text(L("Services")).tag(Workspace.Panel.utilities)
            Text(L("Cost")).tag(Workspace.Panel.costs)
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
                Label { Text(object.title).accessibilityIdentifier("selected") } icon: { Image(systemName: ObjectSymbols.name(forType: object.typeId)) }
                    .font(.headline)
                Spacer()
                Button { workspace.selectedObjectID = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain)
                    .help(L("Deselect"))
            }
            HStack(spacing: 8) {
                NumberField(value: object.transform.width, unit: "×", factor: Format.lengthFactor, range: least(\.width)...200, step: 0.5, digits: 1) { workspace.resize(object.id, width: $0) }
                NumberField(value: object.transform.height, unit: Format.lengthUnit, factor: Format.lengthFactor, range: least(\.height)...200, step: 0.5, digits: 1) { workspace.resize(object.id, depth: $0) }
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
            standing
            if let asked = object.metadata["askedArea"]?.doubleValue, asked > object.transform.width * object.transform.height + 1 {
                Label(L("There was room for this much. %@ would feed everyone as you asked.", Format.area(asked)), systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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

    private var isExisting: Bool { workspace.model.isExisting(object.id) }

    /// What the thing is, where that is the owner's to say.
    @ViewBuilder private var standing: some View {
        if !object.isRoofMounted {
            Toggle(L("Already there"), isOn: Binding(get: { isExisting }, set: { workspace.setExisting($0) }))
                .toggleStyle(.checkbox)
                .help(L("Kept in its place on every plan, and left out of the cost"))
        }
        if isExisting {
            Picker(L("It is"), selection: Binding(get: { object.typeId }, set: { workspace.retypeSelected(to: $0) })) {
                ForEach(kinds, id: \.self) { Text(L(ObjectLibrary[$0]?.label ?? $0)).tag($0) }
            }
        }
        if !isExisting {
            let hasGrid = workspace.model.document.plot.gridPower
            Picker(L("Build it at"), selection: Binding(get: { Stages.kind(of: object, hasGrid: hasGrid) }, set: { workspace.setStage($0) })) {
                ForEach(BuildStage.Kind.allCases) { Text("\($0.rawValue). " + L($0.title)).tag($0) }
            }
        }
        if ObjectLibrary.houseTypeIDs.contains(object.typeId) {
            Picker(L("Storeys"), selection: Binding(get: { object.floors }, set: { workspace.setFloors($0) })) {
                Text(L("One")).tag(1)
                Text(L("Two")).tag(2)
            }
            .pickerStyle(.segmented)
        }
    }

    private var kinds: [String] {
        let usual = ["house", "garage", "barn", "workshop", "shed", "banya", "greenhouse", "cellar", "gazebo", "poultry-coop", "goat-shelter", "cow-byre", "pigsty", "rabbit-hutches"]
        return usual.contains(object.typeId) ? usual : [object.typeId] + usual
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
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID

    var body: some View {
        if let figures = workspace.model.statistics(for: variant.id, region: CostChoice.region(costRegion)) {
            VStack(alignment: .leading, spacing: 22) {
                tiles(figures)
                AdviceCard(workspace: workspace, variant: variant)
                if workspace.model.document.variants.count > 1 { ComparisonCard(workspace: workspace) }
                Card(title: L("Land")) { LandUse(land: figures.land) }
                food(figures.food)
                energy(figures.energy)
                water(figures.water)
                work(figures.labour)
                ObjectList(workspace: workspace, variant: variant)
                Card(title: L("The year")) { YearCalendar(jobs: workspace.model.jobs(for: variant.id, region: CostChoice.region(costRegion)), plot: workspace.model.document.plot) { workspace.scene.show(month: $0) } }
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
            Tile(title: L("Power"), value: figures.energy.produced > 0 ? Format.percent(figures.energy.independence) : "—",
                 note: figures.energy.produced > 0 ? L("of a year’s use is its own") : isOffGrid ? L("all from a generator") : L("all from the grid"), symbol: "bolt.fill")
            Tile(title: L("Work"), value: L("%@ h", Format.number(figures.labour.hoursPerWeek)), note: L("a week, over the year"), symbol: "clock")
            Tile(title: L("Water"), value: Format.volume(figures.water.demand), note: L("a year"), symbol: "drop.fill")
        }
    }

    @ViewBuilder private func food(_ food: PlanStatistics.Food) -> some View {
        Card(title: L("Harvest"), note: food.feedKilograms > 0 ? L("The animals also eat about %@ of feed a year.", Format.weight(food.feedKilograms)) : nil) {
            if food.hayKilograms > 0 {
                Text(food.hayEaten > 0
                    ? L("The meadow gives about %@ of hay a year, and the animals eat %@ of it.", Format.weight(food.hayKilograms), Format.weight(food.hayEaten))
                    : L("The meadow gives about %@ of hay a year, to sell or to mulch with.", Format.weight(food.hayKilograms)))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if food.crops.isEmpty {
                Text(L("Nothing to eat grows here yet.")).foregroundStyle(.secondary)
            } else {
                Meter(share: food.coverage, caption: L("Feeds about %@ of %lld people all year", Format.number(food.coverage * Double(people), digits: 1), people))
                RankedBars(rows: food.crops.map {
                    .init(id: $0.typeId, name: L($0.label), amount: $0.kilocalories, figure: Format.weight($0.kilograms))
                })
                Text(L("Bars compare calories.")).font(.caption).foregroundStyle(.secondary)
                let supplies = food.supplies
                Text(L("Against what %lld people usually eat of it in a year", people)).font(.callout.weight(.medium)).padding(.top, 4)
                facts(supplies.map { (L($0.dish.label), Format.percent($0.share)) })
                let spare = supplies.filter { $0.spare > max(20, $0.kilograms * 0.1) }
                if !spare.isEmpty {
                    Text(L("More than you can eat, to sell or to give away: %@. It is not in the year’s calories.", spare.map { "\(L($0.dish.label).localizedLowercase) \(Format.weight($0.spare))" }.joined(separator: ", ")))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                let summers = Growth.coverage(food)
                if summers.count > 3, let first = summers.first, let last = summers.last, first < last - 0.005 {
                    Text(L("From new ground it takes time: %@ of the year’s food the first summer, %@ the third, and all of it by summer number %lld.", Format.percent(first), Format.percent(summers[2]), summers.count))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var people: Int { workspace.model.effectiveInputs.householdSize }
    private var isOffGrid: Bool { !workspace.model.document.plot.gridPower }

    @ViewBuilder private func energy(_ energy: PlanStatistics.Energy) -> some View {
        Card(title: L("Power"), note: L("With hot water and whatever of the heating runs on electricity: choose it under Services.")) {
            if energy.produced > 0 {
                Meter(share: energy.independence, caption: L("%@ of the %@ kWh used in a year are its own", Format.rough(energy.own), Format.rough(energy.used)))
                MonthBars(months: energy.months)
                facts([
                    (L("Made in a year"), L("%@ kWh", Format.rough(energy.produced))),
                    (L("Solar peak"), energy.peakKilowatts > 0 ? L("%@ kW", Format.number(energy.peakKilowatts, digits: 1)) : nil),
                    (L("Battery lasts"), energy.batteryDays > 0 ? L("%@ days", Format.number(energy.batteryDays, digits: 1)) : nil),
                ])
                if energy.roofLoss > 0.03 {
                    Text(L("The roof does not slope to the noon sun, which costs the panels %@ of what they could give.", Format.percent(energy.roofLoss)))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(isOffGrid ? L("Uses about %@ kWh a year, all of it out of a generator.", Format.rough(energy.used)) : L("Uses about %@ kWh a year, all of it from the grid.", Format.rough(energy.used))).font(.callout)
            }
            Text(L("Where it goes")).font(.callout.weight(.medium)).padding(.top, 4)
            RankedBars(rows: energy.uses.sorted { $0.amount > $1.amount }.prefix(6).map {
                .init(id: $0.key, name: L($0.label), amount: $0.amount, figure: L("%@ kWh", Format.rough($0.amount)))
            })
        }
    }

    @ViewBuilder private func water(_ water: PlanStatistics.Water) -> some View {
        Card(title: L("Water")) {
            RankedBars(rows: water.uses.sorted { $0.amount > $1.amount }.map {
                .init(id: $0.key, name: L($0.label), amount: $0.amount, figure: Format.volume($0.amount))
            })
            facts([
                (L("Busiest summer day"), Format.volume(water.peakDay, digits: 1)),
                (water.isRoofCatchStored ? L("Rain off the roofs") : L("Rain off the roofs, not stored"), Format.volume(water.roofCatch)),
                (L("Of it the tank gives the beds"), water.isRoofCatchStored ? Format.volume(water.rainUsed) : nil),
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
        UtilityLines(rows: rows)
    }
}

/// Everything on the plan by name: the way to it for whoever cannot see the 3D
/// view, or cannot find the well in it.
struct ObjectList: View {
    let workspace: Workspace
    let variant: Variant
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(spacing: 2) {
                ForEach(variant.objects.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }, id: \.id) { object in
                    Button {
                        workspace.selectedObjectID = object.id
                        workspace.scene.focus(object.id)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: ObjectSymbols.name(forType: object.typeId)).foregroundStyle(.secondary).frame(width: 20)
                            Text(object.title).lineLimit(1)
                            if object.locked { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.tertiary).accessibilityLabel(L("Locked")) }
                            Spacer(minLength: 6)
                            Text(Format.area(object.footprintAreaM2)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout).padding(.vertical, 3).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 6)
        } label: {
            Text(L("On the plan (%lld)", variant.objects.count)).font(.headline)
        }
    }
}

/// What would make this plan better, and by how much.
struct AdviceCard: View {
    let workspace: Workspace
    let variant: Variant
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID
    @AppStorage("currency") private var currency = CostChoice.currency

    var body: some View {
        let advice = workspace.model.advice(for: variant.id, region: CostChoice.region(costRegion))
        if !advice.isEmpty {
            Card(title: L("What would help")) {
                ForEach(advice) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: symbol(item)).foregroundStyle(Theme.accent).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name(item)).font(.callout).fontWeight(.medium)
                            Text(gain(item)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Button(L("Do it")) { workspace.take(item) }.controlSize(.small).disabled(workspace.isGenerating)
                            .accessibilityLabel(L("Do it") + ": " + name(item))
                    }
                }
            }
        }
    }

    private func term(_ key: String, in terms: [Sizing.VocabularyTerm]) -> Sizing.VocabularyTerm? { terms.first { $0.key == key } }

    private func name(_ item: Advice) -> String {
        switch item.change {
        case let .crop(key): return L(term(key, in: Sizing.cropVocabulary)?.label ?? key)
        case let .system(key): return L(term(key, in: Sizing.infrastructureVocabulary)?.label ?? key)
        case .secondStorey: return L("A second storey")
        case let .heating(source): return L(source.label)
        }
    }

    private func symbol(_ item: Advice) -> String {
        switch item.change {
        case let .crop(key): return ObjectSymbols.name(forType: term(key, in: Sizing.cropVocabulary)?.typeIds.first ?? "")
        case let .system(key): return ObjectSymbols.name(forType: term(key, in: Sizing.infrastructureVocabulary)?.typeIds.first ?? "")
        case .secondStorey: return "house.lodge"
        case .heating: return "thermometer.medium"
        }
    }

    private func gain(_ item: Advice) -> String {
        switch item.gain {
        case let .food(from, to): return L("Food would go from %@ of the year to %@.", Format.percent(from), Format.percent(to))
        case let .power(from, to): return L("Own power would go from %@ of the year to %@.", Format.percent(from), Format.percent(to))
        case let .dollarsAYear(usd): return L("Saves about %@ a year.", Format.money(usd, in: CurrencyCode(rawValue: currency) ?? .usd))
        case let .ground(short, freed): return L("%@ of the beds you asked for found no room. It gives %@ back to the garden.", Format.area(short), Format.area(freed))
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
            Button(L("Side by side…"), systemImage: "rectangle.split.3x1") { workspace.comparesPlans = true }.controlSize(.small)
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text(L("Plan")).gridColumnAlignment(.leading)
                    Text(L("Food")); Text(L("Work")); Text(L("Cost"))
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(workspace.model.document.variants) { variant in
                    if let figures = workspace.model.statistics(for: variant.id, region: CostChoice.region(costRegion)),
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
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: L("Click to see it")) { workspace.look(at: warning) }
        .help(warning.objectIds.isEmpty ? "" : L("Click to see it"))
    }
}

// MARK: - Cost

/// Where prices come from and what they are shown in, remembered between
/// plans. The first guess is the system's own region.
enum CostChoice {
    static var regionID: String { regionID(inCountry: Locale.current.region?.identifier) }

    static func regionID(inCountry code: String?) -> String {
        switch code {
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

    static var currency: String { currency(inCountry: Locale.current.region?.identifier) }

    static func currency(inCountry code: String?) -> String {
        switch code {
        case "RU": return CurrencyCode.rub.rawValue
        case "DE", "FR", "ES", "IT", "AT", "NL", "BE", "FI", "PT", "IE", "GR", "SK", "SI", "EE", "LV", "LT", "LU", "HR": return CurrencyCode.eur.rawValue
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
        let region = CostChoice.region(costRegion)
        if let cost = workspace.model.costEstimate(for: variant.id, region: region) {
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
                StagesCard(workspace: workspace, variant: variant, region: region, currency: currency)
                Card(title: L("Where it goes")) {
                    RankedBars(rows: cost.rows.filter { $0.installUsd > 0 }.sorted { $0.installUsd > $1.installUsd }.map {
                        .init(id: $0.label, name: L($0.label), amount: $0.installUsd, figure: money($0.installUsd))
                    })
                }
                if let returns = workspace.model.returns(for: variant.id, region: region), returns.foodUsd + returns.savedUsd > 1 { ReturnsCard(returns: returns, currency: currency) }
                LandPriceRow(workspace: workspace, cost: cost, region: region, currency: currency)
                MaterialsPanel(workspace: workspace, variant: variant)
                Text(L("Rough planning figures from typical prices and a fixed exchange rate, not a quote.") + " " + L("Keep another tenth of it aside: something always comes up."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func money(_ usd: Double) -> String { Format.money(usd, in: currency) }
}

/// What the land gives back: food off the shopping list and power off the bill.
struct ReturnsCard: View {
    let returns: Returns
    let currency: CurrencyCode

    var body: some View {
        Card(title: L("What it gives back in a year"), note: L("Once all has grown, at shop prices, and only what you can eat yourselves. Your own hours are not counted.")) {
            RankedBars(rows: returns.food.filter { $0.usd > 1 }.map { .init(id: $0.id, name: L($0.dish.label), amount: $0.usd, figure: money($0.usd)) })
            UtilityLines(rows: [
                (L("Food you need not buy"), returns.foodUsd > 1 ? money(returns.foodUsd) : nil),
                (L("Own power and water"), returns.savedUsd > 1 ? money(returns.savedUsd) : nil),
                (L("Seed, feed and upkeep"), "−" + money(returns.upkeepUsd)),
                (returns.netUsd >= 0 ? L("Left in your pocket") : L("It costs more than it gives"), money(abs(returns.netUsd))),
            ])
            if let power = returns.power, power.costUsd > 0 {
                Text(power.years.map { L("The power plant costs %@ and pays for itself in about %lld years.", money(power.costUsd), max(1, Int($0.rounded()))) }
                    ?? L("The power plant costs %@ and will not pay for itself at these prices: it is for the days when the grid is down.", money(power.costUsd)))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func money(_ usd: Double) -> String { Format.money(usd, in: currency) }
}

// MARK: - Utilities

/// The pipes and cables under the plan, what they carry and what it costs to
/// keep them running.
struct UtilitiesPanel: View {
    let workspace: Workspace
    let variant: Variant
    @AppStorage("costRegion") private var costRegion = CostChoice.regionID
    @AppStorage("currency") private var currencyCode = CostChoice.currency

    var body: some View {
        if let figures = workspace.model.utilities(for: variant.id, region: CostChoice.region(costRegion)) {
            VStack(alignment: .leading, spacing: 22) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                    Tile(title: L("Bills"), value: money(figures.billUsd), note: figures.heat == nil ? L("a year for power and water") : L("a year for power, water and heat"), symbol: "creditcard.fill")
                    Tile(title: L("Saved"), value: money(figures.savedUsd), note: L("a year by making your own"), symbol: "leaf.fill")
                    Tile(title: figures.isOffGrid ? L("Inverter") : L("Connection"), value: L("%@ kW", Format.number(figures.demandKilowatts.rounded(.up))), note: L("the most it draws at once"), symbol: "bolt.fill")
                    Tile(title: L("To lay"), value: money(figures.installUsd), note: L("trenches, pipes and cables"), symbol: "hammer.fill")
                }
                if let heat = figures.heat { HeatingCard(heat: heat, currency: currency, choose: choose, insulate: insulate) }
                Button(L("See it under the ground"), systemImage: "square.split.bottomrightquarter") { workspace.scene.showUnderground() }
                Card(title: L("Under the ground"), note: L("The ground here freezes to %@. House water runs %@ below that, drains fall 2 in every 100.", Format.metres(figures.frostM), Format.metres(0.5))) {
                    UtilityRuns(figures: figures, currency: currency)
                    if figures.isDrainPumped {
                        Label(L("The drains can’t run downhill all the way: they need a pump. Moving the septic tank lower would save it."), systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                    if figures.sleeves > 0 {
                        Text(L("Where house water crosses a drain it goes in a sleeve. Such places here: %lld.", figures.sleeves)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Card(title: L("Electricity"), note: figures.isOffGrid ? L("What a generator burns for it, at the price of petrol. What is spare is lost.") : L("With what heats the rooms and the water, if that is electricity. What is spare is sold or lost, depending on your grid.")) {
                    UtilityLines(rows: [
                        (L("Used in a year"), energy(figures.used)),
                        (L("Made here"), figures.made > 0 ? energy(figures.made) : nil),
                        (figures.isOffGrid ? L("Out of a generator") : L("Bought from the grid"), energy(figures.bought) + " · " + money(figures.electricityUsd)),
                        (L("Spare"), figures.spare > 1 ? energy(figures.spare) : nil),
                    ])
                }
                Card(title: L("What draws the most")) {
                    RankedBars(rows: figures.loads.prefix(6).map {
                        .init(id: $0.key, name: L($0.label), amount: $0.kilowatts, figure: L("%@ kW", Format.number($0.kilowatts, digits: 1)))
                    })
                }
                Card(title: L("Water")) {
                    UtilityLines(rows: [(L("Bought in a year"), figures.waterBought > 0 ? Format.volume(figures.waterBought) + " · " + money(figures.waterUsd) : L("none, the well gives it all"))])
                }
                Text(L("Typical household tariffs of the country chosen under Cost, spring 2026."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func choose(_ source: HeatSource) {
        workspace.store.edit(L("Change the heating")) { workspace.model.updateStructuredInputs { $0.heating = source } }
    }
    private func insulate(_ insulation: Insulation) {
        workspace.store.edit(L("Change the insulation")) { workspace.model.updateStructuredInputs { $0.insulation = insulation == .usual ? nil : insulation } }
    }

    private var currency: CurrencyCode { CurrencyCode(rawValue: currencyCode) ?? .usd }
    private func money(_ usd: Double) -> String { Format.money(usd, in: currency) }
    private func energy(_ kWh: Double) -> String { L("%@ kWh", Format.rough(kWh)) }
}

/// Each kind of pipe with how much of it there is and how deep it goes.
struct UtilityRuns: View {
    let figures: UtilityFigures
    let currency: CurrencyCode

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 7) {
            ForEach(figures.runs) { run in
                GridRow {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.service(run.kind)).frame(width: 11, height: 11)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L(run.kind.label))
                        Text(L("⌀ %lld mm, %@ deep", run.kind.diameterMm, depth(run))).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Format.number(run.lengthM * Format.lengthFactor) + " " + Format.lengthUnit).monospacedDigit().foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Text(Format.money(run.installUsd, in: currency)).monospacedDigit().gridColumnAlignment(.trailing)
                }
            }
        }
        .font(.callout)
    }

    private func depth(_ run: UtilityFigures.Run) -> String {
        let low = Format.number(run.shallowestM * Format.lengthFactor, digits: 1), high = Format.metres(run.deepestM)
        return run.deepestM - run.shallowestM < 0.05 ? high : low + "–" + high
    }
}

struct UtilityLines: View {
    let rows: [(String, String?)]

    var body: some View {
        VStack(spacing: 5) {
            ForEach(rows.filter { $0.1 != nil }, id: \.0) { row in
                HStack(alignment: .firstTextBaseline) { Text(row.0); Spacer(); Text(row.1 ?? "").monospacedDigit().foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
            }
        }
        .font(.callout)
    }
}

// MARK: - Materials

struct MaterialsPanel: View {
    let workspace: Workspace
    let variant: Variant

    var body: some View {
        if let list = workspace.model.materialsTakeoff(for: variant.id) {
            VStack(alignment: .leading, spacing: 22) {
                Card(title: L("Fencing")) {
                    ForEach(list.fences) { fence in
                        row(MaterialNames.fence(fence), Format.metres(fence.lengthM))
                    }
                }
                Card(title: L("Paths")) {
                    ForEach(list.paths, id: \.group) { path in
                        row(MaterialNames.path(path.group), Format.metres(path.lengthM) + " · " + Format.area(path.areaM2))
                    }
                }
                Card(title: L("Footprints")) {
                    ForEach(Array(list.structures.enumerated()), id: \.offset) { _, item in
                        row(L(item.label), "\(Format.number(item.widthM * Format.lengthFactor, digits: 1)) × \(Format.metres(item.heightM)) · \(Format.area(item.areaM2))")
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
    static func style(_ style: FenceStyle) -> String {
        switch style {
        case .rails: return L("Post and rail")
        case .picket: return L("Picket fence")
        case .boards: return L("Solid boards")
        case .metal: return L("Corrugated steel")
        case .mesh: return L("Wire mesh")
        case .hedge: return L("Hedge")
        case .stone: return L("Stone wall")
        case .none: return L("No fence")
        }
    }

    static func fence(_ fence: FenceQuantity) -> String {
        switch fence.fenceType {
        case .perimeter: return fence.style.map { style($0) } ?? L("Boundary fence")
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
