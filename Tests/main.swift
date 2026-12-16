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
click("Highlighter"); click("Yellow"); drag([(350, 480), (600, 480)])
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

let onGradient = pixel(marked, 800, 140), under = pixel(shot, 900, 260) // Highlighter at view (450, 480)
check(onGradient != under && onGradient[2] < under[2], "highlighter tints the export \(under) -> \(onGradient)")

// Sizes
@MainActor func sizeText() -> String { (buttons(view).first { $0.toolTip!.hasPrefix("Smaller") }!.superview!.subviews.compactMap { $0 as? NSTextField }.first!).stringValue }
click("Rectangle")
check(sizeText() == "3 pt", "border width starts at 3 pt")
for _ in 0..<3 { click("Larger") }
drag([(650, 450), (800, 520)])
check(view.annotations.last?.size == 8, "larger border width is used")
click("Line")
check(sizeText() == "8 pt", "shapes share the border width")
for _ in 0..<20 { click("Smaller") }
check(sizeText() == "1 pt", "border width stops at the smallest size")
click("Text")
check(sizeText() == "20 pt", "text has its own size")
click("Larger"); click("Larger")
view.mouseDown(with: mouse(.leftMouseDown, 400, 180))
let sized = view.subviews.compactMap { $0 as? NSTextField }.first!
(sized.currentEditor() as? NSTextView)?.insertText("Big", replacementRange: NSRange(location: NSNotFound, length: 0))
_ = view.performKeyEquivalent(with: key("="))
check(sized.font?.pointSize == 48, "⌘= resizes text while typing")
(sized.currentEditor() as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
check(view.annotations.last?.size == 48, "text keeps its size")

// Numbered steps
click("Numbered"); click("Blue")
drag([(600, 180), (600, 180)]); drag([(660, 180), (660, 180)]); drag([(720, 180), (720, 180)])
check(view.annotations.suffix(3).map(\.text) == ["1", "2", "3"], "steps count up")
_ = view.performKeyEquivalent(with: key("z")); drag([(720, 180), (720, 180)])
check(view.annotations.last?.text == "3", "step numbers follow undo")

// Blur, over a hard black and white edge
do {
    let context = CGContext(data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(.white); context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
    context.setFillColor(.black); context.fill(CGRect(x: 0, y: 0, width: 200, height: 400))
    let blurView = OverlayView(image: context.makeImage()!, size: CGSize(width: 200, height: 200))
    let blurPanel = KeyPanel(contentRect: blurView.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    blurPanel.contentView = blurView
    @MainActor func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        let event = mouse(type, x, y)
        switch type { case .leftMouseDown: blurView.mouseDown(with: event); case .leftMouseDragged: blurView.mouseDragged(with: event); default: blurView.mouseUp(with: event) }
    }
    blurView.selectAll(nil)
    buttons(blurView).first { $0.toolTip == "Blur" }!.performClick(nil)
    send(.leftMouseDown, 50, 100); send(.leftMouseDragged, 150, 180); send(.leftMouseUp, 150, 180)
    let result = blurView.renderSelection()!
    let inside = pixel(result, 190, 120)[0], outside = pixel(result, 190, 300)[0]
    check(inside > 60 && inside < 200, "blur smears the edge inside the box (\(inside))")
    check(outside == 0, "blur leaves pixels outside the box alone")
}

// Clicking a window
do {
    let picker = OverlayView(image: shot, size: size)
    picker.windowFrames = [CGRect(x: 100, y: 100, width: 200, height: 150), CGRect(x: 50, y: 50, width: 500, height: 400)]
    let pickerPanel = KeyPanel(contentRect: picker.frame, styleMask: .borderless, backing: .buffered, defer: false)
    pickerPanel.contentView = picker
    @MainActor func click(_ x: CGFloat, _ y: CGFloat) {
        picker.mouseMoved(with: mouse(.mouseMoved, x, y)); picker.mouseDown(with: mouse(.leftMouseDown, x, y)); picker.mouseUp(with: mouse(.leftMouseUp, x, y))
    }
    click(150, 150)
    check(picker.selection == picker.windowFrames[0], "a click selects the front window")
    picker.clearSelection(); click(500, 400)
    check(picker.selection == picker.windowFrames[1], "a click elsewhere selects the window behind")
    picker.clearSelection(); click(850, 550)
    check(picker.selection == nil, "a click on the desktop selects nothing")
}

// Text and QR codes
do {
    let picture = NSImage(size: CGSize(width: 700, height: 300), flipped: false) { rect in
        NSColor.white.setFill(); rect.fill()
        ("Invoice number 48213" as NSString).draw(at: CGPoint(x: 20, y: 120), withAttributes: [.font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black])
        let code = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data("https://mandato.agency/glint/".utf8)])!.outputImage!
            .transformed(by: CGAffineTransform(scaleX: 6, y: 6))
        NSCIImageRep(ciImage: code).draw(in: CGRect(x: 480, y: 50, width: 200, height: 200))
        return true
    }
    let found = (try? await Shot.text(in: picture.cgImage(forProposedRect: nil, context: nil, hints: nil)!)) ?? "(failed)"
    check(found.contains("Invoice number 48213"), "reads text")
    check(found.contains("https://mandato.agency/glint/"), "reads QR codes")
}

// Cloud folder names
@MainActor func cloudName(_ path: String) -> String { CloudFolder.name(of: URL(fileURLWithPath: path, isDirectory: true)) }
check(cloudName("/Users/a/Library/CloudStorage/GoogleDrive-me@example.com/My Drive/Shots") == "Google Drive (me@example.com)", "names Google Drive")
check(cloudName("/Users/a/Library/CloudStorage/OneDrive-Personal") == "OneDrive", "names OneDrive")
check(cloudName("/Users/a/Library/CloudStorage/Dropbox/Shots") == "Dropbox", "names Dropbox")
check(cloudName("/Users/a/Library/Mobile Documents/com~apple~CloudDocs/Shots") == "iCloud Drive", "names iCloud Drive")
check(cloudName("/Users/a/Pictures/Shots") == "Shots", "names any other folder")

// Overlay preview with every tool, composed the way the panel shows it
click("Blur"); drag([(100, 100), (330, 160)])
let full = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
view.cacheDisplay(in: view.bounds, to: full)
let preview = NSImage(size: size, flipped: false) { rect in
    NSGraphicsContext.current!.cgContext.draw(shot, in: rect)
    return full.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
}
try NSBitmapImageRep(data: preview.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/test-overlay.png"))
let marks = view.annotations.count

// Keyboard
_ = view.performKeyEquivalent(with: key("z"))
check(view.annotations.count == marks - 1, "⌘Z removes the last annotation")
var actions: [OverlayView.Action] = []
view.onAction = { actions.append($0) }
for char in ["c", "s", "t", "p", "u"] { _ = view.performKeyEquivalent(with: key(char)) }
view.keyDown(with: key("\u{1b}", [], code: 53))
check(actions == [.copy, .save, .copyText, .pin, .saveToCloud, .cancel], "shortcuts fire the right actions")
actions = []
for label in ["Copy Text", "Pin", "Save to Cloud", "Share", "Copy (", "Save (", "Close"] { click(label) }
check(actions == [.copyText, .pin, .saveToCloud, .share, .copy, .save, .cancel], "buttons fire the right actions")
view.clearSelection()
check(!view.performKeyEquivalent(with: key("c")), "⌘C does nothing without a selection")
_ = view.performKeyEquivalent(with: key("a"))
check(view.selection == view.bounds, "⌘A selects the whole screen")
check(view.renderSelection()!.width == W, "whole-screen export is full size")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
