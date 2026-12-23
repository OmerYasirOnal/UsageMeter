import Foundation
import Testing
@testable import UsageMeterKit

/// Counting that must survive real log folders: streamed lines, copies, files that
/// can't be read for a moment, folders inside each other.
@Suite("Log counting")
struct LogCountingTests {
    private final class Folder {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("um-count-\(UUID().uuidString)", isDirectory: true).resolvingSymlinksInPath()
        let source: LocalClaudeCodeSource
        let store: UsageStore
        private var tick = 0

        init() throws {
            store = UsageStore(directory: root.appendingPathComponent("store", isDirectory: true))
            source = LocalClaudeCodeSource(store: store, calendar: utcCalendar())
            try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        }
        deinit { try? FileManager.default.removeItem(at: root) }

        var logs: URL { root.appendingPathComponent(".claude/projects", isDirectory: true) }
        func file(_ path: String) -> URL { logs.appendingPathComponent(path) }

        func write(_ path: String, _ lines: [String]) throws {
            try FileManager.default.createDirectory(at: file(path).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(lines.map { $0 + "\n" }.joined().utf8).write(to: file(path))
        }

        func refresh(_ roots: [URL]? = nil) -> ClaudeCodeStats {
            tick += 60
            return source.refresh(roots: roots ?? [logs], now: TestTime.date("2026-06-30T15:00:00Z").addingTimeInterval(Double(tick)))
        }
    }

