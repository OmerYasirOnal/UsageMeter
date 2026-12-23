import Foundation

/// Decodes ChatGPT usage responses (`chatgpt.com/backend-api/wham/usage` and
/// Codex `rate_limits` payloads) into a normalized `ProviderUsage`.
///
/// Privacy hard rule: reads only usage percentages, window durations, reset
/// timestamps, and plan type. Never reads prompts or message content.
public enum ChatGPTUsageDecoder {
    public static func decode(_ data: Data, now: Date = Date()) -> ProviderUsage? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let planLabel = (root["plan_type"] as? String)
            .map { formatPlanLabel($0) }

        var metrics: [ProviderLimitMetric] = []

        // Shape 1: chatgpt.com/backend-api/wham/usage
        // { "plan_type": "plus", "rate_limit": { "primary_window": {...}, "secondary_window": {...} },
        //   "code_review_rate_limit": { "primary_window": {...} } }
        if let rateLimit = root["rate_limit"] as? [String: Any] {
            if let primary = rateLimit["primary_window"] as? [String: Any],
               let parsed = parseWindow(primary, defaultID: "chatgpt-primary", defaultLabel: "5-Hour Limit", now: now) {
                metrics.append(parsed)
            }
            if let secondary = rateLimit["secondary_window"] as? [String: Any],
               let parsed = parseWindow(secondary, defaultID: "chatgpt-secondary", defaultLabel: "Weekly Limit", now: now) {
                metrics.append(parsed)
            }
        }

        // Optional code review bucket on wham/usage.
        if let codeReview = root["code_review_rate_limit"] as? [String: Any],
           let primary = codeReview["primary_window"] as? [String: Any],
           let parsed = parseWindow(primary, defaultID: "chatgpt-code-review", defaultLabel: "Code Review", now: now) {
            metrics.append(parsed)
        }

        // Shape 2: Codex session rate_limits object
        // { "plan_type": "plus", "primary": { "used_percent": 86, "window_minutes": 300, "resets_at": 1797981476 },
        //   "secondary": { "used_percent": 90, "window_minutes": 10080, "resets_at": 1798352455 } }
        if metrics.isEmpty {
            let container = (root["rate_limits"] as? [String: Any]) ?? root
            if let primary = container["primary"] as? [String: Any],
               let parsed = parseWindow(primary, defaultID: "chatgpt-primary", defaultLabel: "5-Hour Limit", now: now) {
                metrics.append(parsed)
            }
            if let secondary = container["secondary"] as? [String: Any],
               let parsed = parseWindow(secondary, defaultID: "chatgpt-secondary", defaultLabel: "Weekly Limit", now: now) {
                metrics.append(parsed)
            }
        }

        guard !metrics.isEmpty else { return nil }
        return ProviderUsage(
            provider: .chatgpt,
            planLabel: planLabel,
            metrics: metrics,
            fetchedAt: now
        )
    }

    private static func parseWindow(
        _ dict: [String: Any],
        defaultID: String,
        defaultLabel: String,
        now: Date
    ) -> ProviderLimitMetric? {
        let percent: Double
        if let used = number(dict["used_percent"]) {
            percent = used
        } else if let util = number(dict["utilization"]) {
            percent = util
        } else if let remaining = number(dict["remaining_fraction"]) {
            percent = (1.0 - min(max(remaining, 0.0), 1.0)) * 100.0
        } else {
            return nil
        }

        let resetDate = parseResetDate(dict, now: now)
        let label = windowLabel(dict, fallback: defaultLabel)
        return ProviderLimitMetric(
            id: defaultID,
            label: label,
            metric: UsageMetric(percent: max(0, percent), resetsAt: resetDate)
        )
    }

    private static func windowLabel(_ dict: [String: Any], fallback: String) -> String {
        let seconds: Double?
        if let s = number(dict["limit_window_seconds"]) {
            seconds = s
        } else if let m = number(dict["window_minutes"]) {
            seconds = m * 60
        } else {
            seconds = nil
        }
        guard let seconds, seconds > 0 else { return fallback }
        if seconds >= 2 * 86_400 {
            let days = Int((seconds / 86_400).rounded())
            switch days {
            case 6...8: return "Weekly Limit"
            case 28...31: return "Monthly Limit"
            default: return "\(days)-Day Limit"
            }
        }
        let hours = Int((seconds / 3600).rounded())
        if hours >= 1 && hours <= 24 {
            return "\(hours)-Hour Limit"
        }
        return fallback
    }

    private static func parseResetDate(_ dict: [String: Any], now: Date) -> Date? {
        if let date = LimitValue.date(dict["reset_at"] ?? dict["resets_at"]) { return date }
        if let after = number(dict["reset_after_seconds"]), after > 0 {
            return now.addingTimeInterval(after)
        }
        return nil
    }

    private static func number(_ value: Any?) -> Double? { LimitValue.number(value) }

    private static func formatPlanLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst().lowercased()
    }
}
