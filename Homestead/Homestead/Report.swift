//
//  Report.swift
//  Homestead
//
//  The plan on paper, on A4: the picture, the drawing to scale, what is under
//  the ground, the figures and the year.
//

import SwiftUI
import AppKit
import HomesteadEngine
import HomesteadCore

enum Report {
    struct Facts {
        let name: String
        let title: String
        let picture: NSImage?
        let figures: PlanStatistics
        let cost: CostEstimate
        let materials: MaterialsTakeoff
        let utilities: UtilityFigures
        let returns: Returns
        let warnings: [Warning]
        let people: Int
        let currency: CurrencyCode
        let plot: Plot
        let variant: Variant
        let jobs: [Year.Job]
        let stages: [BuildStage]
        let budget: Budget?

        init?(model: ProjectModel, variant: Variant, title: String, region: CostRegion, currency: CurrencyCode, picture: NSImage?) {
            guard let figures = model.statistics(for: variant.id, region: region), let cost = model.costEstimate(for: variant.id, region: region),
                  let materials = model.materialsTakeoff(for: variant.id),
                  let returns = model.returns(for: variant.id, region: region),
                  let utilities = model.utilities(for: variant.id, region: region) else { return nil }
            self.name = model.document.name
            self.title = title
            self.picture = picture
            self.figures = figures
            self.cost = cost
            self.materials = materials
            self.utilities = utilities
            self.returns = returns
            self.warnings = model.warnings(for: variant.id)
            self.people = model.effectiveInputs.householdSize
            self.currency = currency
            self.plot = model.document.plot
            self.variant = variant
            self.jobs = model.jobs(for: variant.id, region: region)
            self.stages = model.stages(for: variant.id, region: region)
            self.budget = model.document.budget
        }
    }

