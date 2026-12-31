import Foundation
import Testing
@testable import HomesteadCore
@testable import HomesteadEngine

/// The weather of a place, and what follows from it. The figures to compare
/// with are the usual ones of handbooks for these towns.
struct WeatherTests {
    private func plot(_ town: String) throws -> Plot {
        let place = try #require(Place.all.first { $0.name == town })
        var plot = Plot(boundary: PlotShape.rectangle(width: 50, height: 40))
        plot.site = place.site; plot.climateZone = place.climate
        return plot
    }
    private func object(_ type: String, _ w: Double, _ h: Double, _ metadata: [String: JSONValue] = [:]) -> PlanObject {
        let category = ObjectLibrary[type]!.category
        return PlanObject(id: "obj-\(type)", typeId: type, category: category, transform: Transform(x: 20, y: 20, width: w, height: h), label: type, layerId: category, metadata: metadata)
    }
    private func figures(_ objects: [PlanObject], _ plot: Plot, people: Int = 4) -> PlanStatistics {
        Statistics.compute(objects: objects, paths: [], plot: plot, household: people, climate: plot.climateZone, soil: .loam)
    }

    @Test func everyTownHasAWholeYear() {
        for place in Place.all {
            #expect([place.warmth, place.rain, place.sun, place.thirst].allSatisfy { $0.count == 12 }, Comment(rawValue: place.name))
            let isDry = (place.rain + place.sun + place.thirst).allSatisfy { $0 >= 0 }
            #expect(isDry && (550...2_100).contains(place.site.sunHours!) && (60...3_000).contains(place.site.rainMm!), Comment(rawValue: place.name))
            #expect((250...2_300).contains(place.thirst.reduce(0, +)), Comment(rawValue: place.name))
        }
    }

    /// The equation in Swift against the table, which was worked out apart
    /// from it, by what NASA says of Moscow in July.
    @Test func theEquationAgreesWithTheTable() {
        // FAO-56, example 17: Bangkok in April, 5.7 mm a day.
        let bangkok = Weather.thirst(warmth: 30.2, dew: 24.6, wind: 2, light: 22.7, latitude: 13.73, month: 3)
        #expect(abs(bangkok - 5.7) < 0.5, Comment(rawValue: "\(bangkok)"))
    }

    @Test func dryPlacesAreWateredAndWetOnesHardly() throws {
        func depth(_ town: String) throws -> Double { Weather.of(try plot(town)).irrigation.reduce(0, +) }
        #expect((30...160).contains(try depth("Moscow")))
        #expect((150...300).contains(try depth("Berlin")))
        #expect((450...750).contains(try depth("Madrid")))
        #expect((600...950).contains(try depth("Tashkent")))
        let january = Weather.of(try plot("Moscow")).irrigation[0]
        #expect(january == 0)
    }

    /// Winter lies across the new year, so nothing may be counted twice there,
    /// and south of the equator the summer does.
    @Test func theOtherHalfOfTheWorld() throws {
        var south = try plot("Madrid"), turned = south.site!
        for path in [\Site.warmth, \Site.rain, \Site.sun, \Site.thirst] { turned[keyPath: path] = turned[keyPath: path].map { Array($0[6...] + $0[..<6]) } }
        south.site = turned
        let a = Weather.of(try plot("Madrid")).irrigation, b = Weather.of(south).irrigation
        #expect(abs(a.reduce(0, +) - b.reduce(0, +)) < 25)
        #expect(b[0] > 100 && b[6] == 0)
    }

    @Test func whatRipensWhere() throws {
        func share(_ type: String, _ town: String) throws -> Double { Weather.ripens(type, Year.warmth(of: try plot(town))) }
        #expect(try share("vineyard", "Krasnodar") == 1 && share("vineyard", "Arkhangelsk") < 0.05)
        #expect(try share("vineyard", "Moscow") < 0.5 && share("orchard-trees", "Moscow") > 0.9)
        #expect(try share("orchard-trees", "Murmansk") < 0.1 && share("grain-field", "Murmansk") < 0.1)
        let vines = figures([object("vineyard", 10, 10)], try plot("Murmansk"))
        #expect(vines.food.crops.isEmpty)
        let warnings = Warnings.ripeningWarnings(plot: try plot("Novosibirsk"), objects: [object("vineyard", 10, 10), object("potato-area", 10, 10)])
        #expect(warnings.map(\.id) == ["warn-ripening-vineyard"])
    }

