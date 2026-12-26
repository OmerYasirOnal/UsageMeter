import SwiftUI
import UsageMeterKit

/// Why a provider has no numbers yet, and the one button that fixes it. Shared by
/// the popover, dashboard, welcome window and settings so they never disagree.
struct ProviderSetupView: View {
    @EnvironmentObject private var model: AppModel
    let provider: AIProvider

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            action.controlSize(.small)
        }
    }

    #if APPSTORE
    private static let agyMissing = ""
    #else
    private static let agyMissing = "The agy command wasn't found on this Mac. AGY limits come from it."
    #endif

    private var message: String {
        switch model.state(of: provider) {
        case .live, .loading:
            return "Checking limits…"
        case .needsConnection(let hasStatusLine):
            return "Connect to see your 5-hour and weekly limits. This adds UsageMeter to Claude Code's status line"
                + (hasStatusLine ? "; the one you have now keeps working." : ".")
        case .needsFolderAccess:
            return provider == .claude
                ? "UsageMeter needs your permission to read Claude Code's session logs."
                : "UsageMeter needs your permission to read Codex's session logs."
        case .needsSignIn:
            return "No limits received. Sign in to \(provider.displayName) in your browser if you haven't yet."
        case .notInstalled:
            switch provider {
            case .claude: return "Claude Code wasn't found on this Mac. Install it and run it once to see your limits."
            case .chatgpt: return "Codex wasn't found on this Mac. ChatGPT limits come from its local logs."
            case .antigravity: return Self.agyMissing
            }
        case .waiting:
            switch provider {
            case .claude: return "Limits appear after the next reply in a Claude Code terminal session (Pro and Max plans)."
            case .chatgpt: return "No current reading. Limits update the next time you use Codex."
            case .antigravity: return "No current reading yet."
            }
        case .noLimitsInThisVersion:
            return "This version shows Claude Code tokens. Claude's limit percentages aren't available in it."
        case .settingsUnreadable:
            return "~/.claude/settings.json isn't valid JSON, so UsageMeter left it alone. Fix the file, then refresh."
        }
    }

    @ViewBuilder
    private var action: some View {
        switch model.state(of: provider) {
        #if !APPSTORE
        case .needsConnection:
            Button("Connect Claude Code") { Task { await model.setClaudeConnected(true) } }
        case .needsSignIn:
            Button(model.signingInProvider == provider ? "Waiting for Browser…" : "Sign In in Browser…") {
                Task { await model.signIn(provider) }
            }
            .disabled(model.signingInProvider != nil)
        #endif
        case .needsFolderAccess:
            Button("Grant Access to ~/\(provider == .claude ? ".claude" : ".codex")…") {
                #if APPSTORE
                Task { await model.grantAccess(to: provider) }
                #endif
            }
        default:
            EmptyView()
        }
    }
}

#if APPSTORE
/// One button per folder the user hasn't opened to UsageMeter yet.
struct GrantButtons: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ForEach(model.ungrantedProviders) { provider in
            Button {
                Task { await model.grantAccess(to: provider) }
            } label: {
                Label("Grant Access to \(provider == .claude ? "Claude Code (~/.claude)" : "Codex (~/.codex)")…",
                      systemImage: "folder.badge.plus")
            }
        }
    }
}
#endif

/// Dismissible message from the last connect or sign-in attempt.
struct ProviderNoticeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let notice = model.providerNotice {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.warning)
                Text(notice).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Dismiss", systemImage: "xmark") { model.providerNotice = nil }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            .font(.caption)
            .padding(9)
            .background(Theme.warningSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }
}

extension AppModel {
    /// The provider with clearly the most room left. Only meaningful as a choice
    /// between providers, so nil unless at least two have limits.
    var mostHeadroom: (provider: AIProvider, percent: Double)? {
        let entries = visibleProviders.compactMap { provider in
            snapshot.limits(for: provider)?.bindingMetric.map { (provider: provider, percent: $0.metric.percent) }
        }
        guard entries.count >= 2,
              let best = entries.min(by: { $0.percent < $1.percent }),
              let busiest = entries.max(by: { $0.percent < $1.percent }),
              busiest.percent - best.percent >= 20 else { return nil }
        return best
    }

    /// The gauge shown in window headers, and in the menu bar when it has no names to
    /// show or a limit is close: filled to the limit closest to full.
    /// `percents` narrows it to the limits named next to it. `inMenuBar` makes the gauge a
    /// template, so macOS draws it like its own icons, until a limit reaches 75%.
    func gaugeImage(percents: [Double] = [], inMenuBar: Bool = false, pointSize: CGFloat = 16, now: Date = Date()) -> NSImage {
        let percents = !percents.isEmpty ? percents : limitProviders.compactMap { snapshot.limits(for: $0)?.bindingMetric?.metric.percent }
        if let percent = percents.max() {
            return MenuBarGaugeRenderer.render(fraction: GaugeGeometry.fillFraction(percent: percent),
                                               level: LimitLevel(percent: percent),
                                               fillColor: inMenuBar && percent < 75 ? nil : NSColor(Theme.gaugeFillColor(percent)),
                                               pointSize: pointSize)
        }
        // Without limits, a neutral dial shows time passed in the 5-hour block.
        // It never escalates: it is a clock, not a quota.
        let elapsed = snapshot.claudeCode.activeBlock.map {
            GaugeGeometry.blockFraction(start: $0.start, end: $0.end, now: now)
        }
        return MenuBarGaugeRenderer.render(fraction: elapsed, level: nil, fillColor: inMenuBar ? nil : NSColor(Theme.dataMuted), pointSize: pointSize)
    }

    /// The limits the menu bar names, in a fixed order so the numbers never swap places.
    var menuBarLimits: [(provider: AIProvider, percent: Double)] {
        let all = limitProviders.compactMap { provider in
            snapshot.limits(for: provider)?.bindingMetric.map { (provider: provider, percent: $0.metric.percent) }
        }
        switch settings.menuBarReadout {
        case .limits: return all.filter { !settings.menuBarHiddenProviders.contains($0.provider) }
        case .highest: return all.max { $0.percent < $1.percent }.map { [$0] } ?? []
        case .tokens, .iconOnly: return []
        }
    }
}

extension AIProvider {
    /// Menu-bar space is scarce.
    var shortName: String { self == .chatgpt ? "GPT" : displayName }
}
