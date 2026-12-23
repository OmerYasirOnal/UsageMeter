import Foundation

/// Reads Claude's local usage limits from `<claudeDir>/.statusline-limits.json`
/// without touching macOS Keychain or making any network requests.
///
/// Works identically in direct and sandboxed Mac App Store builds (via the
/// user's granted `~/.claude` folder). Never prompts for a Keychain password.
public struct LocalClaudeLimitsClient: AccountUsageClient {
    private let claudeDirectory: @Sendable () -> URL?

    public init(claudeDirectory: @escaping @Sendable () -> URL?) {
        self.claudeDirectory = claudeDirectory
    }

    public var isAuthenticated: Bool {
        get async {
            guard let url = limitsFileURL() else { return false }
            return FileManager.default.fileExists(atPath: url.path)
        }
    }

    public func currentUsage() async throws -> AccountUsage? {
        guard let url = limitsFileURL(),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return Self.decode(data, now: Date())
    }

    private func limitsFileURL() -> URL? {
        guard let dir = claudeDirectory() else { return nil }
        return dir.appendingPathComponent(".statusline-limits.json", isDirectory: false)
    }

    /// Decodes `{ "five_hour": { "used_percentage" | "utilization", "resets_at" }, "seven_day": { ... } }`.
    public static func decode(_ data: Data, now: Date = Date()) -> AccountUsage? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let session = (root["five_hour"] as? [String: Any]).flatMap { parseMetric($0) }
        let weekly = (root["seven_day"] as? [String: Any]).flatMap { parseMetric($0) }
        let weeklyOpus = (root["seven_day_opus"] as? [String: Any]).flatMap { parseMetric($0) }
        let weeklyFable = (root["seven_day_fable"] as? [String: Any]).flatMap { parseMetric($0) }

        let usage = AccountUsage(
            session: session,
            weekly: weekly,
            weeklyOpus: weeklyOpus,
            weeklyFable: weeklyFable,
            spend: nil,
            fetchedAt: now
        )
        return usage.hasAnyMetric ? usage : nil
    }

    private static func parseMetric(_ dict: [String: Any]) -> UsageMetric? {
        let percent: Double
        if let used = number(dict["used_percentage"]) {
            percent = used
        } else if let util = number(dict["utilization"]) {
            percent = (util > 0 && util <= 1.0) ? util * 100.0 : util
        } else if let pct = number(dict["percent"]) {
            percent = pct
        } else {
            return nil
        }

        let resetDate = parseDate(dict["resets_at"] ?? dict["reset_at"])
        return UsageMetric(percent: max(0, percent), resetsAt: resetDate)
    }

    private static func parseDate(_ raw: Any?) -> Date? {
        if let ts = number(raw), ts > 1_000_000_000 {
            let seconds = ts > 10_000_000_000 ? ts / 1000.0 : ts
            return Date(timeIntervalSince1970: seconds)
        }
        if let str = raw as? String {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: str) { return d }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let d = iso.date(from: str) { return d }
        }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        return nil
    }
}
