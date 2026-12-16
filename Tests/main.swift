// Drives OverlayView with synthetic events over a fake 2x screenshot and checks the exported pixels.
import AppKit
import SwiftUI

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

_ = NSApplication.shared
var failures = 0
@MainActor func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok   \(name)" : "FAIL \(name)")
    if !condition { failures += 1 }
}

// Every pixel encodes its own position: red = x / 8, green = y (from the top) / 8.
let size = CGSize(width: 900, height: 600), scale = 2
let W = Int(size.width) * scale, H = Int(size.height) * scale
var pixels = [UInt8](repeating: 255, count: W * H * 4)
for y in 0..<H { for x in 0..<W {
    let i = (y * W + x) * 4
    pixels[i] = UInt8(x / 8); pixels[i + 1] = UInt8(y / 8); pixels[i + 2] = 128
} }
let shot = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4,
                   space: CGColorSpace(name: CGColorSpace.displayP3)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                   provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!

@MainActor func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
    let data = image.dataProvider!.data! as Data
    let i = y * image.bytesPerRow + x * 4
    return [Int(data[i]), Int(data[i + 1]), Int(data[i + 2])]
}

let view = OverlayView(image: shot, size: size)
let panel = KeyPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.contentView = view
panel.makeFirstResponder(view)

@MainActor func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                       windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
}
@MainActor func drag(_ points: [(CGFloat, CGFloat)]) {
    view.mouseDown(with: mouse(.leftMouseDown, points[0].0, points[0].1))
    points.dropFirst().forEach { view.mouseDragged(with: mouse(.leftMouseDragged, $0.0, $0.1)) }
    view.mouseUp(with: mouse(.leftMouseUp, points.last!.0, points.last!.1))
}
@MainActor func key(_ char: String, _ flags: NSEvent.ModifierFlags = .command, code: UInt16 = 0) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                     characters: char, charactersIgnoringModifiers: char, isARepeat: false, keyCode: code)!
}
@MainActor func buttons(_ root: NSView) -> [NSButton] { root.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
@MainActor func click(_ label: String) { buttons(view).first { $0.toolTip?.hasPrefix(label) == true }!.performClick(nil) }

// Selection
drag([(300, 300), (301, 301)])
check(view.selection == nil, "a click without a drag selects nothing")
drag([(100, 100), (500, 400)])
check(view.selection == CGRect(x: 100, y: 100, width: 400, height: 300), "drag selects the region")
let plain = view.renderSelection()!
check(plain.width == 800 && plain.height == 600, "export has full Retina resolution")
// Selection's top-left is x = 200 px, y = 1200 - 800 = 400 px from the top.
check(pixel(plain, 0, 0) == [25, 50, 128], "export top-left pixel is exact")
check(pixel(plain, 799, 599) == [124, 124, 128], "export bottom-right pixel is exact")
check(plain.colorSpace?.name == CGColorSpace.displayP3, "export keeps the screen's color space")

drag([(300, 250), (340, 270)])
check(view.selection == CGRect(x: 140, y: 120, width: 400, height: 300), "drag inside moves the selection")
drag([(300, 250), (-900, -900)])
check(view.selection == CGRect(x: 0, y: 0, width: 400, height: 300), "move stops at the screen edge")
drag([(400, 300), (600, 450)])
check(view.selection == CGRect(x: 0, y: 0, width: 600, height: 450), "corner handle resizes")
drag([(0, 225), (700, 225)])
check(view.selection == CGRect(x: 600, y: 0, width: 100, height: 450), "edge handle can cross the opposite edge")
drag([(50, 550), (850, 80)])
check(view.selection == CGRect(x: 50, y: 80, width: 800, height: 470), "drag outside starts a new selection")

// Annotations
click("Rectangle"); drag([(100, 450), (300, 520)])
click("Arrow"); click("Blue"); drag([(100, 300), (300, 400)])
click("Line"); click("Green"); drag([(350, 300), (500, 400)])
click("Pen"); click("White"); drag((0...60).map { (step: Int) -> (CGFloat, CGFloat) in
    let t = CGFloat(step)
    return (550 + t * 4, 350 + 40 * sin(t / 5))
})
click("Marker"); click("Yellow"); drag([(350, 480), (600, 480)])
check(view.annotations.count == 5, "each tool adds one annotation")
check(view.selection == CGRect(x: 50, y: 80, width: 800, height: 470), "drawing leaves the selection alone")
drag([(20, 30), (40, 60)])
check(view.annotations.count == 5, "drawing outside the selection does nothing")

click("Text"); click("Red")
view.mouseDown(with: mouse(.leftMouseDown, 120, 180))
let field = view.subviews.compactMap { $0 as? NSTextField }.first
check(field != nil, "text tool opens a text field")
if let field {
    (field.currentEditor() as? NSTextView)?.insertText("Hello Glint", replacementRange: NSRange(location: NSNotFound, length: 0))
    (field.currentEditor() as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
}
check(view.annotations.last?.text == "Hello Glint", "Return commits the text")
check(!view.subviews.contains { $0 is NSTextField }, "text field closes")
check(panel.firstResponder === view, "keyboard focus returns to the overlay")

let marked = view.renderSelection()!
// Rectangle's left edge: view (100, 480) -> selection px (100, 140).
let edge = pixel(marked, 100, 140)
check(edge[0] > 200 && edge[1] < 120, "rectangle is in the export \(edge)")
check(pixel(marked, 700, 800) == pixel(shot, 800, 900), "unmarked pixels are unchanged")

// Screen view, composed the way the panel shows it.
let live = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
view.cacheDisplay(in: view.bounds, to: live)
let composite = NSImage(size: size, flipped: false) { rect in
    NSGraphicsContext.current!.cgContext.draw(shot, in: rect)
    return live.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
}
try NSBitmapImageRep(data: composite.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/test-overlay.png"))
try NSBitmapImageRep(cgImage: marked).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/test-export.png"))

// Welcome window, in each state
for (name, hasAccess, shortcutWorks) in [("ready", true, true), ("no-shortcut", true, false), ("no-access", false, true)] {
    let host = NSHostingView(rootView: WelcomeView(hasAccess: hasAccess, shortcutWorks: shortcutWorks, primaryAction: {}, close: {})
        .background(Color(nsColor: .windowBackgroundColor)))
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/test-welcome-\(name).png"))
}

// Keyboard
_ = view.performKeyEquivalent(with: key("z"))
check(view.annotations.count == 5, "⌘Z removes the last annotation")
var copied = false, saved = false, cancelled = false
view.onCopy = { copied = true }; view.onSave = { saved = true }; view.onCancel = { cancelled = true }
_ = view.performKeyEquivalent(with: key("c")); _ = view.performKeyEquivalent(with: key("s"))
view.keyDown(with: key("\u{1b}", [], code: 53))
check(copied && saved && cancelled, "⌘C, ⌘S and Esc fire")
view.clearSelection()
check(!view.performKeyEquivalent(with: key("c")), "⌘C does nothing without a selection")
_ = view.performKeyEquivalent(with: key("a"))
check(view.selection == view.bounds, "⌘A selects the whole screen")
check(view.renderSelection()!.width == W, "whole-screen export is full size")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
