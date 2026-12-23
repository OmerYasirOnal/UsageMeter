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
    /// The project or model it is about, so the UI can open it.
    public let subject: UsageItem?
    /// The other side, when it compares two.
    public let counterpart: UsageItem?

    public init(
        id: String,
        severity: Severity,
        category: Category,
        title: String,
        detail: String,
        tag: String,
        subject: UsageItem? = nil,
        counterpart: UsageItem? = nil
    ) {
        self.id = id
        self.severity = severity
        self.category = category
        self.title = title
        self.detail = detail
        self.tag = tag
        self.subject = subject
        self.counterpart = counterpart
    }
}

/// Turns the numbers into suggestions. Every one names what it saw and what the
/// user could do; a rule that isn't sure stays silent.
public enum OptimizationAdvisor {
    /// - Parameters:
    ///   - entries: the ledger, already limited to the providers on screen.
    ///   - live: the last few hours, to say what is filling a short limit.
    public static func analyze(
        snapshot: EngineSnapshot,
        entries: [UsageEntry]? = nil,
        live: [LiveEvent] = [],
        days: Int = 30,
        configAudit: ConfigAuditReport? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [OptimizationInsight] {
        let ledger = entries ?? snapshot.ledger
        let window = DayWindow(count: days, now: now, calendar: calendar)
        let recent = ledger.within(window)
        let results = [
            providerRoutingInsight(snapshot: snapshot),
            pacingInsight(stats: snapshot.claudeCode, now: now, calendar: calendar)
        ] + limitInsights(snapshot: snapshot, ledger: ledger, live: live, now: now, calendar: calendar) + [
            changeInsight(ledger, days: days, now: now, calendar: calendar),
            contextInsight(recent),
            modelComparisonInsight(recent),
            shortReplyInsight(recent),
            spikeInsight(recent),
            temporaryInsight(recent),
            configOverheadInsight(audit: configAudit),
            cacheInsight(recent)
        ]
        // Stable: equally severe ones keep the order above.
        return results.compactMap { $0 }.enumerated()
            .sorted { ($0.element.severity, $0.offset) < ($1.element.severity, $1.offset) }.map(\.element)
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

    /// What is filling a limit that is close: the ledger for weekly limits, the
    /// live events for the 5-hour ones.
    private static func limitInsights(snapshot: EngineSnapshot, ledger: [UsageEntry], live: [LiveEvent],
                                      now: Date, calendar: Calendar) -> [OptimizationInsight] {
        [AIProvider.claude, .chatgpt].compactMap { provider in
            guard let limit = snapshot.limits(for: provider)?.bindingMetric, limit.metric.percent >= 75,
                  let reset = limit.metric.resetsAt else { return nil }
            let weekly = limit.label.lowercased().contains("week")
            let start = reset.addingTimeInterval(weekly ? -7 * 86_400 : -5 * 3600)
            let groups = weekly
                ? ledger.filter { $0.provider == provider && $0.day >= DayWindow.key(start, calendar) }.grouped(by: .project)
                : live.filter { $0.provider == provider && $0.at >= start }.grouped(by: .project)
            let total = groups.reduce(0) { $0 + $1.totals.usage.totalTokens }
            guard let top = groups.first, total > 0 else { return nil }
            let share = percent(top.totals.usage.totalTokens, of: total)
            let others = groups.dropFirst().prefix(2)
                .map { "\($0.item.name) \(percent($0.totals.usage.totalTokens, of: total))%" }.joined(separator: ", ")
            return OptimizationInsight(
                id: "limit-\(provider.rawValue)", severity: .action, category: .pacing,
                title: "\(top.item.name) is filling \(provider.displayName)'s \(weekly ? "weekly" : "5-hour") limit",
                detail: "The limit is at \(limit.metric.displayPercent)%. \(top.item.name) is \(share)% of this Mac's tokens in that window"
                    + (others.isEmpty ? "." : ", then \(others).") + " Pausing or moving that work frees the most room.",
                tag: "\(share)%", subject: top.item)
        }
    }

    private static func changeInsight(_ ledger: [UsageEntry], days: Int, now: Date, calendar: Calendar) -> OptimizationInsight? {
        // Complete days only: today would make the newer period look small.
        let current = DayWindow(count: days, endingDaysAgo: 1, now: now, calendar: calendar)
        let previous = DayWindow(count: days, endingDaysAgo: 1 + days, now: now, calendar: calendar)
        guard let oldest = ledger.map(\.day).min(), oldest <= previous.first else { return nil }
        let changes = ledger.changes(by: .project, from: previous, to: current)
        let before = changes.reduce(0) { $0 + $1.previous.usage.totalTokens }
        let after = changes.reduce(0) { $0 + $1.current.usage.totalTokens }
        guard before >= 1_000_000, abs(after - before) * 4 >= before else { return nil }
        let up = after > before
        func difference(_ c: UsageChange) -> Int { c.current.usage.totalTokens - c.previous.usage.totalTokens }
        guard let driver = changes.max(by: { up ? difference($0) < difference($1) : difference($0) > difference($1) }) else { return nil }
        return OptimizationInsight(
            id: "change", severity: .tip, category: .projects,
            title: "You used \(percent(abs(after - before), of: before))% \(up ? "more" : "less") than in the \(days) days before",
            detail: "\(compact(before)) → \(compact(after)) tokens. \(driver.item.name) changed the most: "
                + "\(compact(driver.previous.usage.totalTokens)) → \(compact(driver.current.usage.totalTokens)).",
            tag: "\(up ? "+" : "-")\(percent(abs(after - before), of: before))%", subject: driver.item)
    }

    /// Context is re-read with every reply, so its size drives the total.
    static let comfortableContext = 100_000

    private static func contextInsight(_ entries: [UsageEntry]) -> OptimizationInsight? {
        let total = UsageTotals(entries).usage.totalTokens
        let candidates = entries.grouped(by: .project).compactMap { group -> (UsageGroup, Int)? in
            let excess = (group.totals.contextPerResponse - comfortableContext) * group.totals.responses
            return group.totals.responses >= 50 && group.totals.contextPerResponse >= 150_000 ? (group, excess) : nil
        }
        guard let (group, excess) = candidates.max(by: { $0.1 < $1.1 }), excess * 20 >= total else { return nil }
        return OptimizationInsight(
            id: "context", severity: .tip, category: .caching,
            title: "\(group.item.name) re-reads about \(compact(group.totals.contextPerResponse)) tokens for every reply",
            detail: "Long sessions carry their whole history along. Starting a new session per task, or running /compact earlier, "
                + "would have saved roughly \(compact(excess)) tokens here if replies averaged \(compact(comfortableContext)) of context.",
            tag: "≈\(compact(excess))", subject: group.item)
    }

    /// Two models in one project is the closest thing to a like-for-like comparison.
    /// Claude only: Codex logs its replies in smaller steps.
    private static func modelComparisonInsight(_ entries: [UsageEntry]) -> OptimizationInsight? {
        for project in entries.grouped(by: .project).prefix(8) {
            let models = entries.filter { $0.project.id == project.item.id && $0.provider == .claude }.grouped(by: .model)
                .filter { $0.totals.responses >= 100 }
                .sorted { $0.totals.outputPerResponse > $1.totals.outputPerResponse }
            guard let most = models.first, let least = models.last, least.totals.outputPerResponse > 0,
                  Double(most.totals.outputPerResponse) >= 1.4 * Double(least.totals.outputPerResponse) else { continue }
            let ratio = Double(most.totals.outputPerResponse) / Double(least.totals.outputPerResponse)
            return OptimizationInsight(
                id: "model-comparison", severity: .tip, category: .models,
                title: "\(most.item.name) writes \(decimal(ratio))× as much per reply as \(least.item.name) in \(project.item.name)",
                detail: "Output per reply is \(compact(most.totals.outputPerResponse)) against \(compact(least.totals.outputPerResponse)), and context "
                    + "\(compact(most.totals.contextPerResponse)) against \(compact(least.totals.contextPerResponse)). "
                    + "Longer replies can also mean fewer of them, so compare them on similar tasks.",
                tag: "\(decimal(ratio))×", subject: most.item, counterpart: least.item)
        }
        return nil
    }

    private static let heavyFamilies: Set<ModelFamily> = [.opus, .fable, .mythos]

    private static func shortReplyInsight(_ entries: [UsageEntry]) -> OptimizationInsight? {
        let heavy = entries.filter { heavyFamilies.contains(ModelFamily(modelIdentifier: $0.modelID)) }
        guard let group = heavy.grouped(by: .project).first(where: {
            $0.totals.responses >= 100 && $0.totals.outputPerResponse < 800
        }) else { return nil }
        return OptimizationInsight(
            id: "short-replies", severity: .tip, category: .models,
            title: "\(group.item.name) may not need the largest models",
            detail: "Opus, Fable or Mythos answered \(group.totals.responses) times there, with only \(group.totals.outputPerResponse) tokens "
                + "of output on average. Short replies are often small steps; try Sonnet there and compare the two under Compare.",
            tag: "Model choice", subject: group.item)
    }

    private static func spikeInsight(_ entries: [UsageEntry]) -> OptimizationInsight? {
        let byDay = Dictionary(grouping: entries, by: \.day).mapValues { UsageTotals($0).usage.totalTokens }
        guard byDay.count >= 7, let peak = byDay.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { return nil }
        let median = byDay.values.sorted()[byDay.count / 2]
        guard median > 0, Double(peak.value) >= 2.5 * Double(median),
              let top = entries.filter({ $0.day == peak.key }).grouped(by: .project).first,
              let date = DayWindow.date(peak.key) else { return nil }
        return OptimizationInsight(
            id: "spike", severity: .tip, category: .pacing,
            title: "\(date.formatted(.dateTime.month(.abbreviated).day())) was \(decimal(Double(peak.value) / Double(median)))× a typical day",
            detail: "\(compact(peak.value)) tokens against a usual \(compact(median)). \(top.item.name) was "
                + "\(percent(top.totals.usage.totalTokens, of: peak.value))% of it.",
            tag: "Peak day", subject: top.item)
    }

    private static func temporaryInsight(_ entries: [UsageEntry]) -> OptimizationInsight? {
        let total = UsageTotals(entries).usage.totalTokens
        let temporary = UsageTotals(entries.filter { $0.project == .temporary }).usage.totalTokens
        guard total >= 1_000_000, temporary * 20 >= total else { return nil }
        return OptimizationInsight(
            id: "temporary", severity: .tip, category: .projects,
            title: "\(percent(temporary, of: total))% of your usage can't be tied to a project",
            detail: "Those sessions ran in temporary folders. Start them inside the project's folder to see them under its name.",
            tag: "\(percent(temporary, of: total))%", subject: UsageItem(id: ProjectRef.temporary.id, name: ProjectRef.temporary.name))
    }

    private static func cacheInsight(_ entries: [UsageEntry]) -> OptimizationInsight? {
        let totals = UsageTotals(entries)
        guard totals.usage.totalTokens >= 1_000_000, let overall = totals.reusedPercent else { return nil }
        if let low = entries.grouped(by: .project).first(where: { $0.totals.responses >= 50 && ($0.totals.reusedPercent ?? 100) < 75 }) {
            return OptimizationInsight(
                id: "cache-low", severity: .tip, category: .caching,
                title: "\(low.item.name) reuses only \(Int((low.totals.reusedPercent ?? 0).rounded()))% of its context",
                detail: "The rest is processed from scratch. Long breaks inside a session and many short sessions are the usual reasons.",
                tag: "Cache", subject: low.item)
        }
        guard overall >= 88 else { return nil }
        return OptimizationInsight(
            id: "cache-high", severity: .good, category: .caching,
            title: "\(Int(overall.rounded()))% of your context comes from the cache",
            detail: "Little is processed twice, so there is nothing to gain here.", tag: "Cache")
    }

    private static func percent(_ part: Int, of whole: Int) -> Int {
        whole > 0 ? Int((Double(part) / Double(whole) * 100).rounded()) : 0
    }
    private static func compact(_ tokens: Int) -> String { DailyBudgetPolicy.compactTokens(tokens) }
    private static func decimal(_ value: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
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
            title: "\(heaviest.displayName) has \(servers) MCP server\(servers == 1 ? "" : "s") and \(skills) skills configured",
            detail: "Tool schemas and skill descriptions can add up to roughly \(estimate) tokens of context per session. Turning off the ones you don't use frees that space.",
            tag: "≈\(estimate)"
        )
    }
}
