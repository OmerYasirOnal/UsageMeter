import Foundation

/// Protocol seam for any additional AI provider's usage limits (ChatGPT, AGY).
/// Mirrors `AccountUsageClient` so every provider stays decoupled and replaceable,
/// and the local-only App Store build compiles out live implementations cleanly.
public protocol ProviderUsageClient: Sendable {
    var provider: AIProvider { get }
    var isAvailable: Bool { get async }
    func currentUsage() async throws -> ProviderUsage?
}

/// No-op provider client used in the local-only App Store build and in tests
/// where a provider is not configured.
public struct LocalOnlyProviderUsageClient: ProviderUsageClient {
    public let provider: AIProvider

    public init(provider: AIProvider) {
        self.provider = provider
    }

    public var isAvailable: Bool { get async { false } }

    public func currentUsage() async throws -> ProviderUsage? { nil }
}
