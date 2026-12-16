import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let capture = CaptureController()
    private let welcome = WelcomeWindow()
    private var shortcutWorks = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Glint")

        let menu = NSMenu()
        let item = menu.addItem(withTitle: "Take Screenshot", action: #selector(takeScreenshot), keyEquivalent: "9")
        item.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(withTitle: "Quit Glint", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        statusItem.menu = menu

        shortcutWorks = HotKey.register { [weak self] in MainActor.assumeIsolated { self?.takeScreenshot() } }
        if !shortcutWorks { item.keyEquivalent = "" }

        if !openedAtLogin { showWelcome() }
    }

    /// Opening Glint while it's already running would otherwise do nothing visible.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWelcome()
        return false
    }

    private var openedAtLogin: Bool {
        NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    private func showWelcome() {
        welcome.show(shortcutWorks: shortcutWorks) { [weak self] in self?.takeScreenshot() }
    }

    @objc private func takeScreenshot() {
        guard CGPreflightScreenCaptureAccess() else { return showWelcome() }
        welcome.close()
        capture.start()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleLogin) { item.state = SMAppService.mainApp.status == .enabled ? .on : .off }
        return true
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
