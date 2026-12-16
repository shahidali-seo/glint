import AppKit
import ScreenCaptureKit

/// Borderless windows refuse keyboard focus by default, and the overlay needs it.
private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Runs a capture from freezing the screens to copying, saving, pinning or sharing the result.
@MainActor
final class CaptureController: NSObject, NSMenuDelegate {
    /// The menu bar button, where the system share sheet opens.
    weak var statusButton: NSView?

    private var panels: [NSPanel] = []
    private var pins: [PinPanel] = []
    private var isCapturing = false
    private var sharePicker: NSSharingServicePicker?

    static var includesPointer: Bool {
        get { UserDefaults.standard.bool(forKey: "includePointer") }
        set { UserDefaults.standard.set(newValue, forKey: "includePointer") }
    }

    func start() {
        // An open alert would block clicks on the overlay, so don't start behind one.
        guard panels.isEmpty, !isCapturing, NSApp.modalWindow == nil else { return }
        isCapturing = true
        Task {
            defer { isCapturing = false }
            do {
                // Grab every screen before showing anything, so no overlay ends up in a screenshot.
                let windows = windowFrames()
                let shots = try await captureScreens()
                shots.forEach { show($0.image, on: $0.screen, windows: windows) }
                let mouse = NSEvent.mouseLocation
                (panels.first { $0.frame.contains(mouse) } ?? panels.first)?.makeKey()
            } catch {
                showError("Couldn't capture the screen", error)
            }
        }
    }

