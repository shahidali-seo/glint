import AppKit

enum Tool: Int, CaseIterable {
    case pen, line, arrow, rectangle, highlighter, text, step, blur

    var symbol: String {
        switch self {
        case .pen: "pencil"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .step: "1.circle"
        case .blur: "drop.halffull"
        }
    }

    var label: String {
        switch self {
        case .pen: "Pen"
        case .line: "Line"
        case .arrow: "Arrow"
        case .rectangle: "Rectangle"
        case .highlighter: "Highlighter"
        case .text: "Text"
        case .step: "Numbered Step"
        case .blur: "Blur"
        }
    }

    /// Sizes the − and + buttons move through, in points: border width, text size or blur strength.
    var sizes: [CGFloat] {
        switch self {
        case .pen, .line, .arrow, .rectangle: [1, 2, 3, 4, 6, 8, 12, 16]
        case .highlighter: [10, 14, 18, 24, 32, 44]
        case .text, .step: [12, 16, 20, 28, 36, 48, 64]
        case .blur: [6, 10, 14, 20, 30]
        }
    }

    /// Tools that share a size setting share a group, so changing the border width applies to all shapes.
    var sizeGroup: Int {
        switch self {
        case .pen, .line, .arrow, .rectangle: 0
        case .highlighter: 1
        case .text: 2
        case .step: 3
        case .blur: 4
        }
    }
}

/// One mark on the screenshot. Coordinates are view points with a bottom-left origin.
@MainActor
struct Annotation {
    let tool: Tool
    let color: NSColor
    let size: CGFloat
    var points: [CGPoint]
    var text = ""
    /// For blur: the whole screenshot, already blurred, and the area it covers.
    var blurred: (image: CGImage, frame: CGRect)?

    static func font(size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .semibold) }

    /// Draws into the current NSGraphicsContext. Used for both the live overlay and the exported image.
    func draw() {
        guard let first = points.first, let last = points.last else { return }
        let path = NSBezierPath()
        path.lineWidth = size
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.set()

        switch tool {
        case .pen:
            path.move(to: first)
            points.dropFirst().forEach { path.line(to: $0) }
            path.stroke()
        case .highlighter:
            path.move(to: first)
            points.dropFirst().forEach { path.line(to: $0) }
            // Multiply keeps dark text dark, like a real highlighter. The light tint shows up on dark screens.
            let context = NSGraphicsContext.current?.cgContext
            context?.setBlendMode(.multiply)
            color.withAlphaComponent(0.7).set()
            path.stroke()
            context?.setBlendMode(.normal)
            color.withAlphaComponent(0.2).set()
            path.stroke()
        case .line:
            path.move(to: first)
            path.line(to: last)
            path.stroke()
        case .rectangle:
            path.lineJoinStyle = .miter
            path.appendRect(CGRect(from: first, to: last))
            path.stroke()
        case .arrow:
            let length = hypot(last.x - first.x, last.y - first.y)
            guard length > 0 else { return }
            let angle = atan2(last.y - first.y, last.x - first.x)
            let head = min(9 + size * 3, length)
            func back(_ distance: CGFloat, _ spread: CGFloat) -> CGPoint {
                CGPoint(x: last.x - distance * cos(angle + spread), y: last.y - distance * sin(angle + spread))
            }
            path.move(to: first)
            path.line(to: back(head * 0.7, 0))
            path.stroke()
            let tip = NSBezierPath()
            tip.move(to: last)
            tip.line(to: back(head, .pi / 7))
            tip.line(to: back(head, -.pi / 7))
            tip.close()
            tip.fill()
        case .text:
            (text as NSString).draw(at: first, withAttributes: [.font: Self.font(size: size), .foregroundColor: color])
        case .step:
            let circle = CGRect(origin: last, size: .zero).insetBy(dx: -size * 0.85, dy: -size * 0.85)
            NSBezierPath(ovalIn: circle).fill()
            let number = NSAttributedString(string: text, attributes: [
                .font: Self.font(size: size), .foregroundColor: color.isLight ? NSColor.black : .white,
            ])
            let textSize = number.size()
            number.draw(at: CGPoint(x: last.x - textSize.width / 2, y: last.y - textSize.height / 2))
        case .blur:
            guard let blurred, let context = NSGraphicsContext.current?.cgContext else { return }
            context.saveGState()
            context.clip(to: CGRect(from: first, to: last))
            context.draw(blurred.image, in: blurred.frame)
            context.restoreGState()
        }
    }
}

extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

private extension NSColor {
    var isLight: Bool {
        guard let rgb = usingColorSpace(.sRGB) else { return false }
        return 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent > 0.65
    }
}
