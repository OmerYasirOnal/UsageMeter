import Testing
import Foundation
@testable import UsageMeterKit
@testable import UsageMeterDirect

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("um-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.resolvingSymlinksInPath()
}

private func write(_ lines: [String], to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
}

private func append(_ line: String, to url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((line + "\n").utf8))
}

// MARK: - Claude Code source

private func claudeLine(_ id: String, at timestamp: String, output: Int, model: String = "claude-opus-4-8") -> String {
    #"{"type":"assistant","requestId":"\#(id)","timestamp":"\#(timestamp)","message":{"model":"\#(model)","usage":{"output_tokens":\#(output)}}}"#
}

@Suite struct ClaudeCodeSourceTests {
    @Test func subagentTokensCountButNotAsSessions() throws {
        let root = try temporaryDirectory(), store = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: store) }
        try write([claudeLine("main", at: "2026-06-30T10:00:00Z", output: 100)],
                  to: root.appendingPathComponent("p/s1.jsonl"))
        try write([claudeLine("sub", at: "2026-06-30T10:01:00Z", output: 40)],
                  to: root.appendingPathComponent("p/s1/subagents/agent.jsonl"))

        let source = LocalClaudeCodeSource(store: UsageStore(directory: store), calendar: utcCalendar())
        let stats = source.refresh(roots: [root], now: TestTime.date("2026-06-30T10:05:00Z"))
        #expect(stats.total.outputTokens == 140)
        #expect(stats.sessionCount == 1)
    }

    @Test func activeBlockEndsOnTheClockWithoutFileChanges() throws {
        let root = try temporaryDirectory(), store = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: store) }
        try write([claudeLine("a", at: "2026-06-30T10:10:00Z", output: 1)], to: root.appendingPathComponent("p/s.jsonl"))
        let source = LocalClaudeCodeSource(store: UsageStore(directory: store), calendar: utcCalendar())

        #expect(source.refresh(roots: [root], now: TestTime.date("2026-06-30T10:20:00Z")).activeBlock != nil)
        #expect(source.refresh(roots: [root], now: TestTime.date("2026-06-30T16:00:00Z")).activeBlock == nil)
        #expect(source.cachedStats(now: TestTime.date("2026-06-30T16:00:00Z")).activeBlock == nil)
    }

    @Test func deletedCacheFileIsRebuiltInFull() throws {
        let root = try temporaryDirectory(), directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: directory) }
        let file = root.appendingPathComponent("p/a.jsonl")
        try write([claudeLine("a", at: "2026-06-30T10:00:00Z", output: 1)], to: file)
        try write([claudeLine("b", at: "2026-06-30T10:00:00Z", output: 2)], to: root.appendingPathComponent("p/b.jsonl"))
        let store = UsageStore(directory: directory)
        let source = LocalClaudeCodeSource(store: store, calendar: utcCalendar())
        let now = TestTime.date("2026-06-30T11:00:00Z")
        _ = source.refresh(roots: [root], now: now)

        try FileManager.default.removeItem(at: store.fileURL)
        try append(claudeLine("c", at: "2026-06-30T10:30:00Z", output: 4), to: file)
        #expect(source.refresh(roots: [root], now: now).total.outputTokens == 7)
    }

    @Test func unwritableCacheKeepsHistoryInMemory() throws {
        let root = try temporaryDirectory(), directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: directory) }
        // A file where the store expects a directory makes every save fail.
        let blocked = directory.appendingPathComponent("blocked")
        try Data("x".utf8).write(to: blocked)
        let file = root.appendingPathComponent("p/a.jsonl")
        try write([claudeLine("a", at: "2026-06-30T10:00:00Z", output: 1)], to: file)
        let source = LocalClaudeCodeSource(store: UsageStore(directory: blocked), calendar: utcCalendar())
        let now = TestTime.date("2026-06-30T11:00:00Z")
        #expect(source.refresh(roots: [root], now: now).total.outputTokens == 1)
        try append(claudeLine("b", at: "2026-06-30T10:30:00Z", output: 2), to: file)
        #expect(source.refresh(roots: [root], now: now).total.outputTokens == 3)
    }

    @Test func dailyBucketsUseOneIDPerModel() throws {
        let stats = DailyAggregator(calendar: utcCalendar()).aggregate(
            records: [makeRecord(id: "1", model: "claude-opus-4-8", at: "2026-06-29T10:00:00Z", output: 5),
                      makeRecord(id: "2", model: "claude-opus-4-8-20260101", at: "2026-06-30T10:00:00Z", output: 7)],
            now: TestTime.date("2026-06-30T12:00:00Z"), totalSessions: 1)
        #expect(stats.dailyByFolder.map(\.usage.outputTokens) == [5, 7])
        #expect(Set(stats.dailyByFolder.map(\.modelID)) == ["claude-opus-4-8"])
    }
}

