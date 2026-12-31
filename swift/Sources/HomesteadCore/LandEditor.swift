import Foundation
import Observation
import HomesteadEngine

/// The plot being chosen: found on the map or drawn on squared paper, one
/// corner at a time. The sheet in the app shows this and passes on the clicks.
///
/// Corners are in metres from `origin`, x east and y south; on paper there is
/// no origin and the top of the sheet is north.
@MainActor @Observable
public final class LandEditor {
    public enum Ground: String, Sendable, CaseIterable, Identifiable {
        case map, paper
        public var id: String { rawValue }
    }

    public enum Trouble: Equatable, Sendable { case noSuchPlace, silentPage, onlyNearby, offline, notInRegister, unreadable }

    public private(set) var ground: Ground
    public private(set) var drawing = PlotDrawing()
    /// Drawn all the way round.
    public private(set) var isClosed = false
    public private(set) var origin: Coordinate?
    /// Bumped when the view ought to go and look at the plot.
    public private(set) var sights = 0
    public private(set) var trouble: Trouble?
    public private(set) var isSearching = false
    public private(set) var isSurveying = false
    /// What the file read last had in it, the largest first, and which of them
    /// is on the drawing.
    public private(set) var outlines: [PlotOutline] = []
    public private(set) var outline = 0
    /// The outline is right but nobody says where it lies: it has yet to be
    /// moved to its place.
    public private(set) var isAdrift = false
    /// For the climate, where there are no coordinates to ask it by.
    public var town: Place?

    /// How big to draw a plot nobody has drawn: as in the listing, or as in
    /// the plan being changed.
    private var usualArea: Double
    private var past: [(PlotDrawing, Bool, Coordinate?)] = []
    /// Where the whole plot was when it was taken hold of.
    private var held: [Point]?
    private let service: LandService

    public init(ground: Ground, document: PlanDocument? = nil, service: LandService) {
        self.ground = ground
        self.service = service
        usualArea = document.map { Polygon.area($0.plot.boundary) } ?? 1_000
        guard let document, let frame = document.frame ?? (ground == .paper ? LandFrame(origin: Coordinate(latitude: 0, longitude: 0), turnDeg: document.plot.northAngleDeg) : nil) else { return }
        // Back from the page to the lie of the land.
        drawing = PlotDrawing(corners: document.plot.boundary.map { frame.unturned($0) }, road: PlotDrawing(corners: document.plot.boundary).likelyFront)
        isClosed = true
        origin = document.frame?.origin
        self.ground = document.frame == nil ? .paper : ground
        sights = 1
    }

    public func change(to ground: Ground) {
        self.ground = ground
        trouble = nil
        sights += 1
    }

    public var problem: PlotDrawing.Problem? { isClosed ? drawing.problem : .unfinished }
    public var isReady: Bool { problem == nil && !isSurveying && (ground == .paper || origin != nil) }
    public var canUndo: Bool { !past.isEmpty }

    // MARK: - Drawing

    private func remember() {
        past.append((drawing, isClosed, origin))
        if past.count > 100 { past.removeFirst() }
    }

    public func undo() {
        guard let last = past.popLast() else { return }
        (drawing, isClosed, origin) = last
    }

    public func clear() {
        remember()
        isAdrift = false
        drawing = PlotDrawing()
        isClosed = false
    }

    /// Where a point on the map is on the drawing. The first one of a drawing
    /// is where it is measured from.
    public func point(at c: Coordinate) -> Point { LandFrame(origin: origin ?? c).point(c) }
    public func coordinate(of p: Point) -> Coordinate? { origin.map { LandFrame(origin: $0).coordinate(p) } }

    public func click(at c: Coordinate, reach: Double) {
        guard !isClosed else { return }
        if drawing.corners.isEmpty { remember(); origin = c; drawing.corners = [Point(x: 0, y: 0)]; return }
        click(point(at: c), reach: reach)
    }

