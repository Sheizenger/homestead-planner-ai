//
//  Figures.swift
//  Homestead
//
//  The few marks every panel of numbers is made of. A figure is always
//  written out beside its bar: the bar is for comparing, the text for reading.
//

import SwiftUI
import HomesteadEngine

/// One headline number.
struct Tile: View {
    let title: String
    let value: String
    let note: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(height: 15)
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                // As tall when it had to be made smaller, or tiles side by
                // side stand at different heights.
                .frame(height: 27)
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct Card<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline)
            content
            if let note {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Side by side they start level, whatever is inside.
        .alignmentGuide(.top) { _ in 0 }
    }
}

/// How much of what is needed is covered. The bar stops at the end of its
/// track; the figure does not.
struct Meter: View {
    let share: Double
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(Theme.bar)
                        .frame(width: max(share > 0 ? 6 : 0, space.size.width * min(1, max(0, share))))
                }
            }
            .frame(height: 8)
            Text(caption).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Format.percent(share))
    }
}

/// A year of power month by month: how much is used, and how much of that is
/// its own. A year's total hides December, and December decides.
struct MonthBars: View {
    let months: [PlanStatistics.Energy.Month]
    private static let letters = Calendar.current.veryShortStandaloneMonthSymbols
    private static let names = Calendar.current.standaloneMonthSymbols

    var body: some View {
        let most = max(1, months.map(\.used).max() ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(months.indices, id: \.self) { i in
                    let month = months[i]
                    VStack(spacing: 3) {
                        ZStack(alignment: .bottom) {
                            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3).fill(Theme.track).frame(height: 56 * month.used / most)
                            UnevenRoundedRectangle(topLeadingRadius: month.share > 0.97 ? 3 : 0, topTrailingRadius: month.share > 0.97 ? 3 : 0).fill(Theme.bar).frame(height: 56 * month.own / most)
                        }
                        .frame(height: 56, alignment: .bottom)
                        Text(Self.letters[i]).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                    .help(caption(i))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.names[i])
                    .accessibilityValue(caption(i))
                }
            }
            HStack(spacing: 12) {
                key(Theme.bar, L("Own power"))
                key(Theme.track, L("From the grid"))
            }
            .font(.caption).foregroundStyle(.secondary)
            if let worst = months.indices.min(by: { months[$0].share < months[$1].share }), months[worst].share < 0.95 {
                Text(L("Leanest in %@: %@ of what is used that month.", Self.names[worst], Format.percent(months[worst].share)))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func caption(_ i: Int) -> String {
        L("%@: %@ of %@ kWh are its own", Self.names[i], Format.rough(months[i].own), Format.rough(months[i].used))
    }

    private func key(_ colour: Color, _ name: String) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(colour).frame(width: 10, height: 10); Text(name) }
    }
}

/// Amounts ranked against each other, on one baseline and in one colour.
struct RankedBars: View {
    struct Row: Identifiable {
        let id: String
        let name: String
        let amount: Double
        let figure: String
    }

    let rows: [Row]

    var body: some View {
        let most = max(rows.map(\.amount).max() ?? 1, 1e-9)
        VStack(spacing: 8) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(row.figure).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    GeometryReader { space in
                        UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3)
                            .fill(Theme.bar)
                            .frame(width: max(2, space.size.width * row.amount / most))
                    }
                    .frame(height: 5)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Where the ground goes: one bar, and the list it is the key to.
struct LandUse: View {
    let land: PlanStatistics.Land

    private var parts: [(name: String, area: Double, colour: Color)] {
        [
            (L("Water"), land.water, Theme.water), (L("Buildings"), land.buildings, Theme.buildings),
            (L("Growing"), land.growing, Theme.growing), (L("Animals"), land.animals, Theme.animals),
            (L("Paths and yards"), land.paved, Theme.paved), (L("Open ground"), land.open, Theme.open),
        ].filter { $0.1 > 0.5 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { space in
                let gaps = 2 * Double(max(0, parts.count - 1))
                HStack(spacing: 2) {
                    ForEach(parts, id: \.name) { part in
                        Rectangle().fill(part.colour)
                            .frame(width: max(2, (space.size.width - gaps) * part.area / max(1, land.total)))
                            .help("\(part.name): \(Format.area(part.area))")
                    }
                }
            }
            .frame(height: 12)
            .clipShape(.rect(cornerRadius: 4))
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                ForEach(parts, id: \.name) { part in
                    GridRow {
                        RoundedRectangle(cornerRadius: 3).fill(part.colour).frame(width: 11, height: 11)
                        Text(part.name).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Format.area(part.area)).monospacedDigit().foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        Text(Format.percent(part.area / max(1, land.total))).monospacedDigit().gridColumnAlignment(.trailing)
                    }
                }
            }
            .font(.callout)
        }
    }
}
