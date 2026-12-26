import Testing
import Foundation
@testable import UsageMeterKit

private func entry(_ day: String, _ project: String, _ model: String = "claude-opus-5-6", provider: AIProvider = .claude,
                   read: Int = 0, new: Int = 0, output: Int = 0, responses: Int = 1) -> UsageEntry {
    UsageEntry(day: day, provider: provider, project: ProjectRef(id: "/p/\(project)", name: project), modelID: model,
               usage: TokenUsage(inputTokens: new, cacheReadTokens: read, outputTokens: output), responses: responses)
}

@Suite struct LedgerAnalysisTests {
    private let now = TestTime.date("2026-12-23T12:00:00Z")

    @Test func measuresAndRatios() {
        let totals = UsageTotals([entry("2026-12-01", "a", read: 900, new: 100, output: 50, responses: 5)])
        #expect(UsageMeasure.allCases.map(totals.value) == [1050, 150, 50, 5])
        #expect(totals.contextPerResponse == 200)
        #expect(totals.outputPerResponse == 10)
        #expect(totals.reusedPercent == 90)
        #expect(UsageTotals().contextPerResponse == 0 && UsageTotals().reusedPercent == nil)
    }

    @Test func periodsTouchWithoutOverlapping() {
        let current = DayWindow(count: 7, now: now, calendar: utcCalendar())
        let previous = DayWindow(count: 7, endingDaysAgo: 7, now: now, calendar: utcCalendar())
        #expect(current.first == "2026-12-17" && current.last == "2026-12-23" && current.days.count == 7)
        #expect(previous.first == "2026-12-10" && previous.last == "2026-12-16")
        #expect(!DayWindow(days: []).contains("2026-12-10"))
    }

    @Test func groupsAndChanges() {
        let entries = [entry("2026-12-16", "a", output: 100), entry("2026-12-20", "a", output: 150),
                       entry("2026-12-20", "b", "gpt-6-luna", provider: .chatgpt, output: 200), entry("2026-12-15", "c", output: 10)]
        #expect(entries.grouped(by: .project).map(\.item.name) == ["a", "b", "c"])
        #expect(entries.grouped(by: .model).map(\.item.name) == ["Claude Opus 5.6", "GPT-6 Luna"])
        #expect(entries.daily(by: .project)["/p/a"]?["2026-12-20"]?.usage.outputTokens == 150)
        let changes = entries.changes(by: .project, from: DayWindow(count: 7, endingDaysAgo: 7, now: now, calendar: utcCalendar()),
                                      to: DayWindow(count: 7, now: now, calendar: utcCalendar()))
        #expect(changes.map(\.item.name) == ["b", "a", "c"])
        #expect(changes.map { $0.change(.total) } == [nil, 0.5, -1])
    }

    @Test func csvCannotCarryFormulas() {
        let csv = [entry("2026-12-20", "=HYPERLINK(\"x\")", output: 5)].csv()
        #expect(csv.contains("\"'=HYPERLINK(\"\"x\"\")\""))
        #expect(csv.split(separator: "\n").count == 2)
    }
}

@Suite struct AdvisorTests {
    private let now = TestTime.date("2026-12-23T12:00:00Z")

    private func insights(_ entries: [UsageEntry], live: [LiveEvent] = [], chatGPT: ProviderUsage? = nil) -> [OptimizationInsight] {
        OptimizationAdvisor.analyze(snapshot: EngineSnapshot(chatGPT: chatGPT, ledger: entries), live: live, now: now, calendar: utcCalendar())
    }

    @Test func silentWithoutEvidence() {
        #expect(insights([]).isEmpty)
        #expect(insights([entry("2026-12-20", "a", read: 1000, output: 10)]).isEmpty)
    }

    @Test func namesTheProjectWithTheHeaviestContext() throws {
        let found = insights([entry("2026-12-20", "big", read: 25_000_000, output: 100_000, responses: 100),
                              entry("2026-12-20", "small", read: 5_000_000, output: 100_000, responses: 100)])
        let context = try #require(found.first { $0.id == "context" })
        #expect(context.subject?.name == "big")
        #expect(context.title.contains("250K"))
        #expect(context.tag == "≈15M")    // (250K - 100K) × 100 replies
    }

