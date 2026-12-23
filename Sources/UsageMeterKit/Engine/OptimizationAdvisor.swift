import Foundation

/// Actionable optimization insight derived from live provider limits and local
/// usage history. Pure and deterministic so it's 100% unit-testable.
public struct OptimizationInsight: Identifiable, Equatable, Sendable {
    public enum Severity: Int, Equatable, Sendable, Comparable {
        case action = 0   // highest priority: immediate quota relief or routing
        case tip = 1      // efficiency improvement
        case good = 2     // positive reinforcement

        public static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public enum Category: String, Equatable, Sendable {
        case providers
        case models
        case caching
        case pacing
        case projects
        case config
    }

    public let id: String
    public let severity: Severity
    public let category: Category
    public let title: String
    public let detail: String
    public let tag: String

    public init(
        id: String,
        severity: Severity,
        category: Category,
        title: String,
        detail: String,
        tag: String
    ) {
        self.id = id
        self.severity = severity
        self.category = category
        self.title = title
        self.detail = detail
        self.tag = tag
    }
}

/// Analyzes an `EngineSnapshot` and produces prioritized, actionable insights
/// to help the user stretch quotas across Claude, ChatGPT, and AGY.
public enum OptimizationAdvisor {
    public static func analyze(
        snapshot: EngineSnapshot,
        configAudit: ConfigAuditReport? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [OptimizationInsight] {
        var results: [OptimizationInsight] = []

        if let providerTip = providerRoutingInsight(snapshot: snapshot) {
            results.append(providerTip)
        }
        if let paceTip = pacingInsight(stats: snapshot.claudeCode, now: now, calendar: calendar) {
            results.append(paceTip)
        }
        if let modelTip = modelMixInsight(stats: snapshot.claudeCode) {
            results.append(modelTip)
        }
        if let cacheTip = cacheEfficiencyInsight(stats: snapshot.claudeCode) {
            results.append(cacheTip)
        }
        if let projectTip = projectConcentrationInsight(stats: snapshot.claudeCode) {
            results.append(projectTip)
        }
        if let configTip = configOverheadInsight(audit: configAudit) {
            results.append(configTip)
        }

        return results.sorted { $0.severity < $1.severity }
    }

    // MARK: - Rules

    private static func providerRoutingInsight(snapshot: EngineSnapshot) -> OptimizationInsight? {
        var providers: [(name: String, peak: Double)] = []
        if let account = snapshot.account, account.hasAnyMetric {
            providers.append(("Claude", account.peakPercent))
        }
        if let gpt = snapshot.chatGPT, gpt.hasAnyMetric {
            providers.append(("ChatGPT", gpt.peakPercent))
        }
        if let agy = snapshot.antigravity, agy.hasAnyMetric {
            providers.append(("AGY", agy.peakPercent))
        }
        guard providers.count >= 2,
              let busiest = providers.max(by: { $0.peak < $1.peak }),
              let freest = providers.min(by: { $0.peak < $1.peak }),
              busiest.name != freest.name,
              busiest.peak >= 75,
              freest.peak <= 55 else {
            return nil
        }

        let busiestPct = Int(busiest.peak.rounded())
        let headroom = max(0, 100 - Int(freest.peak.rounded()))
        return OptimizationInsight(
            id: "provider-routing-\(busiest.name.lowercased())-\(freest.name.lowercased())",
            severity: .action,
            category: .providers,
            title: "Shift heavy work to \(freest.name)",
            detail: "\(busiest.name) is at \(busiestPct)% while \(freest.name) still has \(headroom)% headroom available.",
            tag: "Load balance"
        )
    }

    private static func pacingInsight(
        stats: ClaudeCodeStats,
        now: Date,
        calendar: Calendar
    ) -> OptimizationInsight? {
        guard let forecast = DayEndForecast.compute(
            tokensToday: stats.today.totalTokens,
            costToday: stats.todayEstimatedCost,
            now: now,
            calendar: calendar,
            profile: stats.intradayProfile
        ) else { return nil }

        let allPoints = DashboardMetrics.dailyPoints(from: stats, calendar: calendar)
        let recent = DashboardMetrics.filtered(allPoints, range: .days30)
        let avg = DashboardMetrics.insights(recent).averageDailyTokens
        guard avg > 0 else { return nil }

        let ratio = Double(forecast.projectedTokens) / Double(avg)
        guard ratio >= 1.5 else { return nil }

        return OptimizationInsight(
            id: "pacing-high",
            severity: .action,
            category: .pacing,
            title: String(format: "Today's pace is %.1f× your usual day", ratio),
            detail: "Projected to finish around \(DailyBudgetPolicy.compactTokens(forecast.projectedTokens)) tokens vs your \(DailyBudgetPolicy.compactTokens(avg)) daily average.",
            tag: "High pace"
        )
    }

    private static func modelMixInsight(stats: ClaudeCodeStats) -> OptimizationInsight? {
        let total = stats.byModel.reduce(0) { $0 + $1.usage.totalTokens }
        guard total >= 1_000_000 else { return nil }

        let heavyFamilies: Set<ModelFamily> = [.opus, .fable, .mythos]
        let heavyTokens = stats.byModel
            .filter { heavyFamilies.contains($0.family) }
            .reduce(0) { $0 + $1.usage.totalTokens }
        let ratio = Double(heavyTokens) / Double(total)
        guard ratio >= 0.70 else { return nil }

        let pct = Int((ratio * 100).rounded())
        return OptimizationInsight(
            id: "model-mix-heavy",
            severity: .tip,
            category: .models,
            title: "Heavy models account for \(pct)% of tokens",
            detail: "Using Sonnet or Haiku for routine edits, refactors, and searches stretches your 5-hour and weekly limits.",
            tag: "Model mix"
        )
    }

    private static func cacheEfficiencyInsight(stats: ClaudeCodeStats) -> OptimizationInsight? {
        let u = stats.total
        let denom = u.inputTokens + u.cacheCreationTokens + u.cacheReadTokens
        guard denom >= 100_000 else { return nil }

        let ratio = Double(u.cacheReadTokens) / Double(denom)
        let pct = Int((ratio * 100).rounded())

        if ratio < 0.60 {
            return OptimizationInsight(
                id: "cache-low",
                severity: .tip,
                category: .caching,
                title: "Prompt cache hit rate is \(pct)%",
                detail: "Staying in a thread and compacting context instead of starting fresh keeps prompts cached and cuts token burn.",
                tag: "Cache \(pct)%"
            )
        }
        if ratio >= 0.88 {
            return OptimizationInsight(
                id: "cache-high",
                severity: .good,
                category: .caching,
                title: "Strong cache efficiency (\(pct)%)",
                detail: "Most of your context is served from prompt cache, keeping effective token overhead low.",
                tag: "Cache \(pct)%"
            )
        }
        return nil
    }

    private static func projectConcentrationInsight(stats: ClaudeCodeStats) -> OptimizationInsight? {
        guard stats.byProject.count >= 2 else { return nil }
        let total = stats.byProject.reduce(0) { $0 + $1.usage.totalTokens }
        guard total >= 1_000_000,
              let top = stats.byProject.max(by: { $0.usage.totalTokens < $1.usage.totalTokens }) else {
            return nil
        }
        let ratio = Double(top.usage.totalTokens) / Double(total)
        guard ratio >= 0.65 else { return nil }

        let pct = Int((ratio * 100).rounded())
        return OptimizationInsight(
            id: "project-concentration",
            severity: .tip,
            category: .projects,
            title: "\(top.displayName) drives \(pct)% of local usage",
            detail: "Trimming large file reads or splitting long sessions in this repo will give you the biggest quota savings.",
            tag: "Top repo"
        )
    }

    private static func configOverheadInsight(audit: ConfigAuditReport?) -> OptimizationInsight? {
        guard let audit,
              let heaviest = AIProvider.allCases.max(by: {
                  audit.estimatedOverheadTokens(for: $0) < audit.estimatedOverheadTokens(for: $1)
              }) else { return nil }
        let servers = audit.mcpServers.filter { $0.source == heaviest }.count
        let skills = audit.skillDirectories.filter { $0.source == heaviest }.reduce(0) { $0 + $1.count }
        guard servers >= 6 || skills >= 20 else { return nil }
        let estimate = DailyBudgetPolicy.compactTokens(audit.estimatedOverheadTokens(for: heaviest))
        return OptimizationInsight(
            id: "config-overhead",
            severity: .tip,
            category: .config,
            title: "\(heaviest.displayName) has \(servers) MCP servers and \(skills) skills configured",
            detail: "Tool schemas and skill descriptions can add up to roughly \(estimate) tokens of context per session. Turning off the ones you don't use frees that space.",
            tag: "≈\(estimate)"
        )
    }
}
