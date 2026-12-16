import AppKit
import ScreenCaptureKit

/// Borderless windows refuse keyboard focus by default, and the overlay needs it.
private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Runs one capture from freezing the screens to copying or saving the result.
@MainActor
final class CaptureController {
    private var panels: [NSPanel] = []
    private var isCapturing = false

    func start() {
        guard panels.isEmpty, !isCapturing, hasPermission() else { return }
        isCapturing = true
        Task {
            defer { isCapturing = false }
            do {
                // Grab every screen before showing anything, so no overlay ends up in a screenshot.
                let shots = try await captureScreens()
                shots.forEach { show($0.image, on: $0.screen) }
                let mouse = NSEvent.mouseLocation
                (panels.first { $0.frame.contains(mouse) } ?? panels.first)?.makeKey()
            } catch {
                showError("Couldn't capture the screen", error)
            }
        }
    }

    private func hasPermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        // macOS shows its own prompt only once, so after that we have to point to the setting ourselves.
        if !UserDefaults.standard.bool(forKey: "askedForPermission") {
            UserDefaults.standard.set(true, forKey: "askedForPermission")
            CGRequestScreenCaptureAccess()
            return false
        }
        let alert = NSAlert()
        alert.messageText = "Glint needs Screen Recording access"
        alert.informativeText = "Turn on Glint in System Settings, under Privacy & Security, then quit and reopen Glint."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }

    private func captureScreens() async throws -> [(screen: NSScreen, image: CGImage)] {
        let displays = try await SCShareableContent.current.displays
        var shots: [(NSScreen, CGImage)] = []
        for screen in NSScreen.screens {
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            config.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            config.showsCursor = false
            shots.append((screen, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)))
        }
        return shots
    }

    private func show(_ image: CGImage, on screen: NSScreen) {
        let panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let background = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        background.wantsLayer = true
        background.layer?.contents = image
        let overlay = OverlayView(image: image, size: screen.frame.size)
        overlay.onSelectionStarted = { [weak self, weak overlay] in
            self?.overlays.filter { $0 !== overlay }.forEach { $0.clearSelection() }
        }
        overlay.onCopy = { [weak self, weak overlay] in overlay.map { self?.copy($0) } }
        overlay.onSave = { [weak self, weak overlay] in overlay.map { self?.save($0) } }
        overlay.onCancel = { [weak self] in self?.finish() }
        background.addSubview(overlay)

        panel.contentView = background
        panel.setFrame(screen.frame, display: true)
        panel.makeFirstResponder(overlay)
        panel.orderFrontRegardless()
        panels.append(panel)
    }

    private var overlays: [OverlayView] {
        panels.compactMap { $0.contentView?.subviews.first as? OverlayView }
    }

    private func finish() {
        panels.forEach { $0.close() }
        panels = []
        NSCursor.arrow.set()
    }

    private func bitmap(of overlay: OverlayView) -> NSBitmapImageRep? {
        guard let image = overlay.renderSelection(), let size = overlay.selection?.size else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = size // Records the Retina scale, so the image opens at its on-screen size.
        return bitmap
    }

    private func copy(_ overlay: OverlayView) {
        guard let bitmap = bitmap(of: overlay) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(bitmap.representation(using: .png, properties: [:]), forType: .png)
        pasteboard.setData(bitmap.tiffRepresentation, forType: .tiff)
        finish()
    }

    private func save(_ overlay: OverlayView) {
        guard let png = bitmap(of: overlay)?.representation(using: .png, properties: [:]) else { return }
        // The overlay sits above normal windows, so hide it while the save dialog is up.
        panels.forEach { $0.orderOut(nil) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.png]
        dialog.nameFieldStringValue = "Screenshot \(formatter.string(from: Date()))"
        NSApp.activate()
        if dialog.runModal() == .OK, let url = dialog.url {
            do {
                try png.write(to: url)
                finish()
                return
            } catch {
                showError("Couldn't save the screenshot", error)
            }
        }
        // Cancelled or failed: bring the capture back instead of losing it.
        panels.forEach { $0.orderFrontRegardless() }
        overlay.window?.makeKey()
    }

    private func showError(_ message: String, _ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = message
        alert.informativeText = error.localizedDescription
        NSApp.activate()
        alert.runModal()
    }
}
