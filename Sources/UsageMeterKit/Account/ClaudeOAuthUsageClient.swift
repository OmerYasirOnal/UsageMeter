import Foundation

/// Supplies a short-lived Claude OAuth access token from the local Claude Code
/// session (macOS Keychain). Abstracted so `ClaudeOAuthUsageClient` stays pure
/// and unit-testable in UsageMeterKit.
public protocol ClaudeOAuthTokenProviding: Sendable {
    func accessToken() async -> String?
}

/// Fetches live Claude usage directly from `https://api.anthropic.com/api/oauth/usage`
/// using the local Claude Code OAuth token — zero login screens, zero WebView cookies.
/// Tokens are kept in memory only for the request and never logged or persisted.
public struct ClaudeOAuthUsageClient: AccountUsageClient {
    public static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    private let tokenProvider: any ClaudeOAuthTokenProviding
    private let urlSession: URLSession
    private let decode: @Sendable (Data) -> AccountUsage?

    private static let maxResponseBytes = 1_000_000

    public init(
        tokenProvider: any ClaudeOAuthTokenProviding,
        urlSession: URLSession = .shared,
        decode: @escaping @Sendable (Data) -> AccountUsage? = { AccountUsageDecoder.decode($0) }
    ) {
        self.tokenProvider = tokenProvider
        self.urlSession = urlSession
        self.decode = decode
    }

    public var isAuthenticated: Bool {
        get async { await tokenProvider.accessToken() != nil }
    }

    public func currentUsage() async throws -> AccountUsage? {
        guard let token = await tokenProvider.accessToken(), !token.isEmpty else {
            return nil
        }
        var request = URLRequest(url: Self.usageURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("UsageMeter/1.4", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              data.count <= Self.maxResponseBytes else {
            return nil
        }
        return decode(data)
    }
}

/// Tries a prioritized list of `AccountUsageClient` implementations (e.g.
/// local Claude Code OAuth first, WebView cookie replay second) and returns
/// the first non-nil result.
public struct CompositeAccountUsageClient: AccountUsageClient {
    private let clients: [any AccountUsageClient]

    public init(clients: [any AccountUsageClient]) {
        self.clients = clients
    }

    public var isAuthenticated: Bool {
        get async {
            for client in clients {
                if await client.isAuthenticated { return true }
            }
            return false
        }
    }

    public func currentUsage() async throws -> AccountUsage? {
        for client in clients {
            if let usage = try? await client.currentUsage(), usage.hasAnyMetric {
                return usage
            }
        }
        return nil
    }
}
