import Testing
import Foundation
@testable import UsageMeterKit

@Suite struct BlockBuilderTests {
    func builder() -> BlockBuilder {
        BlockBuilder()
    }

    @Test func floorsBlockStartToTheHourInUTC() {
        let b = builder()
        let floored = b.floorToHourUTC(TestTime.date("2026-06-30T10:37:21.500Z"))
        #expect(floored == TestTime.date("2026-06-30T10:00:00.000Z"))
    }

    @Test func groupsRecordsWithinFiveHoursIntoOneBlock() {
        let records = [
            makeRecord(id: "1", at: "2026-06-30T10:05:00.000Z", output: 10),
            makeRecord(id: "2", at: "2026-06-30T11:00:00.000Z", output: 20),
            makeRecord(id: "3", at: "2026-06-30T14:30:00.000Z", output: 30)
        ]
        let blocks = builder().buildBlocks(from: records, now: TestTime.date("2026-06-30T20:00:00.000Z"))
        #expect(blocks.count == 1)
        #expect(blocks[0].start == TestTime.date("2026-06-30T10:00:00.000Z"))
        #expect(blocks[0].end == TestTime.date("2026-06-30T15:00:00.000Z"))
        #expect(blocks[0].totalTokens == 60)
    }

    @Test func startsNewBlockWhenSpanExceedsFiveHours() {
        let records = [
            makeRecord(id: "1", at: "2026-06-30T10:05:00.000Z", output: 10),
            // 16:00 is >= 10:00 + 5h, so a new block opens at floor(16:00).
            makeRecord(id: "2", at: "2026-06-30T16:00:00.000Z", output: 20)
        ]
        let blocks = builder().buildBlocks(from: records, now: TestTime.date("2026-06-30T20:00:00.000Z"))
        #expect(blocks.count == 2)
        #expect(blocks[1].start == TestTime.date("2026-06-30T16:00:00.000Z"))
    }

    @Test func startsNewBlockAfterFiveHourGap() {
        let records = [
            makeRecord(id: "1", at: "2026-06-30T10:00:00.000Z", output: 10),
            makeRecord(id: "2", at: "2026-06-30T11:00:00.000Z", output: 10),
            // gap from 11:00 to 16:30 is 5.5h >= 5h → new block.
            makeRecord(id: "3", at: "2026-06-30T16:30:00.000Z", output: 10)
        ]
        let blocks = builder().buildBlocks(from: records, now: TestTime.date("2026-06-30T20:00:00.000Z"))
        #expect(blocks.count == 2)
    }

    @Test func marksTheActiveBlock() {
        let now = TestTime.date("2026-06-30T12:00:00.000Z")
        let records = [
            makeRecord(id: "1", at: "2026-06-30T11:00:00.000Z", output: 600),
            makeRecord(id: "2", at: "2026-06-30T11:30:00.000Z", output: 600)
        ]
        let active = builder().activeBlock(from: records, now: now)
        #expect(active != nil)
        #expect(active?.isActive == true)
        #expect(active?.totalTokens == 1200)
    }

    @Test func noActiveBlockWhenUsageIsStale() {
        let now = TestTime.date("2026-06-30T23:00:00.000Z")
        let records = [makeRecord(id: "1", at: "2026-06-30T10:00:00.000Z", output: 10)]
        #expect(builder().activeBlock(from: records, now: now) == nil)
    }
}
