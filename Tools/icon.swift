// Draws the app icon and packs it into Resources/Glint.icns. Run: swift Tools/icon.swift
import AppKit

func icon(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    // Tile on Apple's 1024 grid: 824 points wide with a soft shadow.
    let tile = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    NSColor.black.setFill()
    tile.fill()
    context.restoreGState()
    NSGradient(starting: NSColor(srgbRed: 0.05, green: 0.10, blue: 0.20, alpha: 1),
               ending: NSColor(srgbRed: 0.07, green: 0.38, blue: 0.47, alpha: 1))!.draw(in: tile, angle: 60)

    // Three corners of a capture frame.
    let low: CGFloat = 310, high: CGFloat = 714, arm: CGFloat = 130, radius: CGFloat = 56
    let frame = NSBezierPath()
    frame.lineWidth = 58
    frame.lineCapStyle = .round
    for (corner, dx, dy) in [(CGPoint(x: low, y: low), 1.0, 1.0), (CGPoint(x: high, y: low), -1.0, 1.0), (CGPoint(x: low, y: high), 1.0, -1.0)] {
        frame.move(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
        frame.appendArc(from: corner, to: CGPoint(x: corner.x, y: corner.y + dy * arm), radius: radius)
        frame.line(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
    }
    NSColor.white.setStroke()
    frame.stroke()

    // The fourth corner is the glint.
    let center = CGPoint(x: 690, y: 690), long: CGFloat = 168, waist: CGFloat = 30
    let star = NSBezierPath()
    star.move(to: CGPoint(x: center.x, y: center.y + long))
    for quarter in 1...4 {
        let angle = CGFloat.pi / 2 - CGFloat(quarter) * .pi / 2, middle = angle + .pi / 4
        let tip = CGPoint(x: center.x + long * cos(angle), y: center.y + long * sin(angle))
        let dip = CGPoint(x: center.x + waist * cos(middle), y: center.y + waist * sin(middle))
        star.curve(to: tip, controlPoint1: dip, controlPoint2: dip)
    }
    star.close()
    context.setShadow(offset: .zero, blur: 70 * CGFloat(pixels) / 1024, color: NSColor(srgbRed: 1, green: 0.8, blue: 0.3, alpha: 0.75).cgColor)
    NSColor(srgbRed: 1, green: 0.82, blue: 0.30, alpha: 1).setFill()
    star.fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let set = URL(fileURLWithPath: "build/Glint.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try icon(pixels: size * scale).representation(using: .png, properties: [:])!.write(to: set.appending(path: name))
    }
}
let pack = Process()
pack.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", set.path, "-o", "Resources/Glint.icns"]
try pack.run()
pack.waitUntilExit()
exit(pack.terminationStatus)