    @Test func comparesModelsInsideOneProject() throws {
        let found = insights([entry("2026-12-20", "a", "claude-opus-5-6", read: 1_000_000, output: 400_000, responses: 200),
                              entry("2026-12-20", "a", "claude-sonnet-5-6", read: 1_000_000, output: 200_000, responses: 200)])
        let comparison = try #require(found.first { $0.id == "model-comparison" })
        #expect(comparison.title == "Claude Opus 5.6 writes 2.0× as much per reply as Claude Sonnet 5.6 in a")
        #expect(comparison.counterpart?.name == "Claude Sonnet 5.6")
    }

    @Test func saysWhatFillsALimit() throws {
        let weekly = ProviderUsage(provider: .chatgpt, metrics: [ProviderLimitMetric(
            id: "w", label: "Weekly Limit", metric: UsageMetric(percent: 92, resetsAt: now.addingTimeInterval(86_400)))])
        let found = insights([entry("2026-12-20", "a", provider: .chatgpt, output: 300), entry("2026-12-20", "b", provider: .chatgpt, output: 100),
                              entry("2026-12-20", "c", output: 9_000), entry("2026-12-01", "b", provider: .chatgpt, output: 9_000)], chatGPT: weekly)
        let limit = try #require(found.first)
        #expect(limit.id == "limit-chatgpt" && limit.subject?.name == "a" && limit.tag == "75%")
    }

    @Test func comparesPeriodsOnlyWhenTheLogsCoverBoth() {
        let recent = [entry("2026-12-10", "a", output: 4_000_000), entry("2026-11-10", "a", output: 2_000_000)]
        #expect(!insights(recent).contains { $0.id == "change" })
        #expect(insights(recent + [entry("2026-10-01", "a", output: 1)]).first { $0.id == "change" }?.tag == "+100%")
    }
}

@Suite struct LiveUsageTrackerTests {
    @Test func followsBothLogsWithoutCountingTwice() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("um-live-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let project = base.appendingPathComponent("claude/-p-a", isDirectory: true)
        let sessions = base.appendingPathComponent("codex/sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let now = Date()
        let iso = ISO8601DateFormatter()
        func claude(_ id: String, _ age: TimeInterval) -> String {
            #"{"type":"assistant","requestId":"\#(id)","timestamp":"\#(iso.string(from: now.addingTimeInterval(-age)))","message":{"model":"claude-opus-5-6","usage":{"input_tokens":1,"output_tokens":9}}}"# + "\n"
        }
        func append(_ text: String, to url: URL) throws {
            let old = (try? Data(contentsOf: url)) ?? Data()
            try (old + Data(text.utf8)).write(to: url)
        }
        let log = project.appendingPathComponent("s.jsonl")
        try append(claude("old", 6 * 3600) + claude("r1", 60), to: log)
        try append(claude("r1", 60), to: project.appendingPathComponent("resumed.jsonl"))
        let stamp = iso.string(from: now.addingTimeInterval(-30))
        try append(#"{"timestamp":"\#(stamp)","type":"session_meta","payload":{"cwd":"/p/b","timestamp":"\#(stamp)"}}"# + "\n"
            + #"{"timestamp":"\#(stamp)","type":"turn_context","payload":{"model":"gpt-6-luna"}}"# + "\n"
            + #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":20},"last_token_usage":{"input_tokens":15,"output_tokens":5,"total_tokens":20}}}}"# + "\n",
            to: sessions.appendingPathComponent("rollout-1.jsonl"))

        let tracker = LiveUsageTracker()
        func read(at date: Date = now) async -> [LiveUsageTracker.Event] {
            await tracker.refresh(claudeRoots: [base.appendingPathComponent("claude")], codexDirectory: base.appendingPathComponent("codex"), now: date)
        }
        let first = await read()
        #expect(first.map(\.usage.totalTokens) == [10, 20])
        #expect(first.map(\.modelID) == ["claude-opus-5-6", "gpt-6-luna"])
        #expect(first.last?.folder == "/p/b")
        try append(claude("r2", 5), to: log)
        #expect(await read().count == 3)
        #expect(await read().count == 3)
        #expect(await read(at: now.addingTimeInterval(6 * 3600)).isEmpty)
    }
}
