import SwiftUI
import AppKit
import UsageMeterKit

/// The popover shown when the menu-bar item is clicked.
///
/// Built for a 2-second multi-provider glance:
/// - Full build (`!APPSTORE`): three balanced provider cards (Claude, ChatGPT, AGY)
///   with matching segment colors, reset countdowns, and burn-rate warnings,
///   followed by a compact Claude Code today card.
/// - Local-only App Store build (`APPSTORE`): active 5-hour block hero + Claude Code.
struct MenuBarContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var folderGranted = ClaudeFolderAccess.isGranted

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            Divider()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    if DemoData.isEnabled { SampleDataBanner() }

                    #if !APPSTORE
                    if let banner = globalLimitBanner { banner }
                    if let notice = model.authNotice { authNoticeBanner(notice) }
                    if let best = bestAvailableBanner { best }
                    claudeProviderCard
                    chatGPTProviderCard
                    antigravityProviderCard
                    #else
                    if let account = model.snapshot.account, account.hasAnyMetric {
                        localAccountCard(account)
                    }
                    if let chatGPT = model.snapshot.chatGPT, chatGPT.hasAnyMetric {
                        localChatGPTCard(chatGPT)
                    }
                    #endif

                    // When there is no Claude account session metric, show the local
                    // 5-hour block countdown so the popover still answers "when does my window reset".
                    if model.snapshot.account?.session == nil,
                       let block = model.snapshot.claudeCode.activeBlock {
                        blockHeroCard(block)
                    }

                    claudeCodeCard
                }
                .padding(14)
            }
            .frame(maxHeight: 540)

            Divider()

            footer
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 356)
        .tint(Theme.accent)
        .background(
            Button("") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        )
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(AppSettings.minimumIntervalSeconds))
            }
        }
        .onAppear { folderGranted = ClaudeFolderAccess.isGranted }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: headerIcon)
                .renderingMode(.original)
            Text("UsageMeter").font(.headline)
            Circle()
                .fill(statusIndicator.color)
                .frame(width: 7, height: 7)
                .help(model.snapshot.status?.description ?? "Status unavailable")
                .accessibilityLabel("Claude status: \(statusIndicator.shortLabel)")
            Spacer()
            iconButton("gearshape", help: "Settings (⌘,)") { openSettingsWindow() }
                .keyboardShortcut(",", modifiers: .command)
            if model.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 26, height: 26)
            } else {
                iconButton("arrow.clockwise", help: "Refresh now (⌘R)") {
                    Task { await model.refresh() }
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }

    private var headerIcon: NSImage {
        #if !APPSTORE
        MenuBarGaugeRenderer.render(segments: [
            .init(fraction: 0.72, color: NSColor(Theme.providerColor(.claude))),
            .init(fraction: 0.55, color: NSColor(Theme.providerColor(.chatgpt))),
            .init(fraction: 0.38, color: NSColor(Theme.providerColor(.antigravity)))
        ], pointSize: 18)
        #else
        MenuBarGaugeRenderer.render(fraction: 0.65, fillColor: NSColor(Theme.data), pointSize: 18)
        #endif
    }

    @ViewBuilder
    private var statusIncidentRow: some View {
        if statusIndicator != .none && statusIndicator != .unknown {
            HStack(spacing: 5) {
                Circle().fill(statusIndicator.color).frame(width: 6, height: 6)
                Text(model.snapshot.status?.description ?? statusIndicator.shortLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var statusIndicator: StatusIndicator {
        model.snapshot.status?.indicator ?? .unknown
    }

    // MARK: - Multi-provider cards (full build)

    #if !APPSTORE
    private var highestLimitCandidate: (label: String, metric: UsageMetric)? {
        var candidates: [(label: String, metric: UsageMetric)] = []
        if let account = model.snapshot.account {
            if let m = account.session { candidates.append(("Claude", m)) }
            if let m = account.weekly { candidates.append(("Claude Weekly", m)) }
            if let m = account.weeklyOpus { candidates.append(("Claude Opus", m)) }
            if let m = account.weeklyFable { candidates.append(("Claude Fable", m)) }
        }
        if let gpt = model.snapshot.chatGPT {
            candidates.append(contentsOf: gpt.metrics.map { ("ChatGPT \($0.label)", $0.metric) })
        }
        if let agy = model.snapshot.antigravity {
            candidates.append(contentsOf: agy.metrics.map { ("AGY \($0.label)", $0.metric) })
        }
        return candidates.max(by: { $0.metric.percent < $1.metric.percent })
    }

    @ViewBuilder
    private var globalLimitBanner: (some View)? {
        if let top = highestLimitCandidate, top.metric.percent >= 75 {
            let resets = Formatting.resetDescription(to: top.metric.resetsAt)
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(top.metric.percent >= 90 ? Theme.danger : Theme.warning)
                Text(top.metric.percent >= 90
                     ? "\(top.label) is near its limit\(resets.map { " — resets \($0)" } ?? "")"
                     : "\(top.label) approaching limit\(resets.map { " — resets \($0)" } ?? "")")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(Theme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var bestAvailableProvider: (provider: AIProvider, percent: Double)? {
        let entries: [(AIProvider, Double)] = [
            (model.snapshot.account?.session?.percent ?? model.snapshot.account?.weekly?.percent).map { (.claude, $0) },
            (model.snapshot.chatGPT?.metrics.first?.metric.percent).map { (.chatgpt, $0) },
            (model.snapshot.antigravity?.metrics.first?.metric.percent).map { (.antigravity, $0) }
        ].compactMap { $0 }
        guard entries.count >= 2,
              let best = entries.min(by: { $0.1 < $1.1 }),
              let busiest = entries.max(by: { $0.1 < $1.1 }),
              busiest.1 - best.1 >= 20 else {
            return nil
        }
        return (best.0, best.1)
    }

    @ViewBuilder
    private var bestAvailableBanner: (some View)? {
        if let best = bestAvailableProvider {
            HStack(spacing: 7) {
                BreathingDot(color: Theme.providerColor(best.provider), size: 6, active: true)
                Text("Most headroom: \(best.provider.displayName) (\(max(0, 100 - Int(best.percent.rounded())))% free)")
                    .font(.caption2.weight(.medium))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.providerColor(best.provider).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .foregroundStyle(Theme.providerColor(best.provider))
        }
    }

    private func authNoticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Theme.accent)
                .font(.caption)
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                model.authNotice = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.borderless)
        }
        .padding(9)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    @ViewBuilder
    private func browserAuthAction(for provider: AIProvider, connected: Bool) -> some View {
        if model.signingInProvider == provider {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("Opening Browser…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if connected {
            Button("Sign Out") { Task { await model.signOut(provider) } }
                .buttonStyle(.borderless)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .disabled(model.signingInProvider != nil)
        } else {
            Button("Sign In in Browser") { Task { await model.signInInBrowser(provider) } }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(model.signingInProvider != nil)
        }
    }

    private var claudeProviderCard: some View {
        providerCard(.claude, subtitle: nil, trailing: {
            HStack(spacing: 8) {
                statusIncidentRow
                browserAuthAction(
                    for: .claude,
                    connected: model.hasLocalClaudeLimits || model.snapshot.account?.hasAnyMetric == true
                )
            }
        }) {
            if let account = model.snapshot.account, account.hasAnyMetric {
                if let session = account.session {
                    primaryMetricRow("Session", key: "Session", provider: .claude, metric: session)
                }
                if let weekly = account.weekly {
                    compactMetricRow("Weekly", key: "Weekly", provider: .claude, metric: weekly)
                }
                if let opus = account.weeklyOpus {
                    compactMetricRow("Weekly Opus", key: "Weekly Opus", provider: .claude, metric: opus)
                }
                if let fable = account.weeklyFable {
                    compactMetricRow("Weekly Fable", key: "Weekly Fable", provider: .claude, metric: fable)
                }
                if let spend = account.spend, spend.usedAmount > 0 {
                    HStack {
                        Text("Pay-as-you-go").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text(Formatting.money(spend.usedAmount, currency: spend.currency))
                            .font(.caption.weight(.semibold)).monospacedDigit()
                    }
                }
            } else {
                Text("Sign in via your default browser to sync 5-hour and weekly limits.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var chatGPTProviderCard: some View {
        providerCard(.chatgpt, subtitle: model.snapshot.chatGPT?.planLabel, trailing: {
            browserAuthAction(
                for: .chatgpt,
                connected: model.hasLocalCodexAuth || model.snapshot.chatGPT?.hasAnyMetric == true
            )
        }) {
            if let chatGPT = model.snapshot.chatGPT, chatGPT.hasAnyMetric {
                ForEach(Array(chatGPT.metrics.enumerated()), id: \.element.id) { index, item in
                    if index == 0 {
                        primaryMetricRow(item.label, key: item.id, provider: .chatgpt, metric: item.metric)
                    } else {
                        compactMetricRow(item.label, key: item.id, provider: .chatgpt, metric: item.metric)
                    }
                }
            } else {
                Text("Sign in via your default browser to sync 5-hour and weekly limits.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var antigravityProviderCard: some View {
        providerCard(.antigravity, subtitle: nil, trailing: {
            browserAuthAction(
                for: .antigravity,
                connected: model.snapshot.antigravity?.hasAnyMetric == true
            )
        }) {
            if let agy = model.snapshot.antigravity, agy.hasAnyMetric {
                let visible = agy.metrics.filter { item in
                    item.id.contains("gemini") || item.metric.percent > 0 || item.metric.resetsAt != nil
                }
                let list = visible.isEmpty ? agy.metrics : visible
                ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                    if index == 0 {
                        primaryMetricRow(item.label, key: item.id, provider: .antigravity, metric: item.metric)
                    } else {
                        compactMetricRow(item.label, key: item.id, provider: .antigravity, metric: item.metric)
                    }
                }
            } else if model.isAntigravityCLIInstalled {
                Text("Sign in via your default browser to fetch AGY quotas.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Install the `agy` CLI to track Antigravity limits automatically.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Unified card shell so all three providers share one clean visual language.
    private func providerCard<Trailing: View, Content: View>(
        _ provider: AIProvider,
        subtitle: String?,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                BreathingDot(color: Theme.providerColor(provider), size: 7, active: true)
                SectionLabel(text: provider.displayName)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                trailing()
            }
            content()
        }
        .padding(11)
        .background(
            Color(nsColor: .quaternarySystemFill),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.75)
        )
    }

    /// Highlighted primary window for a provider (5-hour limit): clear % + reset countdown + bar.
    private func primaryMetricRow(
        _ title: String,
        key: String,
        provider: AIProvider,
        metric: UsageMetric
    ) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(metric.displayPercent)%")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.numeralColor(metric.percent))
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(reduceMotion ? nil : .snappy, value: metric.displayPercent)
                    Text(title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let resetsAt = metric.resetsAt,
                       let cd = Formatting.countdown(to: resetsAt, now: context.date) {
                        Text("resets in \(cd)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                UsageBar(percent: metric.percent, color: barColor(for: provider, percent: metric.percent), height: 6)
                if case .exhausts = model.projection(for: key, metric, now: context.date).status {
                    projectionLine(model.projection(for: key, metric, now: context.date))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(provider.displayName) \(title)")
        .accessibilityValue(accessibilityMetricValue(metric))
    }

    /// Compact secondary window (weekly / model-specific limits).
    private func compactMetricRow(
        _ title: String,
        key: String,
        provider: AIProvider,
        metric: UsageMetric
    ) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let reset = Formatting.resetDescription(to: metric.resetsAt, now: context.date) {
                        Text("resets \(reset)").font(.caption2).foregroundStyle(.tertiary)
                    }
                    Text("\(metric.displayPercent)%")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Theme.numeralColor(metric.percent))
                }
                UsageBar(percent: metric.percent, color: barColor(for: provider, percent: metric.percent), height: 4.5)
                if case .exhausts = model.projection(for: key, metric, now: context.date).status {
                    projectionLine(model.projection(for: key, metric, now: context.date))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(provider.displayName) \(title)")
        .accessibilityValue(accessibilityMetricValue(metric))
    }

    /// Provider identity color below 75%, escalating to amber/red when near limit.
    private func barColor(for provider: AIProvider, percent: Double) -> Color {
        switch percent {
        case 90...: return Theme.danger
        case 75..<90: return Theme.warning
        default: return Theme.providerColor(provider)
        }
    }
    #endif

    private func accessibilityMetricValue(_ metric: UsageMetric) -> String {
        var value = "\(metric.displayPercent) percent used"
        if let reset = Formatting.resetDescription(to: metric.resetsAt) {
            value += ", resets \(reset)"
        }
        return value
    }

    @ViewBuilder
    private func projectionLine(_ proj: UsageProjection) -> some View {
        switch proj.status {
        case .exhausts(let ttl, _):
            Label("At this pace: hits limit in ~\(Formatting.duration(ttl))",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption2).foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
        case .resetsFirst, .gathering, .notRising:
            EmptyView()
        }
    }

    #if APPSTORE
    private func localAccountCard(_ account: AccountUsage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                BreathingDot(color: Theme.providerColor(.claude), size: 7, active: true)
                SectionLabel(text: "Claude")
                Spacer()
            }
            if let session = account.session {
                localMetricRow("Session", provider: .claude, metric: session)
            }
            if let weekly = account.weekly {
                localMetricRow("Weekly", provider: .claude, metric: weekly)
            }
        }
        .padding(11)
        .background(Color(nsColor: .quaternarySystemFill),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func localChatGPTCard(_ chatGPT: ProviderUsage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                BreathingDot(color: Theme.providerColor(.chatgpt), size: 7, active: true)
                SectionLabel(text: "ChatGPT")
                if let plan = chatGPT.planLabel {
                    Text(plan).font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
                }
                Spacer()
            }
            ForEach(chatGPT.metrics) { item in
                localMetricRow(item.label, provider: .chatgpt, metric: item.metric)
            }
        }
        .padding(11)
        .background(Color(nsColor: .quaternarySystemFill),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func localMetricRow(_ title: String, provider: AIProvider, metric: UsageMetric) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let reset = Formatting.resetDescription(to: metric.resetsAt) {
                    Text("resets \(reset)").font(.caption2).foregroundStyle(.tertiary)
                }
                Text("\(metric.displayPercent)%")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Theme.numeralColor(metric.percent))
            }
            UsageBar(percent: metric.percent, color: Theme.providerColor(provider), height: 5)
        }
    }
    #endif

    // MARK: - Local Token Summary (Claude Code + Codex)

    private var claudeCodeCard: some View {
        let cc = model.snapshot.claudeCode
        let codex = model.snapshot.codexLocal
        let combinedToday = cc.today.totalTokens + (codex?.today.totalTokens ?? 0)
        let combinedSessions = cc.sessionCount + (codex?.sessionCount ?? 0)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel(text: codex?.hasData == true ? "Local Usage · Today" : "Claude Code · Today")
                Spacer()
                #if APPSTORE
                statusIncidentRow
                #endif
                Text(Formatting.tokens(combinedToday))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }
            if cc.recordCount == 0 && (codex?.hasData != true) {
                emptyState
            } else {
                if let codex, codex.hasData {
                    Text("Claude \(Formatting.tokens(cc.today.totalTokens)) · Codex \(Formatting.tokens(codex.today.totalTokens))")
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                } else {
                    let todayModels = DashboardMetrics.todayModelUsage(cc.dailyByModel)
                    if !todayModels.isEmpty {
                        Text(todayModels.prefix(3)
                            .map { "\($0.family.displayName) \(Formatting.tokens($0.usage.totalTokens))" }
                            .joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("\(combinedSessions) \(combinedSessions == 1 ? "session" : "sessions") · all-time \(Formatting.tokens(cc.total.totalTokens + (codex?.total.totalTokens ?? 0)))")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(11)
        .background(
            Color(nsColor: .quaternarySystemFill),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.hasCompletedFirstRefresh {
            Text("Scanning session logs…")
                .font(.caption2).foregroundStyle(.secondary)
        } else {
            #if APPSTORE
            if !folderGranted {
                VStack(alignment: .leading, spacing: 6) {
                    Text("UsageMeter reads Claude Code's local session logs — token counts only, never your messages.")
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Task {
                            await model.grantClaudeFolderAccess()
                            folderGranted = ClaudeFolderAccess.isGranted
                        }
                    } label: {
                        Label("Grant Access to ~/.claude…", systemImage: "folder.badge.plus")
                    }
                    if model.lastGrantDeclinedAt != nil {
                        Text("No rush — you can grant access anytime in Settings › Data.")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            } else {
                noUsageYet
            }
            #else
            noUsageYet
            #endif
        }
    }

    private var noUsageYet: some View {
        Text("No Claude Code usage yet — appears automatically as you code.")
            .font(.caption2).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func blockHeroCard(_ block: UsageBlock) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                SectionLabel(text: "Current 5-hour block")
                Spacer()
                Text(Formatting.tokens(block.totalTokens))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            TimelineView(.periodic(from: .now, by: 60)) { context in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Formatting.countdown(to: block.end, now: context.date) ?? "0m")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("until reset (\(Formatting.clockTime(block.end)))")
                            .font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                    }
                    UsageBar(
                        percent: GaugeGeometry.blockFraction(start: block.start, end: block.end, now: context.date) * 100,
                        color: Theme.data,
                        height: 6,
                        showsThresholdTicks: false)
                }
            }
        }
        .padding(11)
        .background(
            Color(nsColor: .quaternarySystemFill),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.75)
        )
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let update = model.availableUpdate {
                Link(destination: update.url) {
                    Label("Update available — v\(update.version)", systemImage: "arrow.down.circle")
                        .font(.caption)
                }
                .foregroundStyle(Theme.accent)
            }
            HStack(spacing: 8) {
                Button { openDashboard() } label: {
                    Label("Dashboard", systemImage: "chart.bar.xaxis")
                }
                .keyboardShortcut("d", modifiers: .command)
                Spacer()
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let latest = [
                        model.snapshot.account?.fetchedAt,
                        model.snapshot.chatGPT?.fetchedAt,
                        model.snapshot.antigravity?.fetchedAt,
                        model.snapshot.lastUpdated
                    ].compactMap { $0 }.max()
                    if let stamp = latest {
                        Text("Updated \(Formatting.relativeUpdated(stamp, now: context.date))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    } else {
                        Text("Waiting for update…")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut("q", modifiers: .command)
            }
            .font(.callout)
        }
    }

    // MARK: - Helpers

    private func iconButton(_ name: String, help: String, _ action: @escaping () -> Void) -> some View {
        HoverIconButton(name: name, help: help, action: action)
    }

    private func openDashboard() {
        openWindow(id: AppWindowID.dashboard)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func openSettingsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
        dismiss()
    }
}

private struct HoverIconButton: View {
    let name: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
