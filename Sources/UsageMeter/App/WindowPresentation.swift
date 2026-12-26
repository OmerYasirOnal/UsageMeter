import SwiftUI
import AppKit
import UsageMeterKit

/// The dashboard, settings and welcome windows of a menu-bar app. The app never takes a
/// Dock icon, also while one is open, so a window has to come to the front by itself.
@MainActor
final class WindowPresentation: NSObject {
    static let shared = WindowPresentation()

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose),
            name: NSWindow.willCloseNotification, object: nil)
    }

    func windowAppeared() {
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Gives the window's drawing memory back once it is really gone.
    @objc private func windowWillClose() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            DataEngine.returnUnusedMemory()
        }
    }
}

extension View {
    /// Apply to a window's root view.
    func comesToFront() -> some View { onAppear { WindowPresentation.shared.windowAppeared() } }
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