    // MARK: Capturing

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
            config.showsCursor = Self.includesPointer
            shots.append((screen, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)))
        }
        return shots
    }

    /// Frames of ordinary windows, front to back, in global AppKit coordinates.
    private func windowFrames() -> [CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let top = NSScreen.screens.first?.frame.maxY ?? 0 // Core Graphics counts down from the main screen's top edge.
        return list.compactMap { info in
            guard info[kCGWindowLayer] as? Int == 0, (info[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 40, rect.height > 40
            else { return nil }
            return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        }
    }

    private func show(_ image: CGImage, on screen: NSScreen, windows: [CGRect]) {
        let panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        // Above the menu bar and Dock, but below menus, so the cloud and share menus can open over it.
        panel.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let background = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        background.wantsLayer = true
        background.layer?.contents = image
        let overlay = OverlayView(image: image, size: screen.frame.size)
        overlay.windowFrames = windows.compactMap {
            let visible = $0.intersection(screen.frame)
            return visible.isEmpty ? nil : visible.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY).integral
        }
        overlay.onSelectionStarted = { [weak self, weak overlay] in
            self?.overlays.filter { $0 !== overlay }.forEach { $0.clearSelection() }
        }
        overlay.onAction = { [weak self, weak overlay] action in overlay.map { self?.perform(action, on: $0) } }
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

    /// Overlays sit above normal windows, so hide them while a dialog is up.
    /// If the dialog is cancelled the capture comes back instead of being lost.
    private func finish(if dialog: () -> Bool) {
        let key = panels.first { $0.isKeyWindow }
        let previousApp = NSWorkspace.shared.frontmostApplication
        panels.forEach { $0.orderOut(nil) }
        NSApp.activate()
        if dialog() {
            finish()
            previousApp?.activate()
        } else {
            panels.forEach { $0.orderFrontRegardless() }
            key?.makeKey()
        }
    }

    // MARK: Actions

    private func perform(_ action: OverlayView.Action, on overlay: OverlayView) {
        if case .cancel = action { return finish() }
        guard let image = overlay.renderSelection(), let selection = overlay.selection else { return }
        let shot = Shot(image: image, size: selection.size)
        switch action {
        case .copy:
            shot.copy()
            finish()
        case .copyText:
            copyText(from: shot)
        case .save:
            finish { save(shot) }
        case .saveToCloud:
            if CloudFolder.current == nil {
                popUp(cloudMenu { [weak self] in self?.saveToCloud(shot) }, from: overlay.cloudButton)
            } else {
                saveToCloud(shot)
            }
        case .pin:
            pin(shot, at: overlay.window!.convertPoint(toScreen: overlay.convert(selection.origin, to: nil)))
            finish()
        case .share:
            popUp(shareMenu(for: shot), from: overlay.shareButton)
        case .cancel:
            break
        }
    }

    private func copyText(from shot: Shot) {
        Task {
            do {
                let text = try await Shot.text(in: shot.image)
                guard !panels.isEmpty else { return } // Cancelled while reading.
                guard !text.isEmpty else { return Toast.show("No text found") }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                finish()
                Toast.show("Text copied")
            } catch {
                Toast.show("Couldn't read the text")
            }
        }
    }

    /// Returns false if the user cancelled or saving failed.
    @discardableResult
    private func save(_ shot: Shot) -> Bool {
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.png]
        dialog.nameFieldStringValue = Shot.fileName()
        guard dialog.runModal() == .OK, let url = dialog.url else { return false }
        do {
            try shot.png.write(to: url)
            return true
        } catch {
            showError("Couldn't save the screenshot", error)
            return false
        }
    }

    private func pin(_ shot: Shot, at origin: CGPoint) {
        let pin = PinPanel(shot: shot, origin: origin)
        pin.onSave = { [weak self] shot in
            NSApp.activate()
            self?.save(shot)
        }
        pin.onClose = { [weak self, weak pin] in self?.pins.removeAll { $0 === pin } }
        pin.orderFrontRegardless()
        pins.append(pin)
        Toast.show("Pinned. Drag to move, double-click to close.")
    }

    // MARK: Cloud

    private func saveToCloud(_ shot: Shot) {
        guard let folder = CloudFolder.current else { return }
        do {
            try shot.png.write(to: folder.appending(path: Shot.fileName()))
            finish()
            Toast.show("Saved to \(CloudFolder.name(of: folder))")
        } catch {
            finish {
                showError("Couldn't save to \(CloudFolder.name(of: folder))", error)
                return false
            }
        }
    }

    /// Lists the sync folders on this Mac. Picking one asks for a folder inside it, then runs `then`.
    private func cloudMenu(then: @escaping () -> Void = {}) -> NSMenu {
        let menu = NSMenu()
        fill(cloudMenu: menu, then: then)
        return menu
    }

    private func fill(cloudMenu menu: NSMenu, then: @escaping () -> Void = {}) {
        menu.removeAllItems()
        let current = CloudFolder.current
        if let current {
            menu.addItem(ActionItem("Open \(CloudFolder.name(of: current)) Folder") { NSWorkspace.shared.open(current) })
            menu.addItem(.separator())
        }
        let services = CloudFolder.services()
        for service in services {
            let item = ActionItem(service.name + "…") { [weak self] in self?.chooseCloudFolder(in: service.root, named: service.name, then: then) }
            item.state = current?.path.hasPrefix(service.root.path) == true ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(ActionItem("Other Folder…") { [weak self] in self?.chooseCloudFolder(in: nil, named: nil, then: then) })
        if !services.contains(where: { $0.name.hasPrefix("Google Drive") }) {
            menu.addItem(.separator())
            menu.addItem(ActionItem("Get Google Drive for Mac…") { [weak self] in
                self?.finish()
                NSWorkspace.shared.open(URL(string: "https://www.google.com/drive/download/")!)
            })
        }
    }

    /// Keeps the Cloud Folder submenu in the menu bar current.
    func menuNeedsUpdate(_ menu: NSMenu) { fill(cloudMenu: menu) }

    private func chooseCloudFolder(in root: URL?, named name: String?, then: () -> Void) {
        var picked = false
        let choose = {
            let dialog = NSOpenPanel()
            dialog.canChooseFiles = false
            dialog.canChooseDirectories = true
            dialog.canCreateDirectories = true
            dialog.directoryURL = root
            dialog.prompt = "Use This Folder"
            dialog.message = "Choose where Glint saves screenshots\(name.map { " in \($0)" } ?? "")."
            guard dialog.runModal() == .OK, let url = dialog.url else { return }
            CloudFolder.current = url
            picked = true
        }
        // Opened from the overlay, come back to it so the screenshot can be saved.
        finish { choose(); return false }
        if picked { then() }
    }

    // MARK: Sharing

    private static let sites: [(name: String, url: String)] = [
        ("X", "https://x.com/intent/post"),
        ("LinkedIn", "https://www.linkedin.com/feed/?shareActive=true"),
        ("WhatsApp", "https://web.whatsapp.com/"),
        ("Facebook", "https://www.facebook.com/"),
        ("Reddit", "https://www.reddit.com/submit?type=IMAGE"),
    ]

    private func shareMenu(for shot: Shot) -> NSMenu {
        let menu = NSMenu()
        for site in Self.sites {
            // These sites don't accept an image from a link, so copy it for the user to paste.
            menu.addItem(ActionItem(site.name) { [weak self] in
                shot.copy()
                self?.finish()
                NSWorkspace.shared.open(URL(string: site.url)!)
                Toast.show("Image copied. Press ⌘V in your \(site.name) post.")
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Mail, Messages, AirDrop and More…") { [weak self] in self?.showShareSheet(for: shot) })
        return menu
    }

    private func showShareSheet(for shot: Shot) {
        guard let statusButton else { return }
        let file = FileManager.default.temporaryDirectory.appending(path: Shot.fileName())
        guard (try? shot.png.write(to: file)) != nil else { return Toast.show("Couldn't prepare the image") }
        finish()
        NSApp.activate()
        let picker = NSSharingServicePicker(items: [file])
        sharePicker = picker
        picker.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
    }

    // MARK: Helpers

    private func popUp(_ menu: NSMenu, from button: NSView) {
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 6 : -6), in: button)
    }

    private func showError(_ message: String, _ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = message
        alert.informativeText = error.localizedDescription
        NSApp.activate()
        alert.runModal()
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(performAction), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }
    @objc private func performAction() { run() }
}
