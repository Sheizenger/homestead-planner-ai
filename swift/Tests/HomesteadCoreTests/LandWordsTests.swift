import Foundation
import Testing
import HomesteadEngine
@testable import HomesteadCore

struct LandWordsTests {
    private func read(_ text: String) -> LandWords { BriefText.read(text).land }

    @Test(arguments: [
        ("Участок 10 соток, семья из 4 человек, баня", 1_000), ("дом, огород и баня на 6 сотках", 600), ("шесть соток под Тверью", 600), ("на пятнадцати сотках", 1_500),
        ("7,5 соток", 750), ("гектар земли у озера", 10_000), ("полгектара", 5_000), ("полтора гектара с козами", 15_000), ("1 200 м² и теплица", 1_200), ("1200 кв. м, гараж", 1_200),
        ("10 ares", 1_000), ("a plot of fifteen ares with a sauna", 1_500), ("half an acre with a barn", 2_023), ("a quarter acre lot", 1_012), ("5 acres, goats", 20_234), ("an acre of land", 4_047), ("0.4 ha", 4_000), ("7,500 sq ft plot", 697), ("2 acre homestead", 8_094),
    ]) func howLargeThePlotIs(_ text: String, _ m2: Double) throws {
        #expect(abs(try #require(read(text).area) - m2) < 1, Comment(rawValue: text))
    }

    @Test(arguments: [
        ("участок 20 на 30, семья из 3", 20.0, 30.0), ("20х45 м, баня", 20, 45), ("участок 25 м на 40 м", 25, 40), ("a 100 by 200 feet lot", 30.48, 60.96), ("plot 30 x 50 m", 30, 50), ("30×50", 30, 50),
    ]) func howLongItsSidesAre(_ text: String, _ width: Double, _ depth: Double) {
        let land = read(text)
        #expect(abs((land.width ?? 0) - width) < 0.01 && abs((land.depth ?? 0) - depth) < 0.01, Comment(rawValue: text))
    }

    /// A figure is about whatever was named last before it.
    @Test func aBedIsNotThePlot() {
        for text in ["картошка 2 сотки", "огород 3 сотки, теплица 3 на 6", "greenhouse 4 by 8 m", "баня 6х6", "семья из 4 человек, 10 кур", "пастбище 2 га для коров, коровы 3", "гараж 60 м²"] {
            let land = read(text)
            #expect(land.area == nil && land.width == nil, Comment(rawValue: text))
        }
        let both = read("дом 120 м² на 10 сотках")
        #expect(both.area == 1_000 && both.house == .medium)
        #expect(read("дом 8 на 10, участок 25 на 40").width == 25)
    }

