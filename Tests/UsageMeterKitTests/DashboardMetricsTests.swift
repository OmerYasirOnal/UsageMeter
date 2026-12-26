import Testing
import Foundation
@testable import UsageMeterKit

@Suite struct DashboardMetricsTests {
    func makeStats() -> ClaudeCodeStats {
        var stats = ClaudeCodeStats()
        stats.byDay = [
            DailyUsage(day: "2026-06-30", usage: TokenUsage(outputTokens: 300)),
            DailyUsage(day: "2026-06-28", usage: TokenUsage(outputTokens: 100)),
            DailyUsage(day: "2026-06-29", usage: .zero),
            DailyUsage(day: "2026-06-10", usage: TokenUsage(outputTokens: 50)),
        ]
        return stats
    }

    @Test func dailyPointsAreParsedAndSorted() {
        let points = DashboardMetrics.dailyPoints(from: makeStats(), calendar: utcCalendar())
        #expect(points.count == 4)
        #expect(points.first?.day == "2026-06-10") // sorted ascending
        #expect(points.last?.day == "2026-06-30")
        #expect(points.last?.tokens == 300)
    }

    @Test func filteredByRangeKeepsRecentDays() {
        let points = DashboardMetrics.dailyPoints(from: makeStats(), calendar: utcCalendar())
        let now = TestTime.date("2026-06-30T12:00:00Z")
        let last7 = DashboardMetrics.filtered(points, range: .days7, now: now, calendar: utcCalendar())
        #expect(last7.count == 3)                       // 06-10 dropped
        #expect(last7.contains { $0.day == "2026-06-10" } == false)
        let all = DashboardMetrics.filtered(points, range: .all, now: now, calendar: utcCalendar())
        #expect(all.count == 4)
    }

    @Test func theAverageCountsOnlyActiveDays() {
        let points = DashboardMetrics.dailyPoints(from: makeStats(), calendar: utcCalendar())
        let now = TestTime.date("2026-06-30T12:00:00Z")
        let last7 = DashboardMetrics.filtered(points, range: .days7, now: now, calendar: utcCalendar())
        #expect(DashboardMetrics.averageDailyTokens(last7) == 200)   // 100 and 300; the empty day is left out
        #expect(DashboardMetrics.averageDailyTokens([]) == 0)
    }

    private func point(_ day: String, _ tokens: Int) -> DailyPoint {
        let formatter = DateFormatter()
        formatter.calendar = utcCalendar()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utcCalendar().timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return DailyPoint(day: day, date: formatter.date(from: day)!, tokens: tokens)
    }

    // MARK: - Week over week

    @Test func weekOverWeekComparesCompleteWindows() {
        // Previous 7 complete days (06-14…06-20): 700. Last 7 (06-21…06-27): 1400.
        // Today (06-28) is excluded — it's incomplete.
        var points = (14...20).map { point(String(format: "2026-06-%02d", $0), 100) }
        points += (21...27).map { point(String(format: "2026-06-%02d", $0), 200) }
        points.append(point("2026-06-28", 999_999)) // must be ignored
        let now = TestTime.date("2026-06-28T12:00:00Z")
        let change = DashboardMetrics.weekOverWeekChange(points, now: now, calendar: utcCalendar())
        #expect(change != nil)
        #expect(abs(change! - 1.0) < 0.0001) // +100%
    }

    @Test func weekOverWeekNilWithoutBaseline() {
        // Nothing in the previous window → no meaningful ratio.
        let points = (21...27).map { point(String(format: "2026-06-%02d", $0), 200) }
        let now = TestTime.date("2026-06-28T12:00:00Z")
        #expect(DashboardMetrics.weekOverWeekChange(points, now: now, calendar: utcCalendar()) == nil)
    }
}
