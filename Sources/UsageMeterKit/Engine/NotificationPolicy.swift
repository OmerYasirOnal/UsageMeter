import Foundation

/// What kind of usage alert to raise.
public enum UsageAlertKind: Equatable, Sendable {
    case threshold(Int)   // crossed 75 / 90 %
    case burnRate         // projected to hit the limit before reset
    case budget           // today's local token usage crossed the user's daily budget
}

/// A single alert the app should surface as a notification.
public struct UsageAlert: Equatable, Sendable, Identifiable {
    public let metric: String       // "Session" / "Weekly" / "Weekly Opus"
    public let kind: UsageAlertKind
    public let title: String
    public let body: String

    public var id: String {
        switch kind {
        case .threshold(let t): return "\(metric)-t\(t)"
        case .burnRate: return "\(metric)-burn"
        case .budget: return "\(metric)-budget"
        }
    }
}

/// Per-metric, per-reset-cycle state so a given alert fires at most once per cycle.
public struct MetricAlertState: Codable, Equatable, Sendable {
    public var cycleKey: String
    public var firedThresholds: [Int]
    public var firedBurnRate: Bool
    /// First reading seen in this cycle — used for a smoothed (not 2-sample-noisy) rate.
    public var cycleStartPercent: Double?
    public var cycleStartDate: Date?

    public init(cycleKey: String, firedThresholds: [Int] = [], firedBurnRate: Bool = false,
                cycleStartPercent: Double? = nil, cycleStartDate: Date? = nil) {
        self.cycleKey = cycleKey
        self.firedThresholds = firedThresholds
        self.firedBurnRate = firedBurnRate
        self.cycleStartPercent = cycleStartPercent
        self.cycleStartDate = cycleStartDate
    }
}

/// Pure decision logic for limit notifications (testable; no UNUserNotificationCenter).
public enum NotificationPolicy {
    /// 75 is the first genuinely actionable moment; matches the menu-bar tint
    /// escalation. (50 was noise several times a day on a 5-hour session cycle.)
    public static let thresholds = [75, 90]
    /// Require at least this much observation before projecting a burn-rate, so we
    /// don't extrapolate a multi-day window from a few minutes of data.
    public static let minBurnObservation: TimeInterval = 30 * 60
    /// Don't bother projecting until usage is at least this high.
    public static let minBurnPercent = 25.0

    /// Evaluate one metric against its prior state.
    /// - Returns: alerts to fire now + the updated state to persist.
    public static func evaluate(
        metricName: String,
        percent: Double,
        resetsAt: Date?,
        now: Date,
        prior: MetricAlertState?
    ) -> (alerts: [UsageAlert], state: MetricAlertState) {
        let cycleKey = Self.cycleKey(for: resetsAt)
        var state = prior ?? MetricAlertState(cycleKey: cycleKey)
        if !isSameCycle(state.cycleKey, cycleKey) {
            state = MetricAlertState(cycleKey: cycleKey)   // new cycle → clear fired + samples
        }
        if state.cycleStartPercent == nil {
            state.cycleStartPercent = percent
            state.cycleStartDate = now
        }

        var alerts: [UsageAlert] = []

        // Fire the highest newly-crossed threshold once; mark all crossed as fired.
        let alreadyFired = Set(state.firedThresholds)
        let crossedNow = thresholds.filter { percent >= Double($0) }
        if let highest = crossedNow.filter({ !alreadyFired.contains($0) }).max() {
            alerts.append(UsageAlert(
                metric: metricName, kind: .threshold(highest),
                title: "\(metricName): \(highest)%+ used",
                body: "You've used \(Int(percent.rounded()))% of this limit."))
        }
        state.firedThresholds = Array(alreadyFired.union(crossedNow)).sorted()

        // Burn-rate: project from a SMOOTHED rate measured since the cycle start,
        // not the last two samples, and only after enough observation.
        if !state.firedBurnRate, let resetsAt,
           let startPercent = state.cycleStartPercent, let startDate = state.cycleStartDate {
            let elapsed = now.timeIntervalSince(startDate)
            let consumed = percent - startPercent
            let secondsToReset = resetsAt.timeIntervalSince(now)
            if elapsed >= minBurnObservation, consumed > 0, secondsToReset > 0, percent >= minBurnPercent {
                let projected = percent + (consumed / elapsed) * secondsToReset
                if projected >= 100 {
                    state.firedBurnRate = true
                    alerts.append(UsageAlert(
                        metric: metricName, kind: .burnRate,
                        title: "\(metricName): on track to hit this limit",
                        body: "At your recent pace you'll reach it before it resets."))
                }
            }
        }

        return (alerts, state)
    }

    /// The reset time in whole minutes. Compare with `isSameCycle`: sources report the
    /// same reset with a little jitter.
    public static func cycleKey(for resetsAt: Date?) -> String {
        guard let resetsAt else { return "none" }
        return String(Int(resetsAt.timeIntervalSince1970 / 60))
    }

    public static func isSameCycle(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard let a = Int(a), let b = Int(b) else { return false }
        return abs(a - b) <= 10
    }
}

/// Pure decision logic for the local (Source B) daily-budget alert. Needs no
/// account, so notifications stay useful in the local-only App Store build and
/// for logged-out users. Reuses `MetricAlertState` (cycleKey = local day key;
/// `firedBurnRate` doubles as the "fired today" flag) so the notifier's
/// persisted state format is unchanged.
public enum DailyBudgetPolicy {
    public static let metricName = "Daily budget"

    public static func evaluate(
        todayTokens: Int,
        budgetTokens: Int,
        dayKey: String,
        prior: MetricAlertState?
    ) -> (alerts: [UsageAlert], state: MetricAlertState) {
        var state = prior ?? MetricAlertState(cycleKey: dayKey)
        if state.cycleKey != dayKey {
            state = MetricAlertState(cycleKey: dayKey)   // new day → re-arm
        }
        guard budgetTokens > 0, todayTokens >= budgetTokens, !state.firedBurnRate else {
            return ([], state)
        }
        state.firedBurnRate = true
        let alert = UsageAlert(
            metric: metricName, kind: .budget,
            title: "Daily budget reached",
            body: "Today's Claude Code usage (≈ \(compactTokens(todayTokens)) tokens) crossed your \(compactTokens(budgetTokens))-token daily budget.")
        return ([alert], state)
    }

    /// Compact token count for the notification body ("12.4M", "34K", "900") —
    /// trailing-zero-trimmed so a 10M budget reads "10M", not "10.0M".
    public static func compactTokens(_ count: Int) -> String {
        func trim(_ v: Double, _ suffix: String) -> String {
            v == v.rounded()
                ? String(format: "%.0f%@", v, suffix)
                : String(format: "%.1f%@", v, suffix)
        }
        let n = Double(count)
        switch count {
        case 1_000_000_000...: return trim(n / 1_000_000_000, "B")
        case 1_000_000...: return trim(n / 1_000_000, "M")
        case 1_000...: return trim(n / 1_000, "K")
        default: return "\(count)"
        }
    }
}
