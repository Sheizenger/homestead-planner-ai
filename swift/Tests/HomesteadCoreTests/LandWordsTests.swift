import Testing
import HomesteadEngine
@testable import HomesteadCore

struct LandWordsTests {
    private func read(_ text: String) -> LandWords { BriefText.read(text).land }

    @Test(arguments: [
        ("Участок 10 соток, семья из 4 человек, баня", 1_000), ("дом, огород и баня на 6 сотках", 600), ("шесть соток под Тверью", 600), ("на пятнадцати сотках", 1_500),
        ("7,5 соток", 750), ("гектар земли у озера", 10_000), ("полгектара", 5_000), ("полтора гектара с козами", 15_000), ("1 200 м² и теплица", 1_200), ("1200 кв. м, гараж", 1_200),
        ("half an acre with a barn", 2_023), ("a quarter acre lot", 1_012), ("5 acres, goats", 20_234), ("an acre of land", 4_047), ("0.4 ha", 4_000), ("7,500 sq ft plot", 697), ("2 acre homestead", 8_094),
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
}
