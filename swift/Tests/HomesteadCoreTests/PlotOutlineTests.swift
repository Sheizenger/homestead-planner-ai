import Testing
import Foundation
@testable import HomesteadEngine
@testable import HomesteadCore

/// The same plot, 30 m along the road and 40 m deep with a corner cut off,
/// however it comes.
@Suite struct PlotOutlineTests {
    private func only(_ text: String) throws -> PlotOutline {
        let found = PlotOutline.read(Data(text.utf8))
        try #require(found.count == 1, "\(found.count) in \(text.prefix(60))")
        return found[0]
    }

    /// Metres of a national grid: north, then east.
    private let grid = [(470_100.0, 2_200_000.0), (470_140.0, 2_200_000.0), (470_140.0, 2_200_020.0), (470_130.0, 2_200_030.0), (470_100.0, 2_200_030.0)]

    private func holds(_ o: PlotOutline) {
        #expect(abs(o.area - 1_150) < 3, "\(o.area)")
        #expect(o.corners.count == 5)
        // The cut corner is in the north-east: not mirrored, not turned over.
        let cut = o.corners.filter { $0.x > 0 && $0.y < 0 }
        #expect(cut.count == 2, "\(o.corners)")
    }

    @Test func anExtractFromTheRussianRegister() throws {
        let rows = (grid + [grid[0]]).enumerated().map { "<ordinate><x>\($1.0)</x><y>\($1.1)</y><ord_nmb>\($0 + 1)</ord_nmb><num_geopoint>\($0 + 1)</num_geopoint><delta_geopoint>0.1</delta_geopoint></ordinate>" }.joined(separator: "\n")
        // A shed's worth of an easement, which is no plot.
        let part = [(470_100.0, 2_200_000.0), (470_102.0, 2_200_000.0), (470_102.0, 2_200_002.0)].map { "<ordinate><x>\($0.0)</x><y>\($0.1)</y></ordinate>" }.joined()
        let new = try only("""
        <?xml version="1.0" encoding="UTF-8"?>
        <extract_about_property_land><land_record><object><common_data><type><code>002001001000</code></type><cad_number>50:20:0010203:45</cad_number></common_data></object>
        <contours_location><contours><contour><entity_spatial><sk_id>50.2</sk_id><spatials_elements><spatial_element><ordinates>\(rows)</ordinates></spatial_element></spatials_elements></entity_spatial></contour></contours></contours_location>
        <object_parts><entity_spatial><spatials_elements><spatial_element><ordinates>\(part)</ordinates></spatial_element></spatials_elements></entity_spatial></object_parts></land_record></extract_about_property_land>
        """)
        holds(new)
        #expect(new.name == "50:20:0010203:45")
        #expect(new.origin == nil)

        // As it was written until 2021.
        let units = grid.map { "<ns3:SpelementUnit TypeUnit=\"Точка\"><ns3:Ordinate X=\"\($0.0)\" Y=\"\($0.1)\" Ord_Nmb=\"1\" /></ns3:SpelementUnit>" }.joined()
        let old = try only("<KVZU><Parcels><Parcel CadastralNumber=\"50:20:0010203:45\"><EntitySpatial EntSys=\"ID0\"><ns3:Spatial_Element>\(units)</ns3:Spatial_Element></EntitySpatial></Parcel></Parcels></KVZU>")
        holds(old)
        #expect(old.name == "50:20:0010203:45")
    }

