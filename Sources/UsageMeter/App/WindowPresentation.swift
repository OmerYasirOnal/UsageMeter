import SwiftUI
import AppKit
import UsageMeterKit

/// Manages the app's activation policy so real windows (login / dashboard /
/// settings) behave like a normal app — focusable, keyboard works, they don't
/// drop behind on Enter — while the app stays a menu-bar-only accessory when no
/// such window is open.
///
/// The policy is derived from ground truth (which titled windows are actually
/// visible) rather than a fragile open/close ref-count, because `NSWindow.close()`
/// often skips SwiftUI's `onDisappear`. A `willClose` observer covers every close
/// path (button, ⌘W, programmatic).
@MainActor
final class WindowPresentation: NSObject {
    static let shared = WindowPresentation()

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification, object: nil)
    }

    /// A managed window appeared → become a regular, focusable app.
    func windowAppeared() {
        setPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDisappeared() {
        recompute(excluding: nil)
    }

    @objc private func windowWillClose(_ note: Notification) {
        let closing = note.object as? NSWindow
        // The window is still listed during willClose; recompute excluding it.
        Task { @MainActor in
            self.recompute(excluding: closing)
            // Give the window's drawing memory back once it is really gone.
            try? await Task.sleep(for: .seconds(2))
            DataEngine.returnUnusedMemory()
        }
    }

    private func recompute(excluding: NSWindow?) {
        let hasManagedWindow = NSApp.windows.contains { window in
            window !== excluding && window.isVisible && window.styleMask.contains(.titled)
        }
        setPolicy(hasManagedWindow ? .regular : .accessory)
    }

    private func setPolicy(_ policy: NSApplication.ActivationPolicy) {
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }
}

private struct ManagesActivationPolicy: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear { WindowPresentation.shared.windowAppeared() }
            .onDisappear { WindowPresentation.shared.windowDisappeared() }
    }
}

extension View {
    /// Apply to a window's root view so the app becomes a regular (focusable) app
    /// while the window is open and reverts to a menu-bar accessory when it closes.
    func managesActivationPolicy() -> some View { modifier(ManagesActivationPolicy()) }
}

/// Hears when its window comes on or goes off screen. A `MenuBarExtra` window is
/// kept after it closes, so `onAppear` and `onDisappear` don't say this.
class VisibilityTrackingView: NSView {
    /// Starts as hidden, so only real changes are reported: a window that is still
    /// coming up is never taken for one that was closed.
    private var isShown = false

    func visibilityChanged(_ visible: Bool) {}

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self)
        if let window {
            // A menu-bar panel takes the keyboard when it opens; listening for that
            // too means an open popover is never mistaken for a hidden one.
            for name in [NSWindow.didChangeOcclusionStateNotification,
                         NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                center.addObserver(self, selector: #selector(report), name: name, object: window)
            }
        }
        // Not from within a view update.
        DispatchQueue.main.async { [weak self] in self?.report() }
    }

    @objc private func report() {
        let visible = window.map {
            $0.isVisible && ($0.occlusionState.contains(.visible) || $0.isKeyWindow)
        } ?? false
        guard visible != isShown else { return }
        isShown = visible
        visibilityChanged(visible)
    }
}

private struct WindowVisibilityReader: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> Reader { Reader() }

    func updateNSView(_ view: Reader, context: Context) { view.action = action }

    final class Reader: VisibilityTrackingView {
        var action: ((Bool) -> Void)?

        override func visibilityChanged(_ visible: Bool) { action?(visible) }
    }
}

extension View {
    /// Calls `action` whenever this view's window comes on or goes off screen.
    func onWindowVisibility(_ action: @escaping (Bool) -> Void) -> some View {
        background(WindowVisibilityReader(action: action))
    }
}
