//  Generates a plan and prints the JSON the app hands its 3D renderer.
//
//  The app target cannot be built on Linux, but the renderer is a web page and
//  runs anywhere: open Homestead/Homestead/SceneViewer.html in a browser and
//  call `homestead.setPlan(…)` with this.
//
//      swift run scene-dump 60 45 --water lake --edge west > plan.json
//      swift run scene-dump --say "10 соток у озера, дом 8х10, баня" > plan.json

import Foundation
import HomesteadEngine
import HomesteadCore

var arguments = CommandLine.arguments
@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: "--" + name), index + 1 < arguments.count else { return nil }
    let value = arguments[index + 1]
    arguments.removeSubrange(index...(index + 1))
    return value
}
let seed = Int(option("seed") ?? "") ?? 7
let mode = PlanningMode(rawValue: option("mode") ?? "") ?? .beautyBalanced
let waterName = option("water") ?? "river"
let edgeName = option("edge") ?? "north"
let slopeDrop = Double(option("slope") ?? "")
let fence = FenceStyle(rawValue: option("fence") ?? ""), street = FenceStyle(rawValue: option("street") ?? "")
let isLHouse = option("house") == "lshape"
let size = option("brief") ?? "full"
let said = option("say")
let wantsMeadow = arguments.contains("--meadow")
let showsFigures = arguments.contains("--figures")
arguments.removeAll { $0.hasPrefix("--") }
let width = Double(arguments.dropFirst().first ?? "") ?? 52
let depth = Double(arguments.dropFirst(2).first ?? "") ?? 40

var inputs = StructuredInputs()
inputs.householdSize = 4
inputs.crops = ["potato", "vegetable", "grain", "berries", "orchard", "vineyard", "greenhouse", "raised-beds"]
inputs.animals = [AnimalRequest(type: "goats", count: 6), AnimalRequest(type: "poultry", count: 12)]
inputs.infrastructure = [
    "solar", "well", "septic", "water-tank", "compost", "cellar", "woodshed",
    "garage", "barn", "pool", "gazebo", "apiary", "banya", "smokehouse", "workshop",
]

if size == "small" {
    inputs.householdSize = 2
    inputs.crops = ["vegetable", "berries", "greenhouse"]
    inputs.animals = [AnimalRequest(type: "poultry", count: 6)]
    inputs.infrastructure = ["garage", "well", "septic", "solar", "gazebo"]
} else if size == "waterside" {
    inputs.infrastructure += ["dock", "micro-hydro", "generator", "rainwater-cistern"]
    inputs.crops += ["hydroponic", "vertical-beds"]
}
if wantsMeadow { inputs.crops += ["hay", "woodlot"] }
if isLHouse { inputs.houseShape = .lshape }

var plot = Plot(
    boundary: [
        Point(x: 0, y: 0), Point(x: width, y: 0),
        Point(x: width, y: depth), Point(x: 0, y: depth),
    ],
    waterfront: WaterfrontType(rawValue: waterName).map {
        Waterfront(type: $0, edge: PlotEdge(rawValue: edgeName) ?? .north, widthM: 11, flowSpeedMps: 1.2)
    },
    elevation: slopeDrop.map { PlotElevation(highEdge: .south, dropM: $0) }
)
if fence != nil || street != nil { plot.enclosure = Enclosure(style: fence ?? .rails, street: street) }
var brief = Brief(structuredInputs: inputs)
if let said {
    // In somebody's own words, as on the first screen.
    let model = ProjectModel(document: .blank(name: "", widthM: 60, heightM: 45))
    model.fillIn(from: said)
    plot = model.document.plot
    brief = model.document.brief
}
let layout = Generate.variant(plot: plot, brief: brief, mode: mode, seed: seed)
let variant = Variant(generated: layout, plot: plot, brief: brief)

if showsFigures {
    // What the panel beside the 3D view would say, for captions.
    var document = PlanDocument.blank(name: "Figures", widthM: width, heightM: depth)
    document.plot = plot
    document.brief = brief
    let model = ProjectModel(document: document), region = CostData.costRegions[0]
    let id = model.append(layout, plot: plot, brief: brief)
    if let figures = model.statistics(for: id, region: region), let pipes = model.utilities(for: id, region: region), let cost = model.costEstimate(for: id, region: region) {
        print("food \(figures.food.coverage) energy \(figures.energy.coverage) water \(figures.water.demand) work \(figures.labour.hoursPerWeek)")
        for warning in model.warnings(for: id) { print("\(warning.severity.rawValue): \(warning.message)") }
        if arguments.contains("everything") { dump(figures); dump(pipes) }
        print("used \(pipes.used) made \(pipes.made) bill \(pipes.billUsd) saved \(pipes.savedUsd) lay \(pipes.installUsd) build \(cost.constructionTotalUsd) region \(region.id)")
    }
    exit(0)
}
print(try ViewerPlan(plot: plot, variant: variant).json())
