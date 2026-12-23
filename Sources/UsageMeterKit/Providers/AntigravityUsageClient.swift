import Foundation

/// Runs `agy usage --json` and returns raw stdout bytes. Abstracted so the
/// client and decoder are 100% unit-testable without spawning a subprocess.
public protocol AntigravityCommandRunning: Sendable {
    var isInstalled: Bool { get async }
    func runUsageJSON() async throws -> Data?
}

/// Decodes the JSON output of `agy usage --json` into a normalized `ProviderUsage`.
///
/// AGY reports `remaining_fraction` in 0...1 (1.0 = untouched, 0.0 = exhausted).
/// We invert to `usedPercent = (1 - remaining_fraction) * 100` so every provider
/// in UsageMeter speaks the same "% used" language.
public enum AntigravityUsageDecoder {
    private struct CLIResponse: Decodable {
        var status: String?
        var command: CommandBlock?
    }

    private struct CommandBlock: Decodable {
        var name: String?
        var data: UsageData?
    }

    private struct UsageData: Decodable {
        var groups: [Group]?
    }

    private struct Group: Decodable {
        var name: String
        /// Decoded one by one: a bucket this version doesn't understand must not
        /// hide the ones it does.
        var buckets: [Bucket]

        private enum CodingKeys: String, CodingKey { case name, buckets }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decodeIfPresent(String.self, forKey: .name) ?? "AGY"
            buckets = try container.decodeIfPresent([Lenient<Bucket>].self, forKey: .buckets)?
                .compactMap(\.value) ?? []
        }
    }

    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    private struct Bucket: Decodable {
        var id: String
        var name: String?
        var window: String?
        var remaining_fraction: Double
        var reset_time: String?
    }

    public static func decode(_ data: Data, now: Date = Date()) -> ProviderUsage? {
        guard let jsonData = extractJSONPayload(from: data) else { return nil }
        guard let decoded = try? JSONDecoder().decode(CLIResponse.self, from: jsonData),
              let groups = decoded.command?.data?.groups, !groups.isEmpty else {
            return nil
        }
        if let status = decoded.status?.uppercased(), status != "SUCCESS" {
            return nil
        }

        let isoWithFractional = ISO8601DateFormatter()
        isoWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        var metrics: [ProviderLimitMetric] = []
        for group in groups {
            // Order 5h before weekly within each group so short-window limits lead.
            let orderedBuckets = group.buckets.sorted { lhs, rhs in
                windowSortRank(lhs.window) < windowSortRank(rhs.window)
            }
            for bucket in orderedBuckets {
                let clampedRemaining = min(max(bucket.remaining_fraction, 0.0), 1.0)
                let usedPercent = (1.0 - clampedRemaining) * 100.0
                let resetDate = bucket.reset_time.flatMap { raw -> Date? in
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return nil }
                    return isoWithFractional.date(from: trimmed) ?? isoPlain.date(from: trimmed)
                }
                let label = formatLabel(groupName: group.name, window: bucket.window, bucketName: bucket.name)
                metrics.append(ProviderLimitMetric(
                    id: "agy-\(bucket.id)",
                    label: label,
                    metric: UsageMetric(percent: usedPercent, resetsAt: resetDate)
                ))
            }
        }

        guard !metrics.isEmpty else { return nil }
        return ProviderUsage(
            provider: .antigravity,
            planLabel: nil,
            metrics: metrics,
            fetchedAt: now
        )
    }

    /// Tolerate any leading non-JSON log lines before the root `{` object.
    private static func extractJSONPayload(from data: Data) -> Data? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") { return Data(trimmed.utf8) }
        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}"),
              start <= end else { return nil }
        return Data(trimmed[start...end].utf8)
    }

    private static func windowSortRank(_ window: String?) -> Int {
        switch window?.lowercased() {
        case "5h", "five_hour", "session": return 0
        case "weekly", "7d", "seven_day": return 1
        default: return 2
        }
    }

    private static func formatLabel(groupName: String, window: String?, bucketName: String?) -> String {
        let shortGroup: String
        let lowerGroup = groupName.lowercased()
        if lowerGroup.contains("gemini") {
            shortGroup = "Gemini"
        } else if lowerGroup.contains("claude") || lowerGroup.contains("gpt") || lowerGroup.contains("3p") {
            shortGroup = "Claude / GPT"
        } else {
            shortGroup = groupName
        }

        let shortWindow: String
        switch window?.lowercased() {
        case "5h", "five_hour":
            shortWindow = "5-Hour"
        case "weekly", "7d", "seven_day":
            shortWindow = "Weekly"
        default:
            if let bucketName, !bucketName.isEmpty {
                shortWindow = bucketName.replacingOccurrences(of: " Limit Remaining", with: "")
            } else {
                shortWindow = window ?? "Limit"
            }
        }
        return "\(shortGroup) \(shortWindow)"
    }
}

/// Live client for Google Antigravity (AGY), backed by the local `agy usage --json` CLI.
public struct LiveAntigravityUsageClient: ProviderUsageClient {
    public let provider: AIProvider = .antigravity
    private let runner: any AntigravityCommandRunning

    public init(runner: any AntigravityCommandRunning) {
        self.runner = runner
    }

    public var isAvailable: Bool {
        get async { await runner.isInstalled }
    }

    public func currentUsage() async throws -> ProviderUsage? {
        guard await runner.isInstalled else { return nil }
        guard let data = try await runner.runUsageJSON() else { return nil }
        return AntigravityUsageDecoder.decode(data)
    }
}
