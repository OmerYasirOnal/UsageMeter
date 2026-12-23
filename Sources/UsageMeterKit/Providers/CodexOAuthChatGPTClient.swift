import Foundation

/// Credentials read from `~/.codex/auth.json` (in memory only, never logged).
public struct CodexAuthCredentials: Sendable, Equatable {
    public let accessToken: String
    public let accountID: String?

    public init(accessToken: String, accountID: String? = nil) {
        self.accessToken = accessToken
        self.accountID = accountID
    }
}

/// Supplies local Codex CLI credentials and an optional offline fallback snapshot
/// from the most recent Codex session log (`rate_limits` event).
public protocol CodexAuthProviding: Sendable {
    func credentials() async -> CodexAuthCredentials?
    func fallbackSessionUsage() async -> ProviderUsage?
}

/// Fetches live ChatGPT usage directly from `https://chatgpt.com/backend-api/wham/usage`
/// using the local Codex CLI OAuth token (`~/.codex/auth.json`) — zero login screens.
/// Falls back to the latest local Codex session `rate_limits` event if offline.
public struct CodexOAuthChatGPTClient: ProviderUsageClient {
    public let provider: AIProvider = .chatgpt
    public static let usageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!

    private let authProvider: any CodexAuthProviding
    private let urlSession: URLSession
    private let decode: @Sendable (Data) -> ProviderUsage?

    private static let maxResponseBytes = 1_000_000

    public init(
        authProvider: any CodexAuthProviding,
        urlSession: URLSession = .shared,
        decode: @escaping @Sendable (Data) -> ProviderUsage? = { ChatGPTUsageDecoder.decode($0) }
    ) {
        self.authProvider = authProvider
        self.urlSession = urlSession
        self.decode = decode
    }

    public var isAvailable: Bool {
        get async {
            if await authProvider.credentials() != nil { return true }
            return await authProvider.fallbackSessionUsage() != nil
        }
    }

    public func currentUsage() async throws -> ProviderUsage? {
        if let creds = await authProvider.credentials(), !creds.accessToken.isEmpty {
            var request = URLRequest(url: Self.usageURL)
            request.httpMethod = "GET"
            request.timeoutInterval = 15
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("Bearer \(creds.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("codex-cli", forHTTPHeaderField: "User-Agent")
            if let accountID = creds.accountID, !accountID.isEmpty {
                request.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
            }

            if let (data, response) = try? await urlSession.data(for: request),
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               data.count <= Self.maxResponseBytes,
               let usage = decode(data), usage.hasAnyMetric {
                return usage
            }
        }
        return await authProvider.fallbackSessionUsage()
    }
}

/// Tries a prioritized list of `ProviderUsageClient` implementations (e.g.
/// local Codex OAuth first, WebView cookie replay second).
public struct CompositeProviderUsageClient: ProviderUsageClient {
    public let provider: AIProvider
    private let clients: [any ProviderUsageClient]

    public init(provider: AIProvider, clients: [any ProviderUsageClient]) {
        self.provider = provider
        self.clients = clients
    }

    public var isAvailable: Bool {
        get async {
            for client in clients {
                if await client.isAvailable { return true }
            }
            return false
        }
    }

    public func currentUsage() async throws -> ProviderUsage? {
        for client in clients {
            if let usage = try? await client.currentUsage(), usage.hasAnyMetric {
                return usage
            }
        }
        return nil
    }
}
