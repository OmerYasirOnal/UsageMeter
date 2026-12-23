import Foundation

/// Decodes ChatGPT usage responses (`chatgpt.com/backend-api/wham/usage` and
/// Codex `rate_limits` payloads) into a normalized `ProviderUsage`.
///
/// Privacy hard rule: reads only usage percentages, window durations, reset
/// timestamps, and plan type. Never reads prompts or message content.
public enum ChatGPTUsageDecoder {
    public static func decode(_ data: Data, now: Date = Date()) -> ProviderUsage? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let planLabel = (root["plan_type"] as? String)
            .map { formatPlanLabel($0) }

        var metrics: [ProviderLimitMetric] = []

        // Shape 1: chatgpt.com/backend-api/wham/usage
        // { "plan_type": "plus", "rate_limit": { "primary_window": {...}, "secondary_window": {...} },
        //   "code_review_rate_limit": { "primary_window": {...} } }
        if let rateLimit = root["rate_limit"] as? [String: Any] {
            if let primary = rateLimit["primary_window"] as? [String: Any],
               let parsed = parseWindow(primary, defaultID: "chatgpt-primary", defaultLabel: "5-Hour Limit", now: now) {
                metrics.append(parsed)
            }
            if let secondary = rateLimit["secondary_window"] as? [String: Any],
               let parsed = parseWindow(secondary, defaultID: "chatgpt-secondary", defaultLabel: "Weekly Limit", now: now) {
                metrics.append(parsed)
            }
        }

        // Optional code review bucket on wham/usage.
        if let codeReview = root["code_review_rate_limit"] as? [String: Any],
           let primary = codeReview["primary_window"] as? [String: Any],
           let parsed = parseWindow(primary, defaultID: "chatgpt-code-review", defaultLabel: "Code Review", now: now) {
            metrics.append(parsed)
        }

        // Shape 2: Codex session rate_limits object
        // { "plan_type": "plus", "primary": { "used_percent": 86, "window_minutes": 300, "resets_at": 1797981476 },
        //   "secondary": { "used_percent": 90, "window_minutes": 10080, "resets_at": 1798352455 } }
        if metrics.isEmpty {
            let container = (root["rate_limits"] as? [String: Any]) ?? root
            if let primary = container["primary"] as? [String: Any],
               let parsed = parseWindow(primary, defaultID: "chatgpt-primary", defaultLabel: "5-Hour Limit", now: now) {
                metrics.append(parsed)
            }
            if let secondary = container["secondary"] as? [String: Any],
               let parsed = parseWindow(secondary, defaultID: "chatgpt-secondary", defaultLabel: "Weekly Limit", now: now) {
                metrics.append(parsed)
            }
        }

        guard !metrics.isEmpty else { return nil }
        return ProviderUsage(
            provider: .chatgpt,
            planLabel: planLabel,
            metrics: metrics,
            fetchedAt: now
        )
    }

    private static func parseWindow(
        _ dict: [String: Any],
        defaultID: String,
        defaultLabel: String,
        now: Date
    ) -> ProviderLimitMetric? {
        let percent: Double
        if let used = number(dict["used_percent"]) {
            percent = used
        } else if let util = number(dict["utilization"]) {
            percent = util <= 1.0 && util > 0 ? util * 100.0 : util
        } else if let remaining = number(dict["remaining_fraction"]) {
            percent = (1.0 - min(max(remaining, 0.0), 1.0)) * 100.0
        } else {
            return nil
        }

        let resetDate = parseResetDate(dict, now: now)
        let label = windowLabel(dict, fallback: defaultLabel)
        return ProviderLimitMetric(
            id: defaultID,
            label: label,
            metric: UsageMetric(percent: max(0, percent), resetsAt: resetDate)
        )
    }

    private static func windowLabel(_ dict: [String: Any], fallback: String) -> String {
        let seconds: Double?
        if let s = number(dict["limit_window_seconds"]) {
            seconds = s
        } else if let m = number(dict["window_minutes"]) {
            seconds = m * 60
        } else {
            seconds = nil
        }
        guard let seconds, seconds > 0 else { return fallback }
        if seconds >= 6 * 86_400 {
            return "Weekly Limit"
        }
        let hours = Int((seconds / 3600).rounded())
        if hours >= 1 && hours <= 24 {
            return "\(hours)-Hour Limit"
        }
        return fallback
    }

    private static func parseResetDate(_ dict: [String: Any], now: Date) -> Date? {
        let raw = dict["reset_at"] ?? dict["resets_at"]
        if let ts = number(raw), ts > 1_000_000_000 {
            // Handle both seconds and milliseconds defensively.
            let seconds = ts > 10_000_000_000 ? ts / 1000.0 : ts
            return Date(timeIntervalSince1970: seconds)
        }
        if let str = raw as? String {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: str) { return d }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let d = iso.date(from: str) { return d }
        }
        if let after = number(dict["reset_after_seconds"]), after > 0 {
            return now.addingTimeInterval(after)
        }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        return nil
    }

    private static func formatPlanLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst().lowercased()
    }
}

