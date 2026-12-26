// The 3D page on its own, in the same web view the app shows it in:
//
//     swift scripts/look_at_scene.swift viewer/plans/riverside.json shots/scene
//
// Writes what is seen to <prefix>.png, says what the graphics card made of it,
// and fails if the picture is one flat colour.

import AppKit
import WebKit

/// Draws, and reads the middle of each cell of a grid back from the card.
let probe = """
// First whether this machine draws anything at all in a page: a card painted
// plain red, with and without smoothing, and a triangle.
const control = [true, false].map((antialias) => {
  const c = Object.assign(document.createElement('canvas'), { width: 80, height: 80 });
  c.style.cssText = `position:fixed;z-index:99;bottom:10px;left:${antialias ? 10 : 100}px;width:80px;height:80px`;
  document.body.append(c);
  const g = c.getContext('webgl2', { antialias }), of = (type, text) => { const x = g.createShader(type); g.shaderSource(x, text); g.compileShader(x); return x; };
  g.clearColor(1, 0, 0, 1); g.clear(g.COLOR_BUFFER_BIT);
  const p = g.createProgram(), out = new Uint8Array(4), seen = [];
  g.readPixels(70, 70, 1, 1, g.RGBA, g.UNSIGNED_BYTE, out); seen.push([...out].join());
  g.attachShader(p, of(g.VERTEX_SHADER, '#version 300 es\\nvoid main() { gl_Position = vec4(vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2. - 1., 0., 1.); }'));
  g.attachShader(p, of(g.FRAGMENT_SHADER, '#version 300 es\\nprecision highp float; out vec4 c; void main() { c = vec4(0., 1., 0., 1.); }'));
  g.linkProgram(p); g.useProgram(p); g.drawArrays(g.TRIANGLES, 0, 3);
  g.readPixels(10, 10, 1, 1, g.RGBA, g.UNSIGNED_BYTE, out); seen.push([...out].join());
  return (antialias ? 'smooth ' : 'plain ') + seen.join(' then ') + ' error ' + g.getError();
});
const { probe } = homestead, { renderer, scene } = probe, gl = renderer.getContext(), said = { control: control.join(' | ') };
const shades = () => {
  homestead.freeze(true);
  const found = new Set(), one = new Uint8Array(4), w = gl.drawingBufferWidth, h = gl.drawingBufferHeight;
  for (let i = 1; i < 16; i += 1) for (let j = 1; j < 12; j += 1) { gl.readPixels(Math.floor(w * i / 16), Math.floor(h * j / 12), 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, one); found.add([...one].map((v) => v >> 3).join()); }
  return found.size;
};
const about = gl.getExtension('WEBGL_debug_renderer_info');
said.card = [gl.getParameter(gl.VERSION), about && gl.getParameter(about.UNMASKED_RENDERER_WEBGL)].join(' · ');
said.limits = ['MAX_TEXTURE_IMAGE_UNITS', 'MAX_COMBINED_TEXTURE_IMAGE_UNITS', 'MAX_VERTEX_UNIFORM_VECTORS', 'MAX_FRAGMENT_UNIFORM_VECTORS', 'MAX_VARYING_VECTORS', 'MAX_TEXTURE_SIZE', 'MAX_SAMPLES'].map((n) => n + ' ' + gl.getParameter(gl[n])).join(', ');
let began = performance.now();
homestead.setOptions({ controls: false }); homestead.setPlan(plan);
said.build = Math.round(performance.now() - began); began = performance.now();
said.shades = shades();
said.first = Math.round(performance.now() - began); began = performance.now();
shades(); said.next = Math.round(performance.now() - began);
said.error = gl.getError(); said.lost = gl.isContextLost(); said.canvas = [gl.drawingBufferWidth, gl.drawingBufferHeight, innerWidth, innerHeight, devicePixelRatio].join('x');
said.draws = JSON.stringify(renderer.info.render);
said.camera = [...probe.camera.position.toArray(), probe.camera.near, probe.camera.far].map((v) => Math.round(v * 10) / 10).join();
said.broken = renderer.info.programs.filter((p) => p.diagnostics || !gl.getProgramParameter(p.program, gl.LINK_STATUS)).map((p) => p.name + ' ' + (gl.getProgramInfoLog(p.program) || '') + ' ' + JSON.stringify(p.diagnostics ?? '').slice(0, 1500));
said.programs = renderer.info.programs.length;
said.textures = Math.max(...renderer.info.programs.map(({ program: p }) => {
  let n = 0;
  for (let i = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS) - 1; i >= 0; i -= 1) { const u = gl.getActiveUniform(p, i); if ([gl.SAMPLER_2D, gl.SAMPLER_CUBE, gl.SAMPLER_2D_SHADOW, gl.SAMPLER_3D, gl.SAMPLER_2D_ARRAY].includes(u.type)) n += u.size; }
  return n;
}));
if (said.shades < 12) {
  // Which part of it spoils the rest.
  const fog = scene.fog, clear = new probe.THREE.Fog(0xffffff); for (const n of ['near', 'far']) Object.defineProperty(clear, n, { get: () => (n === 'near' ? 1e5 : 2e5), set: () => {} });
  scene.fog = clear; said.withoutFog = shades(); scene.fog = fog;
  const env = scene.environment; scene.environment = null; said.withoutSky = shades(); scene.environment = env;
  renderer.shadowMap.enabled = false; said.withoutShadows = shades(); renderer.shadowMap.enabled = true;
  const plainly = new probe.THREE.MeshBasicMaterial({ color: 0xff2200 }); scene.overrideMaterial = plainly; said.plainly = shades(); scene.overrideMaterial = null;
  const world = scene.children.find((c) => c.isGroup && c.children.length > 5), all = [...world.children];
  all.forEach((c) => { c.visible = false; }); said.nothing = shades();
  said.each = all.map((c) => { c.visible = true; const n = shades(); c.visible = false; return (c.name || c.userData?.object?.type || c.type) + ' ' + n; }).join(', ');
  all.forEach((c) => { c.visible = true; });
}
homestead.freeze(false);
return JSON.stringify(said);
"""

