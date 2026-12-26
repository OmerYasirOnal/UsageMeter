import SwiftUI
import AppKit
import UsageMeterKit

/// The popover shown when the menu-bar item is clicked.
///
/// Built for a 2-second glance: the limit closest to full as a gauge, the
/// chosen ones as cards, then today's tokens. The rest is in the dashboard.
struct MenuBarContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @State private var isOnScreen = false

    // No ScrollView around this: on macOS 27 one without a fixed height collapses to
    // nothing in a menu-bar window, which left the popover empty.
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if DemoData.isEnabled { SampleDataBanner() }
            ProviderNoticeView()
            statusIncidentRow

            if !liveUsages.isEmpty {
                LimitFocusView(usages: liveUsages, chosen: model.settings.popoverLimits, paceWarnings: paceWarnings) {
                    model.snapshot.windowSpend(for: $0, now: $1)
                }
            }
            // With no usage at all, the Today row already asks for the folders.
            ForEach(model.limitProviders.filter {
                !isLive($0) && (!model.snapshot.ledger.isEmpty || model.state(of: $0) != .needsFolderAccess)
            }) { setupRow($0) }

            // When there is no Claude account session metric, show the local
            // 5-hour block countdown so the popover still answers "when does my window reset".
            if model.isVisible(.claude), model.snapshot.account?.session == nil,
               let block = model.snapshot.claudeCode.activeBlock {
                blockRow(block)
            }

            Divider()
            todayRow
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        .tint(Theme.accent)
        .background(shortcuts)
        // Refresh every minute while the popover is on screen, and only then: the view
        // stays alive after it closes. The automatic refresh covers the rest.
        .onWindowVisibility { isOnScreen = $0 }
        .task(id: isOnScreen) {
            guard isOnScreen else { return }
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(AppSettings.minimumIntervalSeconds))
            }
        }
    }

    /// Work without opening the gear menu.
    private var shortcuts: some View {
        Group {
            Button("") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("") { openSettingsWindow() }.keyboardShortcut(",", modifiers: .command)
            Button("") { Task { await model.refreshNow() } }.keyboardShortcut("r", modifiers: .command)
            Button("") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: - Claude status

    @ViewBuilder
    private var statusIncidentRow: some View {
        if model.isVisible(.claude), statusIndicator != .none, statusIndicator != .unknown {
            HStack(spacing: 5) {
                Circle().fill(statusIndicator.color).frame(width: 6, height: 6)
                Text("Claude service: \(model.snapshot.status?.description ?? statusIndicator.shortLabel)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var statusIndicator: StatusIndicator {
        model.snapshot.status?.indicator ?? .unknown
    }

    // MARK: - Limits

    private var liveUsages: [ProviderUsage] {
        model.limitProviders.compactMap { model.snapshot.limits(for: $0) }
    }

    private func isLive(_ provider: AIProvider) -> Bool {
        model.snapshot.limits(for: provider) != nil
    }

    private func setupRow(_ provider: AIProvider) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(provider.displayName).font(.callout.weight(.medium))
            ProviderSetupView(provider: provider)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Every limit counts here, also one that has no line of its own.
    private func paceWarnings(_ usage: ProviderUsage, now: Date) -> [String] {
        usage.metrics.compactMap { item in
            guard case .exhausts(let timeToLimit, _) = model.projection(for: item.id, item.metric, now: now).status else { return nil }
            return "\(item.label): at this pace full in about \(Formatting.duration(timeToLimit))"
        }
    }

    // MARK: - Today

    @ViewBuilder
    private var todayRow: some View {
        if model.snapshot.ledger.isEmpty {
            emptyState
        } else {
            let entries = model.snapshot.ledger.within(DayWindow(count: 1)).filter { model.isVisible($0.provider) }
            HStack {
                Text("Today")
                Spacer()
                Text("\(Formatting.tokens(UsageTotals(entries).usage.totalTokens)) tokens").monospacedDigit()
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.hasCompletedFirstRefresh {
            Text("Scanning session logs…")
                .font(.caption2).foregroundStyle(.secondary)
        } else {
            #if APPSTORE
            if !model.ungrantedProviders.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("UsageMeter reads the session logs of Claude Code and Codex: token counts only, never your messages. Choose the ones you use.")
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    GrantButtons()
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

    private func blockRow(_ block: UsageBlock) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Claude Code").font(.callout.weight(.medium))
                    Spacer()
                    Text(Formatting.countdown(to: block.end, now: context.date) ?? "0m")
                        .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                UsageBar(percent: GaugeGeometry.blockFraction(start: block.start, end: block.end, now: context.date) * 100,
                         color: Theme.data, height: 6, showsThresholdTicks: false)
                HStack {
                    Text("5-hour window, resets at \(Formatting.clockTime(block.end))")
                    Spacer()
                    Text("\(Formatting.tokens(block.totalTokens)) tokens")
                }
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Button { openDashboard() } label: {
                Label("Dashboard", systemImage: "chart.bar.xaxis")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("d", modifiers: .command)
            Spacer()
            #if !APPSTORE
            if let update = model.availableUpdate {
                Link("Update to v\(update.version)", destination: update.url)
                    .font(.caption).foregroundStyle(Theme.accent)
            }
            #endif
            if model.isRefreshing { ProgressView().controlSize(.small) }
            Menu {
                Button("Settings…") { openSettingsWindow() }
                Button("Refresh Now") { Task { await model.refreshNow() } }
                Divider()
                if let stamp = model.snapshot.lastUpdated {
                    Text("Updated \(Formatting.relativeUpdated(stamp))")
                }
                Button("Quit UsageMeter") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").font(.system(size: 13, weight: .medium))
            }
            .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(.secondary)
            .help("Settings, refresh and quit")
            .accessibilityLabel("Settings, refresh and quit")
        }
    }

    // MARK: - Helpers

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

    static func text(_ date: Date?, now: Date) -> String? {
        guard let date, now.timeIntervalSince(date) > 10 * 60 else { return nil }
        return "as of \(Formatting.relativeUpdated(date, now: now))"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let text = Self.text(date, now: context.date) {
                Text(text)
                    .font(.caption2).foregroundStyle(.secondary)
                    .help("The provider reports limits only while you use it.")
            }
        }
    }
}
