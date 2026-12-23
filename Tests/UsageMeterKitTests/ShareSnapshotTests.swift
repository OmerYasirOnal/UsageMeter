import Foundation
import XCTest
@testable import UsageMeterKit

final class ShareSnapshotTests: XCTestCase {
    private let fixedNow = TestTime.date("2026-12-22T22:10:00Z")

    private func makeRichSnapshot() -> EngineSnapshot {
        let exactModels: [ExactModelUsage] = [
            ExactModelUsage(
                provider: .claude,
                modelID: "claude-opus-4-6",
                displayName: "Claude Opus 4.6",
                usage: TokenUsage(inputTokens: 100_000, cacheCreationTokens: 50_000, cacheReadTokens: 850_000, outputTokens: 120_000),
                recordCount: 40,
                topProjects: ["-Users-alice-TopSecretProject", "/Users/alice/PrivateVault"]
            ),
            ExactModelUsage(
                provider: .claude,
                modelID: "claude-opus-4-5",
                displayName: "Claude Opus 4.5",
                usage: TokenUsage(inputTokens: 80_000, cacheCreationTokens: 20_000, cacheReadTokens: 500_000, outputTokens: 90_000),
                recordCount: 25,
                topProjects: ["BankingCore"]
            ),
            ExactModelUsage(
                provider: .claude,
                modelID: "claude-sonnet-4-6",
                displayName: "Claude Sonnet 4.6",
                usage: TokenUsage(inputTokens: 60_000, cacheCreationTokens: 10_000, cacheReadTokens: 430_000, outputTokens: 80_000),
                recordCount: 30,
                topProjects: ["ClientAlpha"]
            ),
            ExactModelUsage(
                provider: .claude,
                modelID: "claude-haiku-4-5",
                displayName: "Claude Haiku 4.5",
                usage: TokenUsage(inputTokens: 40_000, cacheCreationTokens: 5_000, cacheReadTokens: 255_000, outputTokens: 50_000),
                recordCount: 20
            ),
            ExactModelUsage(
                provider: .claude,
                modelID: "claude-fable-5",
                displayName: "Claude Fable 5",
                usage: TokenUsage(inputTokens: 30_000, cacheCreationTokens: 5_000, cacheReadTokens: 165_000, outputTokens: 40_000),
                recordCount: 10
            ),
            ExactModelUsage(
                provider: .claude,
                modelID: "claude-mythos-5",
                displayName: "Claude Mythos 5",
                usage: TokenUsage(inputTokens: 20_000, cacheCreationTokens: 5_000, cacheReadTokens: 75_000, outputTokens: 25_000),
                recordCount: 8
            ),
            ExactModelUsage(
                provider: .claude,
                modelID: "/Users/alice/local-model",
                displayName: "/Users/alice/SecretModelPath",
                usage: TokenUsage(inputTokens: 5_000, outputTokens: 5_000),
                recordCount: 2
            )
        ]

        let codexModels: [ExactModelUsage] = [
            ExactModelUsage(
                provider: .chatgpt,
                modelID: "gpt-6.3-astra",
                displayName: "GPT-6.3 Astra",
                usage: TokenUsage(inputTokens: 90_000, cacheCreationTokens: 0, cacheReadTokens: 310_000, outputTokens: 100_000),
                recordCount: 18,
                topProjects: ["/Users/alice/HiddenCodexRepo"]
            )
        ]

        var days: [DailyUsage] = []
        for day in 1...20 {
            let key = String(format: "2026-12-%02d", day)
            days.append(DailyUsage(day: key, usage: TokenUsage(inputTokens: day * 10_000)))
        }

        let claudeStats = ClaudeCodeStats(
            total: TokenUsage(
                inputTokens: 335_000,
                cacheCreationTokens: 95_000,
                cacheReadTokens: 2_270_000,
                outputTokens: 410_000
            ),
            today: TokenUsage(inputTokens: 50_000, cacheReadTokens: 150_000, outputTokens: 25_000),
            byModel: [
                ModelUsage(family: .opus, usage: TokenUsage(inputTokens: 200_000, cacheReadTokens: 1_350_000, outputTokens: 210_000))
            ],
            byExactModel: exactModels,
            byProject: [
                ProjectUsage(
                    projectID: "-Users-alice-TopSecretProject",
                    displayName: "TopSecretProject",
                    usage: TokenUsage(inputTokens: 2_000_000),
                    sessionCount: 15
                ),
                ProjectUsage(
                    projectID: "-Users-alice-BankingCore",
                    displayName: "BankingCore",
                    usage: TokenUsage(inputTokens: 200_000),
                    sessionCount: 3
                )
            ],
            byDay: days,
            byProjectModel: [
                ProjectModelUsage(
                    projectID: "-Users-alice-TopSecretProject",
                    displayName: "TopSecretProject",
                    family: .opus,
                    usage: TokenUsage(inputTokens: 2_000_000)
                )
            ],
            sessionCount: 18,
            recordCount: 135
        )

        let codexStats = ProviderLocalStats(
            provider: .chatgpt,
            total: TokenUsage(inputTokens: 90_000, cacheReadTokens: 310_000, outputTokens: 100_000),
            today: TokenUsage(inputTokens: 10_000, cacheReadTokens: 40_000, outputTokens: 10_000),
            byDay: [DailyUsage(day: "2026-12-20", usage: TokenUsage(inputTokens: 50_000))],
            byExactModel: codexModels,
            sessionCount: 4,
            recordCount: 18
        )

        return EngineSnapshot(
            claudeCode: claudeStats,
            codexLocal: codexStats,
            account: AccountUsage(
                session: UsageMetric(percent: 42.4),
                weekly: UsageMetric(percent: 38.0)
            ),
            chatGPT: ProviderUsage(
                provider: .chatgpt,
                planLabel: "Plus",
                metrics: [ProviderLimitMetric(id: "5h", label: "5-Hour", metric: UsageMetric(percent: 40.0))]
            ),
            antigravity: ProviderUsage(
                provider: .antigravity,
                planLabel: "Pro",
                metrics: [ProviderLimitMetric(id: "w", label: "Weekly", metric: UsageMetric(percent: 46.0))]
            ),
            lastUpdated: fixedNow
        )
    }

