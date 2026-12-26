import Foundation

/// Usage for one model family.
public struct ModelUsage: Codable, Sendable, Equatable {
    public var family: ModelFamily
    public var usage: TokenUsage

    public init(family: ModelFamily, usage: TokenUsage = .zero) {
        self.family = family
        self.usage = usage
    }
}

/// Usage for one calendar day.
public struct DailyUsage: Codable, Sendable, Equatable {
    /// `yyyy-MM-dd` in the aggregator's calendar.
    public var day: String
    public var usage: TokenUsage

    public init(day: String, usage: TokenUsage = .zero) {
        self.day = day
        self.usage = usage
    }
}

/// What the Claude Code logs add up to. Views by project and model come from
/// `dailyByFolder`, through `UsageLedger`.
public struct ClaudeCodeStats: Codable, Sendable, Equatable {
    /// All-time totals across the scanned logs.
    public var total: TokenUsage
    /// Today's totals (aggregator's calendar day).
    public var today: TokenUsage

    public var byModel: [ModelUsage]
    public var byDay: [DailyUsage]

    /// Distinct session files seen.
    public var sessionCount: Int
    /// Distinct de-duplicated usage records seen.
    public var recordCount: Int

    /// The active rolling 5-hour block (local Claude Code estimate), if any.
    public var activeBlock: UsageBlock?

    /// How tokens typically accumulate over this user's day (last 14 complete
    /// days), for the day-end forecast. Nil until enough history exists.
    public var intradayProfile: IntradayProfile?

    /// Per-day buckets by project folder and exact model.
    public var dailyByFolder: [DayFolderUsage]

    /// The last days by time of day, for the limit windows.
    public var recentSpend: RecentSpend

    public init(
        total: TokenUsage = .zero,
        today: TokenUsage = .zero,
        byModel: [ModelUsage] = [],
        byDay: [DailyUsage] = [],
        sessionCount: Int = 0,
        recordCount: Int = 0,
        activeBlock: UsageBlock? = nil,
        intradayProfile: IntradayProfile? = nil,
        dailyByFolder: [DayFolderUsage] = [],
        recentSpend: RecentSpend = RecentSpend()
    ) {
        self.total = total
        self.today = today
        self.byModel = byModel
        self.byDay = byDay
        self.sessionCount = sessionCount
        self.recordCount = recordCount
        self.activeBlock = activeBlock
        self.intradayProfile = intradayProfile
        self.dailyByFolder = dailyByFolder
        self.recentSpend = recentSpend
    }

    public static let empty = ClaudeCodeStats()
}