    /// A4, or Letter where that is what printers hold.
    static var page: CGSize { Format.isUS ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842) }

    static func pdf(_ facts: Facts) -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: page)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        var count = 0
        func sheet(_ content: some View, drawing: SitePlan? = nil) {
            count += 1
            let foot = HStack { Text(facts.name).lineLimit(1); Spacer(); Text("\(count)").monospacedDigit() }
                .font(.system(size: 8)).foregroundStyle(.secondary).padding(.horizontal, side).padding(.bottom, 20)
            let renderer = ImageRenderer(content: content.frame(width: page.width, height: page.height, alignment: .top).overlay(alignment: .bottom) { foot }.background(.white).environment(\.colorScheme, .light))
            renderer.render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                // Straight onto the page, so that it is lines and not a picture
                // of them, and to scale.
                if let drawing { ink(drawing, in: context) }
                context.endPDFPage()
            }
        }
        sheet(FirstPage(facts: facts))
        let words = SitePlan.Words(length: { Format.number($0 * Format.lengthFactor, digits: 1) }, north: L("N"))
        let rows = (facts.variant.objects.count + 1) / 2
        let room = Size(width: 515, height: page.height - margin - drawingTop - 24 - 14 * Double(rows))
        let layout = SitePlan(plot: facts.plot, variant: facts.variant, on: room, words: words)
        sheet(DrawingPage(facts: facts, drawing: layout), drawing: layout)
        sheet(SecondPage(facts: facts))
        sheet(HarvestPage(facts: facts))
        for part in IssuesPage.parts(of: facts.warnings) { sheet(IssuesPage(facts: facts, warnings: part)) }
        if !facts.stages.isEmpty { sheet(StagesPage(facts: facts)) }
        let services = SitePlan(plot: facts.plot, variant: facts.variant, subject: .services, on: Size(width: wide, height: page.height - 342), words: words)
        sheet(ServicesPage(facts: facts, drawing: services), drawing: services)
        // As many as the paper is tall for.
        let most = Int((page.height - 160) / 30)
        for from in stride(from: 0, to: facts.jobs.count, by: most) { sheet(YearPage(facts: facts, jobs: Array(facts.jobs[from..<min(facts.jobs.count, from + most)]))) }
        context.closePDF()
        return data as Data
    }

    private static let margin = 40.0
    /// Every page is as wide as the text on A4, whatever the paper.
    private static let wide = 515.0
    private static var side: Double { (page.width - wide) / 2 }
    /// How far down the page a drawing starts, below its title.
    private static let drawingTop = 84.0

    /// The marks of a drawing, in ink.
    private static func ink(_ drawing: SitePlan, in context: CGContext) {
        func colour(_ ink: SitePlan.Ink) -> CGColor {
            let hex = Int((SitePlan.colours[ink] ?? "#000000").dropFirst(), radix: 16) ?? 0
            return CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        // A PDF page counts up from the bottom.
        func at(_ p: Point) -> CGPoint { CGPoint(x: side + p.x, y: page.height - drawingTop - p.y) }
        context.saveGState()
        context.setLineJoin(.round)
        for mark in drawing.marks {
            switch mark {
            case let .area(points, fill, line, width):
                guard points.count > 2 else { continue }
                let path = CGMutablePath()
                path.addLines(between: points.map(at))
                path.closeSubpath()
                if let fill { context.setFillColor(colour(fill)); context.addPath(path); context.fillPath() }
                if let line { context.setStrokeColor(colour(line)); context.setLineWidth(width); context.addPath(path); context.strokePath() }
            case let .line(points, ink, width, dashed):
                context.setStrokeColor(colour(ink))
                context.setLineWidth(width)
                context.setLineDash(phase: 0, lengths: dashed ? [4, 3] : [])
                context.addLines(between: points.map(at))
                context.strokePath()
                context.setLineDash(phase: 0, lengths: [])
            case let .text(text, place, size, angle, bold):
                let words = NSAttributedString(string: text, attributes: [
                    .font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                    .foregroundColor: NSColor(cgColor: colour(.text)) ?? .black,
                ])
                let line = CTLineCreateWithAttributedString(words)
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                context.saveGState()
                let middle = at(place)
                context.translateBy(x: middle.x, y: middle.y)
                context.rotate(by: -angle * .pi / 180)
                context.textMatrix = .identity
                // Capitals and figures are some seven tenths of the size tall.
                context.textPosition = CGPoint(x: -width / 2, y: -size * 0.36)
                CTLineDraw(line, context)
                context.restoreGState()
            }
        }
        context.restoreGState()
    }

    private struct Title: View {
        let text: String
        let note: String

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.system(size: 17, weight: .semibold))
                Text(note).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The drawing to scale, and the list its numbers refer to.
    private struct DrawingPage: View {
        let facts: Facts
        let drawing: SitePlan

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Title(text: L("Site plan"), note: facts.name + " · " + L("Lengths in %@. Print at full size to measure from it.", Format.lengthUnit))
                Color.clear.frame(height: drawing.size.height + drawingTop - margin - 38)
                Spacer(minLength: 0)
                let half = (drawing.items.count + 1) / 2
                HStack(alignment: .top, spacing: 24) {
                    column(drawing.items.prefix(half))
                    column(drawing.items.dropFirst(half))
                }
            }
            .font(.system(size: 9))
            .padding(.vertical, margin).padding(.horizontal, side)
        }

        private func column(_ items: ArraySlice<SitePlan.Item>) -> some View {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    HStack(spacing: 5) {
                        Text(item.number, format: .number).fontWeight(.semibold).frame(width: 15, alignment: .trailing)
                        Text(L(item.label) + (item.isExisting ? " · " + L("already there") : "")).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(item.isOnRoof ? L("on the roof") : Format.number(item.width * Format.lengthFactor, digits: 1) + " × " + Format.number(item.depth * Format.lengthFactor, digits: 1))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .frame(height: 14)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private struct ServicesPage: View {
        let facts: Facts
        let drawing: SitePlan

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Title(text: L("Under the ground"), note: L("The ground here freezes to %@. House water runs %@ below that, drains fall 2 in every 100.", Format.metres(facts.utilities.frostM), Format.metres(0.5)))
                Color.clear.frame(height: drawing.size.height + drawingTop - margin - 38)
                Spacer(minLength: 0)
                UtilityRuns(figures: facts.utilities, currency: facts.currency)
            }
            .font(.system(size: 9))
            .padding(.vertical, margin).padding(.horizontal, side)
        }
    }

    /// What comes out of the ground and what goes into it, all of it.
    private struct HarvestPage: View {
        let facts: Facts

        var body: some View {
            let food = facts.figures.food, energy = facts.figures.energy, water = facts.figures.water
            VStack(alignment: .leading, spacing: 18) {
                Title(text: L("What it gives and what it takes"), note: L("%@ of a year’s calories for people here: %@", Format.percent(food.coverage), Format.number(Double(facts.people))))
                HStack(alignment: .top, spacing: 24) {
                    Card(title: L("Harvest"), note: L("Bars compare calories.")) {
                        RankedBars(rows: food.crops.prefix(18).map { .init(id: $0.typeId, name: L($0.label), amount: $0.kilocalories, figure: Format.weight($0.kilograms)) })
                    }
                    VStack(spacing: 18) {
                        Card(title: L("Power")) {
                            if energy.produced > 0 { MonthBars(months: energy.months) }
                            RankedBars(rows: energy.uses.map { .init(id: $0.key, name: L($0.label), amount: $0.amount, figure: L("%@ kWh", Format.rough($0.amount))) })
                        }
                        Card(title: L("Water")) {
                            RankedBars(rows: water.uses.map { .init(id: $0.key, name: L($0.label), amount: $0.amount, figure: Format.volume($0.amount)) })
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 10))
            .padding(.vertical, margin).padding(.horizontal, side)
        }
    }

    /// Every one of them: a list that ends at the eighth without a word reads
    /// as if there were no ninth.
    private struct IssuesPage: View {
        let facts: Facts
        let warnings: [Warning]

        static func parts(of warnings: [Warning]) -> [[Warning]] {
            stride(from: 0, to: warnings.count, by: 18).map { Array(warnings[$0..<min(warnings.count, $0 + 18)]) }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Title(text: L("Issues"), note: facts.name)
                ForEach(warnings, id: \.id) { warning in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: warning.severity.symbol).foregroundStyle(warning.severity.colour)
                        Text(warning.localisedMessage).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 10))
            .padding(.vertical, margin).padding(.horizontal, side)
        }
    }

    /// What to build in what order.
    private struct StagesPage: View {
        let facts: Facts

        var body: some View {
            let years = facts.budget.map { Stages.years(of: facts.stages, on: $0) } ?? [:]
            VStack(alignment: .leading, spacing: 14) {
                Title(text: L("Stage by stage"), note: facts.name)
                ForEach(Array(facts.stages.enumerated()), id: \.element.id) { index, stage in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(index + 1). " + L(stage.kind.title)).font(.system(size: 12, weight: .semibold))
                            if let when = StagesCard.when(years[stage.kind]) { Text(when).foregroundStyle(.secondary) }
                            Spacer()
                            Text(Format.money(stage.costUsd, in: facts.currency)).fontWeight(.semibold).monospacedDigit()
                        }
                        let half = (stage.items.count + 1) / 2
                        HStack(alignment: .top, spacing: 24) {
                            column(stage.items.prefix(half))
                            column(stage.items.dropFirst(half))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 9))
            .padding(.vertical, margin).padding(.horizontal, side)
        }

        private func column(_ items: ArraySlice<BuildStage.Item>) -> some View {
            VStack(spacing: 3) {
                ForEach(items) { item in
                    HStack { Text(L(item.label)).lineLimit(1); Spacer(minLength: 6); Text(Format.money(item.costUsd, in: facts.currency)).monospacedDigit().foregroundStyle(.secondary) }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private struct YearPage: View {
        let facts: Facts
        let jobs: [Year.Job]

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Title(text: L("The year"), note: facts.name)
                YearCalendar(jobs: jobs, plot: facts.plot, marksToday: false)
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(.vertical, margin).padding(.horizontal, side)
        }
    }

    private struct FirstPage: View {
        let facts: Facts

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(facts.name).font(.system(size: 24, weight: .semibold))
                    Text(facts.title + " · " + Format.area(facts.figures.land.total)).foregroundStyle(.secondary)
                }
                if let picture = facts.picture {
                    Image(nsImage: picture).resizable().scaledToFill()
                        .frame(width: wide, height: page.height - 522).clipShape(.rect(cornerRadius: 8))
                }
                HStack(alignment: .top, spacing: 8) {
                    Tile(title: L("Food"), value: Format.percent(facts.figures.food.coverage), note: L("of a year’s calories"), symbol: "fork.knife")
                    Tile(title: L("Work"), value: L("%@ h", Format.number(facts.figures.labour.hoursPerWeek)), note: L("a week, over the year"), symbol: "clock")
                    Tile(title: L("Water"), value: Format.volume(facts.figures.water.demand), note: L("a year"), symbol: "drop.fill")
                    Tile(title: L("To build"), value: Format.money(facts.cost.constructionTotalUsd, in: facts.currency), note: L("without the land"), symbol: "hammer.fill")
                }
                HStack(alignment: .top, spacing: 24) {
                    Card(title: L("Land")) { LandUse(land: facts.figures.land) }
                    Card(title: L("Harvest"), note: L("Bars compare calories.")) {
                        RankedBars(rows: facts.figures.food.crops.prefix(6).map {
                            .init(id: $0.typeId, name: L($0.label), amount: $0.kilocalories, figure: Format.weight($0.kilograms))
                        })
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(.vertical, margin).padding(.horizontal, side)
        }
    }

    private struct SecondPage: View {
        let facts: Facts

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                Card(title: L("Cost")) {
                    // In two columns: a farm has more kinds of things than a
                    // page has lines.
                    let half = (facts.cost.rows.count + 1) / 2
                    HStack(alignment: .top, spacing: 24) {
                        lines(Array(costs.prefix(half)))
                        lines(Array(costs.dropFirst(half)))
                    }
                    line(L("Total to build"), Format.money(facts.cost.constructionTotalUsd, in: facts.currency)).fontWeight(.semibold)
                    line(L("Gives back in a year, less its upkeep"), Format.money(facts.returns.netUsd, in: facts.currency))
                }
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 18) {
                        Card(title: L("Bills")) {
                            lines(bills)
                            line(L("A year"), Format.money(facts.utilities.billUsd, in: facts.currency)).fontWeight(.semibold)
                            lines([
                                (L("Connection"), L("%@ kW", Format.number(facts.utilities.demandKilowatts.rounded(.up)))),
                                (L("Ground freezes to"), Format.metres(facts.utilities.frostM)),
                            ])
                        }
                        Card(title: L("Land")) {
                            lines([
                                (L("Built on"), Format.area(facts.figures.land.buildings)),
                                (L("Growing"), Format.area(facts.figures.land.growing)),
                                (L("Open ground"), Format.area(facts.figures.land.open)),
                            ])
                        }
                    }
                    Card(title: L("Materials")) {
                        lines(materials)
                    }
                }
                Spacer(minLength: 0)
                Text(L("Rough planning figures from typical prices and a fixed exchange rate, not a quote.") + " " + L("A guide, not a permit: check every distance against your local rules before building.") + " Homestead " + Release.current + ".")
                    .font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .font(.system(size: 11))
            .padding(.vertical, margin).padding(.horizontal, side)
        }

        private typealias Line = (String, String)

        private var costs: [Line] { facts.cost.rows.map { row -> Line in (L(row.label), Format.money(row.installUsd, in: facts.currency)) } }

        private var bills: [Line] {
            var all: [Line] = [
                (L("Electricity"), Format.money(facts.utilities.electricityUsd, in: facts.currency)),
                (L("Water"), Format.money(facts.utilities.waterUsd, in: facts.currency)),
            ]
            if facts.utilities.fuelUsd > 0, let heat = facts.utilities.heat { all.append((L(heat.chosen.source.label), Format.money(facts.utilities.fuelUsd, in: facts.currency))) }
            return all
        }

        private var materials: [Line] {
            let fences = facts.materials.fences.map { fence -> Line in (MaterialNames.fence(fence), Format.metres(fence.lengthM)) }
            let paths = facts.materials.paths.map { path -> Line in (MaterialNames.path(path.group), Format.area(path.areaM2)) }
            return fences + paths
        }

        private func lines(_ rows: [Line]) -> some View {
            VStack(spacing: 4) { ForEach(rows.indices, id: \.self) { index in line(rows[index].0, rows[index].1) } }
                .frame(maxWidth: .infinity)
        }

        private func line(_ name: String, _ figure: String) -> some View {
            HStack { Text(name); Spacer(minLength: 6); Text(figure).monospacedDigit().foregroundStyle(.secondary) }
        }
    }
}
