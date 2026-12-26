import Foundation

/// The plan limits as Claude Code itself reports them, asked for with the `get_usage`
/// control request of its stream-json mode (`claude -p --input-format stream-json`).
/// No message is sent, so no model is called and no tokens are spent.
///
/// The request is not documented for this use, so callers must treat it as optional:
/// check `isSupported(version:)` first and keep the status line file as the fallback.
public enum ClaudeUsageReport {
    /// One line for the tool's input. `skip_behaviors` leaves out the "what's
    /// contributing to your usage" part, which reads every local session log: with a
    /// long history that was 8 seconds of processor time per question, against 0.3.
    public static let request = #"{"type":"control_request","request_id":"usagemeter","request":{"subtype":"get_usage","skip_behaviors":true}}"#
    /// Appears in the line that answers it.
    public static let answerMarker = #""control_response""#

    /// The oldest version this was checked on.
    static let minimumVersion = [2, 1, 355]

    /// `text` is the output of `claude --version`, e.g. "2.1.355 (Claude Code)".
    public static func isSupported(version text: String) -> Bool {
        let parts = text.split(separator: " ").first?.split(separator: ".").compactMap { Int($0) } ?? []
        return parts.count == 3 && !parts.lexicographicallyPrecedes(minimumVersion)
    }

    /// The limits in the answering line; nil when signed out, without a plan, or when
    /// the request was refused.
    public static func decode(_ line: Data, now: Date = Date()) -> AccountUsage? {
        guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              object["type"] as? String == "control_response",
              let response = (object["response"] as? [String: Any])?["response"] as? [String: Any],
              let report = response["rate_limits"] as? [String: Any] else { return nil }
        // Some replies leave the list out and carry the same numbers window by window.
        if let limits = report["limits"] as? [[String: Any]] { return usage(from: limits, now: now) }
        return usage(windows: report, now: now)
    }

    private static func usage(windows report: [String: Any], now: Date) -> AccountUsage? {
        func metric(_ value: Any?) -> UsageMetric? {
            guard let window = value as? [String: Any], let percent = LimitValue.number(window["utilization"]) else { return nil }
            return UsageMetric(percent: max(0, percent), resetsAt: LimitValue.date(window["resets_at"]))
        }
        var usage = AccountUsage(session: metric(report["five_hour"]), weekly: metric(report["seven_day"]), fetchedAt: now)
        usage.weeklyOpus = metric(report["seven_day_opus"])
        for window in report["model_scoped"] as? [[String: Any]] ?? [] {
            switch (window["display_name"] as? String)?.lowercased() {
            case "opus": usage.weeklyOpus = metric(window)
            case "fable": usage.weeklyFable = metric(window)
            default: break
            }
        }
        return usage.hasAnyMetric ? usage : nil
    }

    private static func usage(from limits: [[String: Any]], now: Date) -> AccountUsage? {
        var usage = AccountUsage(fetchedAt: now)
        for limit in limits {
            guard let percent = LimitValue.number(limit["percent"]) else { continue }
            let metric = UsageMetric(percent: max(0, percent), resetsAt: LimitValue.date(limit["resets_at"]))
            switch limit["kind"] as? String {
            case "session": usage.session = metric
            case "weekly_all": usage.weekly = metric
            case "weekly_scoped":
                let model = (limit["scope"] as? [String: Any])?["model"] as? [String: Any]
                switch (model?["display_name"] as? String)?.lowercased() {
                case "opus": usage.weeklyOpus = metric
                case "fable": usage.weeklyFable = metric
                default: break
                }
            default: break
            }
        }
        return usage.hasAnyMetric ? usage : nil
    }
}
