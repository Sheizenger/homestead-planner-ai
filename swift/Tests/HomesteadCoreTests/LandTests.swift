import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

struct LandTests {
    // MARK: - Finding the place

    @Test(arguments: [
        ("55.75580, 37.61730", 55.7558, 37.6173), ("55.75580 37.61730", 55.7558, 37.6173), ("55,75580; 37,61730", 55.7558, 37.6173),
        ("Участок 12 соток, цена 1 200 000, координаты 55.710100, 36.856000", 55.7101, 36.856),
        ("55°45'21.0\"N 37°37'02.3\"E", 55.75583, 37.61731), ("55°45′21″ с.ш. 37°37′02″ в.д.", 55.75583, 37.61722), ("33.8568° S, 151.2153° E", -33.8568, 151.2153),
        ("https://www.google.com/maps/place/X/@55.7000000,37.6000000,17z/data=!3m1!4b1!4m6!3d55.7558!4d37.6173", 55.7558, 37.6173),
        ("https://www.google.com/maps/@55.7558,37.6173,1500m/data=!3m1", 55.7558, 37.6173), ("https://maps.google.com/?q=55.7558,37.6173", 55.7558, 37.6173),
        ("https://yandex.ru/maps/213/moscow/?ll=37.617300%2C55.755800&z=17", 55.7558, 37.6173),
        ("https://yandex.ru/maps/?ll=37.000000%2C55.000000&whatshere%5Bpoint%5D=37.617300%2C55.755800&z=17", 55.7558, 37.6173),
        ("https://2gis.ru/moscow/geo/70030076129543595/37.617300,55.755800?m=37.6,55.7%2F16", 55.7558, 37.6173),
        ("https://www.openstreetmap.org/#map=17/55.75580/37.61730", 55.7558, 37.6173), ("https://maps.apple.com/?ll=55.7558,37.6173&q=Pin", 55.7558, 37.6173),
        ("<div data-map-lat=\"55.755800\" data-map-lon=\"37.617300\">", 55.7558, 37.6173), ("{\"geo\":{\"latitude\":\"44.9778\",\"longitude\":\"-93.2650\"}}", 44.9778, -93.265),
        ("{\\\"lat\\\":55.7558,\\\"lng\\\":37.6173}", 55.7558, 37.6173),
    ])
    func readsCoordinates(text: String, latitude: Double, longitude: Double) throws {
        let found = try #require(Coordinate.read(from: text), Comment(rawValue: text))
        #expect(abs(found.latitude - latitude) < 1e-4 && abs(found.longitude - longitude) < 1e-4, "\(found)")
    }

