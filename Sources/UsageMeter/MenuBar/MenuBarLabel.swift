import AppKit
import SwiftUI
import UsageMeterKit

/// The menu-bar item: the provider gauge (see `AppModel.gaugeImage`) plus the
/// text chosen in Settings.
///
/// Note: AppKit snapshots the menu-bar label to a static image, so a live
/// `Canvas` silently drops out and breaks the layout. `MenuBarGaugeRenderer`
/// sidesteps this by pre-rendering the gauge to a colored (non-template)
/// `NSImage` — shown with `.renderingMode(.original)` so the purple survives the
/// menu-bar tint — instead of drawing it live.
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var didAutoOpen = false

    var body: some View {
        HStack(spacing: 4) {
            if DemoData.isEnabled {
                Text("DEMO").font(.system(size: 10, weight: .bold, design: .rounded))
            }
            // No TimelineView here: the menu-bar label is snapshotted, and a
            // schedule anchored at `.now` re-arms on every evaluation — the
            // resulting update loop keeps the status item from ever appearing.
            // The elapsed-time fill advances on the model's refresh cadence,
            // which is plenty for a 5-hour window.
            Image(nsImage: model.gaugeImage())
                .renderingMode(.original)
            if let text = readoutText {
                Text(text).monospacedDigit()
            }
        }
        .foregroundStyle(tint)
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

    /// Text shown beside the menu-bar gauge, driven by `AppSettings.menuBarReadout`.
    private var readoutText: String? {
        let mode = model.settings.menuBarReadout
        switch mode {
        case .iconOnly:
            return nil
        case .tokens:
            let codex = model.snapshot.codexLocal?.today.totalTokens ?? 0
            return Formatting.tokens(model.snapshot.claudeCode.today.totalTokens + codex)
        case .highest, .claude, .chatgpt, .antigravity:
            return displayedPercent.map { "\(Int(max(0, $0).rounded()))%" }
        }
    }

    /// The percentage the readout stands for; the highest limit when it shows none.
    private var displayedPercent: Double? {
        if let provider = model.settings.menuBarReadout.provider {
            return model.snapshot.limits(for: provider)?.bindingMetric?.metric.percent
        }
        return model.snapshot.peakLimitPercent
    }

    private var accessibilitySummary: String {
        let limits = model.visibleProviders.compactMap { provider in
            model.snapshot.limits(for: provider)?.bindingMetric.map {
                "\(provider.displayName) \($0.metric.displayPercent) percent used"
            }
        }
        return (["UsageMeter"] + limits).joined(separator: ", ")
    }

    /// Menu-bar color means "act now": neutral all day, warning/danger only when
    /// the displayed limit nears, status color only during an incident.
    private var tint: Color {
        if let percent = displayedPercent {
            if percent >= 90 { return Theme.danger }
            if percent >= 75 { return Theme.warning }
        }
        switch model.snapshot.status?.indicator {
        case .minor?, .major?, .critical?:
            return model.snapshot.status?.indicator.color ?? .primary
        default:
            return .primary
        }
    }
}
