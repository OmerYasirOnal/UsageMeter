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
            if let text = readoutText {
                Text(text).monospacedDigit()
            }
        }
        .foregroundStyle(tint)
        .onAppear {
            // The status-bar window exists by now — pin it back to the system
            // appearance in case a forced Light/Dark theme was applied at
            // launch, before the window was created.
            model.pinStatusBarAppearance()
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

    /// Live account session %, or `nil` when logged out / local-only.
    private var sessionPercent: Double? { model.snapshot.account?.session?.percent }

    /// The ring image:
    /// - Full build (`!APPSTORE`): 3-segment ring (Claude = violet, ChatGPT = emerald,
    ///   AGY = blue), each segment filling proportionally to that provider's primary
    ///   limit utilization (0...100%).
    /// - Local-only App Store build (`APPSTORE`): single ring showing the active
    ///   5-hour block's elapsed-time fraction.
    private func gaugeImage(now: Date) -> NSImage {
        #if !APPSTORE
        let claudePercent = model.snapshot.account?.session?.percent
            ?? model.snapshot.account?.weekly?.percent
        let claudeFraction: Double? = claudePercent.map { GaugeGeometry.fillFraction(percent: $0) }
            ?? model.snapshot.claudeCode.activeBlock.map {
                GaugeGeometry.blockFraction(start: $0.start, end: $0.end, now: now)
            }
        let chatGPTPercent = model.snapshot.chatGPT?.metrics.first?.metric.percent
        let agyPercent = model.snapshot.antigravity?.metrics.first?.metric.percent

        let segments: [MenuBarGaugeRenderer.Segment] = [
            .init(fraction: claudeFraction,
                  color: NSColor(Theme.providerColor(.claude))),
            .init(fraction: chatGPTPercent.map { GaugeGeometry.fillFraction(percent: $0) },
                  color: NSColor(Theme.providerColor(.chatgpt))),
            .init(fraction: agyPercent.map { GaugeGeometry.fillFraction(percent: $0) },
                  color: NSColor(Theme.providerColor(.antigravity)))
        ]
        return MenuBarGaugeRenderer.render(segments: segments)
        #else
        let claudePercent = model.snapshot.account?.session?.percent
            ?? model.snapshot.account?.weekly?.percent
        let chatGPTPercent = model.snapshot.chatGPT?.metrics.first?.metric.percent
        if let chatGPTPercent {
            let claudeFraction: Double? = claudePercent.map { GaugeGeometry.fillFraction(percent: $0) }
                ?? model.snapshot.claudeCode.activeBlock.map {
                    GaugeGeometry.blockFraction(start: $0.start, end: $0.end, now: now)
                }
            return MenuBarGaugeRenderer.render(segments: [
                .init(fraction: claudeFraction,
                      color: NSColor(Theme.providerColor(.claude))),
                .init(fraction: GaugeGeometry.fillFraction(percent: chatGPTPercent),
                      color: NSColor(Theme.providerColor(.chatgpt)))
            ])
        }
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
        #endif
    }

    /// Text shown beside the menu-bar gauge, driven by `AppSettings.menuBarReadout`.
    private var readoutText: String? {
        switch model.settings.menuBarReadout {
        case .iconOnly:
            return nil
        case .tokens:
            return Formatting.tokens(model.snapshot.claudeCode.today.totalTokens)
        case .claude:
            let pct = model.snapshot.account?.session?.displayPercent
                ?? model.snapshot.account?.weekly?.displayPercent
            return pct.map { "\($0)%" }
        case .chatgpt:
            return model.snapshot.chatGPT?.metrics.first.map { "\($0.metric.displayPercent)%" }
        case .antigravity:
            return model.snapshot.antigravity?.metrics.first.map { "\($0.metric.displayPercent)%" }
        case .highest:
            guard let peak = highestPrimaryPercent else { return nil }
            return "\(Int(max(0, peak).rounded()))%"
        }
    }

    private var highestPrimaryPercent: Double? {
        let values: [Double] = [
            model.snapshot.account?.session?.percent ?? model.snapshot.account?.weekly?.percent,
            model.snapshot.chatGPT?.metrics.first?.metric.percent,
            model.snapshot.antigravity?.metrics.first?.metric.percent
        ].compactMap { $0 }
        return values.max()
    }

    /// Menu-bar color means "act now": template-neutral all day, warning/danger
    /// only when the displayed/highest limit nears, status color only during an incident.
    private var tint: Color {
        if let peak = highestPrimaryPercent {
            if peak >= 90 { return Theme.danger }
            if peak >= 75 { return Theme.warning }
        }
        switch model.snapshot.status?.indicator {
        case .minor?, .major?, .critical?:
            return model.snapshot.status?.indicator.color ?? .primary
        default:
            return .primary
        }
    }
}