// MARK: - Codex

private func tokenCount(at timestamp: String, total: Int, input: Int, cached: Int = 0, written: Int = 0, output: Int) -> String {
    #"{"timestamp":"\#(timestamp)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"cache_write_input_tokens":\#(written),"output_tokens":\#(output)}}}}"#
}

private func turn(_ model: String, at timestamp: String = "2026-12-22T10:00:00Z") -> String {
    #"{"timestamp":"\#(timestamp)","type":"turn_context","payload":{"model":"\#(model)"}}"#
}

@Suite struct CodexUsageTrackerTests {
    private let now = TestTime.date("2026-12-22T12:00:00Z")

    private func tracker(_ directory: URL) -> CodexUsageTracker {
        CodexUsageTracker(directory: directory, calendar: utcCalendar())
    }

    @Test func splitsInputByModelAndSkipsRepeatedTotals() throws {
        let codex = try temporaryDirectory(), cache = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: codex); try? FileManager.default.removeItem(at: cache) }
        let event = tokenCount(at: "2026-12-22T10:01:00Z", total: 1000, input: 800, cached: 600, written: 100, output: 200)
        try write([turn("gpt-6.3-astra"), event, event, turn("gpt-6-luna"),
                   tokenCount(at: "2026-12-22T11:00:00Z", total: 1500, input: 400, cached: 100, output: 100)],
                  to: codex.appendingPathComponent("sessions/2026/12/22/rollout-a.jsonl"))

        let stats = try #require(tracker(cache).refresh(codexDirectory: codex, now: now))
        #expect(stats.recordCount == 2)
        #expect(stats.total.totalTokens == 1500)   // input + output, nothing counted twice
        let astra = try #require(stats.dailyByFolder.first { $0.modelID == "gpt-6.3-astra" })
        #expect(astra.usage == TokenUsage(inputTokens: 100, cacheCreationTokens: 100, cacheReadTokens: 600, outputTokens: 200))
    }

    @Test func aCacheWithoutTimesOfDayIsReadAgainForRecentSessions() throws {
        let codex = try temporaryDirectory(), cache = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: codex); try? FileManager.default.removeItem(at: cache) }
        try write([turn("gpt-6"), tokenCount(at: "2026-12-22T10:01:00Z", total: 10, input: 8, output: 2)],
                  to: codex.appendingPathComponent("sessions/rollout-a.jsonl"))
        let start = TestTime.date("2026-12-22T10:00:00Z")
        #expect(tracker(cache).refresh(codexDirectory: codex, now: now)?.recentSpend.tokens(since: start) == 10)

        // What an earlier version wrote: the same cache without the new field.
        let url = cache.appendingPathComponent("codex-cache.json")
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        object["sessions"] = (object["sessions"] as? [String: [String: Any]])?.mapValues { $0.filter { $0.key != "recent" } }
        try JSONSerialization.data(withJSONObject: object).write(to: url)

        let stats = tracker(cache).refresh(codexDirectory: codex, now: now)
        #expect(stats?.recentSpend.tokens(since: start) == 10)
        #expect(stats?.total.totalTokens == 10)   // not counted a second time
    }

    @Test func resumesFromTheCacheAndKeepsCompressedSessions() throws {
        let codex = try temporaryDirectory(), cache = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: codex); try? FileManager.default.removeItem(at: cache) }
        let file = codex.appendingPathComponent("sessions/rollout-a.jsonl")
        try write([turn("gpt-6"), tokenCount(at: "2026-12-22T10:01:00Z", total: 10, input: 8, output: 2)], to: file)
        #expect(tracker(cache).refresh(codexDirectory: codex, now: now)?.total.totalTokens == 10)

        // A new instance (relaunch) reads only the appended event and still knows the model.
        try append(tokenCount(at: "2026-12-22T10:02:00Z", total: 15, input: 4, output: 1), to: file)
        let resumed = try #require(tracker(cache).refresh(codexDirectory: codex, now: now))
        #expect(resumed.total.totalTokens == 15)
        #expect(resumed.dailyByFolder.map(\.modelID) == ["gpt-6"])

        // Codex compresses it; another session was compressed before we ever saw it.
        try FileManager.default.moveItem(at: file, to: codex.appendingPathComponent("sessions/rollout-a.jsonl.zst"))
        try Data("z".utf8).write(to: codex.appendingPathComponent("sessions/rollout-old.jsonl.zst"))
        let compressed = try #require(tracker(cache).refresh(codexDirectory: codex, now: now))
        #expect(compressed.total.totalTokens == 15)
        #expect(compressed.unreadableSessionCount == 1)
    }

    @Test func ignoresHistoryCopiedFromAParentSession() throws {
        let codex = try temporaryDirectory(), cache = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: codex); try? FileManager.default.removeItem(at: cache) }
        try write([#"{"timestamp":"2026-12-22T10:00:00Z","type":"session_meta","payload":{"timestamp":"2026-12-22T10:00:00Z"}}"#,
                   tokenCount(at: "2026-12-21T09:00:00Z", total: 100, input: 90, output: 10),
                   tokenCount(at: "2026-12-22T10:05:00Z", total: 107, input: 5, output: 2)],
                  to: codex.appendingPathComponent("sessions/rollout-child.jsonl"))
        #expect(tracker(cache).refresh(codexDirectory: codex, now: now)?.total.totalTokens == 7)
    }

    @Test func rateLimitsKeepTheirMeasurementTimeAndPreferTheMainLimit() throws {
        let codex = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: codex) }
        func limits(_ id: String, _ percent: Int, at timestamp: String) -> String {
            #"{"timestamp":"\#(timestamp)","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"\#(id)","primary":{"used_percent":\#(percent),"window_minutes":300,"resets_at":1798000000}}}}"#
        }
        try write([limits("codex", 20, at: "2026-12-22T10:00:00Z"), limits("codex", 30, at: "2026-12-22T11:00:00Z"),
                   limits("other", 99, at: "2026-12-22T11:01:00Z")],
                  to: codex.appendingPathComponent("sessions/rollout-a.jsonl"))
        // Granting only the sessions folder works too.
        let usage = try #require(CodexRateLimitReader.latest(in: codex.appendingPathComponent("sessions")))
        #expect(usage.metrics.first?.metric.displayPercent == 30)
        #expect(usage.fetchedAt == TestTime.date("2026-12-22T11:00:00Z"))
        #expect(usage.metrics.count == 2)
    }

    @Test func labelsWindowsByTheirRealLength() {
        func label(_ minutes: Int) -> String? {
            ChatGPTUsageDecoder.decode(Data(#"{"primary":{"used_percent":1,"window_minutes":\#(minutes)}}"#.utf8))?.metrics.first?.label
        }
        #expect(label(300) == "5-Hour Limit")
        #expect(label(10_080) == "Weekly Limit")
        #expect(label(43_200) == "Monthly Limit")
        #expect(label(4_320) == "3-Day Limit")
    }
}

// MARK: - Claude limits file

private final class TestClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private final class LiveAnswers: @unchecked Sendable {
    private var answers: [AccountUsage]
    init(_ answers: [AccountUsage]) { self.answers = answers }
    func next() -> AccountUsage? { answers.isEmpty ? nil : answers.removeFirst() }
}

@Suite struct LocalClaudeLimitsClientTests {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    private func save(_ percent: Double, resetsIn: TimeInterval, to directory: URL, modified: Date,
                      name: String = StatusLineBridge.limitsFileName) throws {
        let url = directory.appendingPathComponent(name)
        let reset = Int(start.addingTimeInterval(resetsIn).timeIntervalSince1970)
        try Data(#"{"five_hour":{"used_percentage":\#(percent),"resets_at":\#(reset)}}"#.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    @Test func readsTheNewestFileWithItsRealAge() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = TestClock(start)
        let client = LocalClaudeLimitsClient(claudeDirectory: { directory }, clock: { clock.now })
        #expect(try await client.currentUsage() == nil)

        try save(80, resetsIn: 3600, to: directory, modified: start.addingTimeInterval(-900), name: ".statusline-limits.json")
        // 0.6 means 0.6 %, never 60 %.
        try save(0.6, resetsIn: 3600, to: directory, modified: start.addingTimeInterval(-300))
        let usage = try await client.currentUsage()
        #expect(usage?.session?.percent == 0.6)
        #expect(usage?.fetchedAt == start.addingTimeInterval(-300))
    }

    @Test func dropsWindowsThatAlreadyReset() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try save(95, resetsIn: -60, to: directory, modified: start.addingTimeInterval(-3600))
        let now = start
        let client = LocalClaudeLimitsClient(claudeDirectory: { directory }, clock: { now })
        #expect(try await client.currentUsage() == nil)
    }

    @Test func anOldFileNeverReplacesALiveAnswer() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = TestClock(start)
        let answers = LiveAnswers([AccountUsage(weekly: UsageMetric(percent: 88))])
        let client = LocalClaudeLimitsClient(claudeDirectory: { directory }, live: { answers.next() }, clock: { clock.now })
        try save(40, resetsIn: 86_400, to: directory, modified: start.addingTimeInterval(-3600))
        #expect(try await client.currentUsage()?.weekly?.percent == 88)
        // The next live question fails: no answer is better than the older file.
        clock.now = start.addingTimeInterval(60)
        #expect(try await client.currentUsage() == nil)
        try save(41, resetsIn: 86_400, to: directory, modified: start.addingTimeInterval(50))
        #expect(try await client.currentUsage()?.session?.percent == 41)
    }

    @Test func aFileLeftBehindForDaysIsNotShown() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = start
        let client = LocalClaudeLimitsClient(claudeDirectory: { directory }, clock: { now })
        try save(40, resetsIn: 86_400, to: directory, modified: start.addingTimeInterval(-3 * 86_400))
        #expect(try await client.currentUsage() == nil)
    }

    @Test func idleSessionCannotLowerARecentReading() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = TestClock(start)
        let client = LocalClaudeLimitsClient(claudeDirectory: { directory }, clock: { clock.now })
        try save(50, resetsIn: 7200, to: directory, modified: start)
        _ = try await client.currentUsage()
        try save(30, resetsIn: 7200, to: directory, modified: start.addingTimeInterval(60))
        clock.now = start.addingTimeInterval(60)
        #expect(try await client.currentUsage()?.session?.percent == 50)
        // After a while the lower value is believed (limits can be reset early).
        clock.now = start.addingTimeInterval(20 * 60)
        #expect(try await client.currentUsage()?.session?.percent == 30)
    }
}