    /// `reach` is how near counts as on it, in metres: a few points of screen.
    public func click(_ p: Point, reach: Double) {
        guard !isClosed else { return }
        if drawing.corners.count > 2, distance(p, drawing.corners[0]) < reach { return close() }
        remember()
        // Square to the side drawn last; the way back to the start is not
        // drawn yet and pulls at nothing.
        drawing.corners.append(p)
        let last = drawing.corners.count - 1
        if last >= 2 { drawing.corners[last] = tidy(PlotDrawing(corners: Array(drawing.corners.suffix(3))).snapped(p, moving: 2, within: reach), was: p) } else { drawing.corners[last] = tidy(p, was: p) }
    }

    public func close() {
        guard !isClosed, drawing.corners.count > 2 else { return }
        remember()
        isClosed = true
    }

    public func beginMoving() { remember() }

    public func move(_ i: Int, to p: Point, reach: Double) {
        guard drawing.corners.indices.contains(i) else { return }
        drawing.corners[i] = tidy(isClosed ? drawing.snapped(p, moving: i, within: reach) : p, was: p)
    }

    /// Half metres on squared paper, unless it has already been squared up.
    private func tidy(_ q: Point, was p: Point) -> Point {
        guard ground == .paper, q == p else { return q }
        return Point(x: (p.x * 2).rounded() / 2, y: (p.y * 2).rounded() / 2)
    }

    /// The whole plot, by the handle in the middle of it.
    public func moveAll(by d: Point) {
        if held == nil { remember(); held = drawing.corners }
        drawing.corners = held!.map { Point(x: $0.x + d.x, y: $0.y + d.y) }
        isAdrift = false
    }

    public func endMovingAll() { held = nil }

    public func split(_ side: Int, at p: Point) {
        remember()
        drawing.insert(at: p, onSide: side)
    }

    public func remove(_ i: Int) {
        guard drawing.corners.count > (isClosed ? 3 : 0) else { return }
        remember()
        drawing.remove(i)
    }

    public func setRoad(_ side: Int) {
        remember()
        drawing.road = drawing.road == side ? nil : side
    }

    public func setLength(_ metres: Double, ofSide i: Int) { remember(); drawing.setLength(metres, ofSide: i) }

    public func setArea(_ m2: Double) {
        usualArea = m2
        guard isClosed else { return }
        remember()
        drawing.setArea(m2)
    }

    /// An oblong to pull into shape.
    public func start() {
        remember()
        isAdrift = false
        drawing = .rectangle(area: usualArea, about: Point(x: 0, y: 0))
        isClosed = true
        sights += 1
    }

    // MARK: - Finding it

    /// Coordinates, a link to a map or a listing, or an address.
    public func find(_ text: String) async {
        guard !isSearching, text.contains(where: { !$0.isWhitespace }) else { return }
        // Corners out of a paper, pasted where the address goes.
        if Listing.link(in: text) == nil, case let corners = PlotOutline.read(Data(text.utf8)), !corners.isEmpty { return use(corners) }
        isSearching = true
        trouble = nil
        defer { isSearching = false }
        let area = Listing.area(in: text)
        var found = await service.locate(text)
        var isNearby = false
        if found == nil, Listing.link(in: text) == nil, let hit = await service.search(text) { (found, isNearby) = (hit.place, !hit.isExact) }
        guard let found else {
            // Not "no such village" to somebody whose Wi-Fi is off.
            let isOffline = await service.isOffline()
            return trouble = isOffline ? .offline : Listing.link(in: text) == nil ? .noSuchPlace : .silentPage
        }
        put(at: found, area: area)
        if isNearby { trouble = .onlyNearby }
    }

    /// Puts the plot there: the one already drawn, or an oblong of the size
    /// the listing gives.
    public func put(at c: Coordinate, area: Double? = nil) {
        remember()
        if let area { usualArea = area }
        origin = c
        ground = .map
        isAdrift = false
        if isClosed, area == nil, let box = Rect(bounding: drawing.corners) {
            drawing.corners = drawing.corners.map { Point(x: $0.x - box.midX, y: $0.y - box.midY) }
        } else {
            drawing = .rectangle(area: usualArea, about: Point(x: 0, y: 0))
            isClosed = true
        }
        sights += 1
    }