/// Live ChatGPT usage client backed by an isolated `WKWebsiteDataStore` login
/// (same architecture as `LiveAccountUsageClient` for Claude).
///
/// Replay flow:
///   1. Sends first-party cookies to `chatgpt.com/api/auth/session` to fetch a
///      short-lived in-memory bearer token (never written to disk).
///   2. Calls the discovered usage endpoint (defaulting to
///      `https://chatgpt.com/backend-api/wham/usage`) with cookies + bearer token.
///   3. Falls back to the last recent WebView-captured usage on transient errors.
public struct LiveChatGPTUsageClient: ProviderUsageClient {
    public let provider: AIProvider = .chatgpt
    public static let defaultUsageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    public static let sessionURL = URL(string: "https://chatgpt.com/api/auth/session")!

    private let session: any AccountSessionProviding
    private let endpoint: (any AccountEndpointProviding)?
    private let captured: (any ProviderCapturedUsageProviding)?
    private let urlSession: URLSession
    private let extraHeaders: [String: String]
    private let capturedMaxAge: TimeInterval
    private let decode: @Sendable (Data) -> ProviderUsage?
    private let onAuthResult: (@Sendable (Bool) -> Void)?

    private static let maxResponseBytes = 1_000_000

    public init(
        session: any AccountSessionProviding,
        endpoint: (any AccountEndpointProviding)? = nil,
        captured: (any ProviderCapturedUsageProviding)? = nil,
        urlSession: URLSession = .shared,
        extraHeaders: [String: String] = [:],
        capturedMaxAge: TimeInterval = 600,
        decode: @escaping @Sendable (Data) -> ProviderUsage? = { ChatGPTUsageDecoder.decode($0) },
        onAuthResult: (@Sendable (Bool) -> Void)? = nil
    ) {
        self.session = session
        self.endpoint = endpoint
        self.captured = captured
        self.urlSession = urlSession
        self.extraHeaders = extraHeaders
        self.capturedMaxAge = capturedMaxAge
        self.decode = decode
        self.onAuthResult = onAuthResult
    }

    public var isAvailable: Bool {
        get async { await session.isLoggedIn }
    }

    public func currentUsage() async throws -> ProviderUsage? {
        let targetURL: URL
        let method: String
        if let info = await endpoint?.usageEndpoint(),
           let resolved = info.resolvedURL,
           ChatGPTHosts.isFirstParty(url: resolved) {
            targetURL = resolved
            method = info.method
        } else {
            targetURL = Self.defaultUsageURL
            method = "GET"
        }

        guard let host = targetURL.host,
              let cookieHeader = await session.cookieHeader(for: host), !cookieHeader.isEmpty else {
            return nil
        }

        // ChatGPT backend-api endpoints expect the bearer accessToken from
        // /api/auth/session alongside the session cookies.
        let bearerToken = await fetchSessionAccessToken(cookieHeader: cookieHeader)

        var request = URLRequest(url: targetURL)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("UsageMeter/1.0", forHTTPHeaderField: "User-Agent")
        if let bearerToken, !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            return await capturedFallback()
        }

        guard let http = response as? HTTPURLResponse else {
            return await capturedFallback()
        }
        if http.statusCode == 401 {
            onAuthResult?(false)
            return nil
        }
        if http.statusCode == 403 {
            return await capturedFallback()
        }
        guard (200...299).contains(http.statusCode) else {
            return await capturedFallback()
        }
        guard data.count <= Self.maxResponseBytes, let usage = decode(data) else {
            return await capturedFallback()
        }
        onAuthResult?(true)
        return usage
    }

    private func fetchSessionAccessToken(cookieHeader: String) async -> String? {
        var req = URLRequest(url: Self.sessionURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in extraHeaders {
            req.setValue(value, forHTTPHeaderField: key)
        }
        guard let (data, response) = try? await urlSession.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["accessToken"] as? String, !token.isEmpty else {
            return nil
        }
        return token
    }

    private func capturedFallback() async -> ProviderUsage? {
        guard let captured else { return nil }
        return await captured.recentCapturedUsage(maxAge: capturedMaxAge)
    }
}
