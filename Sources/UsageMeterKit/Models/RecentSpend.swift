import Foundation

/// Tokens the local logs show in five-minute slots of the last days, to answer "how
/// much was spent since this limit window began". The daily history can't: a window
/// starts at any time of day.
public struct RecentSpend: Codable, Sendable, Equatable {
    /// The longest window counted is a week.
    public static let reach: TimeInterval = 8 * 86_400
    static let slot: TimeInterval = 5 * 60

    /// Tokens by slot number, counted from 1970.
    private var slots: [Int: Int] = [:]

    public init() {}

    public mutating func add(_ tokens: Int, at date: Date) {
        slots[Self.number(date), default: 0] += tokens
    }

    public mutating func merge(_ other: RecentSpend) {
        slots.merge(other.slots, uniquingKeysWith: +)
    }

    /// Everything from the slot `start` falls in.
    public func tokens(since start: Date) -> Int {
        let first = Self.number(start)
        return slots.reduce(0) { $1.key >= first ? $0 + $1.value : $0 }
    }

    private static func number(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / slot).rounded(.down)) }
}

/// What this Mac's logs show for a provider's current windows.
public struct WindowSpend: Sendable, Equatable {
    public var fiveHours: Int?
    public var week: Int?

    public init(fiveHours: Int? = nil, week: Int? = nil) {
        self.fiveHours = fiveHours
        self.week = week
    }
}

extension EngineSnapshot {
    /// Tokens since the provider's 5-hour and weekly windows began. A window's start is
    /// its reset time less its length, so without a reset time there is no number.
    /// Only the account-wide limits count: a limit of one model would need its own tally.
    /// Nil for a provider without local logs.
    public func windowSpend(for provider: AIProvider, now: Date = Date()) -> WindowSpend? {
        let recent: RecentSpend?
        switch provider {
        case .claude: recent = claudeCode.recentSpend
        case .chatgpt: recent = codexLocal?.recentSpend
        case .antigravity: recent = nil
        }
        guard let recent, let metrics = limits(for: provider)?.metrics else { return nil }

        func tokens(_ labels: Set<String>, length: TimeInterval) -> Int? {
            guard let metric = metrics.first(where: { labels.contains($0.label) })?.metric,
                  let resetsAt = metric.resetsAt, resetsAt > now else { return nil }
            return recent.tokens(since: resetsAt.addingTimeInterval(-length))
        }
        let spend = WindowSpend(fiveHours: tokens(["Session", "5-Hour Limit"], length: 5 * 3600),
                                week: tokens(["Weekly", "Weekly Limit"], length: 7 * 86_400))
        return spend == WindowSpend() ? nil : spend
    }
}
