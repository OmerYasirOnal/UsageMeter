import Foundation

/// Token analytics from local Codex CLI session logs
/// (`~/.codex/sessions/**/rollout-*.jsonl`).
///
/// Privacy hard rule: reads ONLY `session_meta.timestamp`/`cwd` (the project folder), `turn_context.model`,
/// `timestamp`, and the numeric `token_count` fields. Never prompts, tool
/// arguments, or message content.
///
/// Incremental like Source B: each session's running aggregate and byte offset
/// are persisted, so a refresh reads only appended bytes. Codex compresses older
/// sessions to `.jsonl.zst` (or moves them to `archived_sessions`); a session
/// read before that keeps its numbers.
public final class CodexUsageTracker: @unchecked Sendable {
    struct SessionState: Codable, Equatable {
        var stamp: FileStamp
        var parsedBytes = 0
        var parsedLines = 0
        var currentModel = "codex"
        var startedAt: Date?
        /// Working folder, to attribute the session to a project.
        var folder = ""
        var lastCumulativeTotal = -1
        var buckets: [DayExactModelUsage] = []
        /// Nil in a cache written before this was counted. Optional, so that such a
        /// cache still loads: compressed sessions could not be read again.
        var recent: RecentSpend?
    }

    struct Cache: Codable, Equatable {
        static let currentVersion = 2
        var version = Cache.currentVersion
        var timeZone: String
        /// Keyed by rollout name (stable across compression and archiving).
        var sessions: [String: SessionState] = [:]
    }

    private let cacheURL: URL
    private let calendar: Calendar
    private var cache: Cache?

    public init(directory: URL? = nil, calendar: Calendar = .autoupdatingCurrent) {
        self.cacheURL = (directory ?? UsageStore.defaultDirectory())
            .appendingPathComponent("codex-cache.json", isDirectory: false)
        self.calendar = calendar
    }

    /// Accepts either `~/.codex` or `~/.codex/sessions` (a sandbox grant may be
    /// limited to the latter).
    static func sessionRoots(for directory: URL) -> [URL] {
        if directory.lastPathComponent == "sessions" { return [directory] }
        return ["sessions", "archived_sessions"].map { directory.appendingPathComponent($0, isDirectory: true) }
    }

    public func refresh(codexDirectory: URL, now: Date = Date()) -> ProviderLocalStats? {
        let zone = calendar.timeZone.identifier
        let loaded = cache ?? load() ?? Cache(timeZone: zone)
        var next = loaded
        var readable: [String: ScannedFile] = [:]
        var compressed = Set<String>()

        for root in Self.sessionRoots(for: codexDirectory) {
            for file in Self.files(under: root) {
                let name = file.url.lastPathComponent
                if name.hasSuffix(".jsonl") {
                    readable[String(name.dropLast(6))] = file
                } else if name.hasSuffix(".jsonl.zst") {
                    compressed.insert(String(name.dropLast(10)))
                }
            }
        }
        guard !readable.isEmpty || !compressed.isEmpty || !loaded.sessions.isEmpty else { return nil }

        // Unreachable folder (revoked grant, unmounted volume): keep history.
        if !readable.isEmpty || !compressed.isEmpty {
            next.sessions = next.sessions.filter { readable[$0.key] != nil || compressed.contains($0.key) }
        }

        let zoneChanged = loaded.timeZone != zone
        next.timeZone = zone
        let recentStart = now.addingTimeInterval(-RecentSpend.reach)
        for (id, file) in readable {
            var previous = zoneChanged ? nil : next.sessions[id]
            // A recent session without its times of day is read once more, from the start.
            if previous?.recent == nil, file.modifiedAt >= recentStart { previous = nil }
            let stamp = FileStamp(modifiedAt: file.modifiedAt, size: file.size)
            if let previous, previous.stamp.size == stamp.size,
               abs(previous.stamp.modifiedAt.timeIntervalSince(stamp.modifiedAt)) < 1 {
                // Too old for any window: drop what was kept for them.
                if file.modifiedAt < recentStart, previous.recent != nil { next.sessions[id]?.recent = nil }
                continue
            }
            // Unreadable right now: keep what is known and try again next time.
            if let state = parse(file.url, stamp: stamp, resuming: previous) { next.sessions[id] = state }
        }

        if next != loaded { save(next) }
        cache = next
        return summarize(next, unreadable: compressed.subtracting(next.sessions.keys).count, now: now)
    }

    public func reset() {
        cache = nil
        try? FileManager.default.removeItem(at: cacheURL)
    }

    // MARK: - Parsing