    // MARK: - Theme Building

    func testAllThemesBuildValidPayloads() throws {
        let snapshot = makeRichSnapshot()
        let allowedProviders: Set<String> = ["claude", "chatgpt", "antigravity"]
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        for theme in ShareCardTheme.allCases {
            let payload = ShareSnapshotBuilder.build(
                from: snapshot,
                theme: theme,
                displayName: "Yasir",
                now: fixedNow
            )

            XCTAssertEqual(payload.schemaVersion, 1)
            XCTAssertEqual(payload.theme, theme)
            XCTAssertEqual(payload.displayName, "Yasir")
            XCTAssertNotNil(iso.date(from: payload.createdAt))
            XCTAssertFalse(payload.periodLabel.isEmpty)
            XCTAssertEqual(payload.totalTokens, 3_610_000)
            XCTAssertEqual(payload.todayTokens, 285_000)
            XCTAssertEqual(payload.sessions, 22)
            XCTAssertEqual(payload.activeDays, 20)
            XCTAssertTrue((0...100).contains(payload.cacheHitPercent))
            XCTAssertTrue((0...100).contains(payload.efficiencyScore))
            XCTAssertTrue(Set(payload.providers.keys).isSubset(of: allowedProviders))
            XCTAssertTrue(payload.providers.values.allSatisfy { (0...100).contains($0) })
            XCTAssertLessThanOrEqual(payload.topModels.count, 6)
            XCTAssertLessThanOrEqual(payload.dailySparkline.count, 14)
            XCTAssertLessThanOrEqual(payload.insightHighlight.count, 160)
            XCTAssertFalse(payload.insightHighlight.isEmpty)

            let decoded = try JSONDecoder().decode(ShareSnapshotPayload.self, from: JSONEncoder().encode(payload))
            XCTAssertEqual(decoded, payload)
        }
    }

