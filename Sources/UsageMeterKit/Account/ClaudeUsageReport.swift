import Foundation

/// Decodes the plan limits printed by Claude Code's own `/usage` command
/// (`claude -p "/usage" --output-format stream-json --verbose`).
///
/// This output is not documented, so callers must treat it as optional: check
/// `isSupported(version:)` first, stop using it when `usedModel` is true, and
/// keep the status line file as the fallback.
public enum ClaudeUsageReport {
    public struct Result: Sendable, Equatable {
        public var usage: AccountUsage?
        /// The command reached a model instead of being answered locally. It then
        /// costs the user tokens and must not be repeated.
        public var usedModel: Bool
    }

    /// The oldest version checked to answer `/usage` without calling a model.
    static let minimumVersion = [2, 1, 352]

    /// `text` is the output of `claude --version`, e.g. "2.1.355 (Claude Code)".
    public static func isSupported(version text: String) -> Bool {
        let parts = text.split(separator: " ").first?.split(separator: ".").compactMap { Int($0) } ?? []
        return parts.count == 3 && !parts.lexicographicallyPrecedes(minimumVersion)
    }

    public static func decode(_ output: Data, now: Date = Date()) -> Result {
        var result = Result(usage: nil, usedModel: false)
        for line in output.split(separator: UInt8(ascii: "\n")) {
            guard let object = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            if let turns = LimitValue.number(object["num_turns"]), turns > 0 { result.usedModel = true }
            if let report = object["usage_report"] as? [String: Any],
               let limits = (report["rate_limits"] as? [String: Any])?["limits"] as? [[String: Any]] {
                result.usage = usage(from: limits, now: now)
            }
        }
        return result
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
