// Gives the main display the largest size it offers: a build machine starts on
// 1024 × 768, where most of a picture of the app would be cut off.
import CoreGraphics

let display = CGMainDisplayID()
let modes = (CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode] ?? []).filter { $0.isUsableForDesktopGUI() }
print(modes.map { "\($0.width)x\($0.height)" }.joined(separator: " "))
if let best = modes.filter({ $0.width <= 1_920 }).max(by: { $0.width * $0.height < $1.width * $1.height }) {
    print("now", best.width, best.height, CGDisplaySetDisplayMode(display, best, nil) == .success)
}
