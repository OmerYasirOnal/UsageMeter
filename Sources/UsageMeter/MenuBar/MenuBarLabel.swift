import AppKit
import SwiftUI
import UsageMeterKit

/// The menu-bar item: the ring alone, or the text the user chose in Settings.
///
/// AppKit takes one image and one text from this label and snapshots them, so
/// everything written here is a single `Text`, without a live `Canvas` or a
/// `TimelineView` (its schedule re-arms on every evaluation and the item never appears).
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var didAutoOpen = false

    var body: some View {
        HStack(spacing: 4) {
            if showsRing {
                let ring = model.gaugeImage(percents: model.menuBarLimits.map(\.percent), inMenuBar: true)
                Image(nsImage: ring).renderingMode(ring.isTemplate ? .template : .original)
            }
            if !readout.isEmpty { Text(readout).monospacedDigit() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .onAppear {
            // The status-bar window exists by now — pin it back to the system
            // appearance in case a forced Light/Dark theme was applied at
            // launch, before the window was created.
            model.pinStatusBarAppearance()
            appDelegate.openDashboard = { openWindow(id: AppWindowID.dashboard) }
            // Self-test / screenshot hooks: open a window on launch when requested.
            if !didAutoOpen, ProcessInfo.processInfo.environment["USAGEMETER_OPEN_DASHBOARD"] == "1" {
                didAutoOpen = true
                openWindow(id: AppWindowID.dashboard)
            }
            // One-time welcome: a menu-bar-only app is invisible on first launch —
            // open the pointer window once, then never again. Last so the dev
            // hooks above take precedence.
            if !didAutoOpen, WelcomeGate.shouldShow {
                didAutoOpen = true
                WelcomeGate.markShown()
                openWindow(id: AppWindowID.welcome)
            }
        }
    }

    /// Names carry the numbers on a normal day. The ring joins them when one of them
    /// needs attention: AppKit ignores text color here, so the image has to say it.
    private var showsRing: Bool {
        model.menuBarLimits.isEmpty || model.menuBarLimits.contains { $0.percent >= 75 }
    }

    private var readout: String {
        var parts = model.menuBarLimits.map { "\($0.provider.shortName) \(Int(max(0, $0.percent).rounded()))%" }
        if model.settings.menuBarReadout == .tokens {
            let codex = model.snapshot.codexLocal?.today.totalTokens ?? 0
            parts = [Formatting.tokens(model.snapshot.claudeCode.today.totalTokens + codex)]
        }
        if DemoData.isEnabled { parts.insert("DEMO", at: 0) }
        return parts.joined(separator: "  ")
    }

    private var accessibilitySummary: String {
        let limits = model.visibleProviders.compactMap { provider in
            model.snapshot.limits(for: provider)?.bindingMetric.map {
                "\(provider.displayName) \($0.metric.displayPercent) percent used"
            }
        }
        return (["UsageMeter"] + limits).joined(separator: ", ")
    }
}
