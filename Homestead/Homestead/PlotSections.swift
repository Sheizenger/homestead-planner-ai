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
            LabeledContent(L("Width")) { NumberField(value: bounds.width, unit: L("m"), range: 10...1_000) { set(width: $0) } }
            LabeledContent(L("Depth")) { NumberField(value: bounds.height, unit: L("m"), range: 10...1_000) { set(depth: $0) } }
            LabeledContent(L("Area")) {
                VStack(alignment: .trailing, spacing: 3) {
                    NumberField(value: Polygon.area(plot.boundary), unit: L("m²"), range: 100...1_000_000, hasStepper: false, change: setArea)
                    Text(L("%@ ares · %@ ha", Format.number(Polygon.area(plot.boundary) / 100, digits: 1), Format.number(Polygon.area(plot.boundary) / 10_000, digits: 2)))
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
                LabeledContent(L("Its width")) { NumberField(value: notch.width, unit: L("m"), range: 2...max(3, bounds.width - 5)) { var next = notch; next.width = $0; rebuild(next) } }
                LabeledContent(L("Its depth")) { NumberField(value: notch.depth, unit: L("m"), range: 2...max(3, bounds.height - 5)) { var next = notch; next.depth = $0; rebuild(next) } }
            }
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
                    SideOptions()
                }
                LabeledContent(L("Reaches in")) {
                    NumberField(value: water.widthM, unit: L("m"), range: 1...max(2, model.mostWater(from: water.edge))) { width in change { $0.widthM = width } }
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

struct SlopeRows: View {
    let workspace: Workspace

    private var model: ProjectModel { workspace.model }
    private var slope: PlotElevation? { model.document.plot.elevation }

    var body: some View {
        Picker(L("Highest side"), selection: Binding(get: { slope?.highEdge }, set: { edge in
            set(edge.map { PlotElevation(highEdge: $0, dropM: slope?.dropM ?? 3) })
        })) {
            Text(L("Level ground")).tag(PlotEdge?.none)
            ForEach(PlotEdge.allCases, id: \.self) { Text(L($0.rawValue.capitalized)).tag(PlotEdge?.some($0)) }
        }
        if let slope {
            LabeledContent(L("Falls by")) {
                NumberField(value: slope.dropM, unit: L("m"), range: 0.5...40, step: 0.5, digits: 1) { set(PlotElevation(highEdge: slope.highEdge, dropM: $0)) }
            }
        }
    }

    private func set(_ slope: PlotElevation?) {
        workspace.store.edit(L("Change the slope")) { model.updateElevation(slope) }
    }
}

private struct SideOptions: View {
    var body: some View {
        ForEach(PlotEdge.allCases, id: \.self) { Text(L($0.rawValue.capitalized)).tag($0) }
    }
}

/// A number you can type or nudge. What is typed takes effect on Return or on
/// leaving the field, not at every digit: a plot 6 m wide on the way to 60
/// would be laid out, and drawn, for nothing.
struct NumberField: View {
    let value: Double
    let unit: String
    let range: ClosedRange<Double>
    var step = 1.0
    var digits = 0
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
                .frame(width: 74)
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

    private func refresh() { text = value.formatted(.number.precision(.fractionLength(0...max(digits, 1))).grouping(.never)) }

    private func nudge(_ by: Double) { change(min(range.upperBound, max(range.lowerBound, value + by))) }

    private func commit() {
        // Either decimal mark, whatever the system's own is.
        guard let typed = Double(text.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace }) else { return refresh() }
        let next = min(range.upperBound, max(range.lowerBound, typed))
        if abs(next - value) > 0.051 { change(next) } else { refresh() }
    }
}
