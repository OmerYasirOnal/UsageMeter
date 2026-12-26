import Foundation

/// A rolling 5-hour Claude Code usage window.
///
/// IMPORTANT: this is a *local estimate for Claude Code only*. Claude Code bills
/// in rolling 5-hour windows with boundaries aligned to the hour in UTC. The
/// authoritative account session/weekly percentages come from Source A, never this.
public struct UsageBlock: Codable, Sendable, Equatable, Identifiable {
    /// Block start (floored to the hour, UTC).
    public var start: Date
    /// Block end (`start` + 5h).
    public var end: Date
    public var usage: TokenUsage
    /// Whether `Date.now` falls inside `[start, end)`.
    public var isActive: Bool

    public var id: Date { start }

    public init(
        start: Date,
        end: Date,
        usage: TokenUsage = .zero,
        isActive: Bool = false
    ) {
        self.start = start
        self.end = end
        self.usage = usage
        self.isActive = isActive
    }

    /// Total tokens burned in the block.
    public var totalTokens: Int { usage.totalTokens }
}
