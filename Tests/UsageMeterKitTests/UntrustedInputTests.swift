import Foundation
import Testing
@testable import UsageMeterKit
@testable import UsageMeterDirect

/// Logs, command output and shared files can hold anything. Nothing in them may
/// crash the app: a damaged line would do so again on every launch.
@Suite("Untrusted input")
struct UntrustedInputTests {
    private func line(model: String = "claude-opus-5-6", input: String, id: String = "r1") -> String {
        #"{"type":"assistant","requestId":"\#(id)","timestamp":"2026-12-20T10:00:00Z","message":{"model":"\#(model)","usage":{"input_tokens":\#(input),"output_tokens":5}}}"#
    }

    @Test(arguments: ["9223372036854775807", "1e300", "99999999999999999999999"])
    func absurdTokenCountsAreCapped(_ count: String) {
        let records = JSONLParser().parse(data: Data(line(input: count).utf8), projectID: "p")
        #expect(records.first?.usage.inputTokens == Untrusted.maxTokens)
        #expect(records.first?.usage.totalTokens == Untrusted.maxTokens + 5)
    }

    @Test func negativeCountsBecomeZero() {
        #expect(JSONLParser().parse(data: Data(line(input: "-9223372036854775808").utf8), projectID: "p").first?.usage.totalTokens == 5)
        #expect(CodexUsageTracker.usage(["input_tokens": Int.max, "cached_input_tokens": -5, "output_tokens": 1])?.totalTokens
            == Untrusted.maxTokens + 1)
    }

    @Test func sumsStopAtTheLargestValue() {
        let huge = TokenUsage(inputTokens: .max, outputTokens: .max)
        #expect(huge.totalTokens == .max)
        #expect((huge + huge).inputTokens == .max)
    }

    @Test func absurdLimitsDoNotTrap() throws {
        let json = #"{"primary":{"used_percent":1e300,"window_minutes":1e300,"resets_at":1e300},"secondary":{"used_percent":5,"reset_after_seconds":1e300}}"#
        let metrics = try #require(ChatGPTUsageDecoder.decode(Data(json.utf8))).metrics
        #expect(metrics.map(\.metric.displayPercent) == [1_000, 5])
        #expect(metrics.map(\.metric.resetsAt) == [nil, nil])
        #expect(metrics[0].label == "5-Hour Limit")
        #expect(UsageMetric(percent: .nan).displayPercent == 0)
        #expect(UsageMetric(percent: -.infinity).displayPercent == 0)
    }

    @Test func longModelNamesAreCutBeforeTheyAreMatched() {
        let clock = ContinuousClock()
        let time = clock.measure { _ = ModelDisplayName.normalizeID(String(repeating: "[", count: 500_000)) }
        #expect(time < .seconds(1))
        #expect(Untrusted.text("a\u{0}b\nc") == "abc")
        #expect(Untrusted.text("Ömer's proje") == "Ömer's proje")
    }

    @Test func homeWithExtraSlashesIsHome() {
        let resolver = ProjectResolver(home: URL(fileURLWithPath: "/Users/me", isDirectory: true))
        for path in ["/Users/me", "/Users/me/", "/Users/me//"] { #expect(resolver.project(forPath: path) == .home) }
        #expect(resolver.project(forPath: "/Users/me//gone/app//").name == "app")
        // A real folder can be called "temporary" without becoming the built-in entry.
        #expect(resolver.project(forSlug: "temporary").id != ProjectRef.temporary.id)
    }

    @Test func scannerSkipsPipesAndLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let project = root.appendingPathComponent("project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("{}\n".utf8).write(to: project.appendingPathComponent("real.jsonl"))
        #expect(mkfifo(project.appendingPathComponent("pipe.jsonl").path, 0o600) == 0)
        try FileManager.default.createSymbolicLink(at: project.appendingPathComponent("link.jsonl"),
                                                   withDestinationURL: URL(fileURLWithPath: "/dev/zero"))
        #expect(ProjectScanner().scan(roots: [root]).map(\.url.lastPathComponent) == ["real.jsonl"])
    }

    @Test func oversizedLinesAreSkippedAndCounted() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        // Longer than one 4 MB read, so the start is dropped before the newline arrives.
        let long = "\"usage\"" + String(repeating: "x", count: 9 << 20)
        let text = "\"usage\" 1\n" + long + "\n\"usage\" 2\n"
        try Data(text.utf8).write(to: url)
        var seen: [Int] = []
        let progress = JSONLines.scan(url, containingAny: ["\"usage\""], maxLineLength: 1 << 20) { _, index, _ in seen.append(index) }
        #expect(seen == [0, 2])
        #expect(progress == .init(consumedBytes: text.utf8.count, consumedLines: 3))
    }

    @Test func csvModelNamesCannotInjectFormulasOrRows() {
        let project = ProjectRef(id: "p", name: "\t=1+1")
        let entry = UsageEntry(day: "2026-12-20", provider: .claude, project: project, modelID: "=2+5,\"x\"\n2026,claude",
                               usage: TokenUsage(outputTokens: 1), responses: 1)
        let rows = [entry].csv().split(separator: "\n")
        #expect(rows.count == 2)
        #expect(rows[1].hasPrefix(#"2026-12-20,claude,"' =1+1","'=2+5,""x"" 2026,claude",1,"#))
    }

    @Test func updateLinksStayOnTheReleasesPage() {
        for url in ["file:///Applications/Calculator.app", "https://example.com/OmerYasirOnal/UsageMeter/releases/tag/v9",
                    "http://github.com/OmerYasirOnal/UsageMeter/releases/tag/v9", "https://github.com/someone/else/releases/tag/v9"] {
            #expect(UpdateChecker.decodeLatest(Data(#"{"tag_name":"v9","html_url":"\#(url)","draft":false,"prerelease":false}"#.utf8)) == nil)
        }
    }

    @Test func implausibleTeamFilesAreRejected() {
        func file(member: String = "A", date: String = "2026-07-02T12:00:00Z", tokens: String = "1") -> TeamSummary? {
            TeamSummary.decode(Data(#"{"schemaVersion":1,"member":"\#(member)","generatedAt":"\#(date)","days":90,"totalTokens":1,"sessionCount":1,"byModel":[],"byDay":[{"day":"2026-07-01","tokens":\#(tokens)}]}"#.utf8))
        }
        #expect(file() != nil)
        #expect(file(tokens: "9223372036854775807") == nil)
        #expect(file(tokens: "-1") == nil)
        #expect(file(member: "") == nil)
        #expect(file(member: String(repeating: "a", count: 101)) == nil)
        #expect(file(date: "2999-01-01T00:00:00Z") == nil)
        #expect(TeamSummary.decode(Data(count: TeamSummary.maxFileSize + 1)) == nil)
    }
}
