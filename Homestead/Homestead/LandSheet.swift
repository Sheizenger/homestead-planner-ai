//
//  LandSheet.swift
//  Homestead
//
//  Choosing the plot: a real one, found on the map from a listing, an address
//  or its coordinates, or one drawn on squared paper. What a click does is
//  decided in LandEditor, under test; here it is only drawn.
//

import SwiftUI
import MapKit
import ImageIO
import UniformTypeIdentifiers
import HomesteadEngine
import HomesteadCore

struct LandSheet: View {
    let workspace: Workspace
    @State private var editor: LandEditor
    @State private var text = ""
    @State private var wanted = ""
    @State private var isOpening = false
    @State private var survey: Task<Void, Never>?
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss

    init(workspace: Workspace, ground: LandEditor.Ground) {
        self.workspace = workspace
        _editor = State(initialValue: LandEditor(ground: ground, document: workspace.model.document, service: .live))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ground
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                panel
                    .frame(width: 320)
            }
            Divider()
            footer
        }
        .frame(minWidth: 740, idealWidth: 1_000, minHeight: 500, idealHeight: 640)
        .onAppear { isTyping = editor.ground == .map && editor.origin == nil }
        .onDisappear { survey?.cancel() }
        .fileImporter(isPresented: $isOpening, allowedContentTypes: [.item]) { result in
            if case .success(let file) = result { read(file) }
        }
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first(where: \.isFileURL) else { return false }
            read(file)
            return true
        }
    }

    // MARK: - The ground

    private var ground: some View {
        ZStack {
            switch editor.ground {
            case .map: LandMap(editor: editor)
            case .paper: LandPaper(editor: editor)
            }
        }
        .overlay(alignment: .top) {
            Text(hint)
                .font(.callout)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(.regularMaterial, in: .capsule)
                .padding(.top, 12)
                .allowsHitTesting(false)
        }
        .overlay {
            if editor.isSurveying {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(L("Reading the hills, roads, woods and weather of the place…"))
                }
                .padding(22)
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
        .disabled(editor.isSurveying)
    }

    private var hint: String {
        if editor.isClosed { return L("Drag the corners. The dot on a side makes a new one.") }
        switch editor.drawing.corners.count {
        case 0: return L("Click where the first corner is")
        case 1, 2: return L("Click the next corner")
        default: return L("Click the first corner to finish")
        }
    }

    // MARK: - The panel

    private var panel: some View {
        Form {
            Section {
                Picker(L("Plot"), selection: Binding(get: { editor.ground }, set: { editor.change(to: $0) })) {
                    Text(L("On the map")).tag(LandEditor.Ground.map)
                    Text(L("On paper")).tag(LandEditor.Ground.paper)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                switch editor.ground {
                case .map:
                    search
                    if editor.hasRegister {
                        Button(L("Take the boundary from the land register"), systemImage: "building.columns") { Task { await editor.askRegister() } }
                            .disabled(editor.isSearching)
                            .help(L("Finds the plot the middle of the drawing lies on"))
                    }
                case .paper:
                    LabeledContent(L("Nearest town")) { TownMenu(title: town) { editor.town = $0 } }
                }
                Button(L("Open a file with the corners…"), systemImage: "doc.badge.arrow.up") { isOpening = true }
                    .help(L("An extract from the Russian land register (XML, or the ZIP it came in), GeoJSON, KML, KMZ, GPX, GML, or a table of coordinates"))
                if editor.trouble == .unreadable { trouble(L("No plot was found in that file. It takes an extract from the Russian land register as XML or ZIP, not PDF, or GeoJSON, KML, KMZ, GPX, GML, or rows of coordinates.")) }
                if editor.outlines.count > 1 {
                    // Kept as it was: the next file may have fewer in it.
                    let outlines = editor.outlines
                    // A block of the register has hundreds of plots in it.
                    if outlines.count > 12 {
                        TextField(L("Number of the plot"), text: $wanted, prompt: Text(outlines.first { $0.name != nil }?.name ?? ""))
                            .accessibilityIdentifier("plot-number")
                            .onSubmit {
                                let whole = outlines.firstIndex { $0.name == wanted || $0.name?.hasSuffix(":" + wanted) == true }
                                if !wanted.isEmpty, let i = whole ?? outlines.firstIndex(where: { $0.name?.contains(wanted) == true }) { editor.take(i) }
                            }
                    }
                    Picker(L("Outline in the file"), selection: Binding(get: { editor.outline }, set: { editor.take($0) })) {
                        ForEach(outlines.indices.filter { $0 == editor.outline || wanted.isEmpty || outlines[$0].name?.contains(wanted) == true }.prefix(200), id: \.self) { i in
                            Text([outlines[i].name, Format.acreage(outlines[i].area)].compactMap { $0 }.joined(separator: " · ")).tag(i)
                        }
                    }
                }
                if let address = editor.address {
                    LabeledContent(L("Address")) { Text(address).multilineTextAlignment(.trailing).textSelection(.enabled) }
                    HStack {
                        Button(L("Take it to its address"), systemImage: "mappin.and.ellipse") { Task { await editor.goToAddress() } }
                            .disabled(editor.isSearching)
                            .help(L("Asks OpenStreetMap where that is and puts the plot there on the map"))
                        if editor.isSearching { ProgressView().controlSize(.small) }
                    }
                    if editor.ground == .paper { outcome }
                }
                if editor.isAdrift {
                    Label(L("The shape is exact, but the paper gives a local grid, not a place on the map. Drag it by the handle in the middle to where it lies."), systemImage: "hand.draw")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text(editor.ground == .map
                    ? L("From the coordinates come the real hills, roads, houses, woods and water around, the climate and the soil.")
                    : L("The top of the sheet is north. The town gives the climate and the depth of frost."))
            }
            if editor.isClosed { outline } else {
                Section {
                    Button(L("Start with a rectangle"), systemImage: "rectangle") { editor.start() }
                        .disabled(editor.ground == .map && editor.origin == nil)
                }
            }
        }
        .formStyle(.grouped)
        .disabled(editor.isSurveying)
    }

    private var town: String {
        (editor.town?.name ?? workspace.model.document.plot.site?.name).map { L($0) } ?? L("Not chosen")
    }

    @ViewBuilder private var search: some View {
        TextField(L("Link, coordinates or address"), text: $text, prompt: Text(L("Paste a listing, a map link, coordinates or an address")), axis: .vertical)
            .labelsHidden()
            .lineLimit(1...5)
            .focused($isTyping)
            .onSubmit(find)
        HStack {
            Button(L("Find"), systemImage: "magnifyingglass", action: find)
                .disabled(editor.isSearching || text.allSatisfy(\.isWhitespace))
            if editor.isSearching { ProgressView().controlSize(.small) }
        }
        outcome
    }

    /// Why a place wasn’t found.
    @ViewBuilder private var outcome: some View {
        switch editor.trouble {
        case .noSuchPlace: trouble(L("Nothing was found by that. Try the coordinates, or the name of the nearest village, and move the plot from there."))
        case .silentPage: trouble(L("That page doesn’t say where the plot is. Copy the coordinates or the address from it instead."))
        case .onlyNearby: trouble(L("The exact address isn’t on the map, only the place it is in. Move the plot to where it lies."))
        case .offline: trouble(L("There is no connection to the internet, so the place can’t be looked up. Draw the plot on paper, or try again later."))
        case .notInRegister: trouble(L("The register has no plot at the middle of the drawing. Move it onto the plot and ask again."))
        case .unreadable, nil: EmptyView()
        }
    }

    private func trouble(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }

    private func read(_ file: URL) {
        let isLent = file.startAccessingSecurityScopedResource()
        defer { if isLent { file.stopAccessingSecurityScopedResource() } }
        wanted = ""
        editor.read((try? Data(contentsOf: file, options: .mappedIfSafe)) ?? Data())
    }

    private func find() {
        // Return in a tall field adds a line before it submits.
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = wanted
        isTyping = false
        Task { await editor.find(wanted) }
    }

    private var outline: some View {
        Section(L("Outline")) {
            LabeledContent(L("Area")) {
                VStack(alignment: .trailing, spacing: 3) {
                    NumberField(value: editor.drawing.area, unit: Format.areaUnit, factor: Format.areaFactor, range: PlotDrawing.smallest...PlotDrawing.largest, hasStepper: false) { editor.setArea($0) }
                    Text(Format.acreage(editor.drawing.area)).font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent(L("All the way round")) { Text(Format.metres(editor.drawing.perimeter)).monospacedDigit() }
            ForEach(editor.drawing.corners.indices, id: \.self) { side in
                LabeledContent {
                    HStack(spacing: 8) {
                        NumberField(value: editor.drawing.length(ofSide: side), unit: Format.lengthUnit, factor: Format.lengthFactor, range: 1...PlotDrawing.longest, digits: 1, hasStepper: false) { editor.setLength($0, ofSide: side) }
                        Toggle(L("Road"), systemImage: "road.lanes", isOn: Binding(get: { editor.drawing.road == side }, set: { _ in editor.setRoad(side) }))
                            .toggleStyle(.button)
                            .labelStyle(.iconOnly)
                            .help(L("The road is on this side: the gate goes here"))
                    }
                } label: {
                    Text(L("Side %lld", side + 1))
                }
            }
            if editor.drawing.road == nil {
                Text(editor.ground == .map ? L("The gate will face the nearest road. Mark a side to choose it yourself.") : L("Mark the side the road is on: the gate goes there."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - The foot

    private var footer: some View {
        HStack(spacing: 10) {
            Button { editor.undo() } label: { Label(L("Undo"), systemImage: "arrow.uturn.backward") }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!editor.canUndo || isTyping)
            Button(L("Start over")) { editor.clear() }.disabled(editor.drawing.corners.isEmpty)
            Spacer()
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            Button(L("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(L("Use this plot"), action: finish)
                .buttonStyle(.borderedProminent)
                .disabled(!editor.isReady)
        }
        .padding(14)
    }

    private var problem: String? {
        switch editor.isClosed ? editor.drawing.problem : nil {
        case .crossing: return L("The sides cross each other.")
        case .tooSmall: return L("Too small to plan: at least %@.", Format.area(PlotDrawing.smallest))
        case .tooLarge: return L("Too large to plan.")
        case .tooNarrow: return L("Too narrow to build on.")
        case .unfinished, nil: return nil
        }
    }

    private func finish() {
        if editor.ground == .paper {
            workspace.useDrawing(editor.drawing, town: editor.town)
            return dismiss()
        }
        survey = Task {
            guard let land = await editor.survey() else { return }
            workspace.use(land)
            dismiss()
        }
    }
}

// MARK: - The map

private struct LandMap: View {
    let editor: LandEditor
    @State private var camera: MapCameraPosition = .region(LandMap.wide)
    @State private var region: MKCoordinateRegion = LandMap.wide
    @State private var isSatellite = true

    /// Europe and western Russia, until there is somewhere to look at.
    private static let wide = MKCoordinateRegion(center: .init(latitude: 52, longitude: 25), span: .init(latitudeDelta: 34, longitudeDelta: 60))

    var body: some View {
        GeometryReader { space in
            // Metres to a point of screen.
            let grain = max(0.001, region.span.latitudeDelta * 111_132 / max(1, space.size.height))
            MapReader { proxy in
                Map(position: $camera, interactionModes: [.pan, .zoom]) {
                    // Under the outline, so that something shows while the map moves.
                    if corners.count > 2 { MapPolygon(coordinates: corners).foregroundStyle(Theme.accent.opacity(editor.isClosed ? 0.18 : 0)) }
                }
                .mapStyle(isSatellite ? MapStyle.hybrid(elevation: .flat) : MapStyle.standard(elevation: .flat))
                .mapControls { MapScaleView(); MapZoomStepper() }
                .onMapCameraChange(frequency: .continuous) { region = $0.region }
                .onTapGesture(coordinateSpace: .local) { point in
                    guard let c = proxy.convert(point, from: .local) else { return }
                    editor.click(at: Coordinate(latitude: c.latitude, longitude: c.longitude), reach: grain * 12)
                }
                .overlay {
                    OutlineEditor(
                        editor: editor, reach: grain * 9, revision: [region.center.latitude, region.center.longitude, region.span.latitudeDelta, space.size.width, space.size.height],
                        toScreen: { p in
                            editor.coordinate(of: p).flatMap { proxy.convert(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude), to: .local) }
                        },
                        toPlot: { point in
                            proxy.convert(point, from: .local).map { editor.point(at: Coordinate(latitude: $0.latitude, longitude: $0.longitude)) }
                        }
                    )
                }
                .clipped()
            }
        }
        .overlay(alignment: .bottomLeading) {
            Picker(L("Map"), selection: $isSatellite) {
                Text(L("Satellite")).tag(true)
                Text(L("Map")).tag(false)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(3)
            .background(.regularMaterial, in: .rect(cornerRadius: 9))
            // Above the names of those the map belongs to, which have to show.
            .padding(.leading, 10).padding(.bottom, 32)
        }
        .onChange(of: editor.sights, initial: true) { look() }
    }

    private var corners: [CLLocationCoordinate2D] {
        editor.drawing.corners.compactMap { editor.coordinate(of: $0) }.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    /// The whole plot, with room to see what is beside it.
    private func look() {
        guard let origin = editor.origin else { return }
        let box = Rect(bounding: editor.drawing.corners) ?? Rect(minX: -20, minY: -20, maxX: 20, maxY: 20)
        let middle = editor.coordinate(of: Point(x: box.midX, y: box.midY)) ?? origin
        let wide = max(box.width, box.height, 25) * 2.2
        camera = .region(MKCoordinateRegion(center: .init(latitude: middle.latitude, longitude: middle.longitude), latitudinalMeters: wide, longitudinalMeters: wide))
    }
}

// MARK: - Squared paper

private struct LandPaper: View {
    let editor: LandEditor
    /// What is in the middle, and points of screen to a metre.
    @State private var middle = Point(x: 0, y: 0)
    @State private var scale = 7.0
    @State private var held: (middle: Point, scale: Double)?

    var body: some View {
        GeometryReader { space in
            let size = space.size
            Canvas { context, size in squares(context, size) }
                .background(Color(nsColor: .textBackgroundColor))
                .contentShape(.rect)
                .onTapGesture(coordinateSpace: .local) { point in editor.click(plot(point, size), reach: 12 / scale) }
                .gesture(DragGesture(minimumDistance: 4).onChanged { drag in
                    let from = held ?? (middle: middle, scale: scale)
                    held = from
                    middle = Point(x: from.middle.x - drag.translation.width / scale, y: from.middle.y - drag.translation.height / scale)
                }.onEnded { _ in held = nil })
                .simultaneousGesture(MagnifyGesture().onChanged { pinch in
                    let from = held ?? (middle: middle, scale: scale)
                    held = from
                    scale = limited(from.scale * pinch.magnification)
                }.onEnded { _ in held = nil })
                .overlay {
                    OutlineEditor(
                        editor: editor, reach: 9 / scale, revision: [middle.x, middle.y, scale, size.width, size.height],
                        toScreen: { CGPoint(x: size.width / 2 + ($0.x - middle.x) * scale, y: size.height / 2 + ($0.y - middle.y) * scale) },
                        toPlot: { plot($0, size) }
                    )
                }
                .clipped()
                .onChange(of: editor.sights, initial: true) { look(size) }
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 6) {
                Button { scale = limited(scale / 1.4) } label: { Image(systemName: "minus.magnifyingglass") }.help(L("Zoom out"))
                Button { scale = limited(scale * 1.4) } label: { Image(systemName: "plus.magnifyingglass") }.help(L("Zoom in"))
            }
            .padding(12)
        }
        .overlay(alignment: .topTrailing) {
            Label(L("North"), systemImage: "location.north.fill").font(.caption).foregroundStyle(.secondary).padding(14)
        }
    }

    private func plot(_ p: CGPoint, _ size: CGSize) -> Point {
        Point(x: middle.x + (p.x - size.width / 2) / scale, y: middle.y + (p.y - size.height / 2) / scale)
    }

    private func limited(_ scale: Double) -> Double { min(60, max(0.4, scale)) }

    private func look(_ size: CGSize) {
        guard let box = Rect(bounding: editor.drawing.corners), box.width > 0, box.height > 0, size.width > 0 else { return }
        middle = Point(x: box.midX, y: box.midY)
        scale = limited(min(size.width / box.width, size.height / box.height) * 0.62)
    }

    /// A square is a metre close to, and ten or a hundred further off.
    private func squares(_ context: GraphicsContext, _ size: CGSize) {
        let step = scale > 14 ? 1.0 : scale > 3 ? 5 : scale > 0.8 ? 20 : 100
        let left = middle.x - size.width / 2 / scale, top = middle.y - size.height / 2 / scale
        var fine = Path(), bold = Path()
        for i in stride(from: Int((left / step).rounded(.up)), through: Int(((left + size.width / scale) / step).rounded(.down)), by: 1) {
            let x = (Double(i) * step - left) * scale, line = Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }
            if i % 5 == 0 { bold.addPath(line) } else { fine.addPath(line) }
        }
        for i in stride(from: Int((top / step).rounded(.up)), through: Int(((top + size.height / scale) / step).rounded(.down)), by: 1) {
            let y = (Double(i) * step - top) * scale, line = Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }
            if i % 5 == 0 { bold.addPath(line) } else { fine.addPath(line) }
        }
        context.stroke(fine, with: .color(.primary.opacity(0.06)), lineWidth: 1)
        context.stroke(bold, with: .color(.primary.opacity(0.14)), lineWidth: 1)
        context.draw(Text(L("A square is %@", Format.metres(step))).font(.caption).foregroundStyle(.secondary), at: CGPoint(x: 14, y: size.height - 18), anchor: .leading)
    }
}

// MARK: - The outline over either

private struct OutlineEditor: View {
    let editor: LandEditor
    let reach: Double
    /// Changes whenever the ground under it has moved.
    let revision: [Double]
    let toScreen: (Point) -> CGPoint?
    let toPlot: (CGPoint) -> Point?

    @State private var held: Int?
    /// Falls back by itself, even when a drag is cut short.
    @GestureState private var isDragging = false

    var body: some View {
        let corners = editor.drawing.corners, places = corners.compactMap(toScreen)
        ZStack {
            Color.clear.allowsHitTesting(false)
            if places.count == corners.count, !places.isEmpty {
                line(places)
                if editor.isClosed {
                    ForEach(places.indices, id: \.self) { side in middle(of: side, places) }
                }
                ForEach(places.indices, id: \.self) { i in corner(i, at: places[i]) }
                if editor.isClosed { handle(places) }
            }
        }
        .coordinateSpace(.named("outline"))
        .onChange(of: isDragging) { if !isDragging { held = nil } }
    }

    private func line(_ places: [CGPoint]) -> some View {
        ZStack {
            Path { path in
                path.addLines(places)
                if editor.isClosed { path.closeSubpath() }
            }
            .fill(Theme.accent.opacity(editor.isClosed ? 0.16 : 0))
            Path { path in
                path.addLines(places)
                if editor.isClosed { path.closeSubpath() }
            }
            .stroke(editor.isClosed && editor.drawing.problem != nil ? Color.orange : Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if let road = editor.drawing.road, editor.isClosed, places.indices.contains(road) {
                Path { $0.addLines([places[road], places[(road + 1) % places.count]]) }
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }

    private func corner(_ i: Int, at place: CGPoint) -> some View {
        Circle()
            .fill(.white)
            .stroke(i == 0 && !editor.isClosed ? Color.orange : Theme.accent, lineWidth: 3)
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .padding(7)
            .contentShape(.circle)
            .onTapGesture { if i == 0 { editor.close() } }
            .highPriorityGesture(drag { i })
            .contextMenu { Button(L("Remove this corner"), role: .destructive) { editor.remove(i) }.disabled(editor.drawing.corners.count < 4) }
            .position(place)
            .accessibilityLabel(L("Corner %lld", i + 1))
    }

    /// Takes the whole plot along.
    @ViewBuilder private func handle(_ places: [CGPoint]) -> some View {
        let xs = places.map(\.x), ys = places.map(\.y)
        // In the way of the corners when the plot is a speck.
        if let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(), min(right - left, bottom - top) > 90 {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(.regularMaterial, in: .circle)
                .overlay { Circle().strokeBorder(editor.isAdrift ? Color.orange : Theme.accent, lineWidth: editor.isAdrift ? 3 : 1.5) }
                .contentShape(.circle)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named("outline"))
                        .onChanged { drag in
                            guard let from = toPlot(drag.startLocation), let to = toPlot(drag.location) else { return }
                            editor.moveAll(by: Point(x: to.x - from.x, y: to.y - from.y))
                        }
                        .onEnded { _ in editor.endMovingAll() }
                )
                .position(x: (left + right) / 2, y: (top + bottom) / 2)
                .help(L("Move the whole plot"))
                .accessibilityLabel(L("Move the whole plot"))
        }
    }

    private func middle(of side: Int, _ places: [CGPoint]) -> some View {
        let a = places[side], b = places[(side + 1) % places.count], long = hypot(b.x - a.x, b.y - a.y)
        let at = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        // The length stands off the side, away from the middle of the plot.
        let centre = CGPoint(x: places.map(\.x).reduce(0, +) / Double(places.count), y: places.map(\.y).reduce(0, +) / Double(places.count))
        var out = CGPoint(x: (b.y - a.y) / max(1, long), y: (a.x - b.x) / max(1, long))
        if out.x * (at.x - centre.x) + out.y * (at.y - centre.y) < 0 { out = CGPoint(x: -out.x, y: -out.y) }
        return ZStack {
            // One being pulled out stays, however short its side becomes.
            if long > 34 || held == side + 1 {
                Circle().fill(Theme.accent).stroke(.white, lineWidth: 1.5).frame(width: 9, height: 9)
                    .padding(8)
                    .contentShape(.circle)
                    .highPriorityGesture(drag { editor.split(side, at: toPlot(at) ?? editor.drawing.corners[side]); return side + 1 })
                    .position(at)
            }
            if long > 44 {
                Text(Format.metres(editor.drawing.length(ofSide: side)))
                    .font(.caption.weight(.medium)).monospacedDigit()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.regularMaterial, in: .capsule)
                    .position(x: at.x + out.x * 30, y: at.y + out.y * 22)
                    .allowsHitTesting(false)
            }
        }
    }

    /// `start` says which corner is being dragged, making it if need be.
    private func drag(_ start: @escaping () -> Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("outline"))
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                if held == nil {
                    let before = editor.drawing.corners.count, i = start()
                    if editor.drawing.corners.count == before { editor.beginMoving() }
                    held = i
                }
                if let held, let p = toPlot(value.location) { editor.move(held, to: p, reach: reach) }
            }
            .onEnded { _ in held = nil }
    }
}

// MARK: - Heights

extension LandService {
    static let live = LandService { data in Picture.rgb(data) }
}

/// The one thing the core cannot do for itself: a PNG into bytes. The numbers
/// in a height tile are not colours, so they are taken as they are stored.
private enum Picture {
    nonisolated static func rgb(_ png: Data) -> [UInt8]? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.bitsPerComponent == 8, let data = image.dataProvider?.data as Data? else { return nil }
        // Red first, or last, by how the decoder laid it out.
        let red = image.bitmapInfo.contains(.byteOrder32Little) ? 2 : 0
        let step = image.bitsPerPixel / 8, row = image.bytesPerRow, width = image.width, height = image.height
        guard step >= 3, data.count >= row * (height - 1) + step * width else { return nil }
        var out = [UInt8](repeating: 0, count: width * height * 3)
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for y in 0..<height {
                for x in 0..<width {
                    let from = y * row + x * step, to = (y * width + x) * 3
                    out[to] = bytes[from + red]; out[to + 1] = bytes[from + 1]; out[to + 2] = bytes[from + 2 - red]
                }
            }
        }
        return out
    }
}
