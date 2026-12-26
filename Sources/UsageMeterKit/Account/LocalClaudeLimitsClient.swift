import Foundation

/// Claude limits: an optional live source (asking Claude Code itself), otherwise
/// the rate limits its status line saved through `StatusLineBridge`. No Keychain
/// and no credentials.
///
/// Every open Claude Code session rewrites the file with the limits it last saw,
/// so an idle session can briefly replace a newer reading with an older, lower
/// one. Within one window usage only grows, so a higher recent reading wins —
/// but only for `holdDuration`, in case limits are reset early on the server.
public final class LocalClaudeLimitsClient: AccountUsageClient, @unchecked Sendable {
    /// `.statusline-limits.json` is the same payload written by custom status
    /// lines that predate the bridge.
    /// Written by the status line that the direct download can set up.
    public static let statusLineFileName = "usagemeter-limits.json"
    public static let fileNames = [statusLineFileName, ".statusline-limits.json"]
    static let holdDuration: TimeInterval = 15 * 60
    /// The file only moves while Claude Code runs in a terminal; work in the desktop app
    /// leaves it behind. A three-day-old file once showed 40% while 88% was used.
    static let maximumFileAge: TimeInterval = 12 * 3600

    private let claudeDirectory: @Sendable () -> URL?
    private let live: @Sendable () async -> AccountUsage?
    private let clock: @Sendable () -> Date
    private let lock = NSLock()
    private var highest: [String: (metric: UsageMetric, seenAt: Date)] = [:]
    private var lastLiveAnswer: Date?

    public init(claudeDirectory: @escaping @Sendable () -> URL?,
                live: @escaping @Sendable () async -> AccountUsage? = { nil },
                clock: @escaping @Sendable () -> Date = { Date() }) {
        self.claudeDirectory = claudeDirectory
        self.live = live
        self.clock = clock
    }

    public func currentUsage() async throws -> AccountUsage? {
        if let usage = await live(), usage.hasAnyMetric {
            lock.withLock { lastLiveAnswer = clock() }
            return usage
        }
        let now = clock()
        // Older than the last live answer: nil, so that the engine keeps that answer for a while.
        let oldest = max(lock.withLock { lastLiveAnswer } ?? .distantPast, now.addingTimeInterval(-Self.maximumFileAge))
        guard let file = newestFile(), file.modifiedAt >= oldest, let data = try? Data(contentsOf: file.url) else { return nil }
        guard var usage = Self.decode(data, measuredAt: file.modifiedAt)?.droppingExpiredWindows(now: now) else {
            return nil
        }
        lock.withLock {
            usage.session = steady("session", usage.session, now: now)
            usage.weekly = steady("weekly", usage.weekly, now: now)
        }
        return usage
    }

    private func steady(_ key: String, _ metric: UsageMetric?, now: Date) -> UsageMetric? {
        guard let metric else { return nil }
        if let held = highest[key], !held.metric.isExpired(now: now),
           now.timeIntervalSince(held.seenAt) < Self.holdDuration,
           held.metric.percent > metric.percent,
           let a = held.metric.resetsAt, let b = metric.resetsAt, abs(a.timeIntervalSince(b)) < 600 {
            return held.metric
        }
        highest[key] = (metric, now)
        return metric
    }

    private func newestFile() -> (url: URL, modifiedAt: Date)? {
        guard let directory = claudeDirectory() else { return nil }
        return Self.fileNames.compactMap { name -> (URL, Date)? in
            let url = directory.appendingPathComponent(name, isDirectory: false)
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            return (attributes?[.modificationDate] as? Date).map { (url, $0) }
        }
        .max { $0.1 < $1.1 }
    }

    /// Decodes `{ "five_hour": { "used_percentage", "resets_at" }, "seven_day": … }`.
    /// Percentages are always 0...100, never fractions.
    public static func decode(_ data: Data, measuredAt: Date) -> AccountUsage? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func metric(_ key: String, length: TimeInterval) -> UsageMetric? {
            guard let window = root[key] as? [String: Any],
                  let percent = LimitValue.number(window["used_percentage"] ?? window["utilization"]) else { return nil }
            // Without a reset time, the reading is good for one window length.
            let resetsAt = LimitValue.date(window["resets_at"])
            return UsageMetric(percent: max(0, percent), resetsAt: resetsAt ?? measuredAt.addingTimeInterval(length))
        }
        let week: TimeInterval = 7 * 86_400
        let usage = AccountUsage(
            session: metric("five_hour", length: 5 * 3600),
            weekly: metric("seven_day", length: week),
            weeklyOpus: metric("seven_day_opus", length: week),
            weeklyFable: metric("seven_day_fable", length: week),
            fetchedAt: measuredAt
        )
        return usage.hasAnyMetric ? usage : nil
    }
}

/// Tolerant scalar parsing shared by the limit decoders.
enum LimitValue {
    static func number(_ value: Any?) -> Double? {
        (value as? NSNumber).map(\.doubleValue).flatMap { $0.isFinite ? $0 : nil }
    }

    /// Epoch seconds, epoch milliseconds, or ISO-8601.
    static func date(_ value: Any?) -> Date? {
        if let timestamp = number(value), timestamp > 1_000_000_000 {
            let seconds = timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp
            return seconds < 10_000_000_000 ? Date(timeIntervalSince1970: seconds) : nil
        }
        return TimestampParser().date(from: value as? String)
    }
}
