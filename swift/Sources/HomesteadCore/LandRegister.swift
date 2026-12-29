import Foundation
import HomesteadEngine

/// The land registers that show their boundaries to anybody: free, without a
/// key, told nothing but the coordinates. Nobody's name is asked for.
///
/// Most countries have none like that, Russia among them; there the outline
/// comes out of a file: see `PlotOutline.read`.
struct LandRegister: Sendable {
    let name: String
    /// South, west, north, east; roughly, as it only saves asking in vain.
    private let box: (Double, Double, Double, Double)
    private let ask: @Sendable (Coordinate) -> String

    func url(at c: Coordinate) -> URL? {
        guard c.latitude > box.0, c.longitude > box.1, c.latitude < box.2, c.longitude < box.3 else { return nil }
        return URL(string: ask(c))
    }

    static func covers(_ c: Coordinate) -> Bool { all.contains { $0.url(at: c) != nil } }

    /// A few metres about the place, for those that are asked by a rectangle.
    private static func about(_ c: Coordinate, latitudeFirst: Bool) -> String {
        let s = c.latitude - 0.00005, n = c.latitude + 0.00005, w = c.longitude - 0.00005, e = c.longitude + 0.00005
        return (latitudeFirst ? [s, w, n, e] : [w, s, e, n]).map { String(format: "%.6f", $0) }.joined(separator: ",")
    }

    /// The states whose counties have put their plots together, all on the same
    /// kind of server.
    private static func state(_ name: String, _ box: (Double, Double, Double, Double), _ layer: String) -> LandRegister {
        LandRegister(name: name, box: box) {
            "https://\(layer)/query?f=geojson&returnGeometry=true&outSR=4326&inSR=4326&geometryType=esriGeometryPoint&spatialRel=esriSpatialRelIntersects&geometry=\($0.longitude),\($0.latitude)"
        }
    }

