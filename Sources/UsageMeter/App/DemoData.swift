import Foundation
import UsageMeterKit

/// Synthetic, attractive, PII-free data for marketing screenshots and for
/// previewing the app before there's any real Claude Code history.
/// Enabled by the `USAGEMETER_DEMO=1` environment variable (see `make demo`) or
/// the "Show sample data" Settings toggle.
enum DemoData {
    /// UserDefaults key backing the runtime "Show sample data" toggle. Kept next
    /// to `isEnabled` so the gate and the persisted setting can't drift apart.
    static let defaultsKey = "settings.showSampleData"

    /// Sample mode is active when the screenshot env var is set OR the user turned
    /// on "Show sample data" in Settings — read live so the toggle takes effect at
    /// runtime (every demo call site goes through this single gate).
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["USAGEMETER_DEMO"] == "1"
            || UserDefaults.standard.bool(forKey: defaultsKey)
    }

    static func snapshot(now: Date = Date()) -> EngineSnapshot {
        let (claude, codex) = (claudeCode(now: now), codexLocal(now: now))
        return EngineSnapshot(
            claudeCode: claude,
            codexLocal: codex,
            status: ServiceStatus(indicator: .none, description: "All Systems Operational", fetchedAt: now),
            account: account(now: now),
            chatGPT: chatGPT(now: now),
            antigravity: antigravity(now: now),
            lastUpdated: now,
            ledger: ledger(claude: claude, codex: codex))
    }

    static let configAudit = ConfigAuditReport(
        mcpServers: [
            DiscoveredMCPServer(name: "github", source: .claude),
            DiscoveredMCPServer(name: "postgres", source: .claude),
            DiscoveredMCPServer(name: "github", source: .chatgpt)
        ],
        skillDirectories: [SkillDirectorySummary(label: "Claude skills", count: 12, source: .claude)]
    )

    /// Codex history shaped like the Claude one, about a sixth of its size.
    private static func codexLocal(now: Date) -> ProviderLocalStats {
        func scaled(_ u: TokenUsage) -> TokenUsage {
            TokenUsage(inputTokens: u.inputTokens, cacheReadTokens: u.cacheReadTokens / 6, outputTokens: u.outputTokens / 9)
        }
        let claude = claudeCode(now: now)
        let byDay = claude.byDay.map { DailyUsage(day: $0.day, usage: scaled($0.usage), estimatedCost: nil) }
        let daily = byDay.map { DayExactModelUsage(day: $0.day, modelID: "gpt-6-astra", usage: $0.usage, recordCount: 24) }
        let total = scaled(claude.total)
        return ProviderLocalStats(
            provider: .chatgpt, total: total, today: scaled(claude.today), byDay: byDay,
            byExactModel: [ExactModelUsage(provider: .chatgpt, modelID: "gpt-6-astra", displayName: "GPT-6 Astra",
                                           usage: total, recordCount: 24 * byDay.count)],
            sessionCount: 52, recordCount: 24 * byDay.count, dailyByExactModel: daily)
    }

    private static func chatGPT(now: Date) -> ProviderUsage? {
        #if APPSTORE
        return nil
        #else
        return ProviderUsage(
            provider: .chatgpt,
            planLabel: "Plus",
            metrics: [
                ProviderLimitMetric(
                    id: "chatgpt-primary",
                    label: "5-Hour Limit",
                    metric: UsageMetric(percent: 58, resetsAt: now.addingTimeInterval(3 * 3600 + 12 * 60))
                ),
                ProviderLimitMetric(
                    id: "chatgpt-secondary",
                    label: "Weekly Limit",
                    metric: UsageMetric(percent: 44, resetsAt: now.addingTimeInterval(4 * 86_400 + 2 * 3600))
                )
            ],
            fetchedAt: now
        )
        #endif
    }

    private static func antigravity(now: Date) -> ProviderUsage? {
        #if APPSTORE
        return nil
        #else
        return ProviderUsage(
            provider: .antigravity,
            planLabel: nil,
            metrics: [
                ProviderLimitMetric(
                    id: "agy-gemini-5h",
                    label: "Gemini 5-Hour",
                    metric: UsageMetric(percent: 16, resetsAt: now.addingTimeInterval(4 * 3600 + 5 * 60))
                ),
                ProviderLimitMetric(
                    id: "agy-gemini-weekly",
                    label: "Gemini Weekly",
                    metric: UsageMetric(percent: 42, resetsAt: now.addingTimeInterval(5 * 86_400 + 6 * 3600))
                )
            ],
            fetchedAt: now
        )
        #endif
    }

    /// Synthetic account — omitted in the local-only App Store build so demo
    /// screenshots match that build (Claude Code + status only, no account %).
    private static func account(now: Date) -> AccountUsage? {
        #if APPSTORE
        return nil
        #else
        return AccountUsage(
            session: UsageMetric(percent: 42, resetsAt: now.addingTimeInterval(2 * 3600 + 9 * 60)),
            weekly: UsageMetric(percent: 18, resetsAt: now.addingTimeInterval(3 * 86_400 + 4 * 3600)),
            weeklyOpus: UsageMetric(percent: 31, resetsAt: now.addingTimeInterval(3 * 86_400 + 4 * 3600)),
            weeklyFable: UsageMetric(percent: 6, resetsAt: now.addingTimeInterval(3 * 86_400 + 4 * 3600)),
            fetchedAt: now)
        #endif
    }

    private static func claudeCode(now: Date) -> ClaudeCodeStats {
        let calc = CostCalculator(pricing: .defaults)
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        var byDay: [DailyUsage] = []
        var total = TokenUsage.zero
        var today = TokenUsage.zero

        for i in 0..<150 {
            guard let date = calendar.date(byAdding: .day, value: -i, to: calendar.startOfDay(for: now)) else { continue }
            let weekday = calendar.component(.weekday, from: date)
            let weekend = (weekday == 1 || weekday == 7)
            // Deterministic wave + occasional spikes → realistic-looking history.
            var factor = max(0.05, 0.5 + 0.4 * sin(Double(i) / 4.0) + 0.12 * cos(Double(i) / 13.0))
            factor *= weekend ? 0.4 : 1.0
            if i % 23 == 3 { factor *= 2.6 }
            if i > 128 { factor *= 0.25 }
            let usage = TokenUsage(
                inputTokens: Int(140_000 * factor),
                cacheCreationTokens: Int(900_000 * factor),
                cacheReadTokens: Int(26_000_000 * factor),
                outputTokens: Int(1_900_000 * factor))
            byDay.append(DailyUsage(day: formatter.string(from: date), usage: usage,
                                    estimatedCost: calc.cost(usage: usage, family: .opus)))
            total += usage
            if i == 0 { today = usage }
        }
        byDay.reverse()

        func model(_ family: ModelFamily, _ u: TokenUsage) -> ModelUsage {
            ModelUsage(family: family, usage: u, estimatedCost: calc.cost(usage: u, family: family))
        }
        let byModel = [
            model(.opus, TokenUsage(inputTokens: 5_200_000, cacheCreationTokens: 42_000_000,
                                    cacheReadTokens: 1_850_000_000, outputTokens: 24_000_000)),
            model(.fable, TokenUsage(inputTokens: 1_100_000, cacheCreationTokens: 8_000_000,
                                     cacheReadTokens: 330_000_000, outputTokens: 5_400_000)),
            model(.sonnet, TokenUsage(inputTokens: 600_000, cacheCreationTokens: 3_200_000,
                                      cacheReadTokens: 120_000_000, outputTokens: 2_100_000)),
            model(.haiku, TokenUsage(inputTokens: 220_000, cacheCreationTokens: 700_000,
                                     cacheReadTokens: 26_000_000, outputTokens: 540_000))
        ]

        func project(_ name: String, _ u: TokenUsage, _ sessions: Int) -> ProjectUsage {
            ProjectUsage(projectID: name, displayName: name, usage: u,
                         estimatedCost: calc.cost(usage: u, family: .opus), sessionCount: sessions)
        }
        let byProject = [
            project("usage-meter", TokenUsage(cacheReadTokens: 980_000_000, outputTokens: 12_000_000), 64),
            project("web-platform", TokenUsage(cacheReadTokens: 520_000_000, outputTokens: 6_400_000), 38),
            project("data-pipeline", TokenUsage(cacheReadTokens: 240_000_000, outputTokens: 3_100_000), 21),
            project("ios-client", TokenUsage(cacheReadTokens: 110_000_000, outputTokens: 1_500_000), 14),
            project("infra-scripts", TokenUsage(cacheReadTokens: 60_000_000, outputTokens: 820_000), 9)
        ]

        func projectModel(_ name: String, _ family: ModelFamily, _ u: TokenUsage) -> ProjectModelUsage {
            ProjectModelUsage(projectID: name, displayName: name, family: family, usage: u,
                              estimatedCost: calc.cost(usage: u, family: family))
        }
        let byProjectModel = [
            projectModel("usage-meter", .opus, TokenUsage(cacheReadTokens: 620_000_000, outputTokens: 8_000_000)),
            projectModel("usage-meter", .sonnet, TokenUsage(cacheReadTokens: 300_000_000, outputTokens: 3_500_000)),
            projectModel("usage-meter", .haiku, TokenUsage(cacheReadTokens: 60_000_000, outputTokens: 500_000)),
            projectModel("web-platform", .sonnet, TokenUsage(cacheReadTokens: 420_000_000, outputTokens: 5_200_000)),
            projectModel("web-platform", .fable, TokenUsage(cacheReadTokens: 100_000_000, outputTokens: 1_200_000)),
            projectModel("data-pipeline", .opus, TokenUsage(cacheReadTokens: 180_000_000, outputTokens: 2_400_000)),
            projectModel("data-pipeline", .haiku, TokenUsage(cacheReadTokens: 60_000_000, outputTokens: 700_000)),
            projectModel("ios-client", .sonnet, TokenUsage(cacheReadTokens: 90_000_000, outputTokens: 1_200_000)),
            projectModel("ios-client", .mythos, TokenUsage(cacheReadTokens: 20_000_000, outputTokens: 300_000)),
            projectModel("infra-scripts", .haiku, TokenUsage(cacheReadTokens: 60_000_000, outputTokens: 820_000))
        ]

        // Today's model split (Fable-forward) — powers the popover's per-model line.
        func slice(_ u: TokenUsage, _ f: Double) -> TokenUsage {
            TokenUsage(inputTokens: Int(Double(u.inputTokens) * f),
                       cacheCreationTokens: Int(Double(u.cacheCreationTokens) * f),
                       cacheReadTokens: Int(Double(u.cacheReadTokens) * f),
                       outputTokens: Int(Double(u.outputTokens) * f))
        }
        let todayKey = formatter.string(from: calendar.startOfDay(for: now))
        let dailyByModel = [
            DayModelUsage(day: todayKey, family: .fable, usage: slice(today, 0.52),
                          estimatedCost: calc.cost(usage: slice(today, 0.52), family: .fable)),
            DayModelUsage(day: todayKey, family: .opus, usage: slice(today, 0.29),
                          estimatedCost: calc.cost(usage: slice(today, 0.29), family: .opus)),
            DayModelUsage(day: todayKey, family: .sonnet, usage: slice(today, 0.19),
                          estimatedCost: calc.cost(usage: slice(today, 0.19), family: .sonnet))
        ]

        // Exact versions: the same split every day, so every range adds up.
        let versions: [(id: String, name: String, share: Double)] = [
            ("claude-opus-5-6", "Claude Opus 5.6", 0.5), ("claude-fable-5-2", "Claude Fable 5.2", 0.27),
            ("claude-sonnet-5-6", "Claude Sonnet 5.6", 0.17), ("claude-haiku-5-5", "Claude Haiku 5.5", 0.06)
        ]
        let dailyByExactModel = byDay.flatMap { day in
            versions.map { DayExactModelUsage(day: day.day, modelID: $0.id, usage: slice(day.usage, $0.share),
                                              recordCount: max(1, Int(65 * $0.share))) }
        }
        let byExactModel = versions.map {
            ExactModelUsage(provider: .claude, modelID: $0.id, displayName: $0.name, usage: slice(total, $0.share),
                            recordCount: Int(9_842 * $0.share), topProjects: ["usage-meter", "web-platform"])
        }

        return ClaudeCodeStats(
            total: total,
            totalEstimatedCost: calc.cost(usage: total, family: .opus),
            today: today,
            todayEstimatedCost: calc.cost(usage: today, family: .opus),
            byModel: byModel,
            byExactModel: byExactModel,
            byProject: byProject,
            byDay: byDay,
            byProjectModel: byProjectModel,
            sessionCount: 146,
            recordCount: 9_842,
            activeBlock: UsageBlock(start: now.addingTimeInterval(-1 * 3600),
                                    end: now.addingTimeInterval(4 * 3600),
                                    usage: today, estimatedCost: calc.cost(usage: today, family: .opus),
                                    isActive: true),
            intradayProfile: IntradayProfile(
                cumulativeFraction: (0...24).map { min(1, max(0, (Double($0) - 7) / 15)) },
                dispersion: Array(repeating: 0.12, count: 25), dayCount: 40),
            dailyByModel: dailyByModel,
            dailyByExactModel: dailyByExactModel)
    }
}

