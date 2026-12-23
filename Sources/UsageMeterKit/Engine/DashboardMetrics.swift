import Foundation

/// One day of Claude Code usage as a chart-ready point.
public struct DailyPoint: Sendable, Equatable {
    public let day: String          // "yyyy-MM-dd"
    public let date: Date           // start of that day
    public let tokens: Int

    public init(day: String, date: Date, tokens: Int) {
        self.day = day
        self.date = date
        self.tokens = tokens
    }
}

/// Time window for the dashboard charts.
public enum DashboardRange: Sendable, Equatable, CaseIterable {
    case days7, days30, days90, all

    public var label: String {
        switch self {
        case .days7: return "7D"
        case .days30: return "30D"
        case .days90: return "90D"
        case .all: return "All"
        }
    }

    public var dayCount: Int? {
        switch self {
        case .days7: return 7
        case .days30: return 30
        case .days90: return 90
        case .all: return nil
        }
    }

    /// Running-text form for card subtitles ("By model · last 7 days").
    public var proseLabel: String {
        switch self {
        case .days7: return "last 7 days"
        case .days30: return "last 30 days"
        case .days90: return "last 90 days"
        case .all: return "all time"
        }
    }
}

/// Pure transforms from `ClaudeCodeStats` to the numbers the insights use: testable, no UI.
public enum DashboardMetrics {
    /// Convert the aggregator's per-day buckets into dated points (sorted ascending).
    public static func dailyPoints(from stats: ClaudeCodeStats, calendar: Calendar = .current) -> [DailyPoint] {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        return stats.byDay
            .compactMap { daily -> DailyPoint? in
                guard let date = formatter.date(from: daily.day) else { return nil }
                return DailyPoint(day: daily.day, date: date, tokens: daily.usage.totalTokens)
            }
            .sorted { $0.date < $1.date }
    }

    /// Keep only points within `range` relative to `now`.
    public static func filtered(_ points: [DailyPoint], range: DashboardRange,
                                now: Date = Date(), calendar: Calendar = .current) -> [DailyPoint] {
        guard let dayCount = range.dayCount else { return points }
        let startOfToday = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -(dayCount - 1), to: startOfToday) else {
            return points
        }
        return points.filter { $0.date >= cutoff }
    }

    /// Fractional change of the last 7 COMPLETE days vs the 7 before them
    /// (+1.0 = doubled, -0.5 = halved). Today is excluded — it's still being
    /// written and would understate the current week every morning. Nil when
    /// the baseline window has no usage (a ratio against zero means nothing).
    public static func weekOverWeekChange(
        _ points: [DailyPoint], now: Date = Date(), calendar: Calendar = .current
    ) -> Double? {
        let startOfToday = calendar.startOfDay(for: now)
        guard let lastStart = calendar.date(byAdding: .day, value: -7, to: startOfToday),
              let previousStart = calendar.date(byAdding: .day, value: -14, to: startOfToday)
        else { return nil }
        var last = 0, previous = 0
        for point in points {
            if point.date >= lastStart && point.date < startOfToday {
                last += point.tokens
            } else if point.date >= previousStart && point.date < lastStart {
                previous += point.tokens
            }
        }
        guard previous > 0 else { return nil }
        return Double(last - previous) / Double(previous)
    }

    /// Averaged over the days with any usage.
    public static func averageDailyTokens(_ points: [DailyPoint]) -> Int {
        let active = points.filter { $0.tokens > 0 }
        return active.isEmpty ? 0 : active.reduce(0) { $0 + $1.tokens } / active.count
    }
}
