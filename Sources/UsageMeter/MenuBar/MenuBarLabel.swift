import AppKit
import SwiftUI
import UsageMeterKit

/// The menu-bar item: a gauge glyph whose ring fills to the live account
/// session % in the gauge-brand purple (escalating to amber/red as the limit
/// nears); when logged out it's just the empty track, with today's Claude Code
/// tokens shown optionally. The "%" text's tint falls back to the service-status
/// color.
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
            Image(nsImage: MenuBarGaugeRenderer.render(
                percent: sessionPercent,
                fillColor: NSColor(Theme.gaugeFillColor(sessionPercent ?? 0))))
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
