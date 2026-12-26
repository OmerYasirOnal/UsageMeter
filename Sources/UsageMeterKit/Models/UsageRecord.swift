import Foundation

/// One de-duplicatable Claude Code usage event, distilled to the privacy-safe minimum.
///
/// This is the *only* shape we persist from Source B. It contains no message
/// content — just the usage counts, the model string, a timestamp, the dedup id,
/// and the project it belongs to.
public struct UsageRecord: Sendable, Equatable, Hashable {
    /// Dedup identity, from `requestId`, else `message.id`, else `uuid`.
    public let id: ResponseID
    /// Raw model identifier as written by Claude Code (e.g. `claude-opus-4-8`).
    public let model: String
    /// Event timestamp (parsed from ISO-8601).
    public let timestamp: Date
    /// Token counts.
    public let usage: TokenUsage
    /// Project slug (the `~/.claude/projects/<slug>` folder name).
    public let projectID: String

    public init(
        id: String,
        model: String,
        timestamp: Date,
        usage: TokenUsage,
        projectID: String
    ) {
        self.init(id: ResponseID(id), timestamp: timestamp, model: model, projectID: projectID, usage: usage)
    }

    init(id: ResponseID, timestamp: Date, model: String, projectID: String, usage: TokenUsage) {
        self.id = id
        self.model = model
        self.timestamp = timestamp
        self.usage = usage
        self.projectID = projectID
    }

    public var family: ModelFamily { ModelFamily(modelIdentifier: model) }
}

extension Collection<UsageRecord> {
    /// One record per id, the one with the largest output count: the lines of a
    /// streamed response repeat its id, and the early ones can be partial.
    func uniqued() -> [UsageRecord] {
        var position: [ResponseID: Int] = [:]
        position.reserveCapacity(count)
        var result: [UsageRecord] = []
        result.reserveCapacity(count)
        for record in self {
            if let index = position[record.id] {
                if record.usage.outputTokens > result[index].usage.outputTokens { result[index] = record }
            } else {
                position[record.id] = result.count
                result.append(record)
            }
        }
        return result
    }
}
