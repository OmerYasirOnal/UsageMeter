import Foundation
import os

/// One day of one exact model version.
public struct DayExactModelUsage: Codable, Sendable, Equatable {
    public var day: String          // "yyyy-MM-dd", local calendar
    public var modelID: String
    public var usage: TokenUsage
    public var recordCount: Int

    public init(day: String, modelID: String, usage: TokenUsage, recordCount: Int) {
        self.day = day
        self.modelID = modelID
        self.usage = usage
        self.recordCount = recordCount
    }
}

struct DayExactModelAccumulator {
    private var storage: [String: [String: DayExactModelUsage]] = [:]

    mutating func add(day: String, modelID: String, usage: TokenUsage, count: Int = 1) {
        var bucket = storage[day]?[modelID]
            ?? DayExactModelUsage(day: day, modelID: modelID, usage: .zero, recordCount: 0)
        bucket.usage += usage
        bucket.recordCount += count
        storage[day, default: [:]][modelID] = bucket
    }

    var buckets: [DayExactModelUsage] {
        storage.values.flatMap(\.values).sorted { ($0.day, $0.modelID) < ($1.day, $1.modelID) }
    }
}

/// Local session analytics for an external provider (e.g. Codex / ChatGPT).
public struct ProviderLocalStats: Codable, Sendable, Equatable {
    public var provider: AIProvider
    public var total: TokenUsage
    public var today: TokenUsage
    public var sessionCount: Int
    public var recordCount: Int
    /// Sessions the provider's CLI has compressed before UsageMeter could read
    /// them; their tokens are missing from the totals and the UI says so.
    public var unreadableSessionCount: Int
    /// Per-day buckets by working folder and exact model.
    public var dailyByFolder: [DayFolderUsage]
    /// The last days by time of day, for the limit windows.
    public var recentSpend: RecentSpend

    public init(
        provider: AIProvider,
        total: TokenUsage = .zero,
        today: TokenUsage = .zero,
        sessionCount: Int = 0,
        recordCount: Int = 0,
        unreadableSessionCount: Int = 0,
        dailyByFolder: [DayFolderUsage] = [],
        recentSpend: RecentSpend = RecentSpend()
    ) {
        self.recentSpend = recentSpend
        self.provider = provider
        self.total = total
        self.today = today
        self.sessionCount = sessionCount
        self.recordCount = recordCount
        self.unreadableSessionCount = unreadableSessionCount
        self.dailyByFolder = dailyByFolder
    }

    public var hasData: Bool { total.totalTokens > 0 || recordCount > 0 }
}

/// Normalizes raw model strings into clean, version-preserving identifiers and
/// display labels so "Claude Opus 5.5" and "Claude Opus 5.6" stay distinct.
public enum ModelDisplayName {
    /// Reduce provider-specific spellings of one model to a single id while
    /// keeping its version: `claude-opus-4-6-20251101`, Bedrock's
    /// `us.anthropic.claude-opus-4-6-20251101-v1:0`, Vertex's
    /// `claude-opus-4-6@20251101` and Claude Code's `claude-opus-4-6[1m]` all
    /// become `claude-opus-4-6`.
    public static func normalizeID(_ raw: String) -> String { ids.value(for: raw, normalized) }

    /// There are only a handful of models, but these run for every record and row.
    private static let ids = Memo()
    private static let labels = Memo()

    private final class Memo: Sendable {
        private let known = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

        func value(for key: String, _ make: (String) -> String) -> String {
            if let value = known.withLock({ $0[key] }) { return value }
            let value = make(key)
            if key.utf8.count <= Untrusted.maxNameLength {
                known.withLock { if $0.count < 500 { $0[key] = value } }
            }
            return value
        }
    }

    private static func normalized(_ raw: String) -> String {
        var id = Untrusted.text(raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !id.isEmpty else { return "unknown" }
        if let slash = id.lastIndex(of: "/") { id = String(id[id.index(after: slash)...]) }
        for pattern in [#"^([a-z-]+\.)?anthropic\."#, #"\[[^\]]*\]$"#, #"-v\d+(:\d+)?$"#,
                        #"@.*$"#, #"-\d{8}$"#, #"-\d{4}-\d{2}-\d{2}$"#] {
            id = id.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return id.isEmpty ? "unknown" : id
    }

    /// Format a raw or normalized model identifier into a crisp human label.
    /// Examples:
    ///   - `claude-opus-4-6-20251101` → `Claude Opus 4.6`
    ///   - `claude-opus-5-5` → `Claude Opus 5.5`
    ///   - `claude-sonnet-4-5` → `Claude Sonnet 4.5`
    ///   - `gpt-6.3-astra` → `GPT-6.3 Astra`
    ///   - `gpt-6-luna` → `GPT-6 Luna`
    ///   - `codex-auto-review` → `Codex Auto Review`
    public static func format(_ raw: String) -> String { labels.value(for: raw, formatted) }

    private static func formatted(_ raw: String) -> String {
        let norm = normalizeID(raw)
        if norm == "<synthetic>" || norm == "unknown" { return "Other" }

        let parts = norm.split(separator: "-").map(String.init)
        guard !parts.isEmpty else { return raw }

        // Claude pattern: claude-<family>-<major>-<minor> or claude-<major>-<minor>-<family>
        if parts.first == "claude" {
            var tokens: [String] = ["Claude"]
            var i = 1
            while i < parts.count {
                let p = parts[i]
                // Merge consecutive single/two-digit numbers: "4", "6" → "4.6"
                if i + 1 < parts.count,
                   p.allSatisfy(\.isNumber), p.count <= 2,
                   parts[i + 1].allSatisfy(\.isNumber), parts[i + 1].count <= 2 {
                    tokens.append("\(p).\(parts[i + 1])")
                    i += 2
                } else {
                    tokens.append(capitalizeToken(p))
                    i += 1
                }
            }
            return tokens.joined(separator: " ")
        }

        // GPT pattern: gpt-6.3-astra → GPT-6.3 Astra, gpt-5-4 → GPT-5.4
        if parts.first == "gpt", parts.count >= 2 {
            var version = parts[1]
            var nextIdx = 2
            if nextIdx < parts.count,
               version.allSatisfy(\.isNumber),
               parts[nextIdx].allSatisfy(\.isNumber), parts[nextIdx].count <= 2 {
                version += ".\(parts[nextIdx])"
                nextIdx += 1
            }
            let tail = parts[nextIdx...].map(capitalizeToken).joined(separator: " ")
            return tail.isEmpty ? "GPT-\(version)" : "GPT-\(version) \(tail)"
        }

        // Generic fallback: join capitalized tokens, merging numeric pairs.
        var out: [String] = []
        var i = 0
        while i < parts.count {
            let p = parts[i]
            if i + 1 < parts.count,
               p.allSatisfy(\.isNumber), p.count <= 2,
               parts[i + 1].allSatisfy(\.isNumber), parts[i + 1].count <= 2 {
                out.append("\(p).\(parts[i + 1])")
                i += 2
            } else {
                out.append(capitalizeToken(p))
                i += 1
            }
        }
        return out.joined(separator: " ")
    }

    private static func capitalizeToken(_ token: String) -> String {
        switch token.lowercased() {
        case "gpt": return "GPT"
        case "ai": return "AI"
        case "mini": return "Mini"
        case "pro": return "Pro"
        case "max": return "Max"
        default:
            guard let first = token.first else { return token }
            return first.uppercased() + token.dropFirst()
        }
    }
}