    @Test(arguments: ["", "12 соток за 1 500 000 ₽", "дом 120.5 м², участок 10.25 соток", "8 (495) 123-45-67", "2024.12.26", "Рядом с Москвой", "95.123456, 200.123456"])
    func seesNoCoordinatesWhereThereAreNone(text: String) { #expect(Coordinate.read(from: text) == nil) }

    @Test(arguments: [
        ("Продам дом 120 м² на участке 12 соток", 1_200.0), ("Участок 0,5 га у реки", 5_000), ("3-bed on 2.5 acres", 10_117.15), ("1.5-acre lot", 6_070.29),
        ("Lot 10,890 sq ft", 1_011.7), ("Grundstück 850 m²", 850), ("Finca de 2 hectares", 20_000), ("15 сот. ИЖС", 1_500),
    ])
    func readsTheSizeOfTheLand(text: String, area: Double) throws { #expect(abs(try #require(Listing.area(in: text)) - area) < 0.5) }

    @Test func aFrameGoesThereAndBack() {
        let frame = LandFrame(origin: Coordinate(latitude: 55.71, longitude: 36.856), turnDeg: 37, shift: Point(x: 12, y: -30))
        let p = Point(x: 240, y: -180), back = frame.point(frame.coordinate(p))
        #expect(distance(p, back) < 1e-6)
        // A hundred metres north is a hundred metres along the plan's north.
        let north = frame.point(Coordinate(latitude: 55.71 + 100 / frame.origin.degree.latitude, longitude: 36.856))
        #expect(distance(north, Point(x: 12 + 100 * sin(37 * .pi / 180), y: -30 - 100 * cos(37 * .pi / 180))) < 1e-6)
    }

    // MARK: - Drawing

    private static let slanted = PlotDrawing(corners: [Point(x: 0, y: 0), Point(x: 40, y: 20), Point(x: 20, y: 60), Point(x: -20, y: 40)])

    @Test func theRoadComesToTheBottom() throws {
        for reversed in [false, true] {
            for road in 0..<4 {
                var drawing = Self.slanted
                if reversed { drawing.corners.reverse() }
                drawing.road = road
                let length = drawing.length(ofSide: road)
                let (boundary, frame) = try #require(drawing.plan())
                let box = try #require(Rect(bounding: boundary))
                #expect(abs(box.minX) < 0.011 && abs(box.minY) < 0.011)
                #expect(abs(Polygon.area(boundary) - drawing.area) < 1)
                let front = boundary.filter { abs($0.y - box.maxY) < 0.02 }
                #expect(front.count == 2 && abs(distance(front[0], front[1]) - length) < 0.05)
                // The frame agrees with the outline it came with.
                let origin = Coordinate(latitude: 0, longitude: 0)
                for c in drawing.corners {
                    let q = frame.point(LandFrame(origin: origin).coordinate(c))
                    #expect(boundary.contains { distance($0, q) < 0.02 })
                }
                #expect(Polygon.contains(Point(x: box.midX, y: box.midY), polygon: boundary))
            }
        }
    }

    @Test func aPlainRectangleIsNotTurned() throws {
        let plan = try #require(PlotDrawing(corners: PlotShape.rectangle(width: 60, height: 45)).plan())
        #expect(plan.frame.turnDeg == 0 && PlotShape.describe(plan.boundary) == .rectangle)
    }

    @Test func badDrawingsAreCaught() {
        #expect(PlotDrawing(corners: [Point(x: 0, y: 0), Point(x: 9, y: 9)]).problem == .unfinished)
        #expect(PlotDrawing(corners: [Point(x: 0, y: 0), Point(x: 40, y: 40), Point(x: 40, y: 0), Point(x: 0, y: 40)]).problem == .crossing)
        #expect(PlotDrawing(corners: PlotShape.rectangle(width: 9, height: 9)).problem == .tooSmall)
        #expect(PlotDrawing(corners: PlotShape.rectangle(width: 100, height: 4)).problem == .tooNarrow)
        #expect(PlotDrawing(corners: PlotShape.rectangle(width: 2_000, height: 100)).problem == .tooLarge)
        #expect(Self.slanted.problem == nil)
    }

    @Test func sidesAndSizeCanBeTyped() {
        var drawing = Self.slanted
        drawing.setLength(50, ofSide: 0)
        #expect(abs(drawing.length(ofSide: 0) - 50) < 1e-9)
        drawing.setArea(1_500)
        #expect(abs(drawing.area - 1_500) < 1e-6)
        drawing.road = 2
        drawing.insert(at: Point(x: 30, y: 15), onSide: 0)
        #expect(drawing.road == 3)
        drawing.remove(1)
        #expect(drawing.road == 2)
        // Nearly square goes square.
        let square = PlotDrawing(corners: [Point(x: 0, y: 0), Point(x: 30, y: 0), Point(x: 30.4, y: 20), Point(x: 0, y: 20)])
        #expect(abs(square.snapped(Point(x: 30.4, y: 20.3), moving: 2, within: 1).x - 30) < 1e-9)
    }

    /// Whatever shape is drawn, a plan of it stays inside the lines.
    @Test(arguments: [
        [(0.0, 0.0), (55, 0), (70, 40), (10, 48)], [(0, 0), (60, 10), (30, 70)], [(20, 0), (60, 0), (80, 35), (60, 70), (20, 70), (0, 35)],
        [(0, 0), (80, 0), (80, 30), (50, 30), (50, 60), (0, 60)], [(0, 0), (90, 5), (85, 60), (60, 55), (45, 25), (35, 58), (3, 50)], [(0, 0), (22, 3), (30, 90), (6, 95)],
    ])
    func anyShapeCanBePlanned(corners: [(Double, Double)]) throws {
        let (boundary, _) = try #require(PlotDrawing(corners: corners.map { Point(x: $0.0, y: $0.1) }).plan())
        let model = ProjectModel(document: .blank(name: "", widthM: 10, heightM: 10))
        model.updateDrawing(boundary, turnDeg: 0)
        model.updateStructuredInputs {
            $0.householdSize = 3; $0.crops = ["vegetable", "berries", "greenhouse"]; $0.infrastructure = ["garage", "well", "pump", "septic", "solar"]; $0.animals = [AnimalRequest(type: "poultry", count: 10)]
        }
        for seed in 1...4 {
            let id = model.generateVariant(mode: .beautyBalanced, seed: seed), plan = try #require(model.variant(id))
            #expect(plan.objects.contains { $0.typeId == "house" }, "seed \(seed): no house")
            for o in plan.objects where !o.isRoofMounted { #expect(Polygon.contains(o.transform, polygon: boundary), "seed \(seed): \(o.typeId) is over the line") }
            let ground = plan.objects.filter { !$0.isRoofMounted }
            for (i, a) in ground.enumerated() { for b in ground[(i + 1)...] { #expect(!a.transform.aabb.overlaps(b.transform.aabb, margin: -0.01), "seed \(seed): \(a.typeId) on \(b.typeId)") } }
            for path in plan.paths { for (a, b) in zip(path.points, path.points.dropFirst()) {
                for t in [0.25, 0.5, 0.75] {
                    let p = Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                    let edge = boundary.indices.map { distance(Polygon.project(p, onto: boundary[$0], boundary[($0 + 1) % boundary.count]), p) }.min()!
                    #expect(Polygon.contains(p, polygon: boundary) || edge < 0.3, "seed \(seed): a path leaves the plot by \(edge) m")
                }
            } }
            #expect(PathsAndFences.gate(objects: plan.objects, plot: model.document.plot) != nil)
        }
    }

    // MARK: - Reading the sources

    @Test func readsTheMap() throws {
        let json = """
        {"elements":[
        {"type":"node","id":1,"lat":55.0,"lon":37.0},{"type":"node","id":2,"lat":55.0,"lon":37.001},{"type":"node","id":3,"lat":55.001,"lon":37.001},{"type":"node","id":4,"lat":55.001,"lon":37.0},
        {"type":"way","id":10,"nodes":[1,2],"tags":{"highway":"track"}},{"type":"way","id":11,"nodes":[1,2,3,4,1],"tags":{"building":"house","building:levels":"2"}},
        {"type":"way","id":12,"nodes":[1,2,3]},{"type":"way","id":13,"nodes":[1,4,3]},{"type":"relation","id":20,"members":[{"type":"way","ref":12,"role":"outer"},{"type":"way","ref":13,"role":"outer"}],"tags":{"natural":"water","type":"multipolygon"}},
        {"type":"way","id":14,"nodes":[2,3],"tags":{"waterway":"river","width":"20 m"}},{"type":"way","id":15,"nodes":[2,3],"tags":{"highway":"primary","tunnel":"yes"}}]}
        """
        let found = try MapFeature.read(Data(json.utf8))
        #expect(found.map(\.kind) == [.road("track", width: 3), .building(height: 7), .water, .stream("river", width: 20)])
        #expect(found[2].points.count == 4)
    }

    @Test func aRiverAlongTheSideIsAWaterfront() throws {
        let drawing = PlotDrawing(corners: PlotShape.rectangle(width: 60, height: 50)), origin = Coordinate(latitude: 55, longitude: 37), frame = LandFrame(origin: origin)
        func river(y: Double) -> [MapFeature] { [MapFeature(kind: .stream("river", width: 16), points: [Point(x: -300, y: y), Point(x: 400, y: y)].map(frame.coordinate))] }
        let near = Surroundings(features: river(y: -5), heights: nil, frame: frame, boundary: drawing.corners, reach: 300)
        #expect(near.waterfront(of: drawing.corners).map { $0.edge == .north && $0.type == .river && (2...3).contains($0.widthM) } == true)
        #expect(Surroundings(features: river(y: -40), heights: nil, frame: frame, boundary: drawing.corners, reach: 300).waterfront(of: drawing.corners) == nil)
    }

    @Test func theFrontIsTheSideTheRoadIsOn() {
        let drawing = Self.slanted, frame = LandFrame(origin: Coordinate(latitude: 55, longitude: 37))
        let road = MapFeature(kind: .road("street", width: 5), points: [Point(x: 60, y: 0), Point(x: 10, y: 100)].map(frame.coordinate))
        #expect(Surroundings.front(of: drawing, roads: [road], frame: frame) == 1)
    }

    @Test func groundIsReadAndLevelled() throws {
        let c = Coordinate(latitude: 47, longitude: 11), tiles = HeightField.Tiles(about: c, reach: 400)
        var field = HeightField(tiles)
        // A slope of one in ten, falling to the south, on every tile.
        for tile in tiles.addresses {
            var rgb: [UInt8] = []
            for row in 0..<256 {
                let v = 1_000 - Double((tile.y - tiles.rows.lowerBound) * 256 + row) * 0.65 + 32_768
                for _ in 0..<256 { rgb += [UInt8(Int(v) / 256), UInt8(Int(v) % 256), UInt8((v - v.rounded(.down)) * 256)] }
            }
            field.set(x: tile.x, y: tile.y, rgb: rgb)
        }
        let drawing = PlotDrawing(corners: PlotShape.rectangle(width: 60, height: 50))
        let land = Surroundings(features: [], heights: field, frame: LandFrame(origin: c), boundary: drawing.corners, reach: 300)
        let ground = try #require(land.terrain)
        #expect(abs(ground.height(at: Point(x: 30, y: 50))) < 0.2)
        #expect(abs(ground.height(at: Point(x: 30, y: 0)) - 5) < 0.3)
        let slope = try #require(ElevationModel.plane(of: ground, over: drawing.corners))
        #expect(slope.highEdge == .north && abs(slope.dropM - 5) < 0.3)
    }

    @Test func climateGoesByTheNumbers() {
        #expect(LandService.climate(temperatures: [-9, -8, -2, 6, 13, 17, 19, 17, 11, 5, -1, -6], rain: Array(repeating: 58, count: 12)) == .continental)
        #expect(LandService.climate(temperatures: [9, 10, 12, 14, 18, 23, 26, 26, 22, 18, 13, 10], rain: [90, 80, 70, 60, 30, 10, 2, 5, 40, 90, 110, 110]) == .mediterranean)
        for place in Place.all { #expect(Services.frostDepth(freezing: place.freezing, soil: .loam) <= 2.5) }
        #expect(Place.nearest(to: Coordinate(latitude: 55.9, longitude: 37.4))?.name == "Moscow")
        #expect(Place.nearest(to: Coordinate(latitude: 0, longitude: -30)) == nil)
        #expect(Place.likely(timeZone: "Europe/Moscow")?.name == "Moscow")
        #expect(Place.likely(timeZone: "America/Los_Angeles")?.country == "US")
        #expect(Place.likely(timeZone: "Asia/Kamchatka") != nil && Place.likely(timeZone: "Europe/Kiev") != nil)
        #expect(Place.likely(timeZone: "Asia/Yekaterinburg")?.rules == .ruSanPiN)
        #expect(Place.likely(timeZone: "GMT") == nil)
    }

    @Test func anAddressIsTakenOutOfAListing() {
        let ru = Listing.addresses(in: "Участок 12 соток, ИЖС\nУчасток 12 соток, Московская область, Одинцовский район, деревня Липки, ул. Лесная 5\n4 500 000 ₽")
        #expect(ru.first == "Московская область, Одинцовский район, деревня Липки, ул. Лесная 5")
        #expect(ru.contains("Московская область, Липки, Лесная 5"))
        #expect(ru.last == "Московская область, Липки")
        #expect(Listing.addresses(in: "2.5 acres, 123 Nebraska Valley Rd, Stowe, VT 05672") == ["123 Nebraska Valley Rd, Stowe, VT 05672", "Stowe, VT 05672"])
        #expect(Listing.addresses(in: "Hauptstraße 12, 82467 Garmisch-Partenkirchen") == ["Hauptstraße 12, 82467 Garmisch-Partenkirchen"])
        #expect(Listing.addresses(in: " \n") == [])
        #expect(Listing.addresses(in: "10 соток").isEmpty)
    }

    /// `SEARCH="an address;another" swift test --filter finds`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SEARCH"] != nil))
    func finds() async throws {
        let service = LandService { _ in nil }
        for text in ProcessInfo.processInfo.environment["SEARCH"]!.split(separator: ";") { print(text, "→", await service.search(String(text)) as Any) }
    }

    /// Asks the real sources, only when told a place: `LIVE="55.71,36.85"
    /// OUT=folder swift test --filter live`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE"] != nil))
    func live() async throws {
        let env = ProcessInfo.processInfo.environment, out = URL(fileURLWithPath: env["OUT"] ?? "/tmp")
        let service = LandService { png in
            // Linux has no image decoder of its own.
            let p = Process(), i = Pipe(), o = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = ["ffmpeg", "-v", "error", "-i", "-", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
            p.standardInput = i; p.standardOutput = o
            try? p.run()
            DispatchQueue.global().async { i.fileHandleForWriting.write(png); try? i.fileHandleForWriting.close() }
            return [UInt8](o.fileHandleForReading.readDataToEndOfFile())
        }
        for (n, spot) in env["LIVE"]!.split(separator: ";").enumerated() {
            let c = try #require(await service.locate(String(spot)))
            let area = Listing.area(in: String(spot)) ?? 2_400
            var drawing = PlotDrawing.rectangle(area: area, about: Point(x: 0, y: 0))
            if let t = env["TURN"].flatMap(Double.init) { drawing.corners = drawing.corners.map { LandFrame.turned($0, by: t) } }
            let survey = await service.survey(c, reach: LandChoice.reach(for: drawing))
            let land = try #require(LandChoice(drawing, at: c, survey: survey))
            let model = ProjectModel(document: .blank(name: "", widthM: 10, heightM: 10))
            model.updateStructuredInputs {
                $0.householdSize = 4; $0.crops = ["vegetable", "berries", "greenhouse", "orchard"]
                $0.infrastructure = ["garage", "well", "pump", "septic", "solar", "banya", "patio", "rainwater-cistern"]; $0.animals = [AnimalRequest(type: "poultry", count: 10)]
            }
            model.updateLand(land)
            model.updateEnclosure(n % 2 == 0 ? Enclosure(style: .boards, street: .hedge) : Enclosure(style: .rails, street: .stone))
            let id = model.generateVariant(mode: .beautyBalanced, seed: 7), s = land.surroundings
            print(survey.site, survey.climate as Any, survey.soil as Any, "missing", survey.missing.map(\.rawValue), "frost", Services.frostDepth(of: model.document.plot), "turn", land.frame.turnDeg)
            print("roads", s.roads.count, "streams", s.streams.count, "water", s.water.count, "cover", s.cover.count, "buildings", s.buildings.count, "slope", model.document.plot.elevation as Any, "waterfront", model.document.plot.waterfront as Any)
            let variant = try #require(model.variant(id))
            try ViewerPlan(plot: model.document.plot, variant: variant, surroundings: s).json().write(to: out.appendingPathComponent("live\(n).json"), atomically: true, encoding: .utf8)
        }
    }
}

/// The sheet the plot is chosen in, clicked through without the sheet.
@MainActor @Suite struct LandEditorTests {
    private let service = LandService { _ in nil }
    private func p(_ x: Double, _ y: Double) -> Point { Point(x: x, y: y) }

    @Test func cornersAreClickedOneByOneAndTheFirstCloses() {
        let e = LandEditor(ground: .paper, service: service)
        for q in [p(0, 0), p(40, 0.4), p(40.3, 30), p(0.2, 30.1)] { e.click(q, reach: 1) }
        #expect(e.drawing.corners.count == 4)
        #expect(!e.isReady)
        e.click(p(0.4, 0.4), reach: 1)
        #expect(e.isClosed && e.isReady)
        #expect(e.drawing.corners.count == 4)
        e.click(p(90, 90), reach: 1)
        #expect(e.drawing.corners.count == 4, "a finished outline takes no more corners")
    }

    @Test func everythingCanBeTakenBack() {
        let e = LandEditor(ground: .paper, service: service)
        e.start()
        let first = e.drawing
        e.split(0, at: p(0, -30))
        e.setArea(4_000)
        #expect(abs(e.drawing.area - 4_000) < 1)
        e.undo(); e.undo()
        #expect(e.drawing == first)
        e.undo()
        #expect(e.drawing.corners.isEmpty && !e.canUndo)
    }

    @Test func aFinishedOutlineNeverFallsBelowATriangle() {
        let e = LandEditor(ground: .paper, service: service)
        e.start()
        for _ in 0..<5 { e.remove(0) }
        #expect(e.drawing.corners.count == 3)
    }

    @Test func coordinatesFromAListingComeWithItsSize() async {
        let e = LandEditor(ground: .map, service: service)
        await e.find("Участок 12 соток, 55.912345, 37.123456")
        #expect(e.origin == Coordinate(latitude: 55.912345, longitude: 37.123456))
        #expect(abs(e.drawing.area - 1_200) < 1)
        #expect(e.isReady && e.sights == 1)
        // The same outline somewhere else.
        e.setLength(60, ofSide: 0)
        let area = e.drawing.area
        await e.find("56.012345, 37.223456")
        #expect(abs(e.drawing.area - area) < 0.01)
        #expect(e.origin?.latitude == 56.012345)
    }

    /// Opening the sheet on a plan and closing it again changes nothing.
    @Test func editingAPlacedPlotStartsFromWhereItLies() throws {
        let at = Coordinate(latitude: 55.9, longitude: 37.1)
        let drawn = PlotDrawing(corners: [p(-20, -14), p(22, -18), p(25, 12), p(-18, 20)], road: 1)
        let plan = try #require(drawn.plan(at: at))
        var document = PlanDocument.blank(name: "x", widthM: 60, heightM: 45)
        document.frame = plan.frame
        document.plot.boundary = plan.boundary
        document.plot.northAngleDeg = plan.frame.turnDeg
        let e = LandEditor(ground: .map, document: document, service: service)
        #expect(e.isReady)
        for (a, b) in zip(e.drawing.corners, drawn.corners) { #expect(distance(a, b) < 0.02) }
        #expect(e.drawing.road == 1)
        let again = try #require(e.drawing.plan(at: at))
        for (a, b) in zip(again.boundary, plan.boundary) { #expect(distance(a, b) < 0.03) }
    }

    @Test func sidesAreNamedByWhatTheyReallyFace() {
        #expect(PlotEdge.allCases.map { Compass.name(of: $0, northAngleDeg: 0) } == PlotEdge.allCases.map(\.rawValue.capitalized))
        // North is to the right of the page: what is up is west.
        #expect(Compass.name(of: .north, northAngleDeg: 90) == "West")
        #expect(Compass.name(of: .east, northAngleDeg: 90) == "North")
        #expect(Compass.name(of: .south, northAngleDeg: -45) == "South-west")
    }
}
