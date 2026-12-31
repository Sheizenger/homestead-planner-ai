//
//  SceneController.swift
//  Homestead
//
//  The 3D view. The drawing is done by SceneViewer.html — a self-contained
//  page built from `viewer/`, which asks nothing of the network — in a web
//  view. This class is the whole of the conversation between the two: a plan
//  goes in as JSON, and what was clicked or dragged comes back.
//

import SwiftUI
import WebKit
import HomesteadEngine
import HomesteadCore

@Observable
final class SceneController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private(set) var isReady = false
    private(set) var failure: String?

    /// Made when the window first asks for it: this object is created before
    /// the application is, and a web view needs one.
    @ObservationIgnored private(set) lazy var webView = makeWebView()
    @ObservationIgnored var onSelect: (String?) -> Void = { _ in }
    @ObservationIgnored var onMove: (String, Point) -> Void = { _, _ in }
    /// Its middle and its size after a corner was pulled.
    @ObservationIgnored var onResize: (String, Point, Size) -> Void = { _, _, _ in }
    @ObservationIgnored var onDrop: (String, Point) -> Void = { _, _ in }
    @ObservationIgnored var onKey: (String) -> Void = { _ in }

    @ObservationIgnored private(set) var shown: ViewerPlan?
    @ObservationIgnored private var selected: String?
    @ObservationIgnored private var warned: [String] = []
    @ObservationIgnored private var restarts = 0
    /// Asked to look underground before there was anything to ask.
    @ObservationIgnored private var startsUnderground = false

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.suppressesIncrementalRendering = true
        configuration.userContentController.add(self, name: "homestead")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.allowsMagnification = false
        view.allowsBackForwardNavigationGestures = false
        #if DEBUG
        view.isInspectable = true
        #endif
        load(in: view)
        return view
    }

    private func load(in view: WKWebView) {
        guard let page = Bundle.main.url(forResource: "SceneViewer", withExtension: "html") else {
            // Not while the window is being drawn, which is when this runs.
            Task { failure = L("The 3D view is missing from the app. Build it again from a clean copy.") }
            return
        }
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    // MARK: - Telling it things

    func show(_ plan: ViewerPlan?) {
        guard plan != shown else { return }
        shown = plan
        sendPlan()
    }

    /// Draws the plan again as the document has it — for when the view moved
    /// something and the document would not have it.
    func redraw() { sendPlan() }

    func select(_ id: String?) {
        guard id != selected else { return }
        selected = id
        run("homestead.select(\(literal(id)))")
    }

    func warn(_ ids: [String]) {
        guard ids != warned else { return }
        warned = ids
        run("homestead.setWarnings(\(literal(ids)))")
    }

    /// The keys go to the plan, and not to whatever was being written before.
    func takeKeys() { webView.window?.makeFirstResponder(webView) }

    /// Something of this size is on its way here from the list.
    func expect(_ size: Size) { run("homestead.setOptions({ incoming: { w: \(size.width), d: \(size.height) } })") }

    func focus(_ id: String) { run("homestead.focus(\(literal(id)))") }
    func fit() { run("homestead.fit()") }
    /// A tape to lay from anywhere to anywhere.
    func toggleTape() { run("homestead.tape()") }
    /// The month whose light and colours to show, January being 0.
    func show(month: Int) { run("homestead.setOptions({ month: \(month) })") }
    func toggleTop() { run("homestead.top()") }
    func toggleUnderground() { run("homestead.underground()") }
    func showUnderground() {
        startsUnderground = !isReady
        run("homestead.underground(true)")
    }

    /// What is on screen, as a PNG, without the controls over it.
    func picture(width: Int) async -> Data? {
        guard isReady else { return nil }
        let value = try? await webView.callAsyncJavaScript(
            "return homestead.picture(width)", arguments: ["width": width], in: nil, contentWorld: .page
        )
        guard let url = value as? String, let comma = url.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(url[url.index(after: comma)...]))
    }

    /// The view as it stands in the window, controls and all.
    func snapshot() async -> Data? {
        guard isReady, let tiff = try? await webView.takeSnapshot(configuration: nil).tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    private func sendPlan() {
        guard let shown else { return run("homestead.setPlan(null)") }
        guard let json = try? shown.json() else { return }
        run("homestead.setPlan(\(json)); homestead.select(\(literal(selected)))")
    }

    private func run(_ script: String) {
        // Before the page is up there is nobody to tell; `greet` catches up.
        guard isReady else { return }
        webView.evaluateJavaScript(script + "; null") { [weak self] _, error in
            guard let error = error as NSError? else { return }
            let detail = error.userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription
            MainActor.assumeIsolated { self?.note(detail) }
        }
    }

    private func literal(_ value: some Encodable) -> String {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    /// What the page is told before any plan: its words and its units.
    static func options(editable: Bool) -> String {
        let words: [String: String] = [
            "north": L("Turn north up"), "fit": L("Fit the plot"), "top": L("From above"), "names": L("Names"), "tape": L("Measure"),
            "locked": L("Locked"), "drag": L("Drag to move"), "under": L("Under the ground"), "cut": L("Section"),
            "stretch": L("Depth is drawn three times larger"), "frost": L("Freezes to here"), "noFrost": L("The ground hardly freezes here"),
            "frozen": L("Ground here may never thaw all through. Pipes need a calculation of their own."), "deep": L("deep"),
            "pumped": L("Needs a pump: too far to run downhill"), "m": Format.lengthUnit, "m2": Format.areaUnit, "mm": L("mm"),
        ]
        let json = (try? JSONEncoder().encode(words)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return "{ editable: \(editable), perMetre: \(Format.lengthFactor), strings: \(json) }"
    }

    private func greet() {
        isReady = true
        failure = nil
        run("homestead.setOptions(\(Self.options(editable: true)))")
        sendPlan()
        if startsUnderground { showUnderground() }
        run("homestead.setWarnings(\(literal(warned)))")
    }

    private func note(_ detail: String) {
        NSLog("3D view: %@", detail)
        if !isReady { failure = L("The 3D view couldn’t start.") + "\n" + detail }
    }

    // MARK: - Hearing back

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            greet()
        case "select":
            selected = body["id"] as? String
            onSelect(selected)
        case "move":
            if let id = body["id"] as? String, let x = body["x"] as? Double, let y = body["y"] as? Double {
                onMove(id, Point(x: x, y: y))
            }
        case "resize":
            if let id = body["id"] as? String, let x = body["x"] as? Double, let y = body["y"] as? Double, let w = body["w"] as? Double, let d = body["d"] as? Double {
                onResize(id, Point(x: x, y: y), Size(width: w, height: d))
            }
        case "drop":
            if let what = body["what"] as? String, let x = body["x"] as? Double, let y = body["y"] as? Double {
                onDrop(what, Point(x: x, y: y))
            }
        case "key":
            if let key = body["key"] as? String { onKey(key) }
        case "error":
            note(body["message"] as? String ?? "")
        default:
            break
        }
    }

    /// The page runs in a process of its own, which the system may end when
    /// memory is short. The plan is safe here; start the page again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        restarts += 1
        isReady = false
        if restarts > 3 {
            failure = L("The 3D view keeps stopping. Close other apps and open the plan again.")
        } else {
            load(in: webView)
        }
    }

    /// Nothing but the page itself: a file let go over the plan would
    /// otherwise open in its place.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        return (url.isFileURL && url.lastPathComponent == "SceneViewer.html") || url.absoluteString == "about:blank" ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        note(error.localizedDescription)
    }
}

struct SceneView: NSViewRepresentable {
    let controller: SceneController

    func makeNSView(context: Context) -> WKWebView { controller.webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
