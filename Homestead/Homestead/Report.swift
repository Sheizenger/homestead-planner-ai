//
//  Report.swift
//  Homestead
//
//  The plan on paper: the picture and the figures, on two A4 pages.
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
        let warnings: [Warning]
        let people: Int
        let currency: CurrencyCode

        init?(model: ProjectModel, variant: Variant, title: String, region: CostRegion, currency: CurrencyCode, picture: NSImage?) {
            guard let figures = model.statistics(for: variant.id), let cost = model.costEstimate(for: variant.id, region: region),
                  let materials = model.materialsTakeoff(for: variant.id),
                  let utilities = model.utilities(for: variant.id, region: region) else { return nil }
            self.name = model.document.name
            self.title = title
            self.picture = picture
            self.figures = figures
            self.cost = cost
            self.materials = materials
            self.utilities = utilities
            self.warnings = model.warnings(for: variant.id)
            self.people = model.effectiveInputs.householdSize
            self.currency = currency
        }
    }

    static let page = CGSize(width: 595, height: 842)

    static func pdf(_ facts: Facts) -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: page)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        for sheet in [AnyView(FirstPage(facts: facts)), AnyView(SecondPage(facts: facts))] {
            let renderer = ImageRenderer(content: sheet.frame(width: page.width, height: page.height).background(.white).environment(\.colorScheme, .light))
            renderer.render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
            }
        }
        context.closePDF()
        return data as Data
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
                        .frame(width: 515, height: 320).clipShape(.rect(cornerRadius: 8))
                }
                HStack(spacing: 8) {
                    Tile(title: L("Food"), value: Format.percent(facts.figures.food.coverage), note: L("of a year’s calories"), symbol: "fork.knife")
                    Tile(title: L("Work"), value: L("%@ h", Format.number(facts.figures.labour.hoursPerWeek)), note: L("a week, over the year"), symbol: "clock")
                    Tile(title: L("Water"), value: Format.volume(facts.figures.water.demand), note: L("a year"), symbol: "drop.fill")
                    Tile(title: L("To build"), value: Format.money(facts.cost.constructionTotalUsd, in: facts.currency), note: L("without the land"), symbol: "hammer.fill")
                }
                HStack(alignment: .top, spacing: 24) {
                    Card(title: L("Land")) { LandUse(land: facts.figures.land) }
                    Card(title: L("Harvest")) {
                        RankedBars(rows: facts.figures.food.crops.prefix(6).map {
                            .init(id: $0.typeId, name: L($0.label), amount: $0.kilocalories, figure: Format.weight($0.kilograms))
                        })
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(40)
        }
    }

    private struct SecondPage: View {
        let facts: Facts

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 24) {
                    Card(title: L("Cost")) {
                        ForEach(facts.cost.rows, id: \.label) { line(L($0.label), Format.money($0.installUsd, in: facts.currency)) }
                        line(L("Total to build"), Format.money(facts.cost.constructionTotalUsd, in: facts.currency)).fontWeight(.semibold)
                    }
                    Card(title: L("Materials")) {
                        ForEach(facts.materials.fences, id: \.fenceType) { line(MaterialNames.fence($0.fenceType), Format.metres($0.lengthM)) }
                        ForEach(facts.materials.paths, id: \.group) { line(MaterialNames.path($0.group), Format.area($0.areaM2)) }
                    }
                }
                HStack(alignment: .top, spacing: 24) {
                    Card(title: L("Under the ground")) { UtilityRuns(figures: facts.utilities, currency: facts.currency) }
                    Card(title: L("Bills")) {
                        line(L("Electricity"), Format.money(facts.utilities.electricityUsd, in: facts.currency))
                        line(L("Water"), Format.money(facts.utilities.waterUsd, in: facts.currency))
                        line(L("A year"), Format.money(facts.utilities.billUsd, in: facts.currency)).fontWeight(.semibold)
                        line(L("Connection"), L("%@ kW", Format.number(facts.utilities.demandKilowatts.rounded(.up))))
                        line(L("Ground freezes to"), Format.metres(facts.utilities.frostM))
                    }
                }
                Card(title: L("Footprints")) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 4) {
                        ForEach(Array(facts.materials.structures.enumerated()), id: \.offset) { _, item in line(L(item.label), Format.area(item.areaM2)) }
                    }
                }
                if !facts.warnings.isEmpty {
                    Card(title: L("Issues")) { ForEach(facts.warnings.prefix(8), id: \.id) { Text("• " + $0.localisedMessage).fixedSize(horizontal: false, vertical: true) } }
                }
                Spacer(minLength: 0)
                Text(L("Rough planning figures from typical prices and a fixed exchange rate, not a quote.") + " " + L("A guide, not a permit: check every distance against your local rules before building."))
                    .font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .font(.system(size: 11))
            .padding(40)
        }

        private func line(_ name: String, _ figure: String) -> some View {
            HStack { Text(name); Spacer(minLength: 6); Text(figure).monospacedDigit().foregroundStyle(.secondary) }
        }
    }
}
