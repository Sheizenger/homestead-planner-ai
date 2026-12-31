//
//  YearAndHeat.swift
//  Homestead
//
//  When things are done, and what keeps the house warm.
//

import SwiftUI
import HomesteadEngine

/// The jobs of a year against its twelve months. The bars show when; the names
/// say what, so nothing here is told by colour alone.
struct YearCalendar: View {
    let jobs: [Year.Job]
    let plot: Plot
    /// On paper there is no this month.
    var marksToday = true
    /// Shows the plot as it is in a month, January being 0.
    var show: ((Int) -> Void)?

    private static let names = Calendar.current.veryShortStandaloneMonthSymbols
    private static let whole = Calendar.current.standaloneMonthSymbols
    private static let days = 365.0

    var body: some View {
        if jobs.isEmpty {
            Text(L("Nothing here needs a season.")).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 7) {
                if let growing = Year.growingDays(of: plot) {
                    Text(L("No frost from about %@ to %@: %lld days.", Self.date(growing.start), Self.date(growing.end), growing.days))
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 0) {
                    ForEach(0..<12, id: \.self) { month in
                        let name = Text(Self.names[month]).frame(maxWidth: .infinity)
                            .fontWeight(marksToday && month == Calendar.current.component(.month, from: .now) - 1 ? .bold : .regular)
                        if let show {
                            Button { show(month) } label: { name.padding(.vertical, 3).contentShape(.rect) }
                                .buttonStyle(.plain)
                                .help(L("See the plot in %@", Self.whole[month]))
                                .accessibilityLabel(L("See the plot in %@", Self.whole[month]))
                        } else {
                            name.accessibilityHidden(true)
                        }
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)
                ForEach(jobs) { job in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(L(job.title)).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(Self.span(job)).monospacedDigit().foregroundStyle(.secondary).font(.caption)
                        }
                        .font(.callout)
                        GeometryReader { space in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.track)
                                ForEach(Array(Self.pieces(job).enumerated()), id: \.offset) { _, piece in
                                    Capsule().fill(Theme.bar)
                                        .frame(width: max(5, space.size.width * (piece.upperBound - piece.lowerBound) / Self.days))
                                        .offset(x: space.size.width * piece.lowerBound / Self.days)
                                }
                            }
                        }
                        .frame(height: 5)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// A job that runs over the new year is two bars.
    private static func pieces(_ job: Year.Job) -> [Range<Double>] {
        job.end <= days ? [job.start..<job.end] : [job.start..<days, 0..<min(days, job.end - days)]
    }

    static func span(_ job: Year.Job) -> String { date(Int(job.start)) + " – " + date(Int(job.end)) }

    /// A day of the year, counted from New Year.
    static func date(_ day: Int) -> String {
        let start = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC"), year: 2025, month: 1, day: 1).date ?? .now
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.timeZone = TimeZone(identifier: "UTC") ?? .current
        return start.addingTimeInterval(Double(day % 365) * 86_400).formatted(style)
    }
}

/// A winter's heat four ways, and the one chosen.
struct HeatingCard: View {
    let heat: HeatFigures
    let currency: CurrencyCode
    let choose: (HeatSource) -> Void
    let insulate: (Insulation) -> Void

    var body: some View {
        Card(title: L("Heating and hot water"), note: L("At the full price of electricity: what your own panels cover is off the bill above.")) {
            Picker(L("Walls and windows"), selection: Binding(get: { heat.insulation }, set: insulate)) {
                Text(L("Old and thin")).tag(Insulation.thin)
                Text(L("As in a new house")).tag(Insulation.usual)
                Text(L("Very thick")).tag(Insulation.thick)
            }
            .font(.callout)
            Text(L("%@ of house need about %@ kWh of heat a year, and %@ kW on the coldest days.", Format.area(heat.floorAreaM2), Format.rough(heat.kilowattHours), Format.number(heat.peakKilowatts, digits: 1)))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Text(L("Hot water takes %@ kWh more.", Format.rough(heat.waterKilowattHours)) + (heat.chosen.source != .wood ? "" : " " + (heat.isWaterElectric ? L("With a stove it is warmed by electricity.") : L("Off the grid a boiler in the stove warms it."))))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            if heat.ownWood > 0.05 {
                Text(L("The woodlot gives about %@ m³ of stacked firewood a year once it is grown, already off the price here.", Format.number(heat.ownWood, digits: 1)))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 2) {
                ForEach(heat.options) { option in
                    let isChosen = option.source == heat.chosen.source
                    Button { choose(option.source) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: isChosen ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(isChosen ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
                            Text(L(option.source.label))
                            Spacer(minLength: 6)
                            Text(Self.amount(option)).foregroundStyle(.secondary)
                            Text(Format.money(option.usd, in: currency)).frame(minWidth: 62, alignment: .trailing)
                        }
                        .font(.callout).monospacedDigit()
                        .padding(.vertical, 3)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
    }

    static func amount(_ option: HeatFigures.Option) -> String {
        switch option.source {
        case .gas: return L("%@ m³", Format.rough(option.amount))
        case .wood: return L("%@ m³ stacked", Format.number(option.amount))
        case .heatPump, .electric: return L("%@ kWh", Format.rough(option.amount))
        }
    }
}
