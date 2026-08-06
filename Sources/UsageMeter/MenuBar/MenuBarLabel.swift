import AppKit
import SwiftUI
import UsageMeterKit

/// The menu-bar item: a gauge glyph whose ring fills to the live account
/// session % in the gauge-brand purple (escalating to amber/red as the limit
/// nears). With no session metric (local-only build / logged out) the ring
/// falls back to the active 5-hour block's *elapsed-time* fraction in neutral
/// data ink — it shows time, not quota, so it never escalates — and with no
/// active block either it's just the empty track. Today's Claude Code tokens
/// shown optionally. The "%" text's tint falls back to the service-status color.
///
/// Note: AppKit snapshots the menu-bar label to a static image, so a live
/// `Canvas` silently drops out and breaks the layout. `MenuBarGaugeRenderer`
/// sidesteps this by pre-rendering the gauge to a colored (non-template)
/// `NSImage` — shown with `.renderingMode(.original)` so the purple survives the
/// menu-bar tint — instead of drawing it live.
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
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
            Image(nsImage: gaugeImage(now: Date()))
                .renderingMode(.original)
            if model.settings.showPercentInMenuBar, let session = model.snapshot.account?.session {
                Text("\(session.displayPercent)%").monospacedDigit()
            } else if model.settings.showTokensInMenuBar {
                // Compact + monospaced so the status item doesn't change width
                // every refresh and nudge neighboring icons.
                Text(Formatting.tokens(model.snapshot.claudeCode.today.totalTokens)).monospacedDigit()
            }
        }
        .foregroundStyle(tint)
        .onAppear {
            // The status-bar window exists by now — pin it back to the system
            // appearance in case a forced Light/Dark theme was applied at
            // launch, before the window was created.
            model.pinStatusBarAppearance()
            // Self-test / screenshot hooks: open a window on launch when requested.
            #if !APPSTORE
            if !didAutoOpen, ProcessInfo.processInfo.environment["USAGEMETER_OPEN_LOGIN"] == "1" {
                didAutoOpen = true
                openWindow(id: AppWindowID.accountLogin)
            }
            #endif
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

    /// Live account session %, or `nil` when logged out / local-only. Drives both
    /// the gauge fill fraction and its color.
    private var sessionPercent: Double? { model.snapshot.account?.session?.percent }

    /// The ring image: session % when available; otherwise the active 5-hour
    /// block's elapsed-time fraction in `Theme.data` — deliberately no
    /// amber/red escalation, elapsed time isn't a limit nearing. Neither →
    /// the empty track (genuinely no claim to make).
    private func gaugeImage(now: Date) -> NSImage {
        if let sessionPercent {
            return MenuBarGaugeRenderer.render(
                fraction: GaugeGeometry.fillFraction(percent: sessionPercent),
                fillColor: NSColor(Theme.gaugeFillColor(sessionPercent)))
        }
        if let block = model.snapshot.claudeCode.activeBlock {
            return MenuBarGaugeRenderer.render(
                fraction: GaugeGeometry.blockFraction(start: block.start, end: block.end, now: now),
                fillColor: NSColor(Theme.data))
        }
        return MenuBarGaugeRenderer.render(fraction: nil, fillColor: NSColor(Theme.data))
    }

    /// Menu-bar color means "act now": template-neutral all day, warning/danger
    /// only when the session limit nears, status color only during an incident.
    /// A permanently-colored item clashes with neighboring template icons and
    /// trains the eye to ignore it.
    private var tint: Color {
        if let session = model.snapshot.account?.session {
            if session.percent >= 90 { return Theme.danger }
            if session.percent >= 75 { return Theme.warning }
        }
        switch model.snapshot.status?.indicator {
        case .minor?, .major?, .critical?:
            return model.snapshot.status?.indicator.color ?? .primary
        default:
            return .primary
        }
    }
}
