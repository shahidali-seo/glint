import AppKit

enum Tool: Int, CaseIterable {
    case pen, line, arrow, rectangle, marker, text

    var symbol: String {
        switch self {
        case .pen: "pencil"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .marker: "highlighter"
        case .text: "textformat"
        }
    }

    var label: String {
        switch self {
        case .pen: "Pen"
        case .line: "Line"
        case .arrow: "Arrow"
        case .rectangle: "Rectangle"
        case .marker: "Marker"
        case .text: "Text"
        }
    }
}

/// One mark on the screenshot. Coordinates are view points with a bottom-left origin.
@MainActor
struct Annotation {
    static let font = NSFont.systemFont(ofSize: 20, weight: .semibold)

    let tool: Tool
    let color: NSColor
    var points: [CGPoint]
    var text = ""

    /// Draws into the current NSGraphicsContext. Used for both the live overlay and the exported image.
    func draw() {
        guard let first = points.first, let last = points.last else { return }
        let path = NSBezierPath()
        path.lineWidth = tool == .marker ? 18 : 3
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        (tool == .marker ? color.withAlphaComponent(0.4) : color).set()

        switch tool {
        case .pen, .marker:
            path.move(to: first)
            points.dropFirst().forEach { path.line(to: $0) }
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
            let head = min(18, length)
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
            (text as NSString).draw(at: first, withAttributes: [.font: Self.font, .foregroundColor: color])
        }
    }
}

extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
