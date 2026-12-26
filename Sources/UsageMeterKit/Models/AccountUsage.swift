import Foundation

/// One usage dimension from the account (Source A): a percentage plus its reset time.
public struct UsageMetric: Codable, Sendable, Equatable {
    /// 0...100 (or beyond, defensively) percentage of the limit used.
    public var percent: Double
    /// When this window resets, if known.
    public var resetsAt: Date?

    public init(percent: Double, resetsAt: Date? = nil) {
        self.percent = percent.isFinite ? min(max(percent, 0), 1_000) : 0
        self.resetsAt = resetsAt
    }

    public func isExpired(now: Date) -> Bool {
        resetsAt.map { $0 <= now } ?? false
    }

    /// Whole percent for compact display.
    public var displayPercent: Int { Int(min(max(percent, 0), 1_000).rounded()) }

    /// Whole percent still free, so that it and `displayPercent` always add up to 100.
    public var displayPercentLeft: Int { max(0, 100 - displayPercent) }
}

/// The headline account numbers (Source A). The *primary* numbers,
/// mirroring `claude.ai/settings/usage`: the current 5-hour session, the rolling
/// 7-day window, and (when the plan exposes it) the separate weekly Opus limit.
///
/// Read from what Claude Code reports to its status line (see `StatusLineBridge`).
/// `nil` until connected, and the app then runs on local logs and status only.
public struct AccountUsage: Codable, Sendable, Equatable {
    public var session: UsageMetric?
    public var weekly: UsageMetric?
    /// Separate weekly Opus limit, when the account/plan reports one.
    public var weeklyOpus: UsageMetric?
    /// Separate weekly Fable limit, when the account/plan reports one (a
    /// model-scoped entry in the `limits[]` array, not a top-level window).
    public var weeklyFable: UsageMetric?
    /// When these numbers were fetched.
    public var fetchedAt: Date?

    public init(
        session: UsageMetric? = nil,
        weekly: UsageMetric? = nil,
        weeklyOpus: UsageMetric? = nil,
        weeklyFable: UsageMetric? = nil,
        fetchedAt: Date? = nil
    ) {
        self.session = session
        self.weekly = weekly
        self.weeklyOpus = weeklyOpus
        self.weeklyFable = weeklyFable
        self.fetchedAt = fetchedAt
    }

    /// Every populated window with its stable name — the one list the UI,
    /// projections and notifications iterate, so no window is forgotten.
    public var namedMetrics: [(name: String, metric: UsageMetric)] {
        [("Session", session), ("Weekly", weekly), ("Weekly Opus", weeklyOpus), ("Weekly Fable", weeklyFable)]
            .compactMap { name, metric in metric.map { (name, $0) } }
    }

    /// The limit that will stop the user first.
    public var bindingMetric: (name: String, metric: UsageMetric)? {
        namedMetrics.max { $0.metric.percent < $1.metric.percent }
    }

    /// Without windows that have already reset: their percentage describes a
    /// period that is over. Nil when nothing current is left.
    public func droppingExpiredWindows(now: Date) -> AccountUsage? {
        func live(_ metric: UsageMetric?) -> UsageMetric? {
            metric.flatMap { $0.isExpired(now: now) ? nil : $0 }
        }
        var usage = self
        usage.session = live(session)
        usage.weekly = live(weekly)
        usage.weeklyOpus = live(weeklyOpus)
        usage.weeklyFable = live(weeklyFable)
        return usage.hasAnyMetric ? usage : nil
    }

    /// Whether any dimension was actually populated.
    public var hasAnyMetric: Bool {
        session != nil || weekly != nil || weeklyOpus != nil || weeklyFable != nil
    }

    /// The highest utilization across dimensions — drives "near limit" logic.
    public var peakPercent: Double {
        [session?.percent, weekly?.percent, weeklyOpus?.percent, weeklyFable?.percent]
            .compactMap { $0 }
            .max() ?? 0
    }
}
