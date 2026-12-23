import Foundation

/// Runtime configuration for the data engine.
public struct EngineConfiguration: Sendable, Equatable {
    /// Directories to scan for Claude Code logs (Source B).
    public var projectRoots: [URL]
    /// How often the app refreshes (seconds). Source A/C clients are polite on top
    /// of this; the UI also refreshes on demand when the popover opens.
    public var refreshInterval: TimeInterval
    /// Providers the user wants tracked; the others are never read.
    public var enabledProviders: Set<AIProvider>

    public init(
        projectRoots: [URL] = ProjectScanner.defaultRoots(),
        refreshInterval: TimeInterval = 180,
        enabledProviders: Set<AIProvider> = Set(AIProvider.allCases)
    ) {
        self.enabledProviders = enabledProviders
        self.projectRoots = projectRoots
        self.refreshInterval = refreshInterval
    }
}

/// An immutable, Sendable snapshot of everything the UI renders.
public struct EngineSnapshot: Sendable, Equatable {
    public var claudeCode: ClaudeCodeStats
    public var codexLocal: ProviderLocalStats?
    public var status: ServiceStatus?
    public var account: AccountUsage?
    public var chatGPT: ProviderUsage?
    public var antigravity: ProviderUsage?
    public var lastUpdated: Date?
    /// Every day × project × model bucket of all local logs.
    public var ledger: [UsageEntry]

    public init(
        claudeCode: ClaudeCodeStats = .empty,
        codexLocal: ProviderLocalStats? = nil,
        status: ServiceStatus? = nil,
        account: AccountUsage? = nil,
        chatGPT: ProviderUsage? = nil,
        antigravity: ProviderUsage? = nil,
        lastUpdated: Date? = nil,
        ledger: [UsageEntry] = []
    ) {
        self.claudeCode = claudeCode
        self.codexLocal = codexLocal
        self.status = status
        self.account = account
        self.chatGPT = chatGPT
        self.antigravity = antigravity
        self.lastUpdated = lastUpdated
        self.ledger = ledger
    }

    /// Additional providers (ChatGPT, AGY) that currently have at least one metric.
    public var activeExtraProviders: [ProviderUsage] {
        [chatGPT, antigravity].compactMap { provider in
            guard let provider, provider.hasAnyMetric else { return nil }
            return provider
        }
    }

    public static let empty = EngineSnapshot()
}