    // MARK: - As it is on paper

    /// A file with the corners in it: see `PlotOutline.read`.
    public func read(_ file: Data) {
        let found = PlotOutline.read(file)
        if found.isEmpty { trouble = .unreadable } else { use(found) }
    }

    private func use(_ found: [PlotOutline]) {
        outlines = found
        trouble = nil
        take(0)
    }

    /// One of the outlines that were read.
    public func take(_ i: Int) {
        guard outlines.indices.contains(i) else { return }
        let new = outlines[i]
        remember()
        outline = i
        isAdrift = false
        if let place = new.origin {
            origin = place
            ground = .map
            drawing = PlotDrawing(corners: new.corners)
        } else if ground == .map, origin != nil {
            // About where the plot was looked for.
            let box = Rect(bounding: drawing.corners)
            drawing = PlotDrawing(corners: new.corners.map { Point(x: $0.x + (box?.midX ?? 0), y: $0.y + (box?.midY ?? 0)) })
            isAdrift = true
        } else {
            ground = .paper
            drawing = PlotDrawing(corners: new.corners)
        }
        isClosed = true
        sights += 1
    }

    /// Where the paper says the plot is, while nobody has put it there yet.
    public var address: String? {
        guard isClosed, ground == .paper || isAdrift, outlines.indices.contains(outline), outlines[outline].origin == nil else { return nil }
        return outlines[outline].address
    }

    /// Takes the plot to its address: to the village, mostly, and from there it
    /// is moved by hand.
    public func goToAddress() async {
        guard !isSearching, let address else { return }
        isSearching = true
        trouble = nil
        defer { isSearching = false }
        guard let hit = await service.search(address) else {
            let isOffline = await service.isOffline()
            return trouble = isOffline ? .offline : .noSuchPlace
        }
        guard isClosed else { return }
        put(at: hit.place)
        isAdrift = true
    }

    private var middle: Coordinate? { Rect(bounding: drawing.corners).flatMap { coordinate(of: Point(x: $0.midX, y: $0.midY)) } }

    public var hasRegister: Bool { ground == .map && isClosed && middle.map(LandService.hasRegister) == true }

    /// The boundary the land register has for the plot the drawing lies on.
    public func askRegister() async {
        guard !isSearching, let middle else { return }
        isSearching = true
        trouble = nil
        defer { isSearching = false }
        if let found = await service.registered(at: middle) { use([found]) } else {
            let isOffline = await service.isOffline()
            trouble = isOffline ? .offline : .notInRegister
        }
    }

    // MARK: - Done

    /// Asks the open sources about the place, and lays the plan on it.
    public func survey() async -> LandChoice? {
        guard isReady, ground == .map, let origin, let box = Rect(bounding: drawing.corners) else { return nil }
        isSurveying = true
        defer { isSurveying = false }
        let middle = LandFrame(origin: origin).coordinate(Point(x: box.midX, y: box.midY))
        let survey = await service.survey(middle, reach: LandChoice.reach(for: drawing))
        return Task.isCancelled ? nil : LandChoice(drawing, at: origin, survey: survey)
    }
}

/// What a side of the page faces, once the page has been turned to the road.
public enum Compass {
    public static let names = ["North", "North-east", "East", "South-east", "South", "South-west", "West", "North-west"]

    public static func name(of edge: PlotEdge, northAngleDeg: Double) -> String {
        let bearing: Double
        switch edge {
        case .north: bearing = 0
        case .east: bearing = 90
        case .south: bearing = 180
        case .west: bearing = 270
        }
        let eighth = Int(((bearing - northAngleDeg) / 45).rounded())
        return names[((eighth % 8) + 8) % 8]
    }
}
