// Renders the real capture overlay over a sample desktop (desktop.html), for the README and website.
// Run Tools/demo/render.sh.
import AppKit

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
_ = NSApplication.shared
let source = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!.cgImage!
let size = CGSize(width: source.width / 2, height: source.height / 2)
let view = OverlayView(image: source, size: size)
let panel = KeyPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.contentView = view

@MainActor func buttons(_ root: NSView) -> [NSButton] { root.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
@MainActor func click(_ label: String) { buttons(view).first { $0.toolTip!.hasPrefix(label) }!.performClick(nil) }
/// Coordinates are from the top left, like the sample page.
@MainActor func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
    for (type, point) in [(NSEvent.EventType.leftMouseDown, a), (.leftMouseDragged, b), (.leftMouseUp, b)] {
        let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: point.0, y: size.height - point.1), modifierFlags: [], timestamp: 0,
                                       windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        default: view.mouseUp(with: event)
        }
    }
}
@MainActor func write(_ text: String, at point: (CGFloat, CGFloat)) {
    drag(point, point)
    let editor = view.subviews.compactMap { $0 as? NSTextField }.first!.currentEditor() as! NSTextView
    editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
}

drag((170, 95), (1180, 735))
click("Blur"); drag((608, 394), (806, 556))
click("Highlighter"); click("Yellow"); click("Larger"); click("Larger"); drag((222, 185), (424, 185))
click("Rectangle"); click("Red"); drag((524, 246), (826, 327))
click("Text"); write("Pack these first", at: (880, 205))
click("Arrow"); drag((940, 222), (834, 272))
click("Numbered"); click("Blue"); drag((524, 246), (524, 246)); drag((1076, 453), (1076, 453))

let overlay = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
view.cacheDisplay(in: view.bounds, to: overlay)
let context = CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let frame = CGRect(x: 0, y: 0, width: source.width, height: source.height)
context.draw(source, in: frame)
context.draw(overlay.cgImage!, in: frame)
try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
