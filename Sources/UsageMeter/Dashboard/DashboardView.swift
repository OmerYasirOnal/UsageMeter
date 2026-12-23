import SwiftUI
import AppKit
import Charts
import UniformTypeIdentifiers
import UsageMeterKit

private enum DashboardSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case models = "Models"
    case projects = "Projects & Activity"
    case context = "Context & Setup"
    case share = "Share Studio"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .models:   return "cpu"
        case .projects: return "folder"
        case .context:  return "wrench.and.screwdriver"
        case .share:    return "square.and.arrow.up.on.square"
        }
    }
}

private enum ProviderScope: String, CaseIterable, Identifiable {
    case all = "All"
    case claude = "Claude"
    case chatgpt = "ChatGPT"
    case antigravity = "AGY"

    var id: String { rawValue }

    var provider: AIProvider? {
        switch self {
        case .all: return nil
        case .claude: return .claude
        case .chatgpt: return .chatgpt
        case .antigravity: return .antigravity
        }
    }

    static var availableCases: [ProviderScope] {
        #if APPSTORE
        [.claude]
        #else
        allCases
        #endif
    }
}

private enum ModelSortOrder: String, CaseIterable, Identifiable {
    case tokens = "Total tokens"
    case output = "Output"
    case cacheHit = "Cache hit %"
    case responses = "Responses"

    var id: String { rawValue }
}

/// Cached derived analytics so hover interactions never trigger re-aggregation.
private struct DashboardDerived {
    var allPoints: [DailyPoint] = []
    var filteredPoints: [DailyPoint] = []
    var insights: UsageInsights = DashboardMetrics.insights([])
    var forecast: DayEndForecast?
    var advisorInsights: [OptimizationInsight] = []
    var exactModels: [ExactModelUsage] = []
    var tokenComposition: TokenUsage = .zero
    var totalSessions: Int = 0
    var totalResponses: Int = 0
    var projectModelBreakdown: [ProjectBreakdown] = []

    static func build(
        snapshot: EngineSnapshot,
        scope: ProviderScope,
        range: DashboardRange,
        now: Date = Date()
    ) -> DashboardDerived {
        let claude = snapshot.claudeCode
        let codex = snapshot.codexLocal

        // Merge daily points according to provider scope.
        let byDay: [DailyUsage]
        let tokenComp: TokenUsage
        let sessions: Int
        let responses: Int
        let exact: [ExactModelUsage]

        switch scope {
        case .all:
            byDay = mergeDaily(claude.byDay, codex?.byDay ?? [])
            tokenComp = claude.total + (codex?.total ?? .zero)
            sessions = claude.sessionCount + (codex?.sessionCount ?? 0)
            responses = claude.recordCount + (codex?.recordCount ?? 0)
            exact = (claude.byExactModel + (codex?.byExactModel ?? []))
                .sorted { $0.usage.totalTokens > $1.usage.totalTokens }
        case .claude:
            byDay = claude.byDay
            tokenComp = claude.total
            sessions = claude.sessionCount
            responses = claude.recordCount
            exact = claude.byExactModel
        case .chatgpt:
            byDay = codex?.byDay ?? []
            tokenComp = codex?.total ?? .zero
            sessions = codex?.sessionCount ?? 0
            responses = codex?.recordCount ?? 0
            exact = codex?.byExactModel ?? []
        case .antigravity:
            byDay = []
            tokenComp = .zero
            sessions = 0
            responses = 0
            exact = []
        }

        let syntheticStats = ClaudeCodeStats(byDay: byDay)
        let all = DashboardMetrics.dailyPoints(from: syntheticStats)
        let filtered = DashboardMetrics.filtered(all, range: range)
        let insights = DashboardMetrics.insights(filtered)
        let forecast: DayEndForecast? = (scope == .all || scope == .claude)
            ? DayEndForecast.compute(
                tokensToday: claude.today.totalTokens,
                costToday: claude.todayEstimatedCost,
                now: now,
                calendar: .current,
                profile: claude.intradayProfile)
            : nil
        let advisor = OptimizationAdvisor.analyze(snapshot: snapshot, now: now)
        let breakdown = DashboardMetrics.projectModelBreakdown(claude.byProjectModel)

        return DashboardDerived(
            allPoints: all,
            filteredPoints: filtered,
            insights: insights,
            forecast: forecast,
            advisorInsights: advisor,
            exactModels: exact,
            tokenComposition: tokenComp,
            totalSessions: sessions,
            totalResponses: responses,
            projectModelBreakdown: breakdown
        )
    }

    private static func mergeDaily(_ a: [DailyUsage], _ b: [DailyUsage]) -> [DailyUsage] {
        var map: [String: TokenUsage] = [:]
        for item in a { map[item.day, default: .zero] += item.usage }
        for item in b { map[item.day, default: .zero] += item.usage }
        return map
            .map { DailyUsage(day: $0.key, usage: $0.value, estimatedCost: nil) }
            .sorted { $0.day < $1.day }
    }
}

