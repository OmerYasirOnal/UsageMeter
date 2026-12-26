import SwiftUI
import AppKit
import UniformTypeIdentifiers
import UsageMeterKit

/// Which day, which project, which model, how much: the window around the
/// sections, with the filters they share.
struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @State var state = DashboardState()
    @State private var isOnScreen = false

    private var historyProviders: [AIProvider] { AIProvider.withHistory.filter(model.isVisible) }

    var body: some View {
        // Leaves a provider filter behind when that provider is hidden.
        let ledger = state.ledger(model.snapshot.ledger, visible: historyProviders)
        HStack(spacing: 0) {
            sidebar.frame(width: 190).background(.bar)
            Divider()
            VStack(spacing: 0) {
                topBar(ledger)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if DemoData.isEnabled { SampleDataBanner() }
                        content(ledger)
                        Text("UsageMeter keeps only token counts, model names, project names, and timestamps, never your messages. Your usage data stays on this Mac.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .frame(maxWidth: 1180, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: 1040, minHeight: 680)
        .tint(Theme.accent)
        .managesActivationPolicy()
        .onChange(of: historyProviders) { _, visible in
            if let provider = state.provider, !visible.contains(provider) { state.provider = nil }
        }
        .task { await model.refresh() }
        // Following the logs costs a walk through all of them every few seconds, so only
        // while this window shows: the view can stay alive after it closes.
        .onWindowVisibility { isOnScreen = $0 }
        .task(id: isOnScreen) { if isOnScreen { await model.followLive() } }
        .task { await model.refreshConfigAudit() }
    }

    @ViewBuilder
    private func content(_ ledger: LedgerView) -> some View {
        switch state.section {
        case .usage, .heatmap, .compare:
            if ledger.current.isEmpty {
                emptyState
            } else {
                switch state.section {
                case .heatmap: HeatmapSection(ledger: ledger, state: state)
                case .compare: CompareSection(ledger: ledger, state: state)
                default: UsageSection(ledger: ledger, state: state, visible: historyProviders)
                }
                partialCodexNote
            }
        case .live: LiveSection(colors: ledger.colors, state: state)
        case .insights: InsightsSection(state: state, visible: historyProviders)
        case .limits: LimitsSection()
        case .setup: SetupSection()
        case .team: TeamCard()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(nsImage: model.gaugeImage(pointSize: 22)).renderingMode(.original).accessibilityHidden(true)
                Text("UsageMeter").font(.headline)
            }
            .padding(.horizontal, 14).padding(.top, 16)

            VStack(spacing: 3) {
                ForEach(sections) { item in
                    let selected = state.section == item
                    Button { state.section = item } label: {
                        HStack(spacing: 9) {
                            Image(systemName: item.icon).frame(width: 18).foregroundStyle(selected ? Theme.accent : .secondary)
                            Text(item.rawValue).font(.callout.weight(selected ? .semibold : .regular))
                            Spacer()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(selected ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Menu {
                    ExtraSectionToggles()
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "ellipsis").frame(width: 18)
                        Text("More")
                        Spacer()
                    }
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .help("Choose which sections are listed here")
            }
            .padding(.horizontal, 10)

            Spacer()
            // A folder that isn't open yet has no limit to report.
            let limited = model.limitProviders.filter { model.state(of: $0) != .needsFolderAccess }
            if !limited.isEmpty {
                Divider().padding(.horizontal, 12)
                Button { state.section = .limits } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Highest limit")
                        ForEach(limited) { limitRow($0) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14).padding(.bottom, 16)
            }
        }
    }

    /// An extra section stays listed while it is open: links lead there too.
    private var sections: [DashboardSection] {
        DashboardSection.available.filter {
            !$0.isExtra || model.settings.extraSections.contains($0) || state.section == $0
        }
    }

    private func limitRow(_ provider: AIProvider) -> some View {
        let percent = model.snapshot.limits(for: provider)?.bindingMetric?.metric.percent
        return VStack(spacing: 3) {
            HStack {
                Text(provider.displayName).foregroundStyle(.secondary)
                Spacer()
                Text(percent.map { Formatting.percent(max(0, $0)) } ?? "No data")
                    .fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.numeralColor(percent ?? 0))
            }
            .font(.caption)
            UsageBar(percent: percent ?? 0, color: Theme.limitColor(provider, percent ?? 0), height: 4)
        }
    }

    // MARK: - Top bar

    private func topBar(_ ledger: LedgerView) -> some View {
        HStack(spacing: 12) {
            Text(state.section.rawValue).font(.title3.bold()).lineLimit(1).fixedSize()
            Spacer()
            if state.section.usesFilters {
                if historyProviders.count > 1 {
                    Picker("Provider", selection: $state.provider) {
                        Text("All").tag(AIProvider?.none)
                        ForEach(historyProviders) { Text($0.displayName).tag(AIProvider?.some($0)) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Picker("Measure", selection: $state.measure) {
                    ForEach(UsageMeasure.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize().help(state.measure.help)
                Picker("Period", selection: $state.range) {
                    ForEach(DashboardRange.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Menu {
                Button("Usage as CSV…", systemImage: "tablecells") { exportCSV(ledger) }
                Button("Summary as Image…", systemImage: "photo") { exportImage(ledger) }
                if model.settings.extraSections.contains(.team) || state.section == .team {
                    Button("Team Summary (.umteam)…", systemImage: "person.2") { exportTeamSummary() }
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton).fixedSize().help("Export")
            Button { Task { await model.refreshNow() } } label: {
                Label("Refresh now", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless).disabled(model.isRefreshing).help("Refresh now")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: - States

    @ViewBuilder
    private var emptyState: some View {
        if !model.hasCompletedFirstRefresh {
            VStack(spacing: 12) {
                ProgressView()
                Text("Reading the session logs on this Mac…").font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 220).card()
        } else {
            EmptyCard(icon: "chart.bar.xaxis", title: "Nothing logged in this period",
                      text: "Usage appears here as you work with Claude Code\(model.isVisible(.chatgpt) ? " or Codex" : "").")
            #if APPSTORE
            ForEach(model.ungrantedProviders) { ProviderSetupView(provider: $0).card() }
            #endif
        }
    }

    /// Codex compresses older sessions; their tokens can't be read.
    @ViewBuilder
    private var partialCodexNote: some View {
        if state.provider != .claude, let count = model.snapshot.codexLocal?.unreadableSessionCount, count > 0 {
            Label("Codex has compressed \(count) older \(count == 1 ? "session" : "sessions"), which UsageMeter can't read. ChatGPT totals cover the rest.",
                  systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Export

    private var fileStem: String {
        "usagemeter-\(state.provider?.rawValue ?? "all")-\(state.range.label.lowercased())"
    }

    private func exportCSV(_ ledger: LedgerView) {
        save(data: Data(ledger.current.csv().utf8), suggestedName: "\(fileStem).csv", type: .commaSeparatedText)
    }

    /// Stats-only file for a team lead (no projects, no content; see TeamSummary).
    private func exportTeamSummary() {
        let summary = TeamSummary.make(from: model.snapshot.claudeCode, member: NSFullUserName(), now: Date())
        save(data: summary.encode(), suggestedName: "usage-summary.\(TeamSummary.fileExtension)",
             type: UTType(filenameExtension: TeamSummary.fileExtension) ?? .json)
    }

    /// Compact card rendered to PNG for sharing. No project names.
    private func shareableCard(_ ledger: LedgerView) -> some View {
        let entries = ledger.current
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(nsImage: model.gaugeImage(pointSize: 24))
                Text("UsageMeter").font(.title2.bold())
                Spacer()
                Text([state.provider?.displayName, state.range.proseLabel].compactMap { $0 }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 28) {
                shareStat("Tokens", Formatting.tokens(UsageTotals(entries).usage.totalTokens))
                shareStat("Active days", "\(Set(entries.map(\.day)).count)")
                shareStat("Projects", "\(Set(entries.map(\.project)).count)")
                if let top = entries.grouped(by: .model).first { shareStat("Most used model", top.item.name) }
            }
        }
        .padding(28)
        .frame(width: 560, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func shareStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func exportImage(_ ledger: LedgerView) {
        let renderer = ImageRenderer(content: shareableCard(ledger))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            present(error: "The image couldn't be created.")
            return
        }
        save(data: png, suggestedName: "\(fileStem).png", type: .png)
    }

    private func save(data: Data, suggestedName: String, type: UTType) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            present(error: error.localizedDescription)
        }
    }

    private func present(error message: String) {
        let alert = NSAlert()
        alert.messageText = "Export failed"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}

/// One switch per section that is off by default; used by the sidebar and Settings.
struct ExtraSectionToggles: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ForEach(DashboardSection.extras) { section in
            Toggle(isOn: Binding(
                get: { model.settings.extraSections.contains(section) },
                set: { if $0 { model.settings.extraSections.insert(section) } else { model.settings.extraSections.remove(section) } }
            )) { Label(section.rawValue, systemImage: section.icon) }
        }
    }
}
