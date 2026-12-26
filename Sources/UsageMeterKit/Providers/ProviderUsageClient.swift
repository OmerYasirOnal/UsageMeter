import Foundation

/// Protocol seam for any additional AI provider's usage limits (ChatGPT, AGY).
/// Mirrors `AccountUsageClient` so every provider stays decoupled and replaceable,
/// and the local-only App Store build compiles out live implementations cleanly.
public protocol ProviderUsageClient: Sendable {
    var provider: AIProvider { get }
    var isAvailable: Bool { get async }
    func currentUsage() async throws -> ProviderUsage?
}