    static let all: [LandRegister] = [
        LandRegister(name: "France", box: (41.3, -5.2, 51.1, 9.6)) {
            "https://apicarto.ign.fr/api/cadastre/parcelle?geom=%7B%22type%22%3A%22Point%22%2C%22coordinates%22%3A%5B\($0.longitude)%2C\($0.latitude)%5D%7D"
        },
        LandRegister(name: "Netherlands", box: (50.7, 3.3, 53.6, 7.3)) {
            "https://api.pdok.nl/kadaster/brk-kadastrale-kaart/ogc/v1/collections/perceel/items?f=json&limit=20&bbox=\(about($0, latitudeFirst: false))"
        },
        LandRegister(name: "Spain", box: (27.6, -18.2, 43.8, 4.4)) {
            "https://ovc.catastro.meh.es/INSPIRE/wfsCP.aspx?service=wfs&version=2&request=getfeature&typenames=cp:cadastralparcel&srsname=EPSG::4326&bbox=\(about($0, latitudeFirst: true))"
        },
        LandRegister(name: "Czechia", box: (48.5, 12.0, 51.1, 18.9)) {
            "https://services.cuzk.cz/wfs/inspire-cp-wfs.asp?service=WFS&version=2.0.0&request=GetFeature&typeNames=CP:CadastralParcel&srsName=urn:ogc:def:crs:EPSG::4326&count=20&bbox=\(about($0, latitudeFirst: true)),urn:ogc:def:crs:EPSG::4326"
        },
        LandRegister(name: "Switzerland", box: (45.8, 5.9, 47.9, 10.6)) {
            "https://api3.geo.admin.ch/rest/services/all/MapServer/identify?geometryType=esriGeometryPoint&layers=all:ch.kantone.cadastralwebmap-farbe&sr=4326&tolerance=0&returnGeometry=true&geometryFormat=geojson&geometry=\($0.longitude),\($0.latitude)"
        },
        LandRegister(name: "Norway", box: (57.9, 4.4, 71.3, 31.2)) {
            "https://ws.geonorge.no/eiendom/v1/punkt/omrader?koordsys=4258&utkoordsys=4258&radius=2&maksTreff=20&nord=\($0.latitude)&ost=\($0.longitude)"
        },
        LandRegister(name: "Estonia", box: (57.5, 21.7, 59.8, 28.3)) {
            "https://gsavalik.envir.ee/geoserver/kataster/ows?service=WFS&version=2.0.0&request=GetFeature&typeNames=kataster:ky_kehtiv&outputFormat=application/json&srsName=EPSG:4326&count=20&cql_filter=INTERSECTS(geom,SRID%3D4326;POINT(\($0.longitude)%20\($0.latitude)))"
        },
        LandRegister(name: "Slovenia", box: (45.4, 13.3, 46.9, 16.7)) {
            "https://ipi.eprostor.gov.si/wfs-si-gurs-kn/wfs?service=WFS&version=2.0.0&request=GetFeature&typeNames=SI.GURS.KN:PARCELE&outputFormat=application/json&srsName=EPSG:4326&count=20&bbox=\(about($0, latitudeFirst: true)),urn:ogc:def:crs:EPSG::4326"
        },
        state("North Carolina", (33.8, -84.4, 36.6, -75.4), "services.nconemap.gov/secure/rest/services/NC1Map_Parcels/FeatureServer/1"),
        state("Vermont", (42.7, -73.5, 45.1, -71.4), "services1.arcgis.com/BkFxaEFNwHqX3tAw/arcgis/rest/services/FS_VCGI_OPENDATA_Cadastral_VTPARCELS_poly_standardized_parcels_SP_v1/FeatureServer/0"),
        state("Massachusetts", (41.2, -73.6, 42.9, -69.9), "services1.arcgis.com/hGdibHYSPO59RG1h/arcgis/rest/services/Massachusetts_Property_Tax_Parcels/FeatureServer/0"),
        state("Connecticut", (40.9, -73.8, 42.1, -71.7), "services3.arcgis.com/3FL1kr7L4LvwA2Kb/arcgis/rest/services/Connecticut_CAMA_and_Parcel_Layer/FeatureServer/0"),
        state("New Jersey", (38.9, -75.6, 41.4, -73.9), "maps.nj.gov/arcgis/rest/services/Framework/Cadastral/MapServer/0"),
        state("Maine", (43.0, -71.1, 47.5, -66.9), "services1.arcgis.com/RbMX0mRVOFNTdLzd/arcgis/rest/services/Maine_Parcels_Organized_Towns/FeatureServer/10"),
        state("Ohio", (38.4, -84.9, 42.0, -80.5), "services2.arcgis.com/MlJ0G8iWUyC7jAmu/arcgis/rest/services/OhioStatewidePacels_full_view/FeatureServer/0"),
        state("Wisconsin", (42.4, -92.9, 47.1, -86.8), "services3.arcgis.com/n6uYoouQZW75n5WI/arcgis/rest/services/Wisconsin_Statewide_Parcels_DB/FeatureServer/0"),
        state("North Dakota", (45.9, -104.1, 49.0, -96.5), "services1.arcgis.com/GOcSXpzwBHyk2nog/arcgis/rest/services/NDGISHUB_Parcels/FeatureServer/0"),
        state("Florida", (24.4, -87.7, 31.0, -79.9), "services9.arcgis.com/Gh9awoU677aKree0/arcgis/rest/services/Florida_Statewide_Cadastral/FeatureServer/0"),
    ]
}

extension LandService {
    public static func hasRegister(at c: Coordinate) -> Bool { LandRegister.covers(c) }

    /// The plot this place is in, by the land register.
    public func registered(at c: Coordinate) async -> PlotOutline? {
        for register in LandRegister.all {
            guard let url = register.url(at: c), let data = await get(url) else { continue }
            if let hit = Self.plot(at: c, in: data) { return hit }
        }
        return nil
    }

    static func plot(at c: Coordinate, in data: Data) -> PlotOutline? {
        PlotOutline.read(data).last { outline in
            outline.origin.map { Polygon.contains(LandFrame(origin: $0).point(c), polygon: outline.corners) } ?? false
        }
    }
}