    /// More heat never means less, up to where it is enough.
    @Test func warmerGrowsMore() {
        let base = Year.warmth(of: Plot(boundary: PlotShape.rectangle(width: 10, height: 10)))
        var last = -1.0
        for step in stride(from: -14.0, through: 6, by: 0.5) {
            let now = Weather.growth(base.map { $0 + step }, most: 1)
            #expect(now >= last - 1e-9 && now <= 1)
            last = now
        }
        #expect(last == 1)
    }

    /// A tank gives no more than it catches, than is wanted, or than it can
    /// hold as often as it fills.
    @Test func aTankIsNoBiggerThanItIs() throws {
        let caught = [Double](repeating: 8, count: 12), wanted = [0, 0, 0, 0, 20, 30, 40, 30, 10, 0, 0, 0].map(Double.init)
        let small = Cistern.gives(caught: caught, wanted: wanted, holds: 1), large = Cistern.gives(caught: caught, wanted: wanted, holds: 60)
        #expect(zip(small, wanted).allSatisfy { $0 <= $1 + 1e-9 })
        #expect(small.reduce(0, +) < large.reduce(0, +) && large.reduce(0, +) <= caught.reduce(0, +) + 1e-9)
        #expect(small[6] <= 8 + 1e-9)
        #expect(Cistern.gives(caught: caught, wanted: wanted, holds: 0).allSatisfy { $0 == 0 })

        let berlin = try plot("Berlin"), beds = [object("house", 12, 10), object("vegetable-area", 10, 20)]
        let without = figures(beds, berlin).water, with = figures(beds + [object("rainwater-cistern", 2.5, 2.5)], berlin).water
        #expect(without.rainUsed == 0 && with.rainUsed > 5 && with.rainUsed < with.roofCatch * 0.7)
        #expect(abs(with.months.reduce(0, +) - with.demand) < 1e-6)
        #expect(with.months[6] > with.months[0] * 1.5)
    }

    /// Nobody lives on two tons of plums.
    @Test func thereIsAnEndToPlums() throws {
        let berlin = try plot("Berlin")
        let orchard = figures([object("orchard-trees", 40, 40)], berlin, people: 2).food, half = figures([object("orchard-trees", 28, 28)], berlin, people: 2).food
        #expect(orchard.kilocalories > half.kilocalories * 1.9)
        #expect(abs(orchard.coverage - half.coverage) < 1e-9 && orchard.coverage < 0.15)
        let fruit = try #require(orchard.supplies.first)
        #expect(orchard.supplies.count == 1 && fruit.dish == .fruit && abs(fruit.spare - (fruit.kilograms - 400)) < 1e-6)
        // Summer by summer it comes to the same.
        #expect(abs(Growth.coverage(orchard).last! - orchard.coverage) < 1e-9)
        #expect(Growth.coverage(orchard).allSatisfy { $0 <= orchard.coverage + 1e-9 })
    }

    /// "Без электричества" is a plan with its own, and the switch does the same.
    @MainActor @Test func aPlotWithNoGrid() throws {
        for text in ["дом на 10 сотках без электричества", "дом, огород, света нет", "автономный дом под Калугой", "off-grid house on 2 acres", "a house off the grid", "cabin with no electricity"] {
            #expect(LandWords.read(text).isOffGrid, Comment(rawValue: text))
        }
        for text in ["дом с автономной канализацией", "дом, есть электричество", "дом без газа", "house with mains electricity", "no gas, a house on the grid", "светлый дом"] {
            #expect(!LandWords.read(text).isOffGrid, Comment(rawValue: text))
        }
        let model = ProjectModel(document: .blank(name: "", widthM: 40, heightM: 50))
        model.fillIn(from: "дом на 20 сотках без электричества")
        #expect(!model.document.plot.gridPower && Set(model.effectiveInputs.infrastructure).isSuperset(of: ["solar", "generator"]))
        model.updateStructuredInputs { $0.gridPower = true }
        #expect(model.document.plot.gridPower)
    }

    /// Plans saved before the months were known count by the year's totals.
    @Test func anOlderPlanStillHasItsWeather() throws {
        var old = try plot("Moscow")
        old.site?.rain = nil; old.site?.sun = nil; old.site?.thirst = nil
        let weather = Weather.of(old)
        #expect(abs(weather.rainYear - old.site!.rainMm!) < 1e-6 && abs(weather.sunYear - old.site!.sunHours!) < 1e-6)
        let saved = try JSONDecoder().decode(Site.self, from: Data(#"{"name":"X","freezing":600,"rainMm":700,"sunHours":950}"#.utf8))
        #expect(saved.rain == nil && saved.rainMm == 700)
    }
}