    @Test func whichWaterAndNotHowFar() {
        #expect(read("участок у реки, баня").water == .river)
        #expect(read("дом на берегу озера").water == .lake)
        #expect(read("хочу пруд и беседку").water == .pond)
        #expect(read("a cabin by the lake").water == .lake)
        for text in ["до реки 500 м", "недалеко от озера", "без реки", "рекомендую теплицу", "300 m from the river", "баня и гараж"] { #expect(read(text).water == nil, Comment(rawValue: text)) }
    }

    @Test func theHouse() {
        let house = read("двухэтажный Г-образный дом 160 м², отопление газом")
        #expect(house.floors == 2 && house.shape == .lshape && house.house == .small && house.heating == .gas)
        #expect(read("дом в 2 этажа").floors == 2 && read("a two-storey house").floors == 2 && read("одноэтажный домик").floors == 1)
        #expect(read("маленький дом и печь").house == .small && read("маленький дом и печь").heating == .wood)
        #expect(read("a large house with a heat pump").heating == .heatPump)
        #expect(read("газон и теплица").heating == nil && read("газа нет").heating == nil && read("генератор газовый").heating == nil)
    }

    @Test func theGround() {
        #expect(read("участок на склоне, глина").slope == .gentle && read("участок на склоне, глина").soil == .clay)
        #expect(read("steep slope, sandy soil").slope == .steep && read("steep slope, sandy soil").soil == .sandy)
        #expect(read("ровный участок").slope == .flat)
    }

    @Test func whereItIs() {
        for (text, name) in [("10 соток в Подмосковье", "Moscow"), ("дача под Казанью", "Kazan"), ("дом в Нижнем Новгороде", "Nizhny Novgorod"), ("near New York", "New York"), ("Краснодарский край", "Krasnodar"), ("a farm in Texas", "Dallas"), ("в Сочи", "Sochi")] {
            #expect(read(text).town?.name == name, Comment(rawValue: text))
        }
        // A cauldron, hard ground, and permaculture.
        for text in ["казан и мангал", "твёрдый грунт", "пермакультура", "сад и осёл", "чистый участок"] { #expect(read(text).town == nil, Comment(rawValue: text)) }
    }

    /// Every town that has a word here is one there is.
    @Test func noWordForATownThereIsNot() {
        for name in LandWords.stems.map(\.name) + Array(LandWords.whole.values) { #expect(Place.named(name) != nil, Comment(rawValue: name)) }
    }

    @Test func theFormTakesItDown() throws {
        let model = ProjectModel(document: .blank(name: "", widthM: 60, heightM: 45))
        let reading = model.fillIn(from: "10 соток под Казанью у реки, семья из 5 человек, двухэтажный дом, баня, 12 кур, без бассейна")
        #expect(!reading.isEmpty)
        let plot = model.document.plot, inputs = model.document.brief.structuredInputs
        #expect(abs(Polygon.area(plot.boundary) - 1_000) < 5)
        #expect(try #require(plot.bounds).height > (try #require(plot.bounds)).width)
        #expect(plot.waterfront?.type == .river && plot.waterfront!.widthM < 20 && plot.site?.name == "Kazan" && plot.regulatoryRegion == .ruSanPiN)
        #expect(inputs.householdSize == 5 && inputs.houseFloors == 2 && inputs.climateZone == .continental)
        #expect(inputs.infrastructure == ["banya"] && inputs.animals.first?.count == 12)
        #expect(plot.elevation == nil)
        model.fillIn(from: "участок на склоне")
        #expect(model.document.plot.elevation?.highEdge == .south, "down to the river")
        // Said again about a plot that has a shape, it keeps the shape.
        model.updatePlotBoundary(PlotShape.rectangle(width: 20, height: 45))
        model.fillIn(from: "участок 18 соток")
        let bounds = try #require(model.document.plot.bounds)
        #expect(abs(bounds.width * bounds.height - 1_800) < 1 && abs(bounds.width / bounds.height - 20.0 / 45) < 0.01)
    }

    /// What is shown while it is written: everything taken in, once each.
    @Test func whatWasUnderstoodIsSaid() {
        let found = BriefText.read("10 соток у озера, нас 3, двухэтажный дом, теплица, 12 кур, без бассейна").findings
        #expect(found == [.area(1_000), .water(.lake), .people(3), .floors(2), .wish("greenhouse"), .animals("poultry", 12), .without("pool")])
        #expect(BriefText.read("абракадабра").findings.isEmpty && BriefText.read("абракадабра").isEmpty)
        for text in ["участок 20 на 30 под Тверью, глина, печь", "a large L-shaped house with a hedge, goats and a sauna, least work"] {
            let found = BriefText.read(text).findings
            #expect(Set(found).count == found.count && !found.isEmpty)
        }
    }

    /// Numbers as they are said, not only as they are written.
    @Test(arguments: [
        ("двадцать пять соток", 2_500), ("сорок соток", 4_000), ("сто соток", 10_000), ("у нас 10 соток", 1_000), ("участок пол гектара", 5_000), ("10сот", 1_000), ("15 сот.", 1_500), ("полакра", 2_023),
        ("Quarter-acre suburban lot", 1_012), ("a 3-bedroom house on a half-acre lot", 2_023), ("5-acre homestead", 20_234), ("twenty-five acres in Montana", 101_172),
    ]) func numbersInWords(_ text: String, _ m2: Double) throws {
        #expect(abs(try #require(read(text).area) - m2) < 1, Comment(rawValue: text))
    }

    @Test(arguments: [
        ("нас двое", 2), ("у нас 10 соток", nil), ("у нас 2 машины и 3 козы", nil), ("семья из пяти человек", 5), ("семьёй из пяти человек", 5), ("Family of four on 2 acres", 4), ("мы с женой и двумя детьми", 4),
        ("семья с двумя детьми и собакой", 4), ("2 взрослых и 3 детей", 5), ("вдвоём, 6 соток", 2), ("a couple with 2 kids", 4), ("a couple of goats", nil), ("we are 3, a barn", 3), ("семья 5 человек", 5),
    ] as [(String, Int?)]) func howManyLiveThere(_ text: String, _ people: Int?) {
        #expect(BriefText.read(text).householdSize == people, Comment(rawValue: text))
    }

    @Test(arguments: [
        ("под Калугой", "Kaluga"), ("в Рязанской области", "Ryazan"), ("Великий Новгород", "Veliky Novgorod"), ("в Нижнем Новгороде", "Nizhny Novgorod"), ("под Курском", "Kursk"), ("Орловская область", "Oryol"),
    ]) func whereItIs(_ text: String, _ town: String) {
        #expect(read(text).town?.name == town, Comment(rawValue: text))
    }

    @Test func whatOnlySoundsLikeAnimals() {
        #expect(BriefText.read("участок под Курском с козырьком, садовый домик").findings == [.town(Place.named("Kursk")!), .house(.small)])
        #expect(BriefText.read("куры в Курске").animals.map(\.type) == ["poultry"])
        // Against all of them at once, and said once.
        let none = BriefText.read("без животных, минимум ухода")
        #expect(none.excluded.isSuperset(of: ["goats", "poultry", "cows"]) && none.findings == [.without("animals"), .aim(.minimumMaintenance)])
        #expect(BriefText.read("минимум три козы").mode == nil)
        #expect(BriefText.read("забор из штакетника, со стороны улицы кирпичный").findings == [.fence(.picket), .street(.stone)])
    }

    /// Words in any order make no sense, and still a reading: nothing breaks,
    /// nothing is said twice, and no plot is larger than land comes.
    @Test func anythingCanBeWritten() {
        let words = ["10", "соток", "двадцать", "пять", "га", "на", "x", "20x30", "м", "дом", "баня", "без", "не", "но", ",", ".", "кур", "нас", "семья", "из", "acre", "half", "-", "quarter-acre", "2,5", "0", "сто", "тысяч", "Казань", "нижний", "у", "реки", "забор", "sq", "ft", "миллион", "999999999999999999999", "½", "🐐", "м²", "\n", "дети", "и", "спальни", "двадцать-пять", "пол"]
        var random = Mulberry32(seed: 7)
        for _ in 0..<3_000 {
            let text = (0..<Int(random.next() * 9 + 1)).map { _ in words[Int(random.next() * Double(words.count))] }.joined(separator: random.next() < 0.8 ? " " : "")
            let reading = BriefText.read(text), found = reading.findings
            #expect(Set(found).count == found.count, Comment(rawValue: text))
            #expect((reading.householdSize ?? 1) >= 0 && (reading.land.area ?? 1) > 0 && (reading.land.area ?? 1).isFinite, Comment(rawValue: text))
            #expect((reading.land.width ?? 1) > 0 && (reading.land.depth ?? 1) > 0, Comment(rawValue: text))
        }
    }

    /// The live answer about the weather, in the shape it comes in.
    @Test func theSunOnThePanels() throws {
        let names = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC", "ANN"]
        func series(_ value: Double) -> String { "{" + names.map { "\"\($0)\":\(value)" }.joined(separator: ",") + "}" }
        func reply(sun: Double) -> Data { Data("{\"properties\":{\"parameter\":{\"T2M\":\(series(5)),\"PRECTOTCORR\":\(series(2)),\"SI_TILTED_AVG_LATITUDE\":\(series(sun))}}}".utf8) }
        // 12 MJ a day is 3.33 kWh; a year of it, less a fifth.
        let sun = try #require(LandService.weather(reply(sun: 12), latitude: 55)?.sun).reduce(0, +)
        #expect(abs(sun - 12 / 3.6 * 365.25 * 0.8) < 0.5)
        // Where it is not known, a middling figure and not minus a thousand.
        #expect(try #require(LandService.weather(reply(sun: -999), latitude: 55)).sun == nil)
    }

    /// What the README promises.
    @Test func theReadmeKeepsItsWord() throws {
        let reading = BriefText.read("15 ares near Tver, four of us, a house 8 by 10, no pool")
        #expect(reading.land.area == 1_500 && reading.householdSize == 4)
        #expect(reading.land.town?.name == "Tver")
        #expect(reading.land.sizes["house"] == [8, 10] && reading.excluded.contains("pool"))
        #expect(!BriefText.read("A house, a barn, goats and a garden by the river").infrastructure.isEmpty)
    }
}
