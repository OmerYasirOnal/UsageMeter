import SwiftUI
import AppKit
import UsageMeterKit

/// The popover shown when the menu-bar item is clicked.
///
/// Built for a 2-second glance: one card per visible provider (limits, reset
/// countdowns, burn-rate warnings), then where today's tokens went.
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

                    limitBanner
                    ProviderNoticeView()
                    headroomBanner
                    usageCard
                    ForEach(model.visibleProviders.filter(hasCard)) { providerCard($0) }

                    // When there is no Claude account session metric, show the local
                    // 5-hour block countdown so the popover still answers "when does my window reset".
                    if model.isVisible(.claude), model.snapshot.account?.session == nil,
                       let block = model.snapshot.claudeCode.activeBlock {
                        blockHeroCard(block)
                    }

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
        .task { await model.followLive() }
        .onAppear { folderGranted = ClaudeFolderAccess.isGranted }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: model.gaugeImage(pointSize: 18))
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

    // MARK: - Provider cards

    /// The store build reads limits only when a status line already saves them, so
    /// a missing Claude reading there isn't something the user can fix.
    private func hasCard(_ provider: AIProvider) -> Bool {
        #if APPSTORE
        if case .live = model.state(of: provider) { return true }
        return provider != .claude
        #else
        return true
        #endif
    }

    @ViewBuilder
    private var limitBanner: some View {
        let limits = model.visibleProviders.compactMap { provider in
            model.snapshot.limits(for: provider)?.bindingMetric.map { (provider, $0) }
        }
        if let (provider, top) = limits.max(by: { $0.1.metric.percent < $1.1.metric.percent }), top.metric.percent >= 75 {
            let reset = Formatting.resetDescription(to: top.metric.resetsAt).map { ", resets \($0)" } ?? ""
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(top.metric.percent >= 90 ? Theme.danger : Theme.warning)
                Text("\(provider.displayName) \(top.label.lowercased()) at \(top.metric.displayPercent)%\(reset)")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(Theme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var headroomBanner: some View {
        if let best = model.mostHeadroom {
            HStack(spacing: 7) {
                Circle().fill(Theme.providerColor(best.provider)).frame(width: 6, height: 6)
                Text("Most headroom: \(best.provider.displayName), \(max(0, 100 - Int(best.percent.rounded())))% left")
                    .font(.caption.weight(.medium))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.providerColor(best.provider).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private func providerCard(_ provider: AIProvider) -> some View {
        let state = model.state(of: provider)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(Theme.providerColor(provider)).frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                SectionLabel(text: provider.displayName)
                if case .live(let usage) = state {
                    if let plan = usage.planLabel, !plan.isEmpty {
                        Text(plan).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if provider == .claude { statusIncidentRow }
                if case .live(let usage) = state { ReadingAge(date: usage.fetchedAt) }
            }
            if case .live(let usage) = state {
                let metrics = shownMetrics(usage)
                ForEach(Array(metrics.enumerated()), id: \.element.id) { index, item in
                    metricRow(item, provider: provider, isPrimary: index == 0)
                }
            } else {
                ProviderSetupView(provider: provider)
            }
        }
        .popoverCard()
    }

    /// AGY also reports buckets for models the user never touches.
    private func shownMetrics(_ usage: ProviderUsage) -> [ProviderLimitMetric] {
        guard usage.provider == .antigravity else { return usage.metrics }
        let used = usage.metrics.filter { $0.id.contains("gemini") || $0.metric.percent > 0 }
        return used.isEmpty ? usage.metrics : used
    }

    private func metricRow(_ item: ProviderLimitMetric, provider: AIProvider, isPrimary: Bool) -> some View {
        let metric = item.metric
        return TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: isPrimary ? 5 : 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if isPrimary {
                        Text("\(metric.displayPercent)%")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Theme.numeralColor(metric.percent))
                            .contentTransition(reduceMotion ? .identity : .numericText())
                            .animation(reduceMotion ? nil : .snappy, value: metric.displayPercent)
                    }
                    Text(item.label).font(.caption.weight(isPrimary ? .medium : .regular)).foregroundStyle(.secondary)
                    Spacer()
                    if let reset = Formatting.resetDescription(to: metric.resetsAt, now: context.date) {
                        Text("resets \(reset)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if !isPrimary {
                        Text("\(metric.displayPercent)%")
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.numeralColor(metric.percent))
                    }
                }
                UsageBar(percent: metric.percent, color: Theme.limitColor(provider, metric.percent),
                         height: isPrimary ? 6 : 4.5)
                if case .exhausts(let timeToLimit, _) = model.projection(for: item.id, metric, now: context.date).status {
                    Label("At this pace you reach it in about \(Formatting.duration(timeToLimit))",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2).foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(provider.displayName) \(item.label)")
        .accessibilityValue("\(metric.displayPercent) percent used"
            + (Formatting.resetDescription(to: metric.resetsAt).map { ", resets \($0)" } ?? ""))
    }

    // MARK: - Where the tokens go

    /// What is running now, then today's projects.
    private var usageCard: some View {
        let today = DayWindow(count: 1)
        let entries = model.snapshot.ledger.within(today).filter { model.isVisible($0.provider) }
        let projects = entries.grouped(by: .project)
        let total = UsageTotals(entries).usage.totalTokens
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                SectionLabel(text: "Today")
                Spacer()
                #if APPSTORE
                statusIncidentRow
                #endif
                Text(Formatting.tokens(total)).font(.callout.weight(.semibold)).monospacedDigit()
            }
            if model.snapshot.ledger.isEmpty {
                emptyState
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let active = LiveUsage.active(model.live, now: context.date)
                    if !active.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "bolt.fill").foregroundStyle(Theme.ok)
                            Text(active.prefix(2).map(\.item.name).joined(separator: ", ") + (active.count > 2 ? " +\(active.count - 2)" : ""))
                                .lineLimit(1)
                            Spacer()
                            Text("\(Formatting.tokens(LiveUsage.rate(model.live, now: context.date)))/min").monospacedDigit()
                        }
                        .font(.caption.weight(.medium))
                        .accessibilityElement(children: .combine)
                    }
                }
                ForEach(projects.prefix(4)) { group in
                    let tokens = group.totals.usage.totalTokens
                    VStack(spacing: 3) {
                        HStack {
                            Text(group.item.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(Formatting.tokens(tokens)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        UsageBar(percent: Double(tokens) / Double(max(1, projects[0].totals.usage.totalTokens)) * 100,
                                 color: Theme.data, height: 4, showsThresholdTicks: false)
                            .accessibilityHidden(true)
                    }
                }
                if projects.isEmpty {
                    Text("Nothing used yet today.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(entries.grouped(by: .model).prefix(3).map { "\($0.item.name) \(Formatting.tokens($0.totals.usage.totalTokens))" }
                        .joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .popoverCard()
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
                    Text("UsageMeter reads Claude Code's local session logs: token counts only, never your messages.")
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
                        Text("You can grant access anytime in Settings › Data.")
                            .font(.caption2).foregroundStyle(.secondary)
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
        Text("No local usage yet. It appears here as you use Claude Code\(model.isVisible(.chatgpt) ? " or Codex" : "").")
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
        .popoverCard()
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let update = model.availableUpdate {
                Link(destination: update.url) {
                    Label("Update available: v\(update.version)", systemImage: "arrow.down.circle")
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
                    if let stamp = model.snapshot.lastUpdated {
                        Text("Updated \(Formatting.relativeUpdated(stamp, now: context.date))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Waiting for update…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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

/// Says how old a reading is once it is old enough to matter.
struct ReadingAge: View {
    let date: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let date, context.date.timeIntervalSince(date) > 10 * 60 {
                Text("as of \(Formatting.relativeUpdated(date, now: context.date))")
                    .font(.caption2).foregroundStyle(.secondary)
                    .help("The provider reports limits only while you use it.")
            }
        }
    }
}

private extension View {
    func popoverCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .quaternarySystemFill), in: shape)
            .overlay(shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.75))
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
