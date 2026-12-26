import Testing
import Foundation
@testable import UsageMeterKit

@Suite struct ClaudeUsageReportTests {
    private let answer = #"{"type":"control_response","response":{"subtype":"success","request_id":"usagemeter","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":90},"limits":[{"kind":"session","percent":90,"resets_at":"2026-12-23T15:40:00+00:00"},{"kind":"weekly_all","percent":12,"resets_at":"2026-12-30T08:00:00+00:00"},{"kind":"weekly_scoped","percent":3,"resets_at":"2026-12-30T08:00:00+00:00","scope":{"model":{"display_name":"Fable"}}},{"kind":"new_kind","percent":99}]}}}}"#

    @Test func readsEveryKnownLimit() {
        let usage = ClaudeUsageReport.decode(Data(answer.utf8))
        #expect(usage?.namedMetrics.map(\.name) == ["Session", "Weekly", "Weekly Fable"])
        #expect(usage?.namedMetrics.map(\.metric.percent) == [90, 12, 3])
        #expect(usage?.session?.resetsAt == TestTime.date("2026-12-23T15:40:00Z"))
    }

    @Test func readsTheWindowsWhenTheListIsMissing() {
        let answer = #"{"type":"control_response","response":{"subtype":"success","response":{"rate_limits":{"five_hour":{"utilization":22,"resets_at":"2026-12-23T15:40:00+00:00"},"seven_day":{"utilization":75,"resets_at":"2026-12-30T08:00:00+00:00"},"seven_day_opus":null,"model_scoped":[{"display_name":"Fable","utilization":3,"resets_at":"2026-12-30T08:00:00+00:00"}]}}}}"#
        let usage = ClaudeUsageReport.decode(Data(answer.utf8))
        #expect(usage?.namedMetrics.map(\.name) == ["Session", "Weekly", "Weekly Fable"])
        #expect(usage?.namedMetrics.map(\.metric.percent) == [22, 75, 3])
    }

    @Test func nothingFromARefusalOrAPlanWithoutLimits() {
        #expect(ClaudeUsageReport.decode(Data(#"{"type":"control_response","response":{"subtype":"error","error":"Unsupported control request"}}"#.utf8)) == nil)
        #expect(ClaudeUsageReport.decode(Data(#"{"type":"control_response","response":{"subtype":"success","response":{"rate_limits_available":false,"rate_limits":null}}}"#.utf8)) == nil)
        #expect(ClaudeUsageReport.decode(Data("not json".utf8)) == nil)
    }

    /// The request never carries a message for a model.
    @Test func asksOnlyForUsage() throws {
        let request = try #require(try JSONSerialization.jsonObject(with: Data(ClaudeUsageReport.request.utf8)) as? [String: Any])
        #expect(request["type"] as? String == "control_request")
        #expect((request["request"] as? [String: Any])?["subtype"] as? String == "get_usage")
    }

    @Test func onlyRunsOnCheckedVersions() {
        #expect(ClaudeUsageReport.isSupported(version: "2.1.355 (Claude Code)"))
        #expect(!ClaudeUsageReport.isSupported(version: "2.1.354"))
        #expect(ClaudeUsageReport.isSupported(version: "3.0.0"))
        #expect(!ClaudeUsageReport.isSupported(version: "2.1.99 (Claude Code)"))
        #expect(!ClaudeUsageReport.isSupported(version: "unknown"))
    }
}

@Suite struct UsageLedgerTests {
    private func resolver(_ home: URL) -> (ProjectResolver, String) {
        (ProjectResolver(home: home), ProjectResolver.slug(home.standardizedFileURL.path))
    }

    @Test func projectsUnderARealHome() throws {
        // Not in the system's temporary folder, which counts as throwaway.
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory: true)
        let home = base.appendingPathComponent("um-test-\(UUID().uuidString)", isDirectory: true)
        for folder in ["Projects/web-app/.git", "Projects/web-app/docs/old", "Projects/web", "Projects/Doğu Türkistan"] {
            try FileManager.default.createDirectory(at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: home) }
        let (resolver, prefix) = resolver(home)
        let web = resolver.project(forPath: home.path + "/Projects/web-app")
        #expect(web.name == "web-app")
        for slug in ["-Projects-web-app", "-Projects-web-app-docs-old", "-Projects-web-app--claude-worktrees-fix-1",
                     "-Projects-web-app-deleted-folder"] {
            #expect(resolver.project(forSlug: prefix + slug) == web, "\(slug)")
        }
        #expect(resolver.project(forPath: home.path + "/Projects/web-app/docs") == web)
        #expect(resolver.project(forSlug: prefix + "-Projects-Do-u-T-rkistan").name == "Doğu Türkistan")
        #expect(resolver.project(forSlug: prefix + "-Projects-gone-app").name == "gone-app")
        #expect(resolver.project(forSlug: prefix) == .home)
        #expect(resolver.project(forSlug: "-private-tmp-x") == .temporary)
        #expect(resolver.project(forPath: "/var/folders/q0/T/x") == .temporary)
    }

    @Test func ledgerJoinsProvidersOnOneProject() {
        let resolver = ProjectResolver(home: URL(fileURLWithPath: "/nonexistent/me"))
        let usage = TokenUsage(outputTokens: 1_000_000)
        let entries = UsageLedger.build(
            claude: [.init(day: "2026-12-01", folder: "-private-tmp-a", modelID: "claude-opus-5-6", usage: usage, responses: 2),
                     .init(day: "2026-12-01", folder: "-private-tmp-b", modelID: "claude-opus-5-6", usage: usage, responses: 1)],
            codex: [.init(day: "2026-12-01", folder: "/private/tmp/a", modelID: "gpt-6-luna", usage: usage, responses: 4)],
            resolver: resolver)
        #expect(entries.count == 2)
        #expect(Set(entries.map(\.project)) == [.temporary])
        #expect(entries.first { $0.provider == .claude }?.responses == 3)
    }
}
