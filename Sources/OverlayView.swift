import AppKit
import CoreImage

/// Covers one screen. Handles region selection, annotation and the toolbar.
/// The frozen screenshot sits in a layer behind this view; this view draws only what goes on top.
final class OverlayView: NSView, NSTextFieldDelegate {
    enum Action {
        case copy, copyText, save, saveToCloud, pin, share, cancel
    }

    private enum Drag {
        case selecting(anchor: CGPoint)
        case moving(start: CGPoint, original: CGRect)
        case resizing(handle: CGPoint, original: CGRect)
        case drawing
    }

    /// Handle positions as fractions of the selection rectangle.
    private static let handles: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 0),
        CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5),
        CGPoint(x: 0, y: 1), CGPoint(x: 0.5, y: 1), CGPoint(x: 1, y: 1),
    ]
    private static let colors: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue, .black, .white]

    let image: CGImage
    var onSelectionStarted: () -> Void = {}
    var onAction: (Action) -> Void = { _ in }
    /// Windows on this screen, front to back, in view coordinates. Clicking one selects it.
    var windowFrames: [CGRect] = []

    private(set) var selection: CGRect?
    private(set) var annotations: [Annotation] = []
    private(set) var tool: Tool?
    private var color = OverlayView.colors[0]
    private var sizes: [Int: CGFloat] = [0: 3, 1: 18, 2: 20, 3: 20, 4: 14] // By Tool.sizeGroup
    private var blurredImages: [CGFloat: CGImage] = [:]
    private var hoveredWindow: CGRect?
    private var drag: Drag?
    private var textField: NSTextField?
    private var toolButtons: [NSButton] = []
    private var colorButtons: [NSButton] = []
    private let sizeLabel = NSTextField(labelWithString: "")
    private var sizeButtons: [NSButton] = []
    private(set) var cloudButton = NSButton()
    private(set) var shareButton = NSButton()
    private lazy var toolbar = makeToolbar()

    /// Screenshot pixels per view point (2 on Retina).
    private var scale: CGFloat { CGFloat(image.width) / bounds.width }

    init(image: CGImage, size: CGSize) {
        self.image = image
        super.init(frame: CGRect(origin: .zero, size: size))
        toolbar.isHidden = true
        addSubview(toolbar)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        updateToolbar()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        if let clear = selection ?? hoveredWindow { dim.append(NSBezierPath(rect: clear).reversed) }
        NSColor.black.withAlphaComponent(0.45).setFill()
        dim.fill()

        guard let selection else {
            drawLabel("Drag to select an area, or click a window.  ⌘A: whole screen.  Esc: cancel.",
                      centeredAt: CGPoint(x: bounds.midX, y: bounds.midY))
            return
        }

        NSGraphicsContext.saveGraphicsState()
        selection.clip()
        // The highlighter blends with the pixels under it, so it needs the screenshot in this view too.
        if annotations.contains(where: { $0.tool == .highlighter }) {
            NSGraphicsContext.current?.cgContext.draw(image, in: bounds)
        }
        annotations.forEach { $0.draw() }
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.setStroke()
        NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5)).stroke()
        for handle in Self.handles {
            let rect = CGRect(origin: position(of: handle, in: selection), size: .zero).insetBy(dx: -3.5, dy: -3.5)
            NSColor.white.setFill()
            rect.fill()
            NSColor.black.setFill()
            rect.frame()
        }

        let size = "\(Int((selection.width * scale).rounded())) × \(Int((selection.height * scale).rounded()))"
        let above = selection.maxY + 16
        drawLabel(size, centeredAt: CGPoint(x: max(selection.minX + 44, 50),
                                            y: above + 12 < bounds.maxY ? above : selection.maxY - 16))
    }

    private func drawLabel(_ string: String, centeredAt center: CGPoint) {
        let text = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
        ])
        let size = text.size()
        let origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: CGRect(origin: origin, size: size).insetBy(dx: -7, dy: -4), xRadius: 5, yRadius: 5).fill()
        text.draw(at: origin)
    }

    private func position(of handle: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + handle.x * rect.width, y: rect.minY + handle.y * rect.height)
    }

    // MARK: Export

    /// The selected region with annotations, at full screenshot resolution.
    func renderSelection() -> CGImage? {
        commitText()
        guard let selection else { return nil }
        let width = Int((selection.width * scale).rounded()), height = Int((selection.height * scale).rounded())
        let source = CGRect(x: (selection.minX * scale).rounded(),
                            y: CGFloat(image.height) - (selection.maxY * scale).rounded(),
                            width: CGFloat(width), height: CGFloat(height))
        guard let crop = image.cropping(to: source),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -selection.minX, y: -selection.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        annotations.forEach { $0.draw() }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    private func blurredImage(strength: CGFloat) -> CGImage? {
        if let cached = blurredImages[strength] { return cached }
        let source = CIImage(cgImage: image)
        let output = source.clampedToExtent().applyingGaussianBlur(sigma: strength * scale).cropped(to: source.extent)
        let result = CIContext().createCGImage(output, from: source.extent, format: .RGBA8,
                                               colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!)
        blurredImages[strength] = result
        return result
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let point = location(of: event)
        if textField != nil {
            commitText()
            return
        }
        if let selection {
            if let handle = handle(at: point) {
                drag = .resizing(handle: handle, original: selection)
            } else if let tool {
                guard selection.contains(point) else { return }
                if tool == .text {
                    beginText(at: point)
                } else {
                    annotations.append(makeAnnotation(tool, at: point))
                    drag = .drawing
                }
            } else if selection.contains(point) {
                drag = .moving(start: point, original: selection)
            } else {
                drag = .selecting(anchor: point)
            }
        } else {
            onSelectionStarted()
            drag = .selecting(anchor: point)
        }
        if drag != nil { toolbar.isHidden = true }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = location(of: event)
        switch drag {
        case .selecting(let anchor):
            selection = CGRect(from: anchor, to: point)
        case .moving(let start, let original):
            selection = CGRect(
                x: min(max(original.minX + point.x - start.x, 0), bounds.maxX - original.width),
                y: min(max(original.minY + point.y - start.y, 0), bounds.maxY - original.height),
                width: original.width, height: original.height)
        case .resizing(let handle, let original):
            // The dragged edges follow the mouse; the opposite edges stay put.
            let a = CGPoint(x: handle.x == 0 ? point.x : original.minX, y: handle.y == 0 ? point.y : original.minY)
            let b = CGPoint(x: handle.x == 1 ? point.x : original.maxX, y: handle.y == 1 ? point.y : original.maxY)
            selection = CGRect(from: a, to: b)
        case .drawing:
            let index = annotations.count - 1
            switch annotations[index].tool {
            case .pen, .highlighter: annotations[index].points.append(point)
            default: annotations[index].points[1] = point
            }
        case nil:
            return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard drag != nil else { return }
        drag = nil
        // A click without a drag, or a sliver, is not a usable selection.
        if let current = selection, current.width < 4 || current.height < 4 { selection = nil }
        if selection == nil { selection = hoveredWindow }
        hoveredWindow = nil
        layoutToolbar()
        needsDisplay = true
        updateCursor(at: location(of: event))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updateCursor(at: point)
        let hovered = selection == nil ? windowFrames.first { $0.contains(point) } : nil
        if hovered != hoveredWindow {
            hoveredWindow = hovered
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredWindow = nil
        needsDisplay = true
    }

    private func makeAnnotation(_ tool: Tool, at point: CGPoint) -> Annotation {
        var annotation = Annotation(tool: tool, color: color, size: size(of: tool), points: [point, point])
        if tool == .step { annotation.text = String(annotations.count { $0.tool == .step } + 1) }
        if tool == .blur { annotation.blurred = blurredImage(strength: annotation.size).map { ($0, bounds) } }
        return annotation
    }

    private func updateCursor(at point: CGPoint) {
        if !toolbar.isHidden, toolbar.frame.contains(point) {
            NSCursor.arrow.set()
        } else if let handle = handle(at: point) {
            if handle.x == 0.5 { NSCursor.resizeUpDown.set() }
            else if handle.y == 0.5 { NSCursor.resizeLeftRight.set() }
            else { NSCursor.crosshair.set() }
        } else if let selection, selection.contains(point), tool == nil {
            NSCursor.openHand.set()
        } else if tool == .text {
            NSCursor.iBeam.set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    /// Mouse position clamped to the screen and snapped to whole screenshot pixels.
    private func location(of event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        func snap(_ value: CGFloat, _ limit: CGFloat) -> CGFloat { (min(max(value, 0), limit) * scale).rounded() / scale }
        return CGPoint(x: snap(point.x, bounds.maxX), y: snap(point.y, bounds.maxY))
    }

    private func handle(at point: CGPoint) -> CGPoint? {
        guard let selection else { return nil }
        return Self.handles.first {
            let center = position(of: $0, in: selection)
            return abs(center.x - point.x) <= 7 && abs(center.y - point.y) <= 7
        }
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onAction(.cancel) } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c" where selection != nil: onAction(.copy)
        case "s" where selection != nil: onAction(.save)
        case "t" where selection != nil: onAction(.copyText)
        case "p" where selection != nil: onAction(.pin)
        case "u" where selection != nil: onAction(.saveToCloud)
        case "z": undo()
        case "=": changeSize(by: 1)
        case "-": changeSize(by: -1)
        case "a" where textField == nil: selectAll(nil)
        default: return false
        }
        return true
    }

    override func selectAll(_ sender: Any?) {
        onSelectionStarted()
        selection = bounds
        layoutToolbar()
        needsDisplay = true
    }

    func clearSelection() {
        endText()
        selection = nil
        annotations = []
        toolbar.isHidden = true
        needsDisplay = true
    }

    @objc private func undo() {
        if textField != nil { endText() } else { _ = annotations.popLast() }
        needsDisplay = true
    }

    // MARK: Text tool

    private func beginText(at point: CGPoint) {
        let field = NSTextField(string: "")
        field.font = Annotation.font(size: size(of: .text))
        field.textColor = color
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.sizeToFit()
        field.frame = CGRect(x: point.x, y: point.y - field.frame.height / 2, width: 40, height: field.frame.height)
        addSubview(field, positioned: .below, relativeTo: toolbar)
        textField = field
        window?.makeFirstResponder(field)
    }

    func controlTextDidChange(_ notification: Notification) { fitTextField() }

    private func fitTextField() {
        guard let field = textField else { return }
        let middle = field.frame.midY, height = field.cell!.cellSize.height
        field.frame = CGRect(x: field.frame.minX, y: middle - height / 2,
                             width: field.attributedStringValue.size().width + field.font!.pointSize * 2, height: height)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): commitText()
        case #selector(cancelOperation(_:)): endText()
        default: return false
        }
        return true
    }

    private func commitText() {
        guard let field = textField else { return }
        if !field.stringValue.isEmpty {
            // NSTextField insets its text by 2 points.
            annotations.append(Annotation(tool: .text, color: field.textColor ?? color, size: field.font!.pointSize,
                                          points: [CGPoint(x: field.frame.minX + 2, y: field.frame.minY)],
                                          text: field.stringValue))
        }
        endText()
        needsDisplay = true
    }

    private func endText() {
        guard let field = textField else { return }
        textField = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
    }

    // MARK: Toolbar

    private func makeToolbar() -> NSView {
        toolButtons = Tool.allCases.map { button($0.symbol, $0.label, #selector(pickTool(_:)), tag: $0.rawValue) }
        colorButtons = zip(Self.colors.indices, ["Red", "Yellow", "Green", "Blue", "Black", "White"]).map {
            button("circle.fill", $1, #selector(pickColor(_:)), tag: $0)
        }
        for (button, color) in zip(colorButtons, Self.colors) { button.contentTintColor = color }
        sizeButtons = [button("minus", "Smaller (⌘−)", #selector(smaller)), button("plus", "Larger (⌘=)", #selector(larger))]
        sizeLabel.textColor = .white
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        sizeLabel.alignment = .center
        sizeLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true
        cloudButton = button("icloud.and.arrow.up", "Save to Cloud Folder (⌘U)", #selector(cloudClicked))
        shareButton = button("square.and.arrow.up", "Share", #selector(shareClicked))

        let top = NSStackView(views: toolButtons + [sizeButtons[0], sizeLabel, sizeButtons[1],
                                                    button("arrow.uturn.backward", "Undo (⌘Z)", #selector(undo))])
        top.setCustomSpacing(12, after: toolButtons.last!)
        top.setCustomSpacing(12, after: sizeButtons[1])
        let bottom = NSStackView(views: colorButtons + [
            button("text.viewfinder", "Copy Text (⌘T)", #selector(copyTextClicked)),
            button("pin", "Pin to Screen (⌘P)", #selector(pinClicked)),
            cloudButton, shareButton,
            button("doc.on.doc", "Copy (⌘C)", #selector(copyClicked)),
            button("square.and.arrow.down", "Save (⌘S)", #selector(saveClicked)),
            button("xmark", "Close (Esc)", #selector(cancelClicked)),
        ])
        bottom.setCustomSpacing(12, after: colorButtons.last!)
        for row in [top, bottom] { row.spacing = 2 }
        let stack = NSStackView(views: [top, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)

        let bar = ToolbarView(frame: CGRect(origin: .zero, size: stack.fittingSize))
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.16, alpha: 0.97).cgColor
        bar.layer?.cornerRadius = 8
        stack.frame = bar.bounds
        bar.addSubview(stack)
        return bar
    }

    private func button(_ symbol: String, _ label: String, _ action: Selector, tag: Int = 0) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)!
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))!
        let button = NSButton(image: image, target: self, action: action)
        button.isBordered = false
        button.contentTintColor = .white
        button.toolTip = label
        button.tag = tag
        button.refusesFirstResponder = true
        button.wantsLayer = true
        button.layer?.cornerRadius = 5
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return button
    }

    private func updateToolbar() {
        let highlight = NSColor(white: 1, alpha: 0.25).cgColor
        for button in toolButtons { button.layer?.backgroundColor = button.tag == tool?.rawValue ? highlight : nil }
        for button in colorButtons { button.layer?.backgroundColor = Self.colors[button.tag] == color ? highlight : nil }
        sizeLabel.stringValue = tool.map { "\(Int(size(of: $0))) pt" } ?? "–"
        for button in sizeButtons { button.isEnabled = tool != nil }
    }

    private func size(of tool: Tool) -> CGFloat { sizes[tool.sizeGroup]! }

    private func changeSize(by step: Int) {
        guard let tool, let index = tool.sizes.firstIndex(of: size(of: tool)) else { return }
        sizes[tool.sizeGroup] = tool.sizes[min(max(index + step, 0), tool.sizes.count - 1)]
        if let textField {
            textField.font = Annotation.font(size: size(of: .text))
            fitTextField()
        }
        updateToolbar()
    }

    /// Below the selection if it fits, otherwise above, otherwise inside its bottom edge.
    private func layoutToolbar() {
        guard let selection else {
            toolbar.isHidden = true
            return
        }
        let size = toolbar.frame.size, gap: CGFloat = 10
        var y = selection.minY - gap - size.height
        if y < gap { y = selection.maxY + gap + 24 }
        if y + size.height > bounds.maxY - gap { y = selection.minY + gap }
        let x = min(max(selection.maxX - size.width, gap), bounds.maxX - size.width - gap)
        toolbar.setFrameOrigin(CGPoint(x: x, y: y))
        toolbar.isHidden = false
    }

    @objc private func pickTool(_ sender: NSButton) {
        commitText()
        let picked = Tool(rawValue: sender.tag)
        tool = picked == tool ? nil : picked
        updateToolbar()
    }

    @objc private func pickColor(_ sender: NSButton) {
        color = Self.colors[sender.tag]
        textField?.textColor = color
        updateToolbar()
    }

    @objc private func smaller() { changeSize(by: -1) }
    @objc private func larger() { changeSize(by: 1) }
    @objc private func copyTextClicked() { onAction(.copyText) }
    @objc private func pinClicked() { onAction(.pin) }
    @objc private func cloudClicked() { onAction(.saveToCloud) }
    @objc private func shareClicked() { onAction(.share) }
    @objc private func copyClicked() { onAction(.copy) }
    @objc private func saveClicked() { onAction(.save) }
    @objc private func cancelClicked() { onAction(.cancel) }
}

/// Swallows clicks in the gaps between buttons so they don't reach the overlay.
private final class ToolbarView: NSView {
    override func mouseDown(with event: NSEvent) {}
}
