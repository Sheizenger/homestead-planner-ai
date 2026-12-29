//
//  PlotSections.swift
//  Homestead
//
//  The land itself: its size and shape, the water along it and the way it
//  falls.
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

struct PlotSection: View {
    let workspace: Workspace

    private var model: ProjectModel { workspace.model }
    private var plot: Plot { model.document.plot }
    private var bounds: Rect { plot.bounds ?? Rect(minX: 0, minY: 0, maxX: 60, maxY: 45) }

    private struct Notch: Equatable {
        var width: Double
        var depth: Double
        var corner: PlotCorner
    }

    /// The document stores an outline, not "which shape was chosen", so the
    /// shape is read back from the geometry every time.
    private var notch: Notch? {
        guard case let .lShape(width, depth, corner) = PlotShape.describe(plot.boundary) else { return nil }
        return Notch(width: width, depth: depth, corner: corner)
    }

    var body: some View {
        Section(L("Plot")) {
            if isDrawn { drawn } else { measured }
            Button(isDrawn ? L("Change the outline…") : L("Draw any shape…"), systemImage: "skew") { workspace.chooseLand(on: isPlaced ? .map : .paper) }
            Button(isPlaced ? L("Move it on the map…") : L("Find a real plot…"), systemImage: "mappin.and.ellipse") { workspace.chooseLand(on: .map) }
            Button(L("Something already stands here…"), systemImage: "building.2") { workspace.setOutWhatStands() }
            if !plot.existingObjects.isEmpty {
                LabeledContent(L("Already there")) { Text(plot.existingObjects.count, format: .number) }
            }
        }
    }

    private var isPlaced: Bool { model.document.frame != nil }

    /// An outline that width and depth alone do not describe.
    private var isDrawn: Bool { isPlaced || PlotShape.describe(plot.boundary) == .freeform }

    @ViewBuilder private var drawn: some View {
        if isPlaced {
            LabeledContent(L("Place")) { Text(plot.site?.name ?? "").multilineTextAlignment(.trailing).textSelection(.enabled) }
        }
        LabeledContent(L("Area")) {
            VStack(alignment: .trailing, spacing: 3) {
                Text(Format.area(Polygon.area(plot.boundary))).monospacedDigit()
                Text(Format.acreage(Polygon.area(plot.boundary))).font(.caption).foregroundStyle(.secondary)
            }
        }
        LabeledContent(L("Sides")) { Text(plot.boundary.count, format: .number) }
        Button(L("Back to a plain rectangle"), systemImage: "rectangle") {
            workspace.store.edit(L("Change the plot")) {
                model.forgetPlace()
                model.updatePlotBoundary(PlotShape.rectangle(width: bounds.width.rounded(), height: bounds.height.rounded()))
            }
        }
    }

