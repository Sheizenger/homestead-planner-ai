import Foundation
import Testing
@testable import HomesteadCore
@testable import HomesteadEngine

/// The film in the README ends on four figures, of the very plan it shows.
/// They are what the app would say today.
@Test func theFilmTellsTheTruth() throws {
    let viewer = URL(filePath: #filePath).appending(path: "../../../../viewer").standardizedFileURL
    let film = try String(contentsOf: viewer.appending(path: "film.cjs"), encoding: .utf8)
    let plan = try JSONDecoder().decode(ViewerPlan.self, from: Data(contentsOf: viewer.appending(path: "plans/riverside.json")))

    var plot = Plot(boundary: plan.boundary.map { Point(x: $0.x, y: $0.y) }, climateZone: .temperate)
    plot.waterfront = Waterfront(type: .river, edge: .north, widthM: 11, flowSpeedMps: 1.2)
    let objects = plan.objects.map { it -> PlanObject in
        let category = ObjectLibrary[it.type]!.category
        var metadata: [String: JSONValue] = [:]
        if let animals = it.animals { metadata["animalCount"] = .number(Double(animals)) }
        if it.roofOf != nil { metadata["roofMounted"] = .bool(true) }
        return PlanObject(id: it.id, typeId: it.type, category: category, transform: Transform(x: it.x, y: it.y, width: it.w, height: it.d, rotationDeg: it.rot), label: it.label, layerId: category, metadata: metadata)
    }
    let region = CostData.region(id: "custom")
    let figures = Statistics.compute(objects: objects, paths: [], plot: plot, household: 4, climate: .temperate, soil: .loam, region: region)
    let bills = Utilities.figures(objects: objects, plot: plot, services: [], statistics: figures, household: 4, region: region)
    let tiles = [
        "\(Int((figures.food.coverage * 100).rounded()))%", "\(Int((figures.energy.independence * 100).rounded()))%",
        "\(Int(figures.labour.hoursPerWeek.rounded())) h", "$" + (Int((bills.billUsd / 10).rounded()) * 10).formatted(.number.locale(Locale(identifier: "en_US"))),
    ]
    let missing = tiles.filter { !film.contains("['\($0)', ") }
    #expect(missing.isEmpty, "the film ought to say \(tiles)")
}
