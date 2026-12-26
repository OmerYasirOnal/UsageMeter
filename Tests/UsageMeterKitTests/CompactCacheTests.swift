import Foundation
import Testing
@testable import UsageMeterKit

/// The binary cache holds everything the JSON one did and never trusts its input.
@Suite struct CompactCacheTests {
    private func sample() -> CacheData {
        var records: [UsageRecord] = []
        for i in 0..<40 {
            records.append(UsageRecord(
                id: "req_\(i)", model: i % 2 == 0 ? "claude-opus-4-8" : "modèle-✓",
                timestamp: Date(timeIntervalSince1970: 1_800_000_000.123 + Double(i) * 977),
                usage: TokenUsage(inputTokens: i, cacheCreationTokens: 127 + i,
                                  cacheReadTokens: i * 1_000_003, outputTokens: i == 7 ? .max : 16_384),
                projectID: "-Users-someone-proj\(i % 3)"))
        }
        return CacheData(files: [
            "/logs/a.jsonl": CachedFile(stamp: FileStamp(modifiedAt: Date(timeIntervalSince1970: 1.5), size: 99), projectID: "p",
                                        records: records, parsedBytes: 98, parsedLines: 41, hasCopies: true),
            "/logs/ü.jsonl": CachedFile(stamp: FileStamp(modifiedAt: Date(timeIntervalSince1970: 2), size: 0), projectID: "q", records: [])
        ], lastUpdated: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func everythingSurvivesTheRoundTrip() {
        #expect(CacheCoding.decode(CacheCoding.encode(sample())) == sample())
        #expect(CacheCoding.decode(CacheCoding.encode(.empty)) == .empty)
    }

    @Test func aFileCutShortIsRejected() {
        let data = CacheCoding.encode(sample())
        for length in 0..<data.count { #expect(CacheCoding.decode(data.prefix(length)) == nil) }
    }

    @Test func damagedBytesNeverCrash() {
        let data = CacheCoding.encode(sample())
        for position in data.indices {
            for value: UInt8 in [0x00, 0x7F, 0xFF] {
                var damaged = data
                damaged[position] = value
                _ = CacheCoding.decode(damaged)
            }
        }
    }

    @Test func writingTheNewFileRemovesTheOldOne() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("um-compact-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = directory.appendingPathComponent("cache.json")
        try Data("{}".utf8).write(to: old)
        #expect(UsageStore(directory: directory).save(sample()))
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(UsageStore(directory: directory).load() == sample())
    }

    /// `activeBlock` sorts only times; it must agree with the full list of blocks.
    @Test func theActiveBlockMatchesTheFullList() {
        let builder = BlockBuilder()
        var seed: UInt64 = 42
        func next(_ limit: UInt64) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double((seed >> 33) % limit)
        }
        for _ in 0..<200 {
            var time = 1_800_000_000.0
            let records = (0..<Int(next(30))).map { i in
                time += next(4) == 0 ? next(30_000) : next(4_000)
                return UsageRecord(id: "\(i)", model: "claude-opus-4-8", timestamp: Date(timeIntervalSince1970: time),
                                   usage: TokenUsage(outputTokens: i + 1), projectID: "p")
            }.shuffled()
            let now = Date(timeIntervalSince1970: time - 4_000 + next(20_000))
            #expect(builder.activeBlock(from: records, now: now)
                == builder.buildBlocks(from: records, now: now).first { $0.isActive })
        }
    }

    /// Lines longer than the read buffer, and one split across reads, count once.
    @Test func linesLongerThanTheBufferAreRead() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("um-long-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        func line(_ id: String, padding: Int) -> String {
            #"{"pad":"\#(String(repeating: "x", count: padding))","type":"assistant","requestId":"\#(id)","timestamp":"2026-06-30T10:00:00Z","message":{"model":"m","usage":{"output_tokens":1}}}"#
        }
        let text = [line("a", padding: 700_000), line("b", padding: 700_000), line("c", padding: 3_000_000), line("d", padding: 1)]
            .joined(separator: "\n") + "\n"
        try Data(text.utf8).write(to: file)
        let result = JSONLParser().parseIncremental(fileAt: file, projectID: "p")
        #expect(result.records.map(\.id) == ["a", "b", "c", "d"])
        #expect(result.parsedBytes == text.utf8.count)
        #expect(result.parsedLines == 4)
    }
}
