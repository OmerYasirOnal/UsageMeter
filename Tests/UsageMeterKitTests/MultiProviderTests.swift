import XCTest
@testable import UsageMeterKit

final class MultiProviderTests: XCTestCase {

    // MARK: - AntigravityUsageDecoder

    func testAntigravityDecodesLiveCLISchema() {
        let json = """
        {
          "conversation_id": "",
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 0.58,
                      "reset_time": "2026-12-28T17:48:29Z"
                    },
                    {
                      "id": "gemini-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.96,
                      "reset_time": "2026-12-23T01:45:30Z"
                    }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {
                      "id": "3p-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 1
                    },
                    {
                      "id": "3p-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.75
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let usage = AntigravityUsageDecoder.decode(Data(json.utf8))
        XCTAssertNotNil(usage)
        XCTAssertEqual(usage?.provider, .antigravity)
        XCTAssertEqual(usage?.metrics.count, 4)

        // 5h is sorted before weekly within each group.
        XCTAssertEqual(usage?.metrics[0].id, "agy-gemini-5h")
        XCTAssertEqual(usage?.metrics[0].label, "Gemini 5-Hour")
        XCTAssertEqual(usage?.metrics[0].metric.percent ?? -1, 4.0, accuracy: 0.01)
        XCTAssertNotNil(usage?.metrics[0].metric.resetsAt)

        XCTAssertEqual(usage?.metrics[1].id, "agy-gemini-weekly")
        XCTAssertEqual(usage?.metrics[1].label, "Gemini Weekly")
        XCTAssertEqual(usage?.metrics[1].metric.percent ?? -1, 42.0, accuracy: 0.01)
        XCTAssertNotNil(usage?.metrics[1].metric.resetsAt)

        XCTAssertEqual(usage?.metrics[2].id, "agy-3p-5h")
        XCTAssertEqual(usage?.metrics[2].label, "Claude / GPT 5-Hour")
        XCTAssertEqual(usage?.metrics[2].metric.percent ?? -1, 25.0, accuracy: 0.01)
        XCTAssertNil(usage?.metrics[2].metric.resetsAt)

        XCTAssertEqual(usage?.metrics[3].id, "agy-3p-weekly")
        XCTAssertEqual(usage?.metrics[3].label, "Claude / GPT Weekly")
        XCTAssertEqual(usage?.metrics[3].metric.percent ?? -1, 0.0, accuracy: 0.01)
        XCTAssertEqual(usage?.peakPercent ?? -1, 42.0, accuracy: 0.01)
    }

    func testAntigravityToleratesLeadingLogLines() {
        let output = """
        I1223 00:37:06.353 server.go:1] Starting
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.5}]}]}}}
        """
        let usage = AntigravityUsageDecoder.decode(Data(output.utf8))
        XCTAssertEqual(usage?.metrics.first?.metric.displayPercent, 50)
    }

    func testAntigravityRejectsNonSuccessStatus() {
        let json = """
        {"status":"ERROR","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.5}]}]}}}
        """
        XCTAssertNil(AntigravityUsageDecoder.decode(Data(json.utf8)))
    }

    // MARK: - ChatGPTUsageDecoder

    func testChatGPTDecodesWhamUsageSchema() {
        let now = Date(timeIntervalSince1970: 1_797_970_000)
        let json = """
        {
          "plan_type": "plus",
          "rate_limit": {
            "primary_window": {
              "used_percent": 86,
              "limit_window_seconds": 18000,
              "reset_at": 1797981476
            },
            "secondary_window": {
              "used_percent": 90,
              "limit_window_seconds": 604800,
              "reset_after_seconds": 3600
            }
          },
          "code_review_rate_limit": {
            "primary_window": {
              "used_percent": 15,
              "reset_after_seconds": 1200
            }
          }
        }
        """

        let usage = ChatGPTUsageDecoder.decode(Data(json.utf8), now: now)
        XCTAssertNotNil(usage)
        XCTAssertEqual(usage?.provider, .chatgpt)
        XCTAssertEqual(usage?.planLabel, "Plus")
        XCTAssertEqual(usage?.metrics.count, 3)

        XCTAssertEqual(usage?.metrics[0].label, "5-Hour Limit")
        XCTAssertEqual(usage?.metrics[0].metric.displayPercent, 86)
        XCTAssertEqual(usage?.metrics[0].metric.resetsAt, Date(timeIntervalSince1970: 1_797_981_476))

        XCTAssertEqual(usage?.metrics[1].label, "Weekly Limit")
        XCTAssertEqual(usage?.metrics[1].metric.displayPercent, 90)
        XCTAssertEqual(usage?.metrics[1].metric.resetsAt, now.addingTimeInterval(3600))

        XCTAssertEqual(usage?.metrics[2].label, "Code Review")
        XCTAssertEqual(usage?.metrics[2].metric.displayPercent, 15)
        XCTAssertEqual(usage?.peakPercent, 90)
    }

    func testChatGPTDecodesCodexRateLimitsShape() {
        let json = """
        {
          "plan_type": "pro",
          "primary": {
            "used_percent": 34.5,
            "window_minutes": 300,
            "resets_at": 1797981476
          },
          "secondary": {
            "used_percent": 61.0,
            "window_minutes": 10080,
            "resets_at": 1798352455
          }
        }
        """

        let usage = ChatGPTUsageDecoder.decode(Data(json.utf8))
        XCTAssertEqual(usage?.planLabel, "Pro")
        XCTAssertEqual(usage?.metrics.count, 2)
        XCTAssertEqual(usage?.metrics[0].label, "5-Hour Limit")
        XCTAssertEqual(usage?.metrics[0].metric.displayPercent, 35)
        XCTAssertEqual(usage?.metrics[1].label, "Weekly Limit")
        XCTAssertEqual(usage?.metrics[1].metric.displayPercent, 61)
    }

    func testChatGPTRejectsUnrelatedJSON() {
        XCTAssertNil(ChatGPTUsageDecoder.decode(Data("{\"hello\":\"world\"}".utf8)))
    }

    // MARK: - LiveAntigravityUsageClient & DataEngine decoupling

    private struct MockAGYRunner: AntigravityCommandRunning {
        var isInstalled: Bool
        var payload: Data?
        func runUsageJSON() async throws -> Data? { payload }
    }

    private struct FailingProviderClient: ProviderUsageClient {
        let provider: AIProvider
        var isAvailable: Bool { get async { true } }
        func currentUsage() async throws -> ProviderUsage? {
            throw AccountUsageError.network("boom")
        }
    }

    private struct StaticProviderClient: ProviderUsageClient {
        let provider: AIProvider
        let usage: ProviderUsage?
        var isAvailable: Bool { get async { usage != nil } }
        func currentUsage() async throws -> ProviderUsage? { usage }
    }

    func testLiveAntigravityClientReturnsNilWhenNotInstalled() async throws {
        let client = LiveAntigravityUsageClient(runner: MockAGYRunner(isInstalled: false, payload: nil))
        let result = try await client.currentUsage()
        XCTAssertNil(result)
    }

    func testDataEngineDecouplesProvidersOnFailure() async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let agyUsage = ProviderUsage(
            provider: .antigravity,
            metrics: [ProviderLimitMetric(id: "agy-gemini-5h", label: "Gemini 5-Hour", metric: UsageMetric(percent: 12))]
        )
        let engine = DataEngine(
            configuration: EngineConfiguration(projectRoots: [tmp]),
            recordStore: UsageStore(directory: tmp),
            statusStore: StatusStore(directory: tmp),
            chatGPTClient: FailingProviderClient(provider: .chatgpt),
            antigravityClient: StaticProviderClient(provider: .antigravity, usage: agyUsage)
        )

        let snap = await engine.refreshAll()
        XCTAssertNil(snap.chatGPT)
        XCTAssertEqual(snap.antigravity?.metrics.first?.metric.displayPercent, 12)
        XCTAssertEqual(snap.activeExtraProviders.count, 1)
    }

    // MARK: - GaugeGeometry multi-segment math

    func testSegmentSpansDivideCircleSymmetrically() {
        let spans = GaugeGeometry.segmentSpans(count: 3, gapDegrees: 24)
        XCTAssertEqual(spans.count, 3)

        // Each slot is 120° with 24° gap → 96° arc.
        XCTAssertEqual(spans[0].startDeg, 78, accuracy: 0.001)
        XCTAssertEqual(spans[0].endDeg, -18, accuracy: 0.001)
        XCTAssertEqual(spans[1].startDeg, -42, accuracy: 0.001)
        XCTAssertEqual(spans[1].endDeg, -138, accuracy: 0.001)
        XCTAssertEqual(spans[2].startDeg, -162, accuracy: 0.001)
        XCTAssertEqual(spans[2].endDeg, -258, accuracy: 0.001)

        // Fill interpolation stays clamped in 0...1.
        XCTAssertEqual(spans[0].filledEndDeg(fraction: 0.0), 78, accuracy: 0.001)
        XCTAssertEqual(spans[0].filledEndDeg(fraction: 0.5), 30, accuracy: 0.001)
        XCTAssertEqual(spans[0].filledEndDeg(fraction: 1.0), -18, accuracy: 0.001)
        XCTAssertEqual(spans[0].filledEndDeg(fraction: 1.5), -18, accuracy: 0.001)
    }

    // MARK: - Composite zero-login fallback

    private struct StaticAccountClient: AccountUsageClient {
        let usage: AccountUsage?
        var isAuthenticated: Bool { get async { usage != nil } }
        func currentUsage() async throws -> AccountUsage? { usage }
    }

    private struct StubCodexAuth: CodexAuthProviding {
        let creds: CodexAuthCredentials?
        let fallback: ProviderUsage?
        func credentials() async -> CodexAuthCredentials? { creds }
        func fallbackSessionUsage() async -> ProviderUsage? { fallback }
    }

    func testCompositeAccountClientFallsBackToSecondClient() async throws {
        let fallback = AccountUsage(session: UsageMetric(percent: 45))
        let composite = CompositeAccountUsageClient(clients: [
            LocalOnlyAccountUsageClient(),
            StaticAccountClient(usage: fallback)
        ])
        let usage = try await composite.currentUsage()
        XCTAssertEqual(usage?.session?.displayPercent, 45)
    }

    func testCodexOAuthClientUsesSessionFallbackWhenNoCredentials() async throws {
        let sessionUsage = ProviderUsage(
            provider: .chatgpt,
            planLabel: "Plus",
            metrics: [ProviderLimitMetric(id: "chatgpt-primary", label: "5-Hour Limit", metric: UsageMetric(percent: 72))]
        )
        let client = CodexOAuthChatGPTClient(authProvider: StubCodexAuth(creds: nil, fallback: sessionUsage))
        let result = try await client.currentUsage()
        XCTAssertEqual(result?.metrics.first?.metric.displayPercent, 72)
    }

    // MARK: - OptimizationAdvisor

    func testAdvisorRecommendsProviderShiftWhenOneIsHighAndAnotherIsFree() {
        let snapshot = EngineSnapshot(
            account: AccountUsage(weekly: UsageMetric(percent: 92)),
            chatGPT: ProviderUsage(
                provider: .chatgpt,
                metrics: [ProviderLimitMetric(id: "gpt-5h", label: "5-Hour", metric: UsageMetric(percent: 85))]
            ),
            antigravity: ProviderUsage(
                provider: .antigravity,
                metrics: [ProviderLimitMetric(id: "agy-5h", label: "Gemini 5-Hour", metric: UsageMetric(percent: 12))]
            )
        )
        let insights = OptimizationAdvisor.analyze(snapshot: snapshot)
        let routing = insights.first { $0.category == .providers }
        XCTAssertNotNil(routing)
        XCTAssertEqual(routing?.severity, .action)
        XCTAssertTrue(routing?.title.contains("AGY") == true)
    }

    func testAdvisorFlagsHeavyModelMixAndLowCache() {
        let stats = ClaudeCodeStats(
            total: TokenUsage(inputTokens: 600_000, cacheCreationTokens: 300_000, cacheReadTokens: 300_000, outputTokens: 100_000),
            today: .zero,
            byModel: [
                ModelUsage(family: .opus, usage: TokenUsage(inputTokens: 1_200_000, outputTokens: 100_000)),
                ModelUsage(family: .sonnet, usage: TokenUsage(inputTokens: 200_000, outputTokens: 20_000))
            ],
            byProject: [
                ProjectUsage(projectID: "a", displayName: "alpha", usage: TokenUsage(inputTokens: 1_300_000), sessionCount: 5),
                ProjectUsage(projectID: "b", displayName: "beta", usage: TokenUsage(inputTokens: 200_000), sessionCount: 2)
            ]
        )
        let insights = OptimizationAdvisor.analyze(snapshot: EngineSnapshot(claudeCode: stats))
        XCTAssertTrue(insights.contains { $0.category == .models })
        XCTAssertTrue(insights.contains { $0.category == .caching && $0.severity == .tip })
        XCTAssertTrue(insights.contains { $0.category == .projects })
    }

    // MARK: - ConfigAuditScanner

    func testConfigAuditScannerDetectsMCPsAndSkillsWithoutReadingSecrets() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        try fm.createDirectory(at: tmp.appendingPathComponent(".codex/skills/my-skill"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tmp.appendingPathComponent(".agents/skills/skill-a"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tmp.appendingPathComponent(".agents/skills/skill-b"), withIntermediateDirectories: true)

        let claudeJSON = """
        { "mcpServers": { "filesystem": { "env": { "SECRET": "never-read" } }, "github": {} } }
        """
        try claudeJSON.write(to: tmp.appendingPathComponent(".claude.json"), atomically: true, encoding: .utf8)

        let codexTOML = """
        [mcp_servers.github]
        command = "npx"
        [mcp_servers.postgres]
        command = "npx"
        """
        try codexTOML.write(to: tmp.appendingPathComponent(".codex/config.toml"), atomically: true, encoding: .utf8)

        let report = ConfigAuditScanner.scan(homeDirectory: tmp, fileManager: fm)
        XCTAssertEqual(report.totalMCPCount, 4) // filesystem + github (claude), github + postgres (codex)
        XCTAssertEqual(report.totalSkillCount, 3)
        XCTAssertEqual(report.duplicateMCPNames, ["github"])
        XCTAssertGreaterThan(report.estimatedSessionOverheadTokens, 0)

        let bigReport = ConfigAuditReport(
            mcpServers: (0..<10).map { DiscoveredMCPServer(name: "mcp-\($0)", source: .claude) },
            skillDirectories: [SkillDirectorySummary(label: "Shared", count: 25)]
        )
        let insights = OptimizationAdvisor.analyze(snapshot: EngineSnapshot(configAudit: bigReport))
        XCTAssertTrue(insights.contains { $0.category == .config && $0.severity == .action })
    }

    // MARK: - ModelDisplayName & CodexLocalUsageScanner

    func testModelDisplayNamePreservesExactVersions() {
        XCTAssertEqual(ModelDisplayName.normalizeID("claude-opus-5-5-20260401"), "claude-opus-5-5")
        XCTAssertEqual(ModelDisplayName.normalizeID("claude-opus-5-6-20260601"), "claude-opus-5-6")
        XCTAssertEqual(ModelDisplayName.format("claude-opus-5-5-20260401"), "Claude Opus 5.5")
        XCTAssertEqual(ModelDisplayName.format("claude-opus-5-6-20260601"), "Claude Opus 5.6")
        XCTAssertEqual(ModelDisplayName.format("claude-sonnet-4-6"), "Claude Sonnet 4.6")
        XCTAssertEqual(ModelDisplayName.format("gpt-6.3-astra"), "GPT-6.3 Astra")
        XCTAssertEqual(ModelDisplayName.format("gpt-6-luna"), "GPT-6 Luna")
    }

    func testCodexLocalUsageScannerAggregatesExactModelsAndDeduplicates() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sessionDir = tmp.appendingPathComponent("sessions/2026/12/22", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)

        let jsonl = """
        {"timestamp":"2026-12-22T10:00:00Z","type":"turn_context","payload":{"model":"gpt-6.3-astra"}}
        {"timestamp":"2026-12-22T10:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":1000},"last_token_usage":{"input_tokens":800,"cached_input_tokens":600,"cache_write_input_tokens":100,"output_tokens":200,"total_tokens":1000}}}}
        {"timestamp":"2026-12-22T10:01:01Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":1000},"last_token_usage":{"input_tokens":800,"cached_input_tokens":600,"cache_write_input_tokens":100,"output_tokens":200,"total_tokens":1000}}}}
        {"timestamp":"2026-12-22T11:00:00Z","type":"turn_context","payload":{"model":"gpt-6-luna"}}
        {"timestamp":"2026-12-22T11:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":1500},"last_token_usage":{"input_tokens":400,"cached_input_tokens":100,"cache_write_input_tokens":0,"output_tokens":100,"total_tokens":500}}}}
        """
        try jsonl.write(to: sessionDir.appendingPathComponent("rollout-test.jsonl"), atomically: true, encoding: .utf8)

        let stats = CodexLocalUsageScanner.scan(codexDir: tmp)
        XCTAssertNotNil(stats)
        XCTAssertEqual(stats?.sessionCount, 1)
        XCTAssertEqual(stats?.recordCount, 2) // duplicate total_tokens=1000 skipped
        XCTAssertEqual(stats?.byExactModel.count, 2)
        XCTAssertEqual(stats?.byExactModel[0].displayName, "GPT-6.3 Astra")
        XCTAssertEqual(stats?.byExactModel[0].usage.inputTokens, 200) // 800 - 600 cached
        XCTAssertEqual(stats?.byExactModel[0].usage.cacheReadTokens, 600)
        XCTAssertEqual(stats?.byExactModel[1].displayName, "GPT-6 Luna")
    }

    // MARK: - LocalClaudeLimitsClient (zero Keychain)

    func testLocalClaudeLimitsClientDecodesStatuslineFile() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let json = """
        {"five_hour":{"used_percentage":23.5,"resets_at":1798000000},"seven_day":{"used_percentage":59,"resets_at":1798012800}}
        """
        try json.write(to: tmp.appendingPathComponent(".statusline-limits.json"), atomically: true, encoding: .utf8)

        let client = LocalClaudeLimitsClient(claudeDirectory: { tmp })
        let available = await client.isAuthenticated
        XCTAssertTrue(available)
        let usage = try await client.currentUsage()
        XCTAssertEqual(usage?.session?.displayPercent, 24)
        XCTAssertEqual(usage?.session?.resetsAt, Date(timeIntervalSince1970: 1_798_000_000))
        XCTAssertEqual(usage?.weekly?.displayPercent, 59)
        XCTAssertEqual(usage?.weekly?.resetsAt, Date(timeIntervalSince1970: 1_798_012_800))
    }

    func testLocalClaudeLimitsClientReturnsNilWhenMissing() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let client = LocalClaudeLimitsClient(claudeDirectory: { tmp })
        let available = await client.isAuthenticated
        XCTAssertFalse(available)
        let usage = try await client.currentUsage()
        XCTAssertNil(usage)
    }
}
