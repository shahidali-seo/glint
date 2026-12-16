import AppKit
import SwiftUI

/// Shown when Glint is opened, and whenever a capture is tried without Screen Recording access.
struct WelcomeView: View {
    let hasAccess: Bool
    let shortcutWorks: Bool
    let primaryAction: () -> Void
    let close: () -> Void

    private var menuBarIcon: Text { Text(Image(systemName: "viewfinder")) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if hasAccess {
                Text("Glint is running").font(.title2.bold())
                if shortcutWorks {
                    Text("Press **⇧⌘9** to take a screenshot, or click \(menuBarIcon) in the menu bar.")
                } else {
                    Text("Click \(menuBarIcon) in the menu bar to take a screenshot. Another app is using the ⇧⌘9 shortcut.")
                }
                Text("Drag to select an area, then press **⌘C** to copy or **⌘S** to save.")
            } else {
                Text("Allow Screen Recording").font(.title2.bold())
                Text("Glint needs this permission to take screenshots.")
                Text("1.  Open System Settings with the button below.\n2.  Turn on **Glint** under Screen Recording.\n3.  Quit Glint from \(menuBarIcon) in the menu bar, then open it again.")
                    .lineSpacing(4)
            }
            HStack {
                Spacer()
                Button("Close", action: close).keyboardShortcut(.cancelAction)
                Button(hasAccess ? "Take Screenshot" : "Open System Settings", action: primaryAction)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 420)
    }
}

@MainActor
final class WelcomeWindow {
    private var window: NSWindow?

    func show(shortcutWorks: Bool, takeScreenshot: @escaping () -> Void) {
        close()
        let hasAccess = CGPreflightScreenCaptureAccess()
        let view = WelcomeView(
            hasAccess: hasAccess, shortcutWorks: shortcutWorks,
            primaryAction: hasAccess ? takeScreenshot : Self.requestAccess,
            close: { [weak self] in self?.close() })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable]
        window.title = "Glint"
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none // So it's gone at once when a capture starts.
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        self.window = window
    }

    func close() {
        window?.close()
        window = nil
    }

    private static func requestAccess() {
        CGRequestScreenCaptureAccess() // Adds Glint to the list in System Settings.
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}
