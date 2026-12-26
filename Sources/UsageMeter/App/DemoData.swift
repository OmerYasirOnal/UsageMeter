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
    private static func codexScaled(_ u: TokenUsage) -> TokenUsage {
        TokenUsage(inputTokens: u.inputTokens, cacheReadTokens: u.cacheReadTokens / 6, outputTokens: u.outputTokens / 9)
    }

    private static func codexLocal(now: Date) -> ProviderLocalStats {
        let claude = claudeCode(now: now)
        return ProviderLocalStats(
            provider: .chatgpt, total: codexScaled(claude.total), today: codexScaled(claude.today),
            sessionCount: 52, recordCount: 24 * claude.byDay.count,
            recentSpend: recentSpend(claude.byDay.map { codexScaled($0.usage) }, now: now))
    }

    private static func chatGPT(now: Date) -> ProviderUsage? {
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
            byDay.append(DailyUsage(day: formatter.string(from: date), usage: usage))
            total += usage
            if i == 0 { today = usage }
        }
        byDay.reverse()

        // The families only appear in the exported team file.
        let byModel = [ModelFamily.opus, .fable, .sonnet, .haiku].enumerated().map {
            ModelUsage(family: $1, usage: slice(total, models[$0].share))
        }

        return ClaudeCodeStats(
            total: total,
            today: today,
            byModel: byModel,
            byDay: byDay,
            sessionCount: 146,
            recordCount: 9_842,
            activeBlock: UsageBlock(start: now.addingTimeInterval(-1 * 3600),
                                    end: now.addingTimeInterval(4 * 3600),
                                    usage: today, isActive: true),
            intradayProfile: IntradayProfile(
                cumulativeFraction: (0...24).map { min(1, max(0, (Double($0) - 7) / 15)) }, dayCount: 40),
            recentSpend: recentSpend(byDay.map(\.usage), now: now))
    }

    /// A part of today within the 5-hour window, and two more days within the week.
    private static func recentSpend(_ days: [TokenUsage], now: Date) -> RecentSpend {
        var spend = RecentSpend()
        for (back, usage) in days.reversed().prefix(3).enumerated() {
            spend.add(back == 0 ? usage.totalTokens * 3 / 5 : usage.totalTokens,
                      at: now.addingTimeInterval(back == 0 ? -3600 : -Double(back) * 86_400))
        }
        return spend
    }

    /// The same split every day, so every range adds up.
    private static let models: [(id: String, share: Double)] = [
        ("claude-opus-5-6", 0.5), ("claude-fable-5-2", 0.27), ("claude-sonnet-5-6", 0.17), ("claude-haiku-5-5", 0.06)
    ]

    private static func slice(_ u: TokenUsage, _ share: Double) -> TokenUsage {
        func part(_ n: Int) -> Int { Int(Double(n) * share) }
        return TokenUsage(inputTokens: part(u.inputTokens), cacheCreationTokens: part(u.cacheCreationTokens),
                          cacheReadTokens: part(u.cacheReadTokens), outputTokens: part(u.outputTokens))
    }
}

// MARK: - Projects and live activity

extension DemoData {
    private static let projects = [("usage-meter", 0.40), ("web-platform", 0.26), ("data-pipeline", 0.17), ("ios-client", 0.11), ("infra-scripts", 0.06)]

    /// Splits each day over projects, with every project having its own busy days.
    static func ledger(claude: ClaudeCodeStats, codex: ProviderLocalStats?) -> [UsageEntry] {
        claude.byDay.enumerated().flatMap { dayNumber, day -> [UsageEntry] in
            var rows = models.map { (AIProvider.claude, $0.id, slice(day.usage, $0.share), max(1, Int(65 * $0.share))) }
            if codex != nil { rows.append((.chatgpt, "gpt-6-astra", codexScaled(day.usage), 24)) }
            return rows.flatMap { provider, modelID, usage, replies in
                projects.enumerated().compactMap { index, project -> UsageEntry? in
                    let wave = max(0, 1 + 1.4 * sin(Double(dayNumber) / Double(2 + index) + Double(index * 2)))
                    let share = project.1 * wave
                    guard share > 0.02 else { return nil }
                    return UsageEntry(day: day.day, provider: provider, project: ProjectRef(id: project.0, name: project.0),
                                      modelID: modelID, usage: slice(usage, share),
                                      responses: max(1, Int(Double(replies * 4) * share)))
                }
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
