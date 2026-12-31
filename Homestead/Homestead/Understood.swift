//
//  Understood.swift
//  Homestead
//
//  What was understood of a description, while it is still being written; and
//  the window that says which keys and which movements do what.
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

/// One chip for each thing read out of the words, land first.
struct Understood: View {
    let points: [BriefText.Finding]

    var body: some View {
        Flow(spacing: 6) {
            ForEach(points, id: \.self) { point in
                let face = Self.face(of: point)
                HStack(spacing: 5) {
                    Image(systemName: face.symbol).foregroundStyle(Theme.accent).frame(minWidth: 15)
                    Text(face.text)
                }
                .font(.callout)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Theme.accent.opacity(0.12), in: .capsule)
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.snappy(duration: 0.2), value: points)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Understood"))
        .accessibilityIdentifier("understood")
    }

    private static func face(of point: BriefText.Finding) -> (symbol: String, text: String) {
        switch point {
        case let .sides(width, depth):
            return ("skew", Format.number(width * Format.lengthFactor) + " × " + Format.number(depth * Format.lengthFactor) + " " + Format.lengthUnit)
        case let .area(area): return ("skew", Format.acreage(area))
        case let .town(town): return ("mappin.and.ellipse", L(town.name))
        case let .water(kind): return ("water.waves", L(kind.rawValue.capitalized))
        case let .slope(slope): return ("mountain.2", slope == .flat ? L("Level ground") : slope == .steep ? L("Steep slope") : L("Slope"))
        case let .soil(soil): return ("square.3.layers.3d.down.right", L("Soil") + ": " + L(soil.rawValue.capitalized))
        case let .people(count): return ("person.2", L("People") + ": \(count)")
        case let .house(size): return ("house", L("House") + ": " + (size == .small ? L("Small") : size == .large ? L("Large") : L("Medium")))
        case let .floors(count): return ("house.lodge", L("Storeys") + ": \(count)")
        case let .shape(shape): return ("house", shape == .lshape ? L("L-shaped, with a courtyard") : L("Straight"))
        case let .heating(source): return ("thermometer.medium", L(source.label))
        case .offGrid: return ("bolt.slash", L("No mains electricity"))
        case let .wish(key): return (ObjectSymbols.name(forType: BriefNames.type(of: key)), BriefNames.name(of: key))
        case let .sized(key, metres): return (ObjectSymbols.name(forType: BriefNames.type(of: key)), BriefNames.name(of: key) + ": " + BriefNames.size(metres))
        case let .animals(key, count):
            let name = L(Livestock.all.first { $0.key == key }?.label ?? key)
            return ("pawprint", count.map { name + ": \($0)" } ?? name)
        case .without("animals"): return ("nosign", L("Without: %@", L("Animals")))
        case let .without(key): return ("nosign", L("Without: %@", BriefNames.name(of: key)))
        case let .fence(style): return ("rectangle.split.3x1", MaterialNames.style(style))
        case let .street(style): return ("road.lanes", MaterialNames.style(style))
        case let .aim(mode): return (mode.symbol, mode.title)
        }
    }
}

/// What the words of a brief stand for on screen.
enum BriefNames {
    static func type(of key: String) -> String {
        (Sizing.cropVocabulary + Sizing.infrastructureVocabulary).first { $0.key == key }?.typeIds.first ?? key
    }
    static func name(of key: String) -> String {
        let term = (Sizing.cropVocabulary + Sizing.infrastructureVocabulary).first { $0.key == key }
        return L(term?.label ?? Livestock.all.first { $0.key == key }?.label ?? ObjectLibrary[key]?.label ?? key)
    }
    /// "8 × 10 м", or "400 м²".
    static func size(_ metres: [Double]) -> String {
        func side(_ metres: Double) -> String {
            let length = metres * Format.lengthFactor
            return Format.number(length, digits: abs(length - length.rounded()) < 0.05 ? 0 : 1)
        }
        return metres.count > 1 ? side(metres[0]) + " × " + side(metres[1]) + " " + Format.lengthUnit : Format.area(metres.first ?? 0)
    }
}

/// Side by side, and on to the next line where there is no more room.
struct Flow: SwiftUI.Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (places, size) = arrange(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: places.isEmpty ? 0 : min(proposal.width ?? size.width, size.width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, arrange(in: bounds.width, subviews).0) {
            view.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(in width: CGFloat, _ subviews: Subviews) -> ([CGPoint], CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0, places: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            places.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return (places, CGSize(width: widest, height: y + line))
    }
}

/// Every key and every movement of the hand, on one page.
struct GuideView: View {
    static let id = "guide"

    private struct Row: Identifiable {
        let does: String
        let how: String
        var id: String { does }
    }

    private var parts: [(title: String, symbol: String, rows: [Row])] {
        [
            (L("Looking round"), "cube", [
                Row(does: L("Turn"), how: L("drag the ground")),
                Row(does: L("Move along"), how: L("drag with the right button")),
                Row(does: L("Nearer and further"), how: L("scroll or pinch")),
                Row(does: L("Fit the plot"), how: "⌘0"),
                Row(does: L("From above"), how: "⌘T"),
                Row(does: L("Under the ground"), how: "⌘U"),
                Row(does: L("Measure"), how: "⌥⌘M"),
            ]),
            (L("Changing the plan"), "hand.draw", [
                Row(does: L("Select"), how: L("click it")),
                Row(does: L("Move"), how: L("drag it, or the arrow keys")),
                Row(does: L("Four times as far"), how: L("⇧ with an arrow key")),
                Row(does: L("Make it larger or smaller"), how: L("pull a corner")),
                Row(does: L("Off the half-metre grid"), how: L("hold ⌥ while dragging")),
                Row(does: L("Rotate"), how: "R, ⌘R"),
                Row(does: L("Lock or Unlock"), how: "L, ⌘L"),
                Row(does: L("Duplicate"), how: "⌘D"),
                Row(does: L("Delete"), how: "⌫, ⌘⌫"),
                Row(does: L("Add…"), how: "⇧⌘A"),
            ]),
            (L("Plans"), "square.on.square", [
                Row(does: L("Make another plan"), how: "⌘G"),
                Row(does: L("Compare plans…"), how: "⌘K"),
                Row(does: L("Undo"), how: "⌘Z"),
                Row(does: L("Export Picture…"), how: "⌘E"),
                Row(does: L("Export Report…"), how: "⌘P"),
            ]),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(L("Lock what must stay where it is, and make another plan: the rest arranges itself round it."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(parts, id: \.title) { part in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(part.title, systemImage: part.symbol).font(.headline)
                        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
                            ForEach(part.rows) { row in
                                GridRow {
                                    Text(row.does)
                                    Text(row.how).foregroundStyle(.secondary).gridColumnAlignment(.leading)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(26)
        }
        .frame(width: 460, height: 620)
    }
}