    /// A block of the register, zipped inside another archive with its
    /// signature, as it is sent: three plots, one with a hole in it and one in
    /// two pieces, the block round them and a zone across them.
    private static let sent = Data(base64Encoded: """
    UEsDBBQAAAAAAAAAIQBc6mEQ7wIAAO8CAAARAAAAUmVzcG9uc2UtODAtMS5aSVBQSwMEFAAAAAgAAAAhAAGlyswAAgAACg8AAAwAAAByZXBvcnQtMS54bWzNl9ty2yAQhu/7FBnf1xws
    JbWHkLs+QXvNIInpqJYgA6Rj9+m7ja2zOgpUOfhqF60+WPZnjdjDqa5ufinrSqPvN2SLNzdK56Yo9Y/7zfdvXz9/2TzwT0ydvJW5F7kspAOzEo+V1MIra0tv7Jmz7klWmfzImVW5sYUo
    pJecQXAhLiNu4HFmsp8q9wAwdW30NR5oQj/VmbI8xQeKDxgTTPHukKQM9R6C038NtTAIqUp9hMlM1UVPsQcy4vXDUQ+TG+3Nk3UCspMedqsbai3OlPalPwv3CCGy4swdRVnAXFvK0MVm
    12dOqErVEO/aoWYE1myhANIr15mcnXhyh+G3xQydODtzSnHjn58Dha4zDgk15rN1fXvMSZY4NI6zG3N2L+PgJU4Sx5nklc5zUG/P0aQgIRUioxWQyApRusChcZyLH16hcV4TThLHIatU
    CM2cKzQ+jqg9qKg7vGjmaKNBi/qffnUb2q/Cm86/J78bTv7m3YnEdie6xKFxnJW6E1mpOxH8Htp/v38rGq2HdIFD4zgr6YGupAeKP3wvRMOrHBpc85qVXLxXltftft/fPrJv/GB5JYsc
    Gs6BWqY4Rl6jvGY5SThnNq9XlNdQC7+NVq4VUSY+xHUadigd7VAapyC6yKHhnL8NIY1U0CInCefM5vXWDWpWOmgoLzT5GEWLH7B/AFBLAwQUAAAAAAAAACEAfaMzpQkAAAAJAAAAEAAA
    AHJlcG9ydC0xLnhtbC5zaWcwgm5vIHBsb3RQSwECFAMUAAAACAAAACEAAaXKzAACAAAKDwAADAAAAAAAAAAAAAAAgAEAAAAAcmVwb3J0LTEueG1sUEsBAhQDFAAAAAAAAAAhAH2jM6UJ
    AAAACQAAABAAAAAAAAAAAAAAAIABKgIAAHJlcG9ydC0xLnhtbC5zaWdQSwUGAAAAAAIAAgB4AAAAYQIAAAAAUEsDBBQAAAAAAAAAIQBp+ws+FAAAABQAAAAKAAAAcmVhZG1lLnR4dE91
    dCBvZiB0aGUgcmVnaXN0ZXIuUEsBAhQDFAAAAAAAAAAhAFzqYRDvAgAA7wIAABEAAAAAAAAAAAAAAIABAAAAAFJlc3BvbnNlLTgwLTEuWklQUEsBAhQDFAAAAAAAAAAhAGn7Cz4UAAAA
    FAAAAAoAAAAAAAAAAAAAAIABHgMAAHJlYWRtZS50eHRQSwUGAAAAAAIAAgB3AAAAWgMAAAAA
    """, options: .ignoreUnknownCharacters)!

