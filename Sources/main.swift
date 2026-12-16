import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let pointerItem = NSUserInterfaceItemIdentifier("pointer")
    private static let loginItem = NSUserInterfaceItemIdentifier("login")

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let capture = CaptureController()
    private let welcome = WelcomeWindow()
    private var shortcutWorks = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Glint")

        let menu = NSMenu()
        let item = menu.addItem(withTitle: "Take Screenshot", action: #selector(takeScreenshot), keyEquivalent: "9")
        item.keyEquivalentModifierMask = [.command, .shift]
        let pointer = ActionItem("Include Mouse Pointer") { CaptureController.includesPointer.toggle() }
        pointer.identifier = Self.pointerItem
        menu.addItem(pointer)
        let cloud = menu.addItem(withTitle: "Cloud Folder", action: nil, keyEquivalent: "")
        cloud.submenu = NSMenu()
        cloud.submenu?.delegate = capture
        menu.addItem(.separator())
        let login = ActionItem("Open at Login") { [weak self] in self?.toggleLogin() }
        login.identifier = Self.loginItem
        menu.addItem(login)
        menu.addItem(ActionItem("How to Use Glint") { NSWorkspace.shared.open(URL(string: "https://mandato.agency/glint/usage/")!) })
        menu.addItem(ActionItem("About Glint") {
            NSApp.activate()
            NSApp.orderFrontStandardAboutPanel(nil)
        })
        menu.addItem(withTitle: "Quit Glint", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        menu.delegate = self
        statusItem.menu = menu
        capture.statusButton = statusItem.button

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

    private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items.first { $0.identifier == Self.pointerItem }?.state = CaptureController.includesPointer ? .on : .off
        menu.items.first { $0.identifier == Self.loginItem }?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
