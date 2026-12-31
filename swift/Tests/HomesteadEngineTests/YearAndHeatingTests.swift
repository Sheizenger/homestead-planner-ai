import Testing
import Foundation
@testable import HomesteadEngine

private let moscow = [-10.7, -9.6, -4.1, 4.2, 12.6, 16.0, 19.0, 17.2, 11.5, 4.2, -2.2, -7.7]
private let seville = [10.9, 12.1, 14.5, 16.9, 21, 25.5, 28.6, 28.6, 24.7, 20.3, 14.5, 11.6]
private let canberra = [21.0, 20, 17.5, 13, 9, 6.5, 5.5, 7, 10, 13, 16, 19]

private func plot(_ warmth: [Double]?, _ zone: ClimateZone = .temperate) -> Plot {
    var plot = Plot(boundary: PlotShape.rectangle(width: 40, height: 40), climateZone: zone)
    if let warmth { plot.site = Site(name: "", freezing: 0, warmth: warmth) }
    return plot
}

private func object(_ type: String, _ width: Double, _ height: Double, floors: Int = 1) -> PlanObject {
    PlanObject(id: type, typeId: type, category: ObjectLibrary[type]!.category, transform: Transform(x: 20, y: 20, width: width, height: height), label: "", locked: false, layerId: ObjectLibrary[type]!.category, metadata: floors > 1 ? ["floors": .number(Double(floors))] : [:])
}

struct YearTests {
    @Test func degreeDaysAreTheOnesInTheCodes() {
        // SP 131.13330 gives Moscow about 4,600-4,900 for its heating season.
        #expect((4_500...5_100).contains(Year.degreeDays(moscow)))
        #expect(Year.degreeDays(seville) < 900)
        // A winter of ten degrees is not a summer: stoves are lit in Melbourne.
        #expect((500...1_100).contains(Year.degreeDays([20, 20, 18, 15, 12, 10, 9, 10, 12, 14, 16, 18])))
        #expect(Year.degreeDays([25, 25, 25, 25, 25, 25, 25, 25, 25, 25, 25, 25]) == 0)
    }

    @Test func frostsStopInMayInMoscow() throws {
        let days = try #require(Year.growingDays(of: plot(moscow)))
        #expect((120...140).contains(days.start), "the first half of May: \(days.start)")
        #expect((255...280).contains(days.end), "late September: \(days.end)")
    }

    /// In the south the summer runs over the new year.
    @Test func theOtherHalfOfTheWorld() throws {
        let garden = [object("vegetable-area", 10, 10)]
        let days = try #require(Year.growingDays(of: plot(canberra)))
        #expect(days.start > 255 && days.end < 150)
        let planting = try #require(Year.jobs(objects: garden, plot: plot(canberra)).first { $0.title == "Plant out seedlings" })
        #expect(planting.months.allSatisfy { [8, 9, 10].contains($0) }, "\(planting.months)")
    }

    @Test(arguments: ClimateZone.allCases) func everyJobIsWithinItsYear(_ zone: ClimateZone) {
        let everything = ObjectLibrary.all.map { object($0.id, 5, 5) }
        let jobs = Year.jobs(objects: everything, plot: plot(nil, zone))
        #expect(jobs.count > 15)
        for job in jobs {
            #expect(job.start >= 0 && job.start < 366 && job.end > job.start && job.end - job.start < 366, "\(zone) \(job)")
            #expect(!job.months.isEmpty && Set(job.months).count >= job.months.count - 1)
            #expect(Year.titles.contains(job.title), "\(job.title) has no translation to check against")
        }
        #expect(Set(jobs.map(\.id)).count == jobs.count)
    }

    @Test func nothingIsGrownWhereItNeverThaws() {
        // Nobody cuts firewood for a house on gas, unless something else burns it.
        let house = [object("house", 5, 5)], fire = "Cut and stack firewood"
        #expect(Year.jobs(objects: house, plot: plot(moscow), heating: .wood).contains { $0.title == fire })
        #expect(!Year.jobs(objects: house, plot: plot(moscow), heating: .gas).contains { $0.title == fire })
        #expect(Year.jobs(objects: house + [object("banya", 30, 5)], plot: plot(moscow), heating: .gas).contains { $0.title == fire })
        #expect(!Year.jobs(objects: house, plot: plot(moscow), heating: .electric).contains { $0.title.contains("chimney") })
        #expect(Year.jobs(objects: [object("vegetable-area", 5, 5)], plot: plot(Array(repeating: -5, count: 12))).isEmpty)
        #expect(Year.growingDays(of: plot(Array(repeating: -5, count: 12))) == nil)
    }

    @Test func thingsComeInTheOrderTheyMust() throws {
        let everything = ObjectLibrary.all.map { object($0.id, 5, 5) }
        let jobs = Year.jobs(objects: everything, plot: plot(moscow))
        func start(_ title: String) throws -> Double { try #require(jobs.first { $0.title == title }).start }
        #expect(try start("Sow seedlings indoors") < start("Plant out seedlings"))
        #expect(try start("Plant out seedlings") < start("Pick the vegetables"))
        #expect(try start("Plant the potatoes") < start("Lift the potatoes"))
        #expect(try start("Fill and start the pool") < start("Close the pool for winter"))
    }
}

struct HeatingTests {
    private let russia = CostData.region(id: "ru-national")

    @Test func aHouseNearMoscowTakesWhatHousesThereTake() throws {
        let heat = try #require(Heating.figures(objects: [object("house", 12, 10)], plot: plot(moscow), source: nil, region: russia))
        // New houses run to 100-170 kWh a square metre.
        #expect((100...170).contains(heat.kilowattHours / 120))
        #expect(heat.chosen.source == .gas)
        #expect((1_400...2_600).contains(heat.chosen.amount), "cubic metres of gas")
        let wood = try #require(heat.options.first { $0.source == .wood })
        #expect((8...16).contains(wood.amount), "stacked cubic metres")
        #expect((5...9).contains(heat.peakKilowatts))
    }

    @Test func twoStoreysOfTheSameRoomsLoseLess() throws {
        let one = try #require(Heating.figures(objects: [object("house", 12, 10)], plot: plot(moscow), source: nil, region: russia))
        let two = try #require(Heating.figures(objects: [object("house", 10, 6, floors: 2)], plot: plot(moscow), source: nil, region: russia))
        #expect(two.floorAreaM2 == one.floorAreaM2)
        #expect(two.kilowattHours < one.kilowattHours)
    }

    @Test func noHouseNoHeating() {
        #expect(Heating.figures(objects: [object("barn", 10, 8)], plot: plot(moscow), source: nil, region: russia) == nil)
    }

    @Test func aHeatPumpBeatsHeatersEverywhere() throws {
        for warmth in [moscow, seville, canberra] {
            let heat = try #require(Heating.figures(objects: [object("house", 12, 10)], plot: plot(warmth), source: .heatPump, region: russia))
            let heaters = try #require(heat.options.first { $0.source == .electric })
            #expect(heat.chosen.usd < heaters.usd)
        }
    }
}
