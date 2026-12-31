//
//  SidebarView.swift
//  Homestead
//
//  The brief: the land, the people, and what they want on it. Every list of
//  terms comes from the engine's published vocabulary — it silently ignores a
//  word it doesn't know, so a copy kept here could offer things that do
//  nothing.
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

struct SidebarView: View {
    @Bindable var workspace: Workspace
    @State private var text = ""
    @AppStorage("showsSiteDetails") private var showsDetails = false

    private var model: ProjectModel { workspace.model }
    private var inputs: StructuredInputs { model.document.brief.structuredInputs }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if workspace.variant != nil { describe }
                PlotSection(workspace: workspace)
                WaterSection(workspace: workspace)
                FenceSection(workspace: workspace)
                household
                picker(L("Garden and crops"), Sizing.cropVocabulary, \.crops)
                animals
                picker(L("Buildings and systems"), Sizing.infrastructureVocabulary, \.infrastructure, footer: needsWaterfront
                    ? L("A dock or a turbine needs water. Choose a waterfront above, or they’ll be left out.") : nil)
                sizes
                unasked
                details
            }
            .formStyle(.grouped)
            Divider()
            footer
        }
    }

    // MARK: - Sections

    private var describe: some View {
        Section(L("In your own words")) {
            TextField("", text: $text, prompt: Text(L("Move the sauna to the river, no pool, add goats…")), axis: .vertical)
                .labelsHidden()
                .lineLimit(1...4)
                .onSubmit(apply)
            if !text.isEmpty { Button(L("Do it"), action: apply) }
        }
    }

    private func apply() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // What was not understood stays, to be put another way.
        if workspace.follow(text) { text = "" }
    }

    private var household: some View {
        Section(L("Household")) {
            Stepper(value: binding(\.householdSize), in: 1...20) {
                LabeledContent(L("People")) { Text(inputs.householdSize, format: .number) }
            }
            Toggle(L("Build a house"), isOn: comes("house"))
            if comes("house").wrappedValue { house }
        }
    }

    @ViewBuilder private var house: some View {
        if inputs.sizes?["house"] != nil {
            size(of: "house")
        } else {
            Picker(L("House"), selection: binding(\.houseSizePreset)) {
                Text(sized(L("Small"), .small)).tag(HouseSizePreset.small)
                Text(sized(L("Medium"), .medium)).tag(HouseSizePreset.medium)
                Text(sized(L("Large"), .large)).tag(HouseSizePreset.large)
            }
        }
        Group {
            Picker(L("Storeys"), selection: Binding(get: { inputs.houseFloors ?? 1 }, set: { binding(\.houseFloors).wrappedValue = $0 > 1 ? $0 : nil })) {
                Text(L("One")).tag(1)
                Text(L("Two, on half the ground")).tag(2)
            }
            Picker(L("Shape"), selection: binding(\.houseShape)) {
                Text(L("Straight")).tag(HouseShape.rect)
                Text(L("L-shaped, with a courtyard")).tag(HouseShape.lshape)
            }
        }
    }

    /// A size out of the description, and the way back to the usual one.
    private func size(of key: String) -> some View {
        LabeledContent(BriefNames.name(of: key)) {
            Text(BriefNames.size(inputs.sizes?[key] ?? []))
            Button(L("Usual size"), systemImage: "arrow.uturn.backward") {
                workspace.store.edit(L("Change the brief")) { model.updateStructuredInputs { $0.sizes?[key] = nil } }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(L("Usual size"))
        }
    }

    /// The sizes that were said, but for the house: it has a row of its own.
    @ViewBuilder private var sizes: some View {
        let keys = (inputs.sizes ?? [:]).keys.filter { $0 != "house" }.sorted()
        if !keys.isEmpty { Section(L("Sizes from your description")) { ForEach(keys, id: \.self) { size(of: $0) } } }
    }

    /// What a plan has on it of itself, and need not have.
    private var unasked: some View {
        Section {
            ForEach(["patio", "shed", "compost"], id: \.self) { Toggle(BriefNames.name(of: $0), isOn: comes($0)) }
        } header: {
            Text(L("Added unasked"))
        } footer: {
            Text(L("Where the plot is too tight for all, these give way first."))
        }
    }

    private func comes(_ key: String) -> Binding<Bool> {
        Binding(
            get: { inputs.without?.contains(key) != true },
            set: { isWanted in
                workspace.store.edit(L("Change the brief")) {
                    model.updateStructuredInputs { inputs in
                        let without = Set(inputs.without ?? []), now = isWanted ? without.subtracting([key]) : without.union([key])
                        inputs.without = now.isEmpty ? nil : now.sorted()
                        if !isWanted { inputs.infrastructure.removeAll { $0 == key } }
                    }
                }
            }
        )
    }

    private func sized(_ name: String, _ preset: HouseSizePreset) -> String {
        name + " · " + Format.area(Sizing.houseArea(preset, shape: inputs.houseShape))
    }

    private var animals: some View {
        Section(L("Animals")) {
            ForEach(Livestock.all) { kind in
                Stepper(value: count(of: kind.key), in: 0...200, step: kind.step) {
                    LabeledContent(L(kind.label)) { Text(count(of: kind.key).wrappedValue, format: .number) }
                }
            }
        }
    }

    private func picker(_ title: String, _ terms: [Sizing.VocabularyTerm], _ list: WritableKeyPath<StructuredInputs, [String]>, footer: String? = nil) -> some View {
        let chosen = Set(inputs[keyPath: list])
        let isFull = terms.allSatisfy { chosen.contains($0.key) }
        return Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(terms) { term in
                    Chip(title: L(term.label), symbol: ObjectSymbols.name(forType: term.typeIds.first ?? ""), isOn: chosen.contains(term.key)) {
                        toggle(term.key, in: list)
                    }
                }
            }
            .padding(.vertical, 2)
        } header: {
            HStack {
                Text(title)
                Spacer()
                Button(isFull ? L("None") : L("All")) { setAll(terms, in: list, on: !isFull) }
                    .buttonStyle(.link)
                    .font(.callout)
            }
        } footer: {
            if let footer { Label(footer, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        }
    }

    private var details: some View {
        Section(isExpanded: $showsDetails) {
            PlaceRows(workspace: workspace)
            Picker(L("Climate"), selection: binding(\.climateZone)) {
                ForEach(ClimateZone.allCases, id: \.self) { Text(L($0.rawValue.capitalized)).tag($0) }
            }
            Picker(L("Soil"), selection: binding(\.soilType)) {
                ForEach(SoilType.allCases, id: \.self) { Text(L($0.rawValue.capitalized)).tag($0) }
            }
            SlopeRows(workspace: workspace)
            Toggle(L("Mains electricity"), isOn: Binding(
                get: { inputs.gridPower },
                set: { isOn in workspace.store.edit(L("Change the brief")) { model.updateStructuredInputs { if isOn { $0.gridPower = true } else { $0.goOffGrid() } } } }
            ))
            Picker(L("Building rules"), selection: Binding(
                get: { model.document.plot.regulatoryRegion ?? .generic },
                set: { region in workspace.store.edit(L("Change rules")) { model.updateRegulatoryRegion(region) } }
            )) {
                Text(L("General")).tag(RegulatoryRegion.generic)
                Text(L("Russia (SP 53.13330)")).tag(RegulatoryRegion.ruSanPiN)
                Text(L("Germany")).tag(RegulatoryRegion.deGeneric)
                Text(L("Spain")).tag(RegulatoryRegion.esGeneric)
                Text(L("United States")).tag(RegulatoryRegion.usGeneric)
            }
            LabeledContent(L("Look")) {
                Slider(value: binding(\.aestheticPreference), in: 0...100, step: 5) { EmptyView() } minimumValueLabel: { Text(L("Plain")) } maximumValueLabel: { Text(L("Decorative")) }
                    .font(.caption)
            }
        } header: {
            Text(L("Place, climate and rules"))
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L("Aim for")).foregroundStyle(.secondary)
                Spacer()
                Picker(L("Aim for"), selection: $workspace.mode) {
                    ForEach(PlanningMode.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            Button { if workspace.variant == nil { workspace.begin() } else { workspace.generate() } } label: {
                Label(workspace.variant == nil ? L("Make a plan") : L("Make another plan"), systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(workspace.isGenerating)
        }
        .padding(14)
    }

    // MARK: - Reading and writing the brief

    private func binding<T>(_ path: WritableKeyPath<StructuredInputs, T>) -> Binding<T> {
        Binding(
            get: { model.document.brief.structuredInputs[keyPath: path] },
            set: { value in workspace.store.edit(L("Change the brief"), joining: true) { model.updateStructuredInputs { $0[keyPath: path] = value } } }
        )
    }

    private func toggle(_ key: String, in list: WritableKeyPath<StructuredInputs, [String]>) {
        workspace.store.edit(L("Change the brief")) {
            model.updateStructuredInputs { inputs in
                if inputs[keyPath: list].contains(key) { inputs[keyPath: list].removeAll { $0 == key } } else { inputs[keyPath: list].append(key) }
            }
        }
    }

    /// One undo step for the whole list: it is a single decision.
    private func setAll(_ terms: [Sizing.VocabularyTerm], in list: WritableKeyPath<StructuredInputs, [String]>, on: Bool) {
        workspace.store.edit(L("Change the brief")) {
            model.updateStructuredInputs { inputs in
                let keys = terms.map(\.key)
                inputs[keyPath: list].removeAll(where: keys.contains)
                if on { inputs[keyPath: list] += keys }
            }
        }
    }

    private func count(of animal: String) -> Binding<Int> {
        Binding(
            get: { model.document.brief.structuredInputs.animals.first { $0.type == animal }?.count ?? 0 },
            set: { count in
                workspace.store.edit(L("Change the brief")) {
                    model.updateStructuredInputs { inputs in
                        inputs.animals.removeAll { $0.type == animal }
                        if count > 0 { inputs.animals.append(AnimalRequest(type: animal, count: count)) }
                    }
                }
            }
        )
    }

    private var needsWaterfront: Bool {
        guard model.document.plot.waterfront == nil else { return false }
        return Sizing.infrastructureVocabulary.contains { term in
            inputs.infrastructure.contains(term.key) && term.typeIds.contains(where: Placement.waterLovingTypes.contains)
        }
    }
}

/// Something that is wanted or not, in one click anywhere on it.
struct Chip: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { Face(title: title, symbol: symbol, isOn: isOn) }
            .buttonStyle(.plain)
            .help(title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    struct Face: View {
        let title: String
        let symbol: String
        let isOn: Bool

        var body: some View {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .frame(width: 18)
                    .foregroundStyle(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                Text(title)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(isOn ? Theme.accent.opacity(0.16) : Color.primary.opacity(0.05), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(isOn ? Theme.accent.opacity(0.7) : .clear) }
            .contentShape(.rect)
        }
    }
}