    func testThemeMetadataValues() {
        XCTAssertEqual(ShareCardTheme.dailyPulse.rawValue, "daily_pulse")
        XCTAssertEqual(ShareCardTheme.dailyPulse.title, "Daily Pulse")
        XCTAssertEqual(ShareCardTheme.dailyPulse.subtitle, "Today's live limits & momentum")

        XCTAssertEqual(ShareCardTheme.weeklyFlex.rawValue, "weekly_flex")
        XCTAssertEqual(ShareCardTheme.weeklyFlex.title, "Weekly Flex")
        XCTAssertEqual(ShareCardTheme.weeklyFlex.subtitle, "7-day volume, streak & sparkline")

        XCTAssertEqual(ShareCardTheme.modelClash.rawValue, "model_clash")
        XCTAssertEqual(ShareCardTheme.modelClash.title, "Model Clash")
        XCTAssertEqual(ShareCardTheme.modelClash.subtitle, "Exact model version comparison")

        XCTAssertEqual(ShareCardTheme.efficiencyScore.rawValue, "efficiency_score")
        XCTAssertEqual(ShareCardTheme.efficiencyScore.title, "Efficiency Score")
        XCTAssertEqual(ShareCardTheme.efficiencyScore.subtitle, "Cache hit rate & optimization grade")
    }

    // MARK: - Privacy Guarantee

    func testPrivacyNeverLeaksProjectNamesOrPathsInPayloadOrFirestoreJSON() throws {
        let snapshot = makeRichSnapshot()
        let forbiddenTokens = [
            "TopSecretProject",
            "BankingCore",
            "ClientAlpha",
            "PrivateVault",
            "HiddenCodexRepo",
            "SecretModelPath",
            "/Users/",
            "alice",
            "project"
        ]

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        for theme in ShareCardTheme.allCases {
            let payload = ShareSnapshotBuilder.build(
                from: snapshot,
                theme: theme,
                displayName: "   ",
                now: fixedNow
            )
            XCTAssertEqual(payload.displayName, "Anonymous")

            let payloadJSON = String(decoding: try encoder.encode(payload), as: UTF8.self)
            let firestoreJSON = String(decoding: try FirestoreRESTShareClient.firestoreDocumentJSON(for: payload), as: UTF8.self)

            for token in forbiddenTokens {
                XCTAssertFalse(
                    payloadJSON.localizedCaseInsensitiveContains(token),
                    "ShareSnapshotPayload leaked '\(token)' for theme \(theme.rawValue)"
                )
                XCTAssertFalse(
                    firestoreJSON.localizedCaseInsensitiveContains(token),
                    "Firestore JSON leaked '\(token)' for theme \(theme.rawValue)"
                )
            }
        }
    }

    // MARK: - Bounds & Scoring

    func testTopModelsCappedAtSixAndSparklineCappedAtFourteen() {
        let snapshot = makeRichSnapshot()
        let payload = ShareSnapshotBuilder.build(from: snapshot, theme: .modelClash, now: fixedNow)

        XCTAssertEqual(payload.topModels.count, 6)
        XCTAssertEqual(payload.topModels[0].name, "Claude Opus 4.6")
        XCTAssertEqual(payload.topModels[1].name, "Claude Opus 4.5")
        XCTAssertEqual(payload.topModels[2].name, "Claude Sonnet 4.6")
        XCTAssertEqual(payload.topModels[3].name, "GPT-6.3 Astra")
        XCTAssertEqual(payload.topModels[3].provider, "chatgpt")

        XCTAssertEqual(payload.dailySparkline.count, 14)
        // First of the last 14 days (Dec 7 through Dec 20).
        XCTAssertEqual(payload.dailySparkline.first, 70_000)
        // Dec 20 combines Claude (200_000) + Codex (50_000).
        XCTAssertEqual(payload.dailySparkline.last, 250_000)
    }

