import Testing
import Foundation
@testable import UsageMeterKit

@Suite struct DailyAggregatorTests {
    func makeAggregator() -> DailyAggregator {
        DailyAggregator(calendar: utcCalendar())
    }

    /// Claude Code logs one line per content block; early ones can be partial.
    @Test func deduplicatesByIdKeepingTheFinalOutput() {
        let records = [
            makeRecord(id: "req_1", at: "2026-06-30T10:00:00.000Z", input: 100, output: 3),
            makeRecord(id: "req_1", at: "2026-06-30T10:00:01.000Z", input: 100, output: 50),
            makeRecord(id: "req_1", at: "2026-06-30T10:00:02.000Z", input: 100, output: 50),
            makeRecord(id: "req_2", model: "claude-sonnet-4-6", at: "2026-06-30T11:00:00.000Z", output: 20)
        ]
        let stats = makeAggregator().aggregate(records: records, now: TestTime.date("2026-06-30T15:00:00.000Z"))
        #expect(stats.recordCount == 2)
        #expect(stats.total == TokenUsage(inputTokens: 100, cacheCreationTokens: 0,
                                          cacheReadTokens: 0, outputTokens: 70))
    }

    @Test func aggregatesRealFixtureCorrectly() {
        let parser = JSONLParser()
        let records = parser.parse(data: Fixture.data("session_basic", "jsonl"), projectID: "proj")
        let stats = makeAggregator().aggregate(records: records, now: TestTime.date("2026-06-30T15:00:00.000Z"))

        #expect(stats.recordCount == 5) // dedup removed the duplicate req_1
        // 3996 (opus, its later and larger line) + 20000 (opus subagent) + 30 (sonnet) + 2000 (haiku) + 5 (synthetic)
        #expect(stats.total.totalTokens == 26_031)
        let opus = stats.byModel.first { $0.family == .opus }
        #expect(opus?.usage.totalTokens == 23_996)
    }

    @Test func todayBucketUsesAggregatorCalendar() {
        let records = [
            makeRecord(id: "today", at: "2026-06-30T23:30:00.000Z", output: 100),
            makeRecord(id: "yesterday", at: "2026-06-29T23:30:00.000Z", output: 5)
        ]
        let stats = makeAggregator().aggregate(records: records, now: TestTime.date("2026-06-30T12:00:00.000Z"))
        #expect(stats.today.totalTokens == 100)
        #expect(stats.byDay.count == 2)
    }

    @Test func groupsByDayProjectAndModel() {
        let records = [
            makeRecord(id: "1", model: "opus", at: "2026-06-30T10:00:00.000Z", project: "A", output: 10),
            makeRecord(id: "2", model: "sonnet", at: "2026-06-30T10:00:00.000Z", project: "A", output: 20),
            makeRecord(id: "3", model: "opus", at: "2026-06-30T11:00:00.000Z", project: "A", output: 5),
            makeRecord(id: "4", model: "opus", at: "2026-06-29T10:00:00.000Z", project: "B", output: 30)
        ]
        let stats = makeAggregator().aggregate(records: records, now: TestTime.date("2026-06-30T12:00:00.000Z"))
        #expect(stats.byModel.map(\.usage.totalTokens) == [45, 20])
        #expect(stats.byDay.map(\.usage.totalTokens) == [30, 35])
        #expect(stats.dailyByFolder.map { "\($0.day) \($0.folder) \($0.modelID) \($0.usage.totalTokens)" }
            == ["2026-06-29 B opus 30", "2026-06-30 A opus 15", "2026-06-30 A sonnet 20"])
    }

    @Test func emptyRecordsProduceEmptyStats() {
        let stats = makeAggregator().aggregate(records: [], now: Date())
        #expect(stats.recordCount == 0)
        #expect(stats.total == .zero)
        #expect(stats.activeBlock == nil)
    }
}
