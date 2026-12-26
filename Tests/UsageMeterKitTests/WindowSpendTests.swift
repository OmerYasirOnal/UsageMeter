import Foundation
import Testing
@testable import UsageMeterKit

@Suite struct WindowSpendTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func spend(_ entries: [(hoursAgo: Double, tokens: Int)]) -> RecentSpend {
        var spend = RecentSpend()
        for entry in entries { spend.add(entry.tokens, at: now.addingTimeInterval(-entry.hoursAgo * 3600)) }
        return spend
    }

    private func snapshot(_ recent: RecentSpend, session: Date?, weekly: Date?, opus: Date? = nil) -> EngineSnapshot {
        EngineSnapshot(
            claudeCode: ClaudeCodeStats(recentSpend: recent),
            account: AccountUsage(session: UsageMetric(percent: 40, resetsAt: session),
                                  weekly: UsageMetric(percent: 20, resetsAt: weekly),
                                  weeklyOpus: opus.map { UsageMetric(percent: 99, resetsAt: $0) }))
    }

    @Test func countsFromEachWindowsStart() {
        // The session began 2 hours ago, the week 3 days ago.
        let recent = spend([(1, 10), (3, 200), (100, 4_000)])
        let result = snapshot(recent, session: now.addingTimeInterval(3 * 3600), weekly: now.addingTimeInterval(4 * 86_400))
            .windowSpend(for: .claude, now: now)
        #expect(result == WindowSpend(fiveHours: 10, week: 210))
    }

    @Test func aLimitWithoutAResetTimeHasNoNumber() {
        let result = snapshot(spend([(1, 10)]), session: nil, weekly: now.addingTimeInterval(86_400))
            .windowSpend(for: .claude, now: now)
        #expect(result == WindowSpend(fiveHours: nil, week: 10))
    }

    @Test func nothingWithoutLimitsOrLogs() {
        let value = EngineSnapshot(claudeCode: ClaudeCodeStats(recentSpend: spend([(1, 10)])))
        #expect(value.windowSpend(for: .claude, now: now) == nil)
        #expect(value.windowSpend(for: .chatgpt, now: now) == nil)
        #expect(value.windowSpend(for: .antigravity, now: now) == nil)
    }

    @Test func aggregationKeepsTheLastDaysByTime() {
        let records = [(1.0, "a"), (30.0, "b"), (24 * 20.0, "c")].map { hours, id in
            UsageRecord(id: id, model: "claude-opus-4-8", timestamp: now.addingTimeInterval(-hours * 3600),
                        usage: TokenUsage(inputTokens: 5), projectID: "p")
        }
        let stats = DailyAggregator().aggregate(records: records, now: now)
        #expect(stats.recentSpend.tokens(since: now.addingTimeInterval(-2 * 3600)) == 5)
        #expect(stats.recentSpend.tokens(since: .distantPast) == 10)   // the 20-day-old one is left out
    }
}
