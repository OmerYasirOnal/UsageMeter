import AppKit

/// Keeps the app menu-bar-only: no Dock icon, no app menu window. The Info.plist
/// in the assembled `.app` also sets `LSUIElement = true`; setting the activation
/// policy here makes `swift run` behave the same way during development.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    /// Set once the menu bar item exists; SwiftUI opens windows only from a view.
    var openDashboard: (() -> Void)?

    /// Opening the app again (Finder, Spotlight, Launchpad) while it already runs:
    /// without a Dock icon nothing would seem to happen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { openDashboard?() }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