// MARK: - Engine

@Suite struct EngineSourceSelectionTests {
    private struct FixedAccount: AccountUsageClient {
        let usage: AccountUsage
        func currentUsage() async throws -> AccountUsage? { usage }
    }

    @Test func disabledProvidersAreNotRead() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let client = CountingAccountClient(usage: AccountUsage(session: UsageMetric(percent: 1)))
        let engine = DataEngine(
            configuration: EngineConfiguration(projectRoots: [], enabledProviders: [.chatgpt]),
            recordStore: UsageStore(directory: directory), statusStore: StatusStore(directory: directory),
            statusClient: StubStatusClient(error: StatusClientError.badStatus(503)), accountClient: client)
        #expect(await engine.refreshAll().account == nil)
        #expect(client.calls == 0)
    }

    @Test func keepsMeasurementTimeAndDropsExpiredWindows() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let measured = now.addingTimeInterval(-1200)
        let engine = DataEngine(
            configuration: EngineConfiguration(projectRoots: []),
            recordStore: UsageStore(directory: directory), statusStore: StatusStore(directory: directory),
            statusClient: StubStatusClient(error: StatusClientError.badStatus(503)),
            accountClient: FixedAccount(usage: AccountUsage(
                session: UsageMetric(percent: 90, resetsAt: now.addingTimeInterval(30)),
                weekly: UsageMetric(percent: 40, resetsAt: now.addingTimeInterval(86_400)),
                fetchedAt: measured)))
        let first = await engine.refreshAccount(now: now)
        #expect(first?.fetchedAt == measured)
        #expect(first?.bindingMetric?.name == "Session")
        // Served from the throttle cache, but the session window has reset meanwhile.
        let second = await engine.refreshAccount(now: now.addingTimeInterval(45))
        #expect(second?.session == nil)
        #expect(second?.weekly?.percent == 40)
    }
}