    func testEfficiencyScoreRewardsHighCacheAndBalancedProviders() {
        let emptyPayload = ShareSnapshotBuilder.build(from: .empty, theme: .efficiencyScore, now: fixedNow)
        XCTAssertEqual(emptyPayload.efficiencyScore, 0)
        XCTAssertEqual(emptyPayload.cacheHitPercent, 0)

        let balancedHighCache = EngineSnapshot(
            claudeCode: ClaudeCodeStats(
                total: TokenUsage(inputTokens: 10_000, cacheReadTokens: 90_000, outputTokens: 10_000)
            ),
            account: AccountUsage(session: UsageMetric(percent: 45)),
            chatGPT: ProviderUsage(
                provider: .chatgpt,
                metrics: [ProviderLimitMetric(id: "5h", label: "5-Hour", metric: UsageMetric(percent: 45))]
            )
        )
        let skewedLowCache = EngineSnapshot(
            claudeCode: ClaudeCodeStats(
                total: TokenUsage(inputTokens: 80_000, cacheReadTokens: 20_000, outputTokens: 10_000)
            ),
            account: AccountUsage(session: UsageMetric(percent: 95)),
            chatGPT: ProviderUsage(
                provider: .chatgpt,
                metrics: [ProviderLimitMetric(id: "5h", label: "5-Hour", metric: UsageMetric(percent: 10))]
            )
        )
        let skewedHighCache = EngineSnapshot(
            claudeCode: ClaudeCodeStats(
                total: TokenUsage(inputTokens: 10_000, cacheReadTokens: 90_000, outputTokens: 10_000)
            ),
            account: AccountUsage(session: UsageMetric(percent: 95)),
            chatGPT: ProviderUsage(
                provider: .chatgpt,
                metrics: [ProviderLimitMetric(id: "5h", label: "5-Hour", metric: UsageMetric(percent: 10))]
            )
        )

        let highScore = ShareSnapshotBuilder.build(from: balancedHighCache, theme: .efficiencyScore, now: fixedNow).efficiencyScore
        let skewedHighCacheScore = ShareSnapshotBuilder.build(from: skewedHighCache, theme: .efficiencyScore, now: fixedNow).efficiencyScore
        let lowScore = ShareSnapshotBuilder.build(from: skewedLowCache, theme: .efficiencyScore, now: fixedNow).efficiencyScore

        XCTAssertGreaterThan(highScore, skewedHighCacheScore)
        XCTAssertGreaterThan(skewedHighCacheScore, lowScore)
        XCTAssertTrue((0...100).contains(highScore))
        XCTAssertTrue((0...100).contains(lowScore))
    }

    // MARK: - Firestore REST v1 Document Shape