    @ViewBuilder private var measured: some View {
            LabeledContent(L("Width")) { NumberField(value: bounds.width, unit: Format.lengthUnit, factor: Format.lengthFactor, range: 10...1_000) { set(width: $0) } }
            LabeledContent(L("Depth")) { NumberField(value: bounds.height, unit: Format.lengthUnit, factor: Format.lengthFactor, range: 10...1_000) { set(depth: $0) } }
            LabeledContent(L("Area")) {
                VStack(alignment: .trailing, spacing: 3) {
                    NumberField(value: Polygon.area(plot.boundary), unit: Format.areaUnit, factor: Format.areaFactor, range: 100...1_000_000, hasStepper: false, change: setArea)
                    Text(Format.acreage(Polygon.area(plot.boundary)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Picker(L("Shape"), selection: shape) {
                Text(L("Rectangle")).tag(false)
                Text(L("L-shaped")).tag(true)
            }
            .pickerStyle(.segmented)
            if let notch {
                Picker(L("Missing corner"), selection: Binding(get: { notch.corner }, set: { corner in var next = notch; next.corner = corner; rebuild(next) })) {
                    Text(L("North-west")).tag(PlotCorner.nw)
                    Text(L("North-east")).tag(PlotCorner.ne)
                    Text(L("South-west")).tag(PlotCorner.sw)
                    Text(L("South-east")).tag(PlotCorner.se)
                }
                LabeledContent(L("Its width")) { NumberField(value: notch.width, unit: Format.lengthUnit, factor: Format.lengthFactor, range: 2...max(3, bounds.width - 5)) { var next = notch; next.width = $0; rebuild(next) } }
                LabeledContent(L("Its depth")) { NumberField(value: notch.depth, unit: Format.lengthUnit, factor: Format.lengthFactor, range: 2...max(3, bounds.height - 5)) { var next = notch; next.depth = $0; rebuild(next) } }
            }
    }

    private var shape: Binding<Bool> {
        Binding(
            get: { notch != nil },
            set: { isL in
                rebuild(isL ? Notch(width: (bounds.width / 3).rounded(), depth: (bounds.height / 3).rounded(), corner: .ne) : nil)
            }
        )
    }

    private func set(width: Double? = nil, depth: Double? = nil) { rebuild(notch, width: width, depth: depth) }

    /// Keeps the proportions: "make it eight hundred square metres" describes
    /// the plot there is, not a new shape.
    private func setArea(_ target: Double) {
        let factor = (target / max(1, Polygon.area(plot.boundary))).squareRoot()
        let scaled = notch.map { Notch(width: $0.width * factor, depth: $0.depth * factor, corner: $0.corner) }
        rebuild(scaled, width: bounds.width * factor, depth: bounds.height * factor)
    }

    private func rebuild(_ notch: Notch?, width: Double? = nil, depth: Double? = nil) {
        let width = min(1_000, max(10, width ?? bounds.width)), depth = min(1_000, max(10, depth ?? bounds.height))
        let boundary = notch.map {
            PlotShape.lShape(width: width, height: depth, notchWidth: min($0.width, width - 5), notchHeight: min($0.depth, depth - 5), corner: $0.corner)
        } ?? PlotShape.rectangle(width: width, height: depth)
        guard boundary != plot.boundary else { return }
        workspace.store.edit(L("Change the plot")) { model.updatePlotBoundary(boundary) }
    }
}

struct WaterSection: View {
    let workspace: Workspace

    private var model: ProjectModel { workspace.model }
    private var water: Waterfront? { model.document.plot.waterfront }

    var body: some View {
        Section(L("Water")) {
            Picker(L("Waterfront"), selection: kind) {
                Text(L("None")).tag(WaterfrontType?.none)
                Text(L("River")).tag(WaterfrontType?.some(.river))
                Text(L("Lake")).tag(WaterfrontType?.some(.lake))
                Text(L("Pond")).tag(WaterfrontType?.some(.pond))
            }
            if let water {
                Picker(L("Along the"), selection: Binding(get: { water.edge }, set: { edge in change { $0.edge = edge } })) {
                    SideOptions(north: model.document.plot.northAngleDeg)
                }
                LabeledContent(L("Reaches in")) {
                    NumberField(value: water.widthM, unit: Format.lengthUnit, factor: Format.lengthFactor, range: 1...max(2, model.mostWater(from: water.edge))) { width in change { $0.widthM = width } }
                }
                if water.type == .river {
                    LabeledContent(L("Current")) {
                        NumberField(value: water.flowSpeedMps ?? 0, unit: L("m/s"), range: 0...6, step: 0.1, digits: 1) { speed in change { $0.flowSpeedMps = speed } }
                    }
                }
            }
        }
    }

    private var kind: Binding<WaterfrontType?> {
        Binding(
            get: { water?.type },
            set: { type in
                workspace.store.edit(L("Change the water")) {
                    guard let type else { return model.updateWaterfront(nil) }
                    var next = water ?? Waterfront(type: type, edge: .north, widthM: 10)
                    next.type = type
                    // Only a river runs.
                    next.flowSpeedMps = type == .river ? (next.flowSpeedMps ?? 1) : nil
                    model.updateWaterfront(next)
                }
            }
        )
    }

    private func change(_ edit: (inout Waterfront) -> Void) {
        guard var next = water else { return }
        edit(&next)
        workspace.store.edit(L("Change the water")) { model.updateWaterfront(next) }
    }
}

/// What closes the plot off, and how one gets in.
struct FenceSection: View {
    let workspace: Workspace

    private var model: ProjectModel { workspace.model }
    private var enclosure: Enclosure { model.document.plot.enclosure ?? Enclosure() }

    var body: some View {
        Section {
            Picker(L("Around the plot"), selection: Binding(get: { enclosure.style }, set: { style in change { $0.style = style } })) {
                ForEach(FenceStyle.allCases, id: \.self) { Text(MaterialNames.style($0)).tag($0) }
            }
            Picker(L("Along the road"), selection: Binding(get: { enclosure.street }, set: { street in change { $0.street = street } })) {
                Text(L("The same")).tag(FenceStyle?.none)
                ForEach(FenceStyle.allCases.filter { $0 != enclosure.style }, id: \.self) { Text(MaterialNames.style($0)).tag(FenceStyle?.some($0)) }
            }
            Toggle(L("Gate of its own for the house"), isOn: Binding(get: { enclosure.hasWicket }, set: { on in change { $0.hasWicket = on } }))
                .help(L("A garden gate opposite the front door, with a path up to it. Without one, everybody comes in by the drive."))
        } header: {
            Text(L("Fence and gates"))
        } footer: {
            if enclosure.style.isSolid {
                Text(L("A solid fence between neighbours often needs their consent. Check the local rules."))
            }
        }
    }

    private func change(_ edit: (inout Enclosure) -> Void) {
        var next = enclosure
        edit(&next)
        workspace.store.edit(L("Change the fence")) { model.updateEnclosure(next) }
    }
}

struct SlopeRows: View {
    let workspace: Workspace

    private var model: ProjectModel { workspace.model }
    private var slope: PlotElevation? { model.document.plot.elevation }

    var body: some View {
        if model.document.plot.terrain != nil {
            // The real ground is not for editing.
            LabeledContent(L("Slope")) {
                Text(slope.map { L("falls %@, from the map", Format.metres($0.dropM)) } ?? L("nearly level, from the map"))
            }
        } else {
            editable
        }
    }

    @ViewBuilder private var editable: some View {
        Picker(L("Highest side"), selection: Binding(get: { slope?.highEdge }, set: { edge in
            set(edge.map { PlotElevation(highEdge: $0, dropM: slope?.dropM ?? 3) })
        })) {
            Text(L("Level ground")).tag(PlotEdge?.none)
            ForEach(PlotEdge.allCases, id: \.self) { Text(L(Compass.name(of: $0, northAngleDeg: model.document.plot.northAngleDeg))).tag(PlotEdge?.some($0)) }
        }
        if let slope {
            LabeledContent(L("Falls by")) {
                NumberField(value: slope.dropM, unit: Format.lengthUnit, factor: Format.lengthFactor, range: 0.5...40, step: 0.5, digits: 1) { set(PlotElevation(highEdge: slope.highEdge, dropM: $0)) }
            }
        }
    }

    private func set(_ slope: PlotElevation?) {
        workspace.store.edit(L("Change the slope")) { model.updateElevation(slope) }
    }
}

/// Where it is, for the winter and the rules of the place, and how deep the
/// ground freezes there: every pipe is laid by it.
struct PlaceRows: View {
    let workspace: Workspace

    private var model: ProjectModel { workspace.model }
    private var plot: Plot { model.document.plot }

    var body: some View {
        if model.document.frame != nil {
            LabeledContent(L("Place")) { Text(plot.site?.name ?? "").multilineTextAlignment(.trailing) }
        } else {
            LabeledContent(L("Nearest town")) {
                TownMenu(title: plot.site.map { L($0.name) } ?? L("Not chosen")) { workspace.choose($0) }
            }
            if plot.site?.isGuess == true {
                Text(L("Guessed from the clock of this Mac. The winter, the building rules and the prices go by it, so choose your own."))
                    .font(.caption).foregroundStyle(.secondary)
            } else if plot.site == nil {
                Text(L("Until a town is chosen the winter is an average one."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        LabeledContent(L("Ground freezes to")) {
            HStack(spacing: 6) {
                NumberField(value: Services.frostDepth(of: plot), unit: Format.lengthUnit, factor: Format.lengthFactor, range: 0...4, step: 0.1, digits: 2) { depth in
                    workspace.store.edit(L("Change the frost depth")) { model.updateFrostDepth(depth) }
                }
                if plot.frostDepthM != nil {
                    Button { workspace.store.edit(L("Change the frost depth")) { model.updateFrostDepth(nil) } } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.borderless)
                        .help(L("Work it out from the climate and the soil"))
                }
            }
        }
        if Services.isBeyondFormula(plot) {
            Label(L("Ground here may never thaw all through. Pipes need a calculation of their own."), systemImage: "snowflake")
                .font(.callout).foregroundStyle(.orange)
        }
    }
}

/// Towns by country, for a climate without coordinates.
struct TownMenu: View {
    let title: String
    let choose: (Place) -> Void

    private struct Country: Identifiable {
        let id: String
        let name: String
        let towns: [Place]
    }

    private static let countries: [Country] = {
        let byCode: [String: [Place]] = Dictionary(grouping: Place.all, by: \.country)
        let all = byCode.map { code, towns -> Country in
            let name = Locale.current.localizedString(forRegionCode: code) ?? code
            return Country(id: code, name: name, towns: towns.sorted { L($0.name).localizedCompare(L($1.name)) == .orderedAscending })
        }
        return all.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }()

    var body: some View {
        Menu(title) {
            ForEach(Self.countries) { country in
                Menu(country.name) {
                    ForEach(country.towns) { town in Button(L(town.name)) { choose(town) } }
                }
            }
        }
        .fixedSize()
    }
}

/// The sides by what they really face; the bottom of the page is the road.
private struct SideOptions: View {
    let north: Double

    var body: some View {
        ForEach(PlotEdge.allCases, id: \.self) { Text(L(Compass.name(of: $0, northAngleDeg: north))).tag($0) }
    }
}

/// A number you can type or nudge. What is typed takes effect on Return or on
/// leaving the field, not at every digit: a plot 6 m wide on the way to 60
/// would be laid out, and drawn, for nothing.
struct NumberField: View {
    let value: Double
    let unit: String
    /// How many of `unit` go to one of `value`.
    var factor = 1.0
    let range: ClosedRange<Double>
    var step = 1.0
    var digits = 0
    var width = 74.0
    var hasStepper = true
    let change: (Double) -> Void

    @State private var text = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 5) {
            TextField("", text: $text)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: width)
                .focused($isEditing)
                .onSubmit(commit)
            Text(unit).foregroundStyle(.secondary)
            if hasStepper {
                Stepper("", onIncrement: { nudge(step) }, onDecrement: { nudge(-step) }).labelsHidden()
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: value) { refresh() }
        .onChange(of: isEditing) { if !isEditing { commit() } }
    }

    /// As it stands in the field: nobody measures ten thousand feet to a tenth.
    private var shown: String {
        let amount = value * factor
        return amount.formatted(.number.precision(.fractionLength(0...(abs(amount) >= 1_000 ? 0 : max(digits, 1)))).grouping(.never))
    }

    private func refresh() { text = shown }

    private func nudge(_ by: Double) { change(min(range.upperBound, max(range.lowerBound, value + by / factor))) }

    private func commit() {
        // It is shown rounded, and leaving the field is not a change.
        guard text != shown, let typed = NumberText.read(text, decimalMark: Locale.current.decimalSeparator ?? ".") else { return refresh() }
        let next = min(range.upperBound, max(range.lowerBound, typed / factor))
        if next != value { change(next) }
        // For when it was out of bounds, or the plan would not have it.
        refresh()
    }
}