    /// `onUsage` also reports each new reading with its time and model.
    func parse(_ url: URL, stamp: FileStamp, resuming previous: SessionState?,
               onUsage: (Date, String, TokenUsage) -> Void = { _, _, _ in }) -> SessionState? {
        var state: SessionState
        if let previous, stamp.size > previous.stamp.size, JSONLines.canResume(url, at: previous.parsedBytes) {
            state = previous
        } else {
            state = SessionState(stamp: stamp)
            state.recent = RecentSpend()
        }
        state.stamp = stamp

        var accumulator = DayExactModelAccumulator()
        for bucket in state.buckets {
            accumulator.add(day: bucket.day, modelID: bucket.modelID, usage: bucket.usage, count: bucket.recordCount)
        }
        let timestamps = TimestampParser()
        guard let progress = JSONLines.scan(
            url, fromByteOffset: state.parsedBytes, lineIndexBase: state.parsedLines,
            containingAny: ["\"turn_context\"", "\"token_count\"", "\"session_meta\""],
            body: { line, _, isTerminated in
            // An unterminated line is re-read once complete; counting it now
            // would count it twice.
            guard isTerminated,
                  let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let payload = object["payload"] as? [String: Any] else { return }
            let timestamp = timestamps.date(from: object["timestamp"] as? String)

            switch object["type"] as? String {
            case "session_meta":
                if state.folder.isEmpty { state.folder = Untrusted.text(payload["cwd"] as? String ?? "", max: Untrusted.maxPathLength) }
                if state.startedAt == nil {
                    state.startedAt = timestamps.date(from: payload["timestamp"] as? String) ?? timestamp
                }
            case "turn_context":
                if let model = payload["model"] as? String, !model.isEmpty { state.currentModel = Untrusted.text(model) }
            case "event_msg" where payload["type"] as? String == "token_count":
                guard let info = payload["info"] as? [String: Any], let timestamp else { return }
                if let total = Self.int((info["total_token_usage"] as? [String: Any])?["total_tokens"]) {
                    // Status refreshes repeat the previous cumulative total.
                    guard total != state.lastCumulativeTotal else { return }
                    state.lastCumulativeTotal = total
                }
                // History copied in from a parent session predates this one and
                // is counted there.
                if let startedAt = state.startedAt, timestamp < startedAt.addingTimeInterval(-1) { return }
                guard let usage = Self.usage(info["last_token_usage"]), usage.totalTokens > 0 else { return }
                let modelID = ModelDisplayName.normalizeID(state.currentModel)
                accumulator.add(day: self.day(timestamp), modelID: modelID, usage: usage)
                if timestamp >= stamp.modifiedAt.addingTimeInterval(-RecentSpend.reach) {
                    state.recent?.add(usage.totalTokens, at: timestamp)
                }
                onUsage(timestamp, modelID, usage)
            default:
                break
            }
        }) else { return nil }
        state.parsedBytes = progress.consumedBytes
        state.parsedLines = progress.consumedLines
        state.buckets = accumulator.buckets
        return state
    }

    /// OpenAI's `input_tokens` already includes cached reads and cache writes
    /// (`input + output == total`), so both are carved out of it.
    static func usage(_ value: Any?) -> TokenUsage? {
        guard let dict = value as? [String: Any] else { return nil }
        let input = int(dict["input_tokens"]) ?? 0
        let cached = min(input, int(dict["cached_input_tokens"]) ?? 0)
        let written = min(input - cached, int(dict["cache_write_input_tokens"]) ?? 0)
        return TokenUsage(inputTokens: input - cached - written,
                          cacheCreationTokens: written,
                          cacheReadTokens: cached,
                          outputTokens: int(dict["output_tokens"]) ?? 0)
    }

    private static func int(_ value: Any?) -> Int? { Untrusted.tokens(value) }

    private func day(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - Summary

    private func summarize(_ cache: Cache, unreadable: Int, now: Date) -> ProviderLocalStats {
        var total = TokenUsage.zero
        var records = 0
        var today = TokenUsage.zero
        let todayKey = day(now)
        var folders = DayFolderAccumulator()
        var recent = RecentSpend()
        for session in cache.sessions.values { if let part = session.recent { recent.merge(part) } }
        for (session, bucket) in cache.sessions.values.flatMap({ s in s.buckets.map { (s, $0) } }) {
            folders.add(day: bucket.day, folder: session.folder, modelID: bucket.modelID,
                        usage: bucket.usage, responses: bucket.recordCount)
            total += bucket.usage
            records += bucket.recordCount
            if bucket.day == todayKey { today += bucket.usage }
        }
        return ProviderLocalStats(
            provider: .chatgpt,
            total: total,
            today: today,
            sessionCount: cache.sessions.count,
            recordCount: records,
            unreadableSessionCount: unreadable,
            dailyByFolder: folders.buckets,
            recentSpend: recent
        )
    }

    // MARK: - Files

    static func files(under root: URL) -> [ScannedFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        return enumerator.compactMap { item -> ScannedFile? in
            guard let url = item as? URL,
                  let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            return ScannedFile(url: url, projectID: "", modifiedAt: values.contentModificationDate ?? .distantPast,
                               size: values.fileSize ?? 0)
        }
    }

    private func load() -> Cache? {
        guard let data = try? Data(contentsOf: cacheURL),
              let cache = try? JSONDecoder().decode(Cache.self, from: data),
              cache.version == Cache.currentVersion else { return nil }
        return cache
    }

    private func save(_ cache: Cache) {
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
    }
}
