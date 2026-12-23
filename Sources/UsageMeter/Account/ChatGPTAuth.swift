#if !APPSTORE
import Foundation
import Combine
import WebKit
import os
import UsageMeterKit

/// App-side bridge for ChatGPT account usage: owns its own isolated, persistent
/// `WKWebsiteDataStore` (separate from Claude's), tracks login state, exposes
/// host-scoped cookies + discovered endpoint to `LiveChatGPTUsageClient`, and
/// handles logout.
///
/// Privacy hard rule: only usage-shaped first-party responses (`wham/usage`,
/// `rate_limit`, `usage`) are ever inspected; never conversation content.
@MainActor
final class ChatGPTAuth: ObservableObject, AccountSessionProviding, AccountEndpointProviding, ProviderCapturedUsageProviding {
    @Published private(set) var isAuthenticated: Bool
    @Published private(set) var endpointInfo: AccountEndpointInfo?
    @Published private(set) var lastCaptured: ProviderUsage?
    @Published private(set) var captureCount = 0

    /// Lazily initialized so WebKit is never loaded when Codex OAuth is used.
    private var _dataStore: WKWebsiteDataStore?
    var dataStore: WKWebsiteDataStore {
        if let existing = _dataStore { return existing }
        let store = WKWebsiteDataStore(forIdentifier: Self.storeIdentifier)
        _dataStore = store
        return store
    }
    private var cookieWarmup: WKWebView?

    private let endpointFileURL: URL
    private let captureFileURL: URL

    private static let log = Logger(subsystem: "com.omeryasir.usagemeter", category: "chatgpt")
    private static let storeIdentifier = UUID(uuidString: "A9C4D5E6-7890-4123-8456-789ABCDEF012")!
    private static let usagePathTokens = ["wham/usage", "rate_limit", "ratelimit", "rate-limit", "usage", "quota"]

    init() {
        let dir = UsageStore.defaultDirectory()
        self.endpointFileURL = dir.appendingPathComponent("chatgpt_endpoint.json", isDirectory: false)
        self.captureFileURL = dir.appendingPathComponent("chatgpt_capture.json", isDirectory: false)

        let info = Self.loadEndpoint(from: endpointFileURL)
        self.endpointInfo = info
        self.isAuthenticated = info != nil

        if info != nil {
            let warmupConfig = WKWebViewConfiguration()
            warmupConfig.websiteDataStore = dataStore
            let warmup = WKWebView(frame: .zero, configuration: warmupConfig)
            warmup.loadHTMLString("", baseURL: nil)
            self.cookieWarmup = warmup
            Task { await reconcileLoginState() }
        }
    }

    // MARK: - AccountSessionProviding

    var isLoggedIn: Bool { get async { isAuthenticated } }

    func cookieHeader(for host: String) async -> String? {
        guard _dataStore != nil else { return nil }
        let target = host.lowercased()
        let relevant = await allCookies().filter { Self.cookie($0, matchesHost: target) }
        guard !relevant.isEmpty else { return nil }
        return relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    private static func cookie(_ cookie: HTTPCookie, matchesHost host: String) -> Bool {
        var domain = cookie.domain.lowercased()
        if domain.hasPrefix(".") { domain.removeFirst() }
        return host == domain || host.hasSuffix("." + domain)
    }

    // MARK: - AccountEndpointProviding

    func usageEndpoint() async -> AccountEndpointInfo? { endpointInfo }

    // MARK: - ProviderCapturedUsageProviding

    func recentCapturedUsage(maxAge: TimeInterval) async -> ProviderUsage? {
        guard let usage = lastCaptured, let at = usage.fetchedAt,
              Date().timeIntervalSince(at) <= maxAge else { return nil }
        return usage
    }

    // MARK: - Auth state

    func setAuthenticated(_ value: Bool) {
        if isAuthenticated != value {
            Self.log.notice("chatgpt auth state \(self.isAuthenticated) → \(value)")
            isAuthenticated = value
        }
        if !value, lastCaptured != nil { lastCaptured = nil }
    }

    private func reconcileLoginState() async {
        defer { cookieWarmup = nil }
        for attempt in 1...6 {
            if await cookieHeader(for: "chatgpt.com") != nil {
                Self.log.notice("reconcile: chatgpt.com cookies present (attempt \(attempt))")
                if endpointInfo != nil { setAuthenticated(true) }
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        setAuthenticated(false)
    }

    // MARK: - Capture

    func ingestCapture(url: String, status: Int, body: String) {
        captureCount += 1
        guard let parsed = URL(string: url), ChatGPTHosts.isFirstParty(url: parsed) else { return }
        let path = parsed.path.lowercased()
        let isUsage = Self.usagePathTokens.contains { path.contains($0) }
        guard isUsage, (200..<300).contains(status), !body.isEmpty else { return }

        let captureFileURL = self.captureFileURL
        Task.detached(priority: .utility) {
            let decoded = ChatGPTUsageDecoder.decode(Data(body.utf8))
            Self.writeLastCapture(url: url, status: status, body: body, to: captureFileURL)
            await MainActor.run {
                if let usage = decoded, usage.hasAnyMetric {
                    self.lastCaptured = usage
                    self.rememberEndpoint(url)
                }
            }
        }
    }

    private func rememberEndpoint(_ url: String) {
        let info = AccountEndpointInfo(url: url, method: "GET", capturedAt: Date())
        guard let resolved = info.resolvedURL, ChatGPTHosts.isFirstParty(url: resolved) else { return }
        if endpointInfo?.url != url {
            endpointInfo = info
            Self.saveEndpoint(info, to: endpointFileURL)
        }
        isAuthenticated = true
    }

    // MARK: - Logout

    func logout() async {
        Self.log.notice("chatgpt logout: user-initiated wipe")
        if _dataStore != nil {
            await removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        }
        cookieWarmup = nil
        _dataStore = nil
        try? FileManager.default.removeItem(at: endpointFileURL)
        try? FileManager.default.removeItem(at: captureFileURL)
        endpointInfo = nil
        lastCaptured = nil
        captureCount = 0
        isAuthenticated = false
    }

    // MARK: - WebKit async wrappers

    private func allCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            dataStore.httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
    }

    private func removeData(ofTypes types: Set<String>) async {
        await withCheckedContinuation { continuation in
            dataStore.removeData(ofTypes: types, modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }

    // MARK: - Persistence

    private static func loadEndpoint(from fileURL: URL) -> AccountEndpointInfo? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(AccountEndpointInfo.self, from: data)
    }

    private static func saveEndpoint(_ info: AccountEndpointInfo, to fileURL: URL) {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(info).write(to: fileURL, options: [.atomic])
    }

    nonisolated private static func writeLastCapture(url: String, status: Int, body: String, to fileURL: URL) {
        struct Capture: Codable { var url: String; var status: Int; var body: String; var at: Date }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = Capture(url: url, status: status, body: String(body.prefix(20000)), at: Date())
        try? encoder.encode(payload).write(to: fileURL, options: [.atomic])
    }
}
#endif