@MainActor final class Look: NSObject, WKScriptMessageHandler {
    let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
    let view: WKWebView
    let plan: String, prefix: String

    init(plan: String, prefix: String) {
        self.plan = plan
        self.prefix = prefix
        let configuration = WKWebViewConfiguration()
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 600), configuration: configuration)
        super.init()
        configuration.userContentController.add(self, name: "homestead")
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        let page = URL(fileURLWithPath: "Homestead/Homestead/SceneViewer.html")
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        Task { try? await Task.sleep(for: .seconds(150)); print("gave up waiting"); exit(1) }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if type == "error" { print("page:", body["message"] ?? "") }
        if type == "ready" { Task { await look() } }
    }

    func look() async {
        do {
            let object = try JSONSerialization.jsonObject(with: Data(plan.utf8))
            let answer = try await view.callAsyncJavaScript(probe, arguments: ["plan": object], in: nil, contentWorld: .page) as? String ?? "{}"
            let said = try JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any] ?? [:]
            for (name, value) in said.sorted(by: { $0.key < $1.key }) { print(name, value) }
            try await Task.sleep(for: .seconds(3))
            // The screen itself, as a person has it.
            try Process.run(URL(fileURLWithPath: "/usr/sbin/screencapture"), arguments: ["-x", prefix + "-screen.png"]).waitUntilExit()
            let image = try await view.takeSnapshot(configuration: nil)
            if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) { try png.write(to: URL(fileURLWithPath: prefix + ".png")) }
            if let url = try await view.callAsyncJavaScript("return homestead.picture(1200)", arguments: [:], in: nil, contentWorld: .page) as? String, let comma = url.firstIndex(of: ",") {
                try Data(base64Encoded: String(url[url.index(after: comma)...]))?.write(to: URL(fileURLWithPath: prefix + "-picture.png"))
            }
            let isFlat = (said["shades"] as? Int ?? 0) < 12
            if isFlat { print("::error::the 3D view draws one flat colour") }
            exit(isFlat ? 1 : 0)
        } catch {
            print("::error::the 3D view did not answer:", error)
            exit(1)
        }
    }
}

@MainActor func main() {
    setvbuf(stdout, nil, _IOLBF, 0)
    let arguments = CommandLine.arguments
    guard arguments.count > 2, let plan = try? String(contentsOfFile: arguments[1], encoding: .utf8) else { fatalError("plan.json prefix") }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let look = Look(plan: plan, prefix: arguments[2])
    app.activate(ignoringOtherApps: true)
    withExtendedLifetime(look) { app.run() }
}

MainActor.assumeIsolated { main() }