    private func line(_ id: String?, output: Int, message: String? = nil, uuid: String = UUID().uuidString) -> String {
        let request = id.map { #""requestId":"\#($0)","# } ?? ""
        let messageID = message.map { #""id":"\#($0)","# } ?? ""
        return #"{"type":"assistant",\#(request)"uuid":"\#(uuid)","timestamp":"2026-06-30T10:00:00Z","message":{\#(messageID)"model":"claude-opus-5-6","usage":{"output_tokens":\#(output)}}}"#
    }

    @Test func finalOutputCountsEvenWhenItArrivesInALaterScan() throws {
        let folder = try Folder()
        try folder.write("a/1.jsonl", [line("r1", output: 3)])
        #expect(folder.refresh().total.outputTokens == 3)
        try folder.write("a/1.jsonl", [line("r1", output: 3), line("r1", output: 900)])
        let stats = folder.refresh()
        #expect(stats.total.outputTokens == 900)
        #expect(stats.recordCount == 1)
    }

    @Test func responsesWithoutRequestIdCountOnce() throws {
        let folder = try Folder()
        try folder.write("a/1.jsonl", [1, 1, 900].map { line(nil, output: $0, message: "msg_1") })
        let stats = folder.refresh()
        #expect(stats.recordCount == 1)
        #expect(stats.total.outputTokens == 900)
    }

    @Test func unreadableFileIsTriedAgain() throws {
        let folder = try Folder()
        try folder.write("a/1.jsonl", [line("r1", output: 1)])
        try folder.write("a/2.jsonl", [line("r2", output: 10)])
        let locked = folder.file("a/2.jsonl").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
        #expect(folder.refresh().total.outputTokens == 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked)
        #expect(folder.refresh().total.outputTokens == 11)
    }

    @Test func foldersInsideEachOtherCountOnce() throws {
        let folder = try Folder()
        try folder.write("a/1.jsonl", [line("r1", output: 1), line("r2", output: 1)])
        let roots = [folder.logs, folder.root.appendingPathComponent(".claude", isDirectory: true), folder.logs]
        #expect(folder.refresh(roots).recordCount == 2)
        try folder.write("a/1.jsonl", [line("r1", output: 1), line("r2", output: 1), line("r3", output: 1)])
        #expect(folder.refresh(roots).recordCount == 3)
    }

    @Test func removingAFileReadsOnlyFilesWithCopies() throws {
        let folder = try Folder()
        try folder.write("a/1.jsonl", [line("r1", output: 1), line("r2", output: 1)])
        try folder.write("a/2.jsonl", [line("r2", output: 1), line("r3", output: 1)])   // resumed: repeats r2
        try folder.write("a/3.jsonl", [line("r4", output: 1)])
        #expect(folder.refresh().recordCount == 4)
        #expect(folder.store.load().files.values.filter(\.hasCopies).count == 1)
        try FileManager.default.removeItem(at: folder.file("a/1.jsonl"))
        #expect(folder.refresh().recordCount == 3)   // r2 is recovered from its copy
    }

    @Test func replacedFileIsReadFromTheStart() throws {
        let folder = try Folder()
        try folder.write("a/1.jsonl", [line("r1", output: 1)])
        _ = folder.refresh()
        try folder.write("a/1.jsonl", (1...4).map { line("replacement-\($0)", output: 1) })
        #expect(folder.refresh().recordCount == 4)
    }

    @Test func activeWorkWritesTheCacheRarelyAndIdleTimeFlushesIt() throws {
        let folder = try Folder()
        try folder.write("a/1.jsonl", [line("r1", output: 1)])
        _ = folder.refresh()
        try folder.write("a/1.jsonl", [line("r1", output: 1), line("r2", output: 1)])
        #expect(folder.refresh().recordCount == 2)
        #expect(folder.store.load().allRecords.count == 1)
        _ = folder.refresh()
        #expect(folder.store.load().allRecords.count == 2)
    }

    @Test func aFolderCreatedLaterResolvesToItsRepository() throws {
        // Not in the system's temporary folder, which counts as throwaway.
        let home = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/um-home-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/old/.git"), withIntermediateDirectories: true)
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let resolver = ProjectResolver(home: home, clock: { now })
        let prefix = ProjectResolver.slug(home.standardizedFileURL.path)
        #expect(resolver.project(forSlug: prefix + "-Projects-old").name == "old")
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/new-app/.git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Projects/new-app/web"), withIntermediateDirectories: true)
        now += 60
        #expect(resolver.project(forSlug: prefix + "-Projects-new-app-web").name == "new-app")
    }
}

@Suite("Refresh behavior")
struct RefreshBehaviorTests {
    private actor Script: AccountUsageClient {
        private(set) var calls = 0
        private let delay: Duration
        private let usage: AccountUsage?
        init(delay: Duration = .zero, usage: AccountUsage?) { self.delay = delay; self.usage = usage }
        func currentUsage() async throws -> AccountUsage? {
            calls += 1
            try await Task.sleep(for: delay)
            return usage
        }
    }

    private func engine(_ client: any AccountUsageClient) -> DataEngine {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("um-refresh-\(UUID().uuidString)", isDirectory: true)
        return DataEngine(configuration: EngineConfiguration(projectRoots: [], refreshInterval: 60),
                          recordStore: UsageStore(directory: store), statusStore: StatusStore(directory: store),
                          statusClient: StubStatusClient(ServiceStatus(indicator: .none, description: "ok")),
                          accountClient: client, calendar: utcCalendar())
    }

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func failingSourceIsAskedLessAndLess() async {
        let client = Script(usage: nil)
        let engine = engine(client)
        for minute in 0..<60 { _ = await engine.refreshAccount(now: start.addingTimeInterval(Double(minute) * 60)) }
        // Minutes 0, 1, 6, 21 and 51.
        #expect(await client.calls == 5)
        await engine.clearLimits(for: .claude)
        _ = await engine.refreshAccount(now: start.addingTimeInterval(3_601))
        #expect(await client.calls == 6)
    }

    @Test func slowLimitsDoNotHoldBackTheRest() async {
        let engine = engine(Script(delay: .seconds(1), usage: AccountUsage(session: UsageMetric(percent: 5))))
        await confirmation { delivered in
            let final = await engine.refreshAll(now: start) { partial in
                #expect(partial.account == nil)
                delivered()
            }
            #expect(final.account?.session?.percent == 5)
        }
    }

    @Test func clearedLimitsAreNotRestoredByAReadInFlight() async throws {
        let client = Script(delay: .milliseconds(300), usage: AccountUsage(session: UsageMetric(percent: 5)))
        let engine = engine(client)
        async let read = engine.refreshAccount(now: start)
        try await Task.sleep(for: .milliseconds(100))
        await engine.clearLimits(for: .claude)
        #expect(await read == nil)
        _ = await engine.refreshAccount(now: start.addingTimeInterval(1))
        #expect(await client.calls == 2)
    }

    @Test func resetJitterAcrossAFullHourAlertsOnce() {
        let hour = TestTime.date("2026-07-01T17:00:00Z"), now = hour.addingTimeInterval(-3_600)
        var state: MetricAlertState?
        var alerts = 0
        for poll in 0..<10 {
            let result = NotificationPolicy.evaluate(metricName: "Session", percent: 80,
                                                     resetsAt: hour.addingTimeInterval(poll.isMultiple(of: 2) ? -0.1 : 0.1),
                                                     now: now.addingTimeInterval(Double(poll)), prior: state)
            state = result.state
            alerts += result.alerts.count
        }
        #expect(alerts == 1)
        #expect(!NotificationPolicy.isSameCycle(NotificationPolicy.cycleKey(for: hour),
                                                NotificationPolicy.cycleKey(for: hour.addingTimeInterval(5 * 3_600))))
    }
}