    func testFirestoreDocumentJSONMatchesV1Structure() throws {
        let payload = ShareSnapshotPayload(
            theme: .weeklyFlex,
            displayName: "Omer",
            createdAt: "2026-12-22T22:10:00Z",
            periodLabel: "Last 7 Days",
            totalTokens: 150_000,
            todayTokens: 25_000,
            cacheHitPercent: 84,
            efficiencyScore: 81,
            activeDays: 5,
            sessions: 9,
            providers: ["claude": 44, "chatgpt": 30],
            topModels: [
                SharedModelStat(
                    name: "Claude Opus 4.6",
                    provider: "claude",
                    tokens: 100_000,
                    sharePercent: 67,
                    cacheHitPercent: 88
                )
            ],
            insightHighlight: "5 active days with 150.0K tokens.",
            dailySparkline: [10_000, 20_000, 25_000]
        )

        let data = try FirestoreRESTShareClient.firestoreDocumentJSON(for: payload)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let fields = try XCTUnwrap(root["fields"] as? [String: Any])

        XCTAssertEqual((fields["schemaVersion"] as? [String: String])?["integerValue"], "1")
        XCTAssertEqual((fields["theme"] as? [String: String])?["stringValue"], "weekly_flex")
        XCTAssertEqual((fields["displayName"] as? [String: String])?["stringValue"], "Omer")
        XCTAssertEqual((fields["createdAt"] as? [String: String])?["stringValue"], "2026-12-22T22:10:00Z")
        XCTAssertEqual((fields["periodLabel"] as? [String: String])?["stringValue"], "Last 7 Days")
        XCTAssertEqual((fields["totalTokens"] as? [String: String])?["integerValue"], "150000")
        XCTAssertEqual((fields["todayTokens"] as? [String: String])?["integerValue"], "25000")
        XCTAssertEqual((fields["cacheHitPercent"] as? [String: String])?["integerValue"], "84")
        XCTAssertEqual((fields["efficiencyScore"] as? [String: String])?["integerValue"], "81")
        XCTAssertEqual((fields["activeDays"] as? [String: String])?["integerValue"], "5")
        XCTAssertEqual((fields["sessions"] as? [String: String])?["integerValue"], "9")
        XCTAssertEqual((fields["insightHighlight"] as? [String: String])?["stringValue"], "5 active days with 150.0K tokens.")

        let providersMap = try XCTUnwrap(fields["providers"] as? [String: Any])
        let providerWrapper = try XCTUnwrap(providersMap["mapValue"] as? [String: Any])
        let providerFields = try XCTUnwrap(providerWrapper["fields"] as? [String: Any])
        XCTAssertEqual((providerFields["claude"] as? [String: String])?["integerValue"], "44")
        XCTAssertEqual((providerFields["chatgpt"] as? [String: String])?["integerValue"], "30")

        let topModelsMap = try XCTUnwrap(fields["topModels"] as? [String: Any])
        let topModelsArray = try XCTUnwrap(topModelsMap["arrayValue"] as? [String: Any])
        let modelValues = try XCTUnwrap(topModelsArray["values"] as? [[String: Any]])
        XCTAssertEqual(modelValues.count, 1)
        let firstModelWrapper = try XCTUnwrap(modelValues[0]["mapValue"] as? [String: Any])
        let firstModelFields = try XCTUnwrap(firstModelWrapper["fields"] as? [String: Any])
        XCTAssertEqual((firstModelFields["name"] as? [String: String])?["stringValue"], "Claude Opus 4.6")
        XCTAssertEqual((firstModelFields["provider"] as? [String: String])?["stringValue"], "claude")
        XCTAssertEqual((firstModelFields["tokens"] as? [String: String])?["integerValue"], "100000")
        XCTAssertEqual((firstModelFields["sharePercent"] as? [String: String])?["integerValue"], "67")
        XCTAssertEqual((firstModelFields["cacheHitPercent"] as? [String: String])?["integerValue"], "88")

        let sparklineMap = try XCTUnwrap(fields["dailySparkline"] as? [String: Any])
        let sparklineArray = try XCTUnwrap(sparklineMap["arrayValue"] as? [String: Any])
        let sparklineValues = try XCTUnwrap(sparklineArray["values"] as? [[String: String]])
        XCTAssertEqual(sparklineValues.map { $0["integerValue"] }, ["10000", "20000", "25000"])
    }

    // MARK: - FirestoreRESTShareClient

    func testClientBuildsRequestURLAndHandlesSuccess() async throws {
        let token = UUID().uuidString
        let session = makeStubSession(token: token) { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            let url = try XCTUnwrap(request.url)
            let urlString = url.absoluteString
            XCTAssertTrue(
                urlString.hasPrefix("https://firestore.googleapis.com/v1/projects/test-project/databases/(default)/documents/shares?documentId="),
                "Unexpected URL: \(urlString)"
            )
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let docID = try XCTUnwrap(components.queryItems?.first(where: { $0.name == "documentId" })?.value)
            XCTAssertEqual(docID.count, 14)

            let bodyData = try XCTUnwrap(Self.readBody(from: request))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
            XCTAssertNotNil(json["fields"])

            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data("{\"name\":\"ok\"}".utf8), response)
        }
        defer { StubURLProtocol.unregister(token: token) }