/// The redesigned, multi-provider analytics dashboard.
struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var section: DashboardSection = .overview
    @State private var scope: ProviderScope = ProviderScope.availableCases.first ?? .claude
    @State private var range: DashboardRange = .days30
    @State private var modelSort: ModelSortOrder = .tokens
    @State private var projectQuery = ""
    @State private var showAllProjects = false
    @State private var derived = DashboardDerived()
    @State private var hovered: DailyPoint?

    private var derivedRevision: String {
        let s = model.snapshot
        return [
            scope.rawValue,
            range.label,
            "\(s.claudeCode.recordCount)",
            "\(s.claudeCode.today.totalTokens)",
            "\(s.codexLocal?.recordCount ?? 0)",
            "\(s.account?.fetchedAt?.timeIntervalSince1970 ?? 0)",
            "\(s.chatGPT?.fetchedAt?.timeIntervalSince1970 ?? 0)",
            "\(s.antigravity?.fetchedAt?.timeIntervalSince1970 ?? 0)",
            "\(s.configAudit?.totalMCPCount ?? 0)-\(s.configAudit?.totalSkillCount ?? 0)"
        ].joined(separator: "|")
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 205)
                .background(.bar)

            Divider()

            VStack(spacing: 0) {
                topBar
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if DemoData.isEnabled { SampleDataBanner() }

                        switch section {
                        case .overview:
                            overviewContent
                        case .models:
                            modelsContent
                        case .projects:
                            projectsContent
                        case .context:
                            contextContent
                        case .share:
                            ShareStudioView(snapshot: model.snapshot)
                        }

                        footer
                    }
                    .padding(22)
                    .frame(maxWidth: 960, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: section)
                }
            }
        }
        .frame(minWidth: 960, minHeight: 660)
        .tint(Theme.accent)
        .managesActivationPolicy()
        .onAppear {
            derived = DashboardDerived.build(snapshot: model.snapshot, scope: scope, range: range)
        }
        .onChange(of: derivedRevision) { _, _ in
            derived = DashboardDerived.build(snapshot: model.snapshot, scope: scope, range: range)
        }
        .task {
            await model.refresh()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(nsImage: sidebarIcon).renderingMode(.original)
                VStack(alignment: .leading, spacing: 0) {
                    Text("UsageMeter").font(.headline)
                    Text("AI Analytics").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)

            VStack(spacing: 4) {
                ForEach(DashboardSection.allCases) { item in
                    let selected = (section == item)
                    Button {
                        section = item
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: item.icon)
                                .frame(width: 16)
                                .foregroundStyle(selected ? Theme.accent : .secondary)
                            Text(item.rawValue)
                                .font(.callout.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? .primary : .secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            selected ? Theme.accentSoft : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            #if !APPSTORE
            Divider().padding(.horizontal, 12)
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Live Limits")
                sidebarProviderRow(.claude, percent: model.snapshot.account?.session?.percent ?? model.snapshot.account?.weekly?.percent)
                sidebarProviderRow(.chatgpt, percent: model.snapshot.chatGPT?.metrics.first?.metric.percent)
                sidebarProviderRow(.antigravity, percent: model.snapshot.antigravity?.metrics.first?.metric.percent)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
            #endif
        }
    }

    private var sidebarIcon: NSImage {
        #if !APPSTORE
        MenuBarGaugeRenderer.render(segments: [
            .init(fraction: 0.72, color: NSColor(Theme.providerColor(.claude))),
            .init(fraction: 0.55, color: NSColor(Theme.providerColor(.chatgpt))),
            .init(fraction: 0.38, color: NSColor(Theme.providerColor(.antigravity)))
        ], pointSize: 22)
        #else
        MenuBarGaugeRenderer.render(fraction: 0.65, fillColor: NSColor(Theme.data), pointSize: 22)
        #endif
    }

    private func sidebarProviderRow(_ provider: AIProvider, percent: Double?) -> some View {
        Button {
            switch provider {
            case .claude: scope = .claude
            case .chatgpt: scope = .chatgpt
            case .antigravity: scope = .antigravity
            }
        } label: {
            HStack(spacing: 7) {
                BreathingDot(color: Theme.providerColor(provider), size: 7, active: percent != nil)
                Text(provider.displayName).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let percent {
                    Text("\(Int(max(0, percent).rounded()))%")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Theme.numeralColor(percent))
                } else {
                    Text("—").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Top Control Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Text(section.rawValue)
                .font(.title2.bold())

            Spacer()

            // Provider scope pills
            HStack(spacing: 4) {
                ForEach(ProviderScope.availableCases) { candidate in
                    let active = (scope == candidate)
                    Button {
                        scope = candidate
                    } label: {
                        HStack(spacing: 5) {
                            if let provider = candidate.provider {
                                Circle()
                                    .fill(Theme.providerColor(provider))
                                    .frame(width: 6, height: 6)
                            }
                            Text(candidate.rawValue)
                                .font(.caption.weight(active ? .semibold : .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            active ? Theme.accentSoft : Color.clear,
                            in: Capsule()
                        )
                        .foregroundStyle(active ? Theme.accent : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color(nsColor: .quaternarySystemFill), in: Capsule())

            Picker("", selection: $range) {
                ForEach(DashboardRange.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 170)

            Menu {
                Button { exportCSV() } label: { Label("Export CSV (Current View)", systemImage: "tablecells") }
                Button { exportImage() } label: { Label("Export Summary (PNG)", systemImage: "photo") }
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Export")

            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isRefreshing)
            .help("Refresh now")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: - Section 1: Overview

    @ViewBuilder
    private var overviewContent: some View {
        #if !APPSTORE
        if scope == .all {
            multiProviderHeroCard
        }
        #endif

        // Live limit cards scoped by provider
        if (scope == .all || scope == .claude),
           let account = model.snapshot.account, account.hasAnyMetric {
            accountCards(account)
        }
        if (scope == .all || scope == .chatgpt),
           let chatGPT = model.snapshot.chatGPT, chatGPT.hasAnyMetric {
            providerSection(chatGPT)
        }
        if (scope == .all || scope == .antigravity),
           let agy = model.snapshot.antigravity, agy.hasAnyMetric {
            providerSection(agy)
        }

        #if !APPSTORE
        connectProvidersStrip
        #endif

        // Optimization Insights
        if !derived.advisorInsights.isEmpty {
            smartInsightsCard(derived.advisorInsights)
        }

        // Token Composition + Usage History for selected provider
        if derived.tokenComposition.totalTokens > 0 {
            tokenCompositionCard(derived.tokenComposition)
            historyCard(derived.filteredPoints)
            if derived.insights.totalTokens > 0 {
                insightsRow(derived.insights)
            }
        } else if scope == .antigravity {
            agyAnalyticsNoteCard
        } else {
            emptyStateCard
        }
    }

    // MARK: - Section 2: Models (Exact version comparison)

    @ViewBuilder
    private var modelsContent: some View {
        if derived.exactModels.isEmpty {
            if scope == .antigravity {
                agyAnalyticsNoteCard
            } else {
                emptyStateCard
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Exact model versions (\(derived.exactModels.count))")
                            .font(.title3.bold())
                        Text("Version-level breakdown (e.g. Opus 4.5 vs 4.6, GPT-6.3 Astra vs GPT-6 Luna) with input, cache, and output split.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Sort", selection: $modelSort) {
                        ForEach(ModelSortOrder.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 150)
                }

                let sorted = sortedExactModels(derived.exactModels)
                let totalTokens = max(1, sorted.reduce(0) { $0 + $1.usage.totalTokens })
                let maxTokens = max(1, sorted.map(\.usage.totalTokens).max() ?? 1)

                VStack(spacing: 10) {
                    ForEach(sorted) { m in
                        exactModelRow(m, totalTokens: totalTokens, maxTokens: maxTokens)
                    }
                }
            }
            .card()

            if derived.tokenComposition.totalTokens > 0 {
                tokenCompositionCard(derived.tokenComposition)
            }
        }
    }

    private func sortedExactModels(_ models: [ExactModelUsage]) -> [ExactModelUsage] {
        switch modelSort {
        case .tokens:    return models.sorted { $0.usage.totalTokens > $1.usage.totalTokens }
        case .output:    return models.sorted { $0.usage.outputTokens > $1.usage.outputTokens }
        case .cacheHit:  return models.sorted { ($0.cacheHitPercent ?? -1) > ($1.cacheHitPercent ?? -1) }
        case .responses: return models.sorted { $0.recordCount > $1.recordCount }
        }
    }

    private func exactModelRow(_ m: ExactModelUsage, totalTokens: Int, maxTokens: Int) -> some View {
        let share = Double(m.usage.totalTokens) / Double(totalTokens) * 100
        let barFrac = Double(m.usage.totalTokens) / Double(maxTokens)
        let u = m.usage
        let mTotal = max(1, u.totalTokens)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Theme.providerColor(m.provider))
                    .frame(width: 8, height: 8)
                Text(m.displayName)
                    .font(.callout.weight(.semibold))
                Text(m.provider.displayName)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.providerColor(m.provider).opacity(0.14), in: Capsule())
                    .foregroundStyle(Theme.providerColor(m.provider))
                if !m.topProjects.isEmpty {
                    Text("· " + m.topProjects.prefix(2).joined(separator: ", "))
                        .font(.caption2).foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer()
                if let hit = m.cacheHitPercent {
                    Text("Cache \(Int(hit.rounded()))%")
                        .font(.caption2.weight(.medium)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((hit >= 80 ? Theme.ok : Theme.warning).opacity(0.14), in: Capsule())
                        .foregroundStyle(hit >= 80 ? Theme.ok : Theme.warning)
                }
                Text("\(m.recordCount) turns")
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                Text(Formatting.percent(share))
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
                Text(Formatting.tokens(u.totalTokens))
                    .font(.callout.weight(.bold)).monospacedDigit()
                    .frame(width: 72, alignment: .trailing)
            }

            // Proportional stacked token-composition bar scaled relative to top model
            GeometryReader { geo in
                let barWidth = max(6, geo.size.width * CGFloat(barFrac))
                let parts: [(Int, Color)] = [
                    (u.cacheReadTokens, Theme.ok),
                    (u.cacheCreationTokens, Theme.accent),
                    (u.inputTokens, Theme.providerColor(.antigravity)),
                    (u.outputTokens, Theme.severe)
                ].filter { $0.0 > 0 }
                HStack(spacing: 1) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                        let w = max(2, barWidth * CGFloat(part.0) / CGFloat(mTotal))
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(part.1)
                            .frame(width: w)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 8)

            HStack(spacing: 14) {
                Text("Input \(Formatting.tokens(u.inputTokens))")
                Text("Cache W \(Formatting.tokens(u.cacheCreationTokens))")
                Text("Cache R \(Formatting.tokens(u.cacheReadTokens))")
                Text("Output \(Formatting.tokens(u.outputTokens))")
                Spacer()
                Text("Avg \(Formatting.tokens(m.averageTokensPerResponse))/turn")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .padding(11)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.55),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Section 3: Projects & Activity

    @ViewBuilder
    private var projectsContent: some View {
        if derived.allPoints.isEmpty && model.snapshot.claudeCode.recordCount == 0 {
            emptyStateCard
        } else {
            if !derived.allPoints.isEmpty {
                weekdayCard(derived.allPoints)
                activityCard(derived.allPoints)
            }

            if scope == .all || scope == .claude {
                summaryStatsCard
                if !model.snapshot.claudeCode.byProject.isEmpty {
                    byProjectCard
                }
                if !derived.projectModelBreakdown.isEmpty {
                    ProjectModelMixCard(breakdown: derived.projectModelBreakdown)
                }
            } else {
                summaryStatsCard
            }
        }
    }

    // MARK: - Section 4: Context & Setup (MCP & Skills)

    @ViewBuilder
    private var contextContent: some View {
        if let audit = model.snapshot.configAudit, audit.hasFindings {
            configAuditCard(audit)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 30)).foregroundStyle(Theme.ok)
                Text("No MCP or skill overhead detected")
                    .font(.headline)
                Text("UsageMeter scans local Claude, Codex, and AGY config files for MCP server names and skill counts (never secrets or env vars).")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 200)
            .card()
        }

        if !derived.advisorInsights.isEmpty {
            smartInsightsCard(derived.advisorInsights)
        }
    }

    #if !APPSTORE
    private var multiProviderHeroCard: some View {
        let claudePct = model.snapshot.account?.session?.percent ?? model.snapshot.account?.weekly?.percent
        let gptPct = model.snapshot.chatGPT?.metrics.first?.metric.percent
        let agyPct = model.snapshot.antigravity?.metrics.first?.metric.percent
        let activeList: [(AIProvider, Double)] = [
            claudePct.map { (.claude, $0) },
            gptPct.map { (.chatgpt, $0) },
            agyPct.map { (.antigravity, $0) }
        ].compactMap { $0 }
        let best = activeList.min(by: { $0.1 < $1.1 })

        return HStack(spacing: 22) {
            MultiProviderRingView(
                claudePercent: claudePct,
                chatGPTPercent: gptPct,
                agyPercent: agyPct,
                size: 112
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("AI Capacity Pulse")
                        .font(.title3.bold())
                    if let best {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.providerColor(best.0)).frame(width: 6, height: 6)
                            Text("Most headroom: \(best.0.displayName) (\(max(0, 100 - Int(best.1.rounded())))% free)")
                                .font(.caption2.weight(.semibold))
                        }
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.providerColor(best.0).opacity(0.14), in: Capsule())
                        .foregroundStyle(Theme.providerColor(best.0))
                    }
                    Spacer()
                    Button {
                        section = .share
                    } label: {
                        Label("Share Card", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 16) {
                    heroProviderStat(.claude, percent: claudePct, resetsAt: model.snapshot.account?.session?.resetsAt ?? model.snapshot.account?.weekly?.resetsAt)
                    heroProviderStat(.chatgpt, percent: gptPct, resetsAt: model.snapshot.chatGPT?.metrics.first?.metric.resetsAt)
                    heroProviderStat(.antigravity, percent: agyPct, resetsAt: model.snapshot.antigravity?.metrics.first?.metric.resetsAt)
                }
            }
        }
        .interactiveCard(accent: Theme.accent)
    }

    private func heroProviderStat(_ provider: AIProvider, percent: Double?, resetsAt: Date?) -> some View {
        Button {
            switch provider {
            case .claude: scope = .claude
            case .chatgpt: scope = .chatgpt
            case .antigravity: scope = .antigravity
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    BreathingDot(color: Theme.providerColor(provider), size: 6, active: percent != nil)
                    Text(provider.displayName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                if let percent {
                    Text("\(Int(max(0, percent).rounded()))%")
                        .font(.title3.weight(.bold)).monospacedDigit()
                        .foregroundStyle(Theme.numeralColor(percent))
                    if let reset = Formatting.resetDescription(to: resetsAt) {
                        Text("resets \(reset)").font(.caption2).foregroundStyle(.tertiary)
                    }
                } else {
                    Text("Not linked").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
    #endif

    // MARK: - Live Provider Limit Cards

    private func accountCards(_ account: AccountUsage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Theme.providerColor(.claude)).frame(width: 8, height: 8)
                SectionLabel(text: "Claude")
            }
            HStack(spacing: 14) {
                if let s = account.session { accountCard("Current Session", key: "Session", provider: .claude, s) }
                if let w = account.weekly { accountCard("Weekly Limit", key: "Weekly", provider: .claude, w) }
                if let o = account.weeklyOpus { accountCard("Weekly Opus", key: "Weekly Opus", provider: .claude, o) }
                if let f = account.weeklyFable { accountCard("Weekly Fable", key: "Weekly Fable", provider: .claude, f) }
                if let spend = account.spend, spend.usedAmount > 0 { spendCard(spend) }
            }
        }
    }

    private func providerSection(_ usage: ProviderUsage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Theme.providerColor(usage.provider)).frame(width: 8, height: 8)
                SectionLabel(text: usage.provider.displayName)
                if let plan = usage.planLabel {
                    Text(plan).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 14) {
                ForEach(usage.metrics) { item in
                    accountCard(item.label, key: item.id, provider: usage.provider, item.metric)
                }
            }
        }
    }

    private func accountCard(_ title: String, key: String, provider: AIProvider, _ metric: UsageMetric) -> some View {
        let color: Color = {
            if metric.percent >= 90 { return Theme.danger }
            if metric.percent >= 75 { return Theme.warning }
            return Theme.providerColor(provider)
        }()
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: 4) {
                        if let reset = Formatting.resetDescription(to: metric.resetsAt, now: context.date) {
                            Text("Resets \(reset)").font(.caption).foregroundStyle(.secondary)
                        }
                        dashProjection(model.projection(for: key, metric, now: context.date))
                    }
                }
            }
            Spacer(minLength: 4)
            AnimatedArcGauge(percent: metric.percent, color: color, size: 60, lineWidth: 6.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .interactiveCard(accent: color)
    }

    @ViewBuilder
    private func dashProjection(_ proj: UsageProjection) -> some View {
        let rate = proj.ratePerHour.map { "≈ \(String(format: "%.0f", $0))%/hr" }
        switch proj.status {
        case .exhausts(let ttl, _):
            projStack("exclamationmark.triangle.fill", Theme.warning,
                      "Hits limit in ~\(Formatting.duration(ttl))", rate)
        case .resetsFirst(let ttl):
            projStack("checkmark.circle", Theme.ok,
                      "Resets first (~\(Formatting.duration(ttl)) to limit)", rate)
        case .gathering:
            Text("Gathering pace…").font(.caption2).foregroundStyle(.tertiary)
        case .notRising:
            Text("Steady right now").font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private func projStack(_ icon: String, _ tint: Color, _ text: String, _ rate: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(text, systemImage: icon).foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            if let rate { Text(rate).foregroundStyle(.secondary) }
        }
        .font(.caption2)
    }

    private func spendCard(_ spend: SpendInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pay-as-you-go").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(Formatting.money(spend.usedAmount, currency: spend.currency))
                .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
            Text("real spend (this period)").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    #if !APPSTORE
    @ViewBuilder
    private var connectProvidersStrip: some View {
        let missingClaude = (scope == .all || scope == .claude) && model.snapshot.account?.hasAnyMetric != true
        let missingChatGPT = (scope == .all || scope == .chatgpt) && model.snapshot.chatGPT?.hasAnyMetric != true
        if missingClaude || missingChatGPT {
            HStack(spacing: 12) {
                Text("Connect accounts for live limits:")
                    .font(.caption).foregroundStyle(.secondary)
                if missingClaude {
                    Button {
                        openWindow(id: AppWindowID.accountLogin)
                        NSApp.activate(ignoringOtherApps: true)
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.providerColor(.claude)).frame(width: 7, height: 7)
                            Text("Sign in to Claude")
                        }
                    }
                    .controlSize(.small)
                }
                if missingChatGPT {
                    Button {
                        openWindow(id: AppWindowID.chatgptLogin)
                        NSApp.activate(ignoringOtherApps: true)
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.providerColor(.chatgpt)).frame(width: 7, height: 7)
                            Text("Sign in to ChatGPT")
                        }
                    }
                    .controlSize(.small)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(nsColor: .quaternarySystemFill),
                        in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
    }
    #endif

    // MARK: - Smart Optimization Insights

    private func smartInsightsCard(_ items: [OptimizationInsight]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Optimization Insights", systemImage: "sparkles")
                    .font(.title3.bold())
                Spacer()
                Text("Actionable recommendations from your data")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: insightIcon(item.severity))
                            .foregroundStyle(insightTint(item.severity))
                            .font(.callout)
                            .frame(width: 18)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.callout.weight(.semibold))
                            Text(item.detail)
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Text(item.tag)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(insightTint(item.severity).opacity(0.14), in: Capsule())
                            .foregroundStyle(insightTint(item.severity))
                    }
                    .padding(10)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.55),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .card()
    }

    private func insightIcon(_ severity: OptimizationInsight.Severity) -> String {
        switch severity {
        case .action: return "bolt.circle.fill"
        case .tip:    return "lightbulb.fill"
        case .good:   return "checkmark.seal.fill"
        }
    }

    private func insightTint(_ severity: OptimizationInsight.Severity) -> Color {
        switch severity {
        case .action: return Theme.warning
        case .tip:    return Theme.accent
        case .good:   return Theme.ok
        }
    }

    // MARK: - Token Composition

    private func tokenCompositionCard(_ u: TokenUsage) -> some View {
        let total = max(1, u.totalTokens)
        let cache5m = max(0, u.cacheCreationTokens - u.cacheCreation1hTokens)
        let segments: [(label: String, count: Int, color: Color, note: String)] = [
            ("Cache Read", u.cacheReadTokens, Theme.ok, "0.1× cost"),
            ("Cache Write (5m)", cache5m, Theme.accent, "1.25× cost"),
            ("Cache Write (1h)", u.cacheCreation1hTokens, Theme.warning, "2× cost"),
            ("Fresh Input", u.inputTokens, Theme.providerColor(.antigravity), "1× cost"),
            ("Output", u.outputTokens, Theme.severe, "5× cost")
        ].filter { $0.count > 0 }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Token composition · \(scope.rawValue)").font(.title3.bold())
                    Text("Breakdown of cache reads, cache writes, fresh input, and generated output")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(Formatting.tokens(u.totalTokens)).font(.headline.monospacedDigit())
            }

            AnimatedStackedBar(
                segments: segments.map { seg in
                    let pct = Double(seg.count) / Double(total) * 100
                    return AnimatedStackedBar.Segment(
                        id: seg.label,
                        label: seg.label,
                        value: Double(seg.count),
                        color: seg.color,
                        detail: "\(Formatting.tokens(seg.count)) · \(Formatting.percent(pct)) · \(seg.note)"
                    )
                },
                height: 13
            )

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 8) {
                ForEach(segments, id: \.label) { seg in
                    let pct = Double(seg.count) / Double(total) * 100
                    HStack(spacing: 8) {
                        Circle().fill(seg.color).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(seg.label).font(.caption.weight(.medium))
                            Text("\(Formatting.tokens(seg.count)) · \(Formatting.percent(pct)) · \(seg.note)")
                                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .card()
    }

    // MARK: - Usage History Chart

    private func historyCard(_ points: [DailyPoint]) -> some View {
        let barColor: Color = scope.provider.map { Theme.providerColor($0) } ?? Theme.data
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Usage history · \(scope.rawValue)").font(.title3.bold())
                    Text("Tokens per day (\(range.proseLabel))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if points.allSatisfy({ $0.tokens == 0 }) {
                Text("No local usage in this range yet.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                let trend = (range == .days7) ? [] : DashboardMetrics.movingAverage(points)
                let today = Calendar.current.startOfDay(for: Date())
                let projection = (range == .days7 || range == .days30)
                    ? derived.forecast.flatMap { f -> (date: Date, from: Int, to: Int)? in
                        guard let todayPoint = points.last, todayPoint.date == today,
                              f.projectedTokens > todayPoint.tokens else { return nil }
                        return (today, todayPoint.tokens, f.projectedTokens)
                    }
                    : nil

                Chart {
                    ForEach(points) { point in
                        BarMark(
                            x: .value("Day", point.date, unit: .day),
                            y: .value("Tokens", point.tokens)
                        )
                        .foregroundStyle(barColor.gradient)
                        .cornerRadius(3)
                    }
                    if let projection {
                        BarMark(
                            x: .value("Day", projection.date, unit: .day),
                            yStart: .value("Tokens", projection.from),
                            yEnd: .value("Projected", projection.to)
                        )
                        .foregroundStyle(barColor.opacity(0.18))
                        .cornerRadius(3)
                        RuleMark(y: .value("Projected", projection.to))
                            .foregroundStyle(Theme.dataMuted)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .annotation(position: .top, alignment: .trailing) {
                                Text("on pace · \(Formatting.tokens(projection.to))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    ForEach(trend) { p in
                        LineMark(
                            x: .value("Day", p.date, unit: .day),
                            y: .value("7-day avg", p.value)
                        )
                        .foregroundStyle(Theme.dataMuted)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                        .interpolationMethod(.monotone)
                    }
                    if let hovered {
                        RuleMark(x: .value("Day", hovered.date, unit: .day))
                            .foregroundStyle(.secondary.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(
                                position: .top, spacing: 6,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                            ) {
                                hoverTooltip(hovered)
                            }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    hovered = nearestPoint(points, at: location, proxy: proxy, geo: geo)
                                case .ended:
                                    hovered = nil
                                }
                            }
                    }
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let i = value.as(Int.self) { Text(Formatting.axisTokens(i)).font(.caption2) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xStrideCount(points))) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 210)
            }
        }
        .card()
    }

    private func nearestPoint(_ points: [DailyPoint], at location: CGPoint,
                              proxy: ChartProxy, geo: GeometryProxy) -> DailyPoint? {
        guard let plotAnchor = proxy.plotFrame else { return nil }
        let plotFrame = geo[plotAnchor]
        guard plotFrame.contains(location),
              let date: Date = proxy.value(atX: location.x - plotFrame.minX) else { return nil }
        let day = Calendar.current.startOfDay(for: date)
        return points.first { $0.date == day }
    }

    private func hoverTooltip(_ point: DailyPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(point.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.caption2).foregroundStyle(.secondary)
            Text(Formatting.tokens(point.tokens)).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator, lineWidth: 0.5))
    }

    private func xStrideCount(_ points: [DailyPoint]) -> Int {
        switch range {
        case .days7: return 1
        case .days30: return 5
        case .days90: return 14
        case .all:
            guard let first = points.first?.date, let last = points.last?.date else { return 7 }
            let span = Calendar.current.dateComponents([.day], from: first, to: last).day ?? points.count
            return max(1, span / 8)
        }
    }

    // MARK: - KPIs, Rhythm, Heatmap, Projects, Config Audit

    private func insightsRow(_ insights: UsageInsights) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 12)], spacing: 12) {
            if let forecast = derived.forecast {
                insightCard("gauge.with.needle", "~" + Formatting.tokens(forecast.projectedTokens),
                            "On pace today · \(Formatting.tokens(forecast.lowTokens))–\(Formatting.tokens(forecast.highTokens))")
            }
            if let wow = DashboardMetrics.weekOverWeekChange(derived.allPoints) {
                insightCard(wow >= 0 ? "arrow.up.right" : "arrow.down.right",
                            String(format: "%+.0f%%", wow * 100), "vs previous 7 days")
            }
            insightCard("chart.bar.fill", Formatting.tokens(insights.averageDailyTokens), "Avg / active day")
            insightCard("flame.fill", insights.peak.map { Formatting.tokens($0.tokens) } ?? "—",
                        insights.peak.map { "Peak · \($0.date.formatted(.dateTime.month(.abbreviated).day()))" } ?? "Peak day")
            insightCard("calendar", "\(insights.activeDays)", "Active days")
            insightCard("number", Formatting.tokens(insights.totalTokens), "Total tokens (range)")
        }
    }

    private func insightCard(_ icon: String, _ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func weekdayCard(_ allPoints: [DailyPoint]) -> some View {
        let averages = DashboardMetrics.weekdayAverages(allPoints)
        if averages.contains(where: { $0.averageTokens > 0 }) {
            let todayWeekday = Calendar.current.component(.weekday, from: Date())
            let symbols = Calendar.current.shortWeekdaySymbols
            let first = Calendar.current.firstWeekday
            let ordered = averages.sorted { ((($0.weekday - first) + 7) % 7) < ((($1.weekday - first) + 7) % 7) }
            let barColor = scope.provider.map { Theme.providerColor($0) } ?? Theme.data

            VStack(alignment: .leading, spacing: 10) {
                Text("Weekly rhythm · \(scope.rawValue)").font(.title3.bold())
                Chart(ordered) { item in
                    BarMark(
                        x: .value("Weekday", symbols[item.weekday - 1]),
                        y: .value("Tokens", item.averageTokens)
                    )
                    .foregroundStyle(item.weekday == todayWeekday
                                     ? AnyShapeStyle(barColor)
                                     : AnyShapeStyle(Theme.dataMuted.opacity(0.5)))
                    .cornerRadius(3)
                }
                .chartXScale(domain: ordered.map { symbols[$0.weekday - 1] })
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let i = value.as(Int.self) { Text(Formatting.axisTokens(i)).font(.caption2) }
                        }
                    }
                }
                .frame(height: 130)
            }
            .card()
        }
    }

    private func activityCard(_ allPoints: [DailyPoint]) -> some View {
        let spikes = DashboardMetrics.anomalousDays(allPoints)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Activity · \(scope.rawValue)").font(.title3.bold())
                Text("Daily usage over the last 12 months").font(.caption).foregroundStyle(.secondary)
            }
            ActivityGrid(points: allPoints)
            if let top = spikes.first {
                Label("\(spikes.count) unusually heavy \(spikes.count == 1 ? "day" : "days") · peak \(Formatting.tokens(top.tokens)) on \(top.date.formatted(.dateTime.month(.abbreviated).day()))",
                      systemImage: "sparkle.magnifyingglass")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var summaryStatsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Summary · \(scope.rawValue)").font(.title3.bold())
            HStack(spacing: 28) {
                stat("Responses", "\(derived.totalResponses)")
                stat("Sessions", "\(derived.totalSessions)")
                stat("All-time tokens", Formatting.tokens(derived.tokenComposition.totalTokens))
                stat("Tokens / session", Formatting.tokens(derived.tokenComposition.totalTokens / max(1, derived.totalSessions)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var byProjectCard: some View {
        let allProjects = model.snapshot.claudeCode.byProject
        let query = projectQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = query.isEmpty
            ? allProjects
            : allProjects.filter { $0.displayName.lowercased().contains(query) }
        let projects = (showAllProjects || !query.isEmpty) ? filtered : Array(filtered.prefix(8))
        let totalTokens = max(1, allProjects.reduce(0) { $0 + $1.usage.totalTokens })

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("By project (Claude Code)").font(.title3.bold())
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Filter projects…", text: $projectQuery).textFieldStyle(.plain)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(width: 180)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                if query.isEmpty && filtered.count > 8 {
                    Button(showAllProjects ? "Top 8" : "All (\(filtered.count))") {
                        showAllProjects.toggle()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption).foregroundStyle(Theme.accent)
                }
            }

            if projects.isEmpty {
                Text("No projects match \"\(projectQuery)\".").font(.callout).foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("Project").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Sessions").frame(width: 70, alignment: .trailing)
                    Text("%").frame(width: 46, alignment: .trailing)
                    Text("Tokens").frame(width: 80, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(projects) { p in
                    HStack {
                        Text(p.displayName).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(p.sessionCount)").frame(width: 70, alignment: .trailing)
                        Text(Formatting.percent(Double(p.usage.totalTokens) / Double(totalTokens) * 100))
                            .foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
                        Text(Formatting.tokens(p.usage.totalTokens)).frame(width: 80, alignment: .trailing)
                    }
                    .font(.callout).monospacedDigit()
                }
            }
        }
        .card()
    }

    private func configAuditCard(_ audit: ConfigAuditReport) -> some View {
        let filteredMCPs = scope.provider.map { p in audit.mcpServers.filter { $0.source == p } } ?? audit.mcpServers
        let dupes = Set(audit.duplicateMCPNames)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Context overhead (MCP & Skills)").font(.title3.bold())
                    Text("Configured MCP tool schemas and installed skills add tokens to every session prompt.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("~\(Formatting.tokens(audit.estimatedSessionOverheadTokens)) / session")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.accentSoft, in: Capsule())
                    .foregroundStyle(Theme.accent)
            }

            if !filteredMCPs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("MCP Servers (\(filteredMCPs.count))")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 8)], alignment: .leading, spacing: 6) {
                        ForEach(filteredMCPs) { server in
                            let isDupe = dupes.contains(server.name.lowercased())
                            HStack(spacing: 6) {
                                Circle().fill(Theme.providerColor(server.source)).frame(width: 7, height: 7)
                                Text(server.name).font(.caption.weight(.medium)).lineLimit(1)
                                Spacer(minLength: 2)
                                if isDupe {
                                    Text("2×").font(.caption2.weight(.semibold)).foregroundStyle(Theme.warning)
                                }
                                Text(server.source.displayName).font(.caption2).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Color(nsColor: .windowBackgroundColor).opacity(0.55),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }
            }

            if !audit.skillDirectories.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Installed Skills (\(audit.totalSkillCount))")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], alignment: .leading, spacing: 4) {
                        ForEach(audit.skillDirectories) { dir in
                            Text("\(dir.label): \(dir.count)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .card()
    }

    private var agyAnalyticsNoteCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("AGY Live Quotas")
                .font(.headline)
            Text("AGY exposes live 5-hour and weekly quota percentages via `agy usage --json`. Local per-turn token history is not currently stored in AGY's CLI logs.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var emptyStateCard: some View {
        VStack(spacing: 12) {
            if !model.hasCompletedFirstRefresh {
                ProgressView()
                Text("Scanning local session logs…").font(.callout).foregroundStyle(.secondary)
            } else {
                Image(systemName: "chart.bar.xaxis").font(.system(size: 32)).foregroundStyle(.tertiary)
                Text("No local usage for \(scope.rawValue) yet").font(.headline)
                #if APPSTORE
                if !ClaudeFolderAccess.isGranted {
                    Button {
                        Task { await model.grantClaudeFolderAccess() }
                    } label: {
                        Label("Grant access to ~/.claude…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                #endif
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .card()
    }

    private var footer: some View {
        Text("Privacy: UsageMeter reads only token counts, model identifiers, and timestamps — never your messages. Everything stays on this Mac.")
            .font(.caption2).foregroundStyle(.tertiary)
    }

    // MARK: - Export

    private func exportCSV() {
        var csv = "date,tokens\n"
        for p in derived.filteredPoints {
            csv += "\(p.day),\(p.tokens)\n"
        }
        save(data: Data(csv.utf8), suggestedName: "usagemeter-\(scope.rawValue.lowercased())-\(range.label).csv", type: .commaSeparatedText)
    }

    private func exportImage() {
        let card = VStack(alignment: .leading, spacing: 12) {
            Text("UsageMeter · \(scope.rawValue)").font(.title2.bold())
            Text("Total tokens: \(Formatting.tokens(derived.tokenComposition.totalTokens))")
            Text("Sessions: \(derived.totalSessions) · Responses: \(derived.totalResponses)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 420, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))

        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        save(data: png, suggestedName: "usagemeter-\(scope.rawValue.lowercased()).png", type: .png)
    }

    private func save(data: Data, suggestedName: String, type: UTType) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
    }
}