    @Test func onlyThePlotsOutOfABlockOfTheRegister() {
        let found = PlotOutline.read(Self.sent)
        #expect(found.map(\.name) == ["50:20:0010203:45", "50:20:0010203:46", "50:20:0010203:47"])
        for (o, area) in zip(found, [1_200.0, 750, 600]) { #expect(abs(o.area - area) < 0.5, "\(o.name ?? "") \(o.area)") }
    }

    /// The same block the buttons are tried on.
    private static let block = try! Data(contentsOf: URL(filePath: #filePath).appending(path: "../../../../Homestead/HomesteadUITests/Block.xml").standardizedFileURL)

    @Test @MainActor func aPlotKnowsItsAddressUntilItIsThere() throws {
        let e = LandEditor(ground: .paper, service: LandService { _ in nil })
        e.read(Self.block)
        #expect(e.outlines.count == 14)
        let i = try #require(e.outlines.firstIndex { $0.name == "50:20:0010203:46" })
        e.take(i)
        #expect(abs(e.drawing.area - 1_040) < 0.5)
        #expect(e.address == "Московская область, Одинцовский район, д. Липки, ул. Лесная, 7")
        #expect(Listing.addresses(in: e.address!).last == "Московская область, Липки")
        // Put somewhere by hand, there is nothing left to look for.
        e.put(at: Coordinate(latitude: 55.7, longitude: 37))
        #expect(e.address == nil)
        #expect(!e.isAdrift)
        // On the map already, it lies about where it was looked for.
        e.take(i)
        #expect(e.isAdrift && e.address != nil)
        e.clear()
        #expect(!e.isAdrift && e.address == nil)
        #expect(PlotOutline.read(Self.sent).allSatisfy { $0.address == nil })
    }

    /// Asks the real map, only when told a file: `EXTRACT=file swift test
    /// --filter goesToItsAddress`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EXTRACT"] != nil))
    @MainActor func goesToItsAddress() async throws {
        let e = LandEditor(ground: .paper, service: LandService { _ in nil })
        e.read(try Data(contentsOf: URL(filePath: ProcessInfo.processInfo.environment["EXTRACT"]!)))
        var seen = Set<String>()
        for i in e.outlines.indices where seen.count < 3 && seen.insert(e.outlines[i].address ?? "").inserted {
            e.change(to: .paper)
            e.take(i)
            await e.goToAddress()
            print(e.outlines[i].name ?? "-", e.outlines[i].address ?? "-", "→", e.origin as Any, e.isAdrift, e.trouble as Any, e.drawing.area)
        }
    }

    @Test func aBrokenArchiveIsNoWorseThanAnEmptyOne() {
        let whole = [UInt8](Self.sent)
        for n in stride(from: 0, to: whole.count, by: 7) { _ = PlotOutline.read(Data(whole[..<n])) }
        for i in whole.indices { for flip in [UInt8(0xFF), 0x10] {
            var bad = whole
            bad[i] ^= flip
            _ = PlotOutline.read(Data(bad))
        } }
    }

    /// Some of the extracts have it so, and the parts others may walk over are
    /// no plots of their own.
    @Test func theOtherSpellingOfAnExtract() throws {
        let row = grid.map { "<ordinate><x>\($0.0)</x><_y>\($0.1)</_y></ordinate>" }.joined()
        let ring = "<entity_spatial><spatials_elements><spatial_element><ordinates>\(row)</ordinates></spatial_element></spatials_elements></entity_spatial>"
        let o = try only("<extract_about_property_land><land_record><object><common_data><cad_number>1:2:3:4</cad_number></common_data></object><object_parts><object_part><contours><contour>\(ring)</contour></contours></object_part></object_parts><contours_location><contours><contour>\(ring)</contour></contours></contours_location></land_record></extract_about_property_land>")
        holds(o)
        #expect(o.name == "1:2:3:4")
    }

    @Test func rowsCopiedOutOfAPaper() throws {
        holds(try only("№ X Y Mt\n" + grid.enumerated().map { "\($0 + 1) \($1.0) \($1.1) 0.10" }.joined(separator: "\n")))
        holds(try only(grid.enumerated().map { "н\($0 + 1);\(String($1.0).replacing(".", with: ","));\(String($1.1).replacing(".", with: ","));0,10" }.joined(separator: "\r\n")))
        // Copied row by row along a street, it says what it is and no more.
        #expect(PlotOutline.read(Data("A house, 120 m², on 10 ares, 5 000 000 roubles\n+7 495 123-45-67".utf8)).isEmpty)
        #expect(PlotOutline.read(Data("55.7512, 37.6184".utf8)).isEmpty)
        #expect(PlotOutline.read(Data()).isEmpty)
    }

    private var degrees: [Coordinate] {
        let frame = LandFrame(origin: Coordinate(latitude: 55.9, longitude: 37.4))
        return grid.map { frame.coordinate(Point(x: $0.1 - 2_200_015, y: 470_120 - $0.0)) }
    }

    @Test func filesInDegreesKnowTheirPlace() throws {
        let d = degrees, closed = d + [d[0]]
        let geo = "[" + closed.map { "[\($0.longitude),\($0.latitude)]" }.joined(separator: ",") + "]"
        // Written out here first: in one expression it is too much for the compiler.
        let commas = closed.map { "\($0.longitude),\($0.latitude),0" }.joined(separator: " ")
        let points = d.map { "<trkpt lat=\"\($0.latitude)\" lon=\"\($0.longitude)\"><ele>180</ele></trkpt>" }.joined()
        let turned = closed.map { "\($0.latitude) \($0.longitude)" }.joined(separator: " ")
        let known = closed.map { "\($0.longitude) \($0.latitude)" }.joined(separator: ", ")
        let rows = d.map { "\($0.latitude), \($0.longitude)" }.joined(separator: "\n")
        let all: [String] = [
            "{\"type\":\"FeatureCollection\",\"features\":[{\"type\":\"Feature\",\"properties\":{\"cad_num\":\"7\"},\"geometry\":{\"type\":\"MultiPolygon\",\"coordinates\":[[\(geo)]]}}]}",
            "{\"type\":\"Polygon\",\"coordinates\":[\(geo)]}",
            "<?xml version=\"1.0\"?><kml xmlns=\"http://www.opengis.net/kml/2.2\"><Document><Placemark><Polygon><outerBoundaryIs><LinearRing><coordinates>\n\(commas)\n</coordinates></LinearRing></outerBoundaryIs></Polygon></Placemark></Document></kml>",
            "<gpx><trk><trkseg>\(points)</trkseg></trk></gpx>",
            "<wfs><gml:Polygon><gml:exterior><gml:LinearRing><gml:posList srsDimension=\"2\">\(turned)</gml:posList></gml:LinearRing></gml:exterior></gml:Polygon></wfs>",
            "POLYGON ((\(known)))",
            rows,
        ]
        for text in all {
            let o = try only(text)
            holds(o)
            #expect(abs((o.origin?.latitude ?? 0) - 55.9) < 1e-5 && abs((o.origin?.longitude ?? 0) - 37.4) < 1e-5)
        }
        // Which of a register's plots it is: the one the place lies in.
        #expect(LandService.plot(at: Coordinate(latitude: 55.9, longitude: 37.4), in: Data(all[0].utf8)) != nil)
        #expect(LandService.plot(at: Coordinate(latitude: 55.901, longitude: 37.4), in: Data(all[0].utf8)) == nil)
        #expect(LandService.hasRegister(at: Coordinate(latitude: 47.2, longitude: 2.6)))
        #expect(!LandService.hasRegister(at: Coordinate(latitude: 55.9, longitude: 37.4)))
    }

    /// Web Mercator stretches everything by almost twice at this latitude.
    @Test func webMercatorIsNotTakenForMetres() throws {
        let k = 6_378_137.0, ring = degrees.map { "[\($0.longitude * .pi / 180 * k),\(asinh(tan($0.latitude * .pi / 180)) * k)]" }.joined(separator: ",")
        holds(try only("{\"type\":\"Polygon\",\"crs\":{\"type\":\"name\",\"properties\":{\"name\":\"urn:ogc:def:crs:EPSG::3857\"}},\"coordinates\":[[\(ring)]]}"))
    }

    @Test func pointsThatAreNoCornersAreLeftOut() throws {
        // Forty along each side of an oblong, none more than 4 cm off it.
        var ring: [(Double, Double)] = []
        for i in 0..<40 { ring.append((500_000 + Double(i), 1_000_000 + (i % 2 == 0 ? 0 : 0.04))) }
        for i in 0..<40 { ring.append((500_040, 1_000_000 + Double(i) * 0.75)) }
        for i in 0..<40 { ring.append((500_040 - Double(i), 1_000_030)) }
        for i in 0..<40 { ring.append((500_000, 1_000_030 - Double(i) * 0.75)) }
        let o = try #require(PlotOutline(north: ring.map(\.0), east: ring.map(\.1)))
        #expect(o.corners.count == 4)
        #expect(abs(o.area - 1_200) < 2)
        // A round one keeps a shape near enough to round.
        let round = (0..<400).map { Double($0) / 200 * .pi }
        let pond = try #require(PlotOutline(north: round.map { sin($0) * 40 }, east: round.map { cos($0) * 40 }))
        #expect(pond.corners.count <= 40 && abs(pond.area - .pi * 1_600) < 80)
    }

    @MainActor @Test func theEditorTakesThem() async throws {
        let service = LandService { _ in nil }
        let paper = grid.enumerated().map { "\($0 + 1) \($1.0) \($1.1)" }.joined(separator: "\n")
        // Looked for on the map first: the shape goes there, to be put in place.
        let e = LandEditor(ground: .map, service: service)
        e.put(at: Coordinate(latitude: 55.9, longitude: 37.4), area: 1_000)
        e.read(Data(paper.utf8))
        #expect(e.ground == .map && e.isReady && e.isAdrift && e.origin != nil)
        #expect(abs(e.drawing.area - 1_150) < 1)
        let before = e.drawing.corners
        e.moveAll(by: Point(x: 5, y: 0)); e.moveAll(by: Point(x: 9, y: -3)); e.endMovingAll()
        #expect(e.drawing.corners[0] == Point(x: before[0].x + 9, y: before[0].y - 3))
        #expect(!e.isAdrift)
        e.undo()
        #expect(e.drawing.corners == before)
        // Nowhere to put it: onto the squared paper.
        let p = LandEditor(ground: .map, service: service)
        await p.find(paper)
        #expect(p.ground == .paper && p.isReady && p.trouble == nil)
        p.read(Data("nothing here".utf8))
        #expect(p.trouble == .unreadable && p.isReady)
    }
}
