import Foundation

/// Source A: Claude's session and weekly limits. A protocol so the engine never
/// depends on where the numbers come from; `nil` or a throw means "no limits
/// known" and everything else keeps working.
public protocol AccountUsageClient: Sendable {
    /// The latest limits, or `nil` when none are known.
    func currentUsage() async throws -> AccountUsage?
}

/// Never has limits. The engine's default.
public struct LocalOnlyAccountUsageClient: AccountUsageClient {
    public init() {}
    public func currentUsage() async throws -> AccountUsage? { nil }
}