        let config = FirebaseShareConfig(projectID: "test-project")
        let client = FirestoreRESTShareClient(config: config, session: session)
        let payload = ShareSnapshotBuilder.build(from: makeRichSnapshot(), theme: .dailyPulse, now: fixedNow)

        let result = try await client.publish(payload)
        XCTAssertEqual(result.shareID.count, 14)
        XCTAssertNotNil(result.shareID.range(of: #"^[A-Za-z0-9]{14}$"#, options: .regularExpression))
        XCTAssertEqual(result.url.absoluteString, "https://test-project.web.app/s/\(result.shareID)")
    }

    func testClientHandlesHTTPError() async {
        let token = UUID().uuidString
        let session = makeStubSession(token: token) { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
            return (Data("permission denied".utf8), response)
        }
        defer { StubURLProtocol.unregister(token: token) }

        let client = FirestoreRESTShareClient(
            config: FirebaseShareConfig(projectID: "test-project"),
            session: session,
            idGenerator: { "AbCdEf12345678" }
        )
        let payload = ShareSnapshotBuilder.build(from: .empty, theme: .dailyPulse, now: fixedNow)

        do {
            _ = try await client.publish(payload)
            XCTFail("Expected SharePublishError.httpStatus")
        } catch let error as SharePublishError {
            XCTAssertEqual(error, .httpStatus(403, "permission denied"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testClientHandlesNetworkErrorAndInvalidConfig() async {
        let token = UUID().uuidString
        let session = makeStubSession(token: token) { _ in
            throw URLError(.notConnectedToInternet)
        }
        defer { StubURLProtocol.unregister(token: token) }

        let payload = ShareSnapshotBuilder.build(from: .empty, theme: .dailyPulse, now: fixedNow)

        let client = FirestoreRESTShareClient(
            config: FirebaseShareConfig(projectID: "test-project"),
            session: session
        )
        do {
            _ = try await client.publish(payload)
            XCTFail("Expected SharePublishError.network")
        } catch let error as SharePublishError {
            if case .network(let message) = error {
                XCTAssertFalse(message.isEmpty)
            } else {
                XCTFail("Expected .network, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let badClient = FirestoreRESTShareClient(
            config: FirebaseShareConfig(projectID: "bad/project?id"),
            session: session
        )
        do {
            _ = try await badClient.publish(payload)
            XCTFail("Expected SharePublishError.invalidConfig")
        } catch let error as SharePublishError {
            XCTAssertEqual(error, .invalidConfig)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Helpers

    private func makeStubSession(
        token: String,
        handler: @escaping @Sendable (URLRequest) throws -> (Data, URLResponse)
    ) -> URLSession {
        StubURLProtocol.register(token: token, handler: handler)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.httpAdditionalHeaders = [StubURLProtocol.tokenHeader: token]
        return URLSession(configuration: config)
    }

    private static func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private final class StubURLProtocol: URLProtocol {
    static let tokenHeader = "X-UsageMeter-Test-Token"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: @Sendable (URLRequest) throws -> (Data, URLResponse)] = [:]

    static func register(
        token: String,
        handler: @escaping @Sendable (URLRequest) throws -> (Data, URLResponse)
    ) {
        lock.lock()
        handlers[token] = handler
        lock.unlock()
    }

    static func unregister(token: String) {
        lock.lock()
        handlers.removeValue(forKey: token)
        lock.unlock()
    }

    private static func handler(for request: URLRequest) -> (@Sendable (URLRequest) throws -> (Data, URLResponse))? {
        guard let token = request.value(forHTTPHeaderField: tokenHeader) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return handlers[token]
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: tokenHeader) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (data, response) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
