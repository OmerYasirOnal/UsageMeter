import Foundation

/// Parses Claude Code session JSONL into privacy-safe `UsageRecord`s.
///
/// Implements the Section 4.3 rules:
///  1. Read line by line; tolerate malformed/partial lines (skip, never crash).
///  2. Only process `assistant` records that contain `message.usage`.
///  3. Subagent (sidechain) records COUNT: they are separate API requests with
///     their own `requestId`, so they use quota and never duplicate the parent.
///  4. Carry a dedup id (prefer `requestId`, fall back to `uuid`); global dedup
///     happens in `DailyAggregator` so it spans files correctly.
///
/// Privacy: the only fields ever read are `type`, `requestId`, `uuid`,
/// `timestamp`, `message.model`, and `message.usage.*` (numeric token
/// counts only, incl. the nested `usage.cache_creation` TTL split). Message
/// content (`message.content`) is never touched.
/// The outcome of an incremental (offset-resumed) parse pass.
public struct IncrementalParseResult: Sendable, Equatable {
    public let records: [UsageRecord]
    /// Absolute offset of the first UNCONSUMED byte (start of the trailing
    /// partial line, if any) — feed this to the next call's `fromByteOffset`.
    public let parsedBytes: Int
    /// Newline-terminated lines consumed up to `parsedBytes` (absolute) —
    /// feed this to the next call's `lineIndexBase`.
    public let parsedLines: Int

    public init(records: [UsageRecord], parsedBytes: Int, parsedLines: Int) {
        self.records = records
        self.parsedBytes = parsedBytes
        self.parsedLines = parsedLines
    }
}

public struct JSONLParser: Sendable {
    public init() {}

    /// Parse a file on disk. Returns `[]` on read failure (never throws).
    public func parse(fileAt url: URL, projectID: String) -> [UsageRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return parse(data: data, projectID: projectID, source: url.lastPathComponent)
    }

    /// Incremental parse for append-only session logs: seek to `fromByteOffset`,
    /// parse the tail. Only newline-terminated lines are CONSUMED (offsets move
    /// past them); a trailing partial line is still parsed opportunistically —
    /// same completeness as the whole-file parse — but will be re-read next
    /// pass, and the aggregator's id-dedup drops the repeat. `lineIndexBase`
    /// keeps synthetic ids (`project/file#line`) identical to a one-shot parse.
    public func parseIncremental(
        fileAt url: URL,
        projectID: String,
        fromByteOffset offset: Int = 0,
        lineIndexBase: Int = 0
    ) -> IncrementalParseResult {
        let formatters = TimestampParser()
        let source = url.lastPathComponent
        var records: [UsageRecord] = []
        let progress = JSONLines.scan(
            url, fromByteOffset: offset, lineIndexBase: lineIndexBase, containingAny: ["\"usage\""]
        ) { line, index, _ in
            if let record = Self.record(from: line, lineIndex: index, projectID: projectID,
                                        source: source, timestamps: formatters) {
                records.append(record)
            }
        }
        return IncrementalParseResult(records: records,
                                      parsedBytes: progress?.consumedBytes ?? offset,
                                      parsedLines: progress?.consumedLines ?? lineIndexBase)
    }

    /// Parse raw JSONL bytes.
    /// - Parameter source: a short identifier (e.g. filename) used only to synthesize
    ///   a stable id for the rare record that has neither `requestId` nor `uuid`.
    /// - Parameter lineIndexBase: starting line index for synthetic ids (used by
    ///   `parseIncremental` so resumed passes number lines like a one-shot parse).
    public func parse(data: Data, projectID: String, source: String = "",
                      lineIndexBase: Int = 0) -> [UsageRecord] {
        let formatters = TimestampParser()
        return data.split(separator: 0x0A, omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            Self.record(from: Data(line), lineIndex: lineIndexBase + index, projectID: projectID,
                        source: source, timestamps: formatters)
        }
    }

    /// One line → one record, or nil for anything that isn't a dated assistant
    /// message with usage (malformed and partial lines included).
    private static func record(from line: Data, lineIndex: Int, projectID: String,
                               source: String, timestamps: TimestampParser) -> UsageRecord? {
        guard !line.isEmpty else { return nil }
        // Fall back to a lossy decode so one bad byte doesn't drop the record.
        let object = (try? JSONSerialization.jsonObject(with: line))
            ?? (try? JSONSerialization.jsonObject(with: Data(String(decoding: line, as: UTF8.self).utf8)))
        guard let dict = object as? [String: Any],
              (dict["type"] as? String) == "assistant",
              let message = dict["message"] as? [String: Any],
              let usageDict = message["usage"] as? [String: Any],
              // A record we cannot place in time would create a 1970 bucket.
              let timestamp = timestamps.date(from: dict["timestamp"] as? String) else { return nil }

        // Cache writes: prefer the legacy aggregate; the `cache_creation`
        // split object (ephemeral_5m/1h) is the forward-compatible source
        // and also tells us the 1h-TTL portion (billed 2x, not 1.25x).
        let legacyCacheWrite = int(usageDict["cache_creation_input_tokens"])
        var oneHourCacheWrite = 0
        var splitTotal = 0
        if let split = usageDict["cache_creation"] as? [String: Any] {
            oneHourCacheWrite = int(split["ephemeral_1h_input_tokens"])
            splitTotal = int(split["ephemeral_5m_input_tokens"]) + oneHourCacheWrite
        }
        let cacheWriteTotal = legacyCacheWrite > 0 ? legacyCacheWrite : splitTotal

        let usage = TokenUsage(
            inputTokens: int(usageDict["input_tokens"]),
            cacheCreationTokens: cacheWriteTotal,
            cacheCreation1hTokens: min(oneHourCacheWrite, cacheWriteTotal),
            cacheReadTokens: int(usageDict["cache_read_input_tokens"]),
            outputTokens: int(usageDict["output_tokens"])
        )

        // Dedup id (prefer requestId, then uuid). For the rare record with
        // neither, synthesize a per-(project, file, line) id so id-less records
        // can't collide across different inputs.
        let id: String
        if let requestID = dict["requestId"] as? String, !requestID.isEmpty {
            id = requestID
        } else if let uuid = dict["uuid"] as? String, !uuid.isEmpty {
            id = uuid
        } else {
            id = "\(projectID)/\(source)#\(lineIndex)"
        }

        return UsageRecord(id: id, model: (message["model"] as? String) ?? "unknown",
                           timestamp: timestamp, usage: usage, projectID: projectID)
    }

    /// Defensive int extraction: accepts Int, Double, or numeric NSNumber; else 0.
    private static func int(_ value: Any?) -> Int {
        if let n = value as? NSNumber { return n.intValue }
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        return 0
    }
}

/// ISO-8601 with or without fractional seconds. Built once per parse pass:
/// `ISO8601DateFormatter` is expensive to create.
struct TimestampParser {
    private let fractional: ISO8601DateFormatter
    private let plain: ISO8601DateFormatter

    init() {
        fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
    }

    func date(from string: String?) -> Date? {
        guard let string else { return nil }
        return fractional.date(from: string) ?? plain.date(from: string)
    }
}
