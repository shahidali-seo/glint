import AppKit

/// A short message that fades out by itself, such as "Text copied".
@MainActor
enum Toast {
    private static var panel: NSPanel?

    static func show(_ message: String) {
        panel?.close()
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = CGSize(width: label.frame.width + 36, height: label.frame.height + 22)
        label.setFrameOrigin(CGPoint(x: 18, y: 11))
        let background = NSView(frame: CGRect(origin: .zero, size: size))
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.95).cgColor
        background.layer?.cornerRadius = size.height / 2
        background.addSubview(label)

        let mouse = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let toast = NSPanel(contentRect: CGRect(x: screen.midX - size.width / 2, y: screen.minY + 90, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        toast.contentView = background
        toast.backgroundColor = .clear
        toast.isOpaque = false
        toast.level = .popUpMenu // Above the capture overlay.
        toast.ignoresMouseEvents = true
        toast.hidesOnDeactivate = false
        toast.isReleasedWhenClosed = false
        toast.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        toast.orderFrontRegardless()
        panel = toast

        Task {
            try? await Task.sleep(for: .seconds(2.5))
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.3; toast.animator().alphaValue = 0 }
            toast.close()
            if panel === toast { panel = nil }
        }
    }
}

/// A screenshot that stays on top of other windows. Drag to move, double-click to close, right-click for more.
final class PinPanel: NSPanel {
    let shot: Shot
    var onSave: (Shot) -> Void = { _ in }
    var onClose: () -> Void = {}

    init(shot: Shot, origin: CGPoint) {
        self.shot = shot
        super.init(contentRect: CGRect(origin: origin, size: shot.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .floating
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PinView(frame: CGRect(origin: .zero, size: shot.size))
        view.wantsLayer = true
        view.layer?.contents = shot.image
        view.layer?.borderWidth = 1
        view.layer?.borderColor = NSColor(white: 0.5, alpha: 0.6).cgColor
        let menu = NSMenu()
        for (title, action) in [("Copy", #selector(copyShot)), ("Save…", #selector(saveShot)), ("Close", #selector(closePin))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        view.menu = menu
        contentView = view
    }

    @objc private func copyShot() { shot.copy() }
    @objc private func saveShot() { onSave(shot) }
    @objc fileprivate func closePin() {
        close()
        onClose()
    }
}

private final class PinView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { (window as? PinPanel)?.closePin() } else { window?.performDrag(with: event) }
    }
}