// MARK: - Projects and live activity

extension DemoData {
    private static let projects = [("usage-meter", 0.40), ("web-platform", 0.26), ("data-pipeline", 0.17), ("ios-client", 0.11), ("infra-scripts", 0.06)]

    /// Splits each day over projects, with every project having its own busy days.
    static func ledger(claude: ClaudeCodeStats, codex: ProviderLocalStats?) -> [UsageEntry] {
        let models = claude.dailyByExactModel.map { (AIProvider.claude, $0) } + (codex?.dailyByExactModel ?? []).map { (.chatgpt, $0) }
        let dayNumber = Dictionary(uniqueKeysWithValues: Set(models.map(\.1.day)).sorted().enumerated().map { ($1, $0) })
        return models.flatMap { provider, bucket in
            projects.enumerated().compactMap { index, project -> UsageEntry? in
                let wave = max(0, 1 + 1.4 * sin(Double(dayNumber[bucket.day] ?? 0) / Double(2 + index) + Double(index * 2)))
                let share = project.1 * wave
                guard share > 0.02 else { return nil }
                func part(_ n: Int) -> Int { Int(Double(n) * share) }
                let u = bucket.usage
                return UsageEntry(day: bucket.day, provider: provider, project: ProjectRef(id: project.0, name: project.0), modelID: bucket.modelID,
                                  usage: TokenUsage(inputTokens: part(u.inputTokens), cacheCreationTokens: part(u.cacheCreationTokens),
                                                    cacheReadTokens: part(u.cacheReadTokens), outputTokens: part(u.outputTokens)),
                                  responses: max(1, part(bucket.recordCount * 4)))
            }
        }
    }

    static func live(now: Date = Date()) -> [LiveEvent] {
        let models: [(AIProvider, String)] = [(.claude, "claude-opus-5-6"), (.claude, "claude-sonnet-5-6"), (.chatgpt, "gpt-6-astra")]
        // Anchored to whole minutes so the picture is steady between updates.
        let anchor = (now.timeIntervalSince1970 / 60).rounded(.down) * 60
        return (0..<280).reversed().compactMap { minute in
            let index = (minute / 23) % 3
            guard sin(Double(minute) / 9) > -0.4 else { return nil }
            let (provider, modelID) = models[(minute / 40) % 3]
            return LiveEvent(at: Date(timeIntervalSince1970: anchor - Double(minute) * 60), provider: provider,
                             project: ProjectRef(id: projects[index].0, name: projects[index].0), modelID: modelID,
                             usage: TokenUsage(cacheCreationTokens: 4_000, cacheReadTokens: 90_000 + (minute % 7) * 14_000, outputTokens: 1_100))
        }
    }
}
