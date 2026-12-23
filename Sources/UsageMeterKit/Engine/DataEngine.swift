import Foundation

/// The data engine: an actor that orchestrates the three decoupled sources off
/// the main thread. The UI talks to it via async calls and renders the returned
/// `EngineSnapshot`.
///
/// Decoupling guarantee: a failure in any one source never breaks the others.
///   • Source B (`ClaudeCodeSource`) — always available, no auth.
///   • Source C (`StatusClient`) — failure keeps the last good status.
///   • Source A (`AccountUsageClient`) — `nil`/throw → local-only mode; B and C
///     still render.
public actor DataEngine {
    private var configuration: EngineConfiguration

    private let claudeCode: ClaudeCodeSource
    private let statusClient: any StatusClient
    private let accountClient: any AccountUsageClient
    private let chatGPTClient: any ProviderUsageClient
    private let antigravityClient: any ProviderUsageClient
    private let enableConfigAudit: Bool
    private let enableCodexLocalScan: Bool
    private let codexDirectoryProvider: @Sendable () -> URL?
    private let statusStore: StatusStore

    /// Last good status (Source C), seeded from disk so launch shows it instantly.
    private var lastStatus: ServiceStatus?

    /// Account (Source A) politeness throttle: the unofficial claude.ai endpoint is
    /// hit at most once per `accountFloor`, no matter how many callers fire
    /// (background loop, popover, wake, network reconnect, manual button). Between
    /// hits, the last good value is served — carrying its real `fetchedAt` so the UI
    /// can show how old it is.
    private var lastAccountFetchAt: Date?
    private var lastAccount: AccountUsage?
    private var lastChatGPTFetchAt: Date?
    private var lastChatGPT: ProviderUsage?
    private var lastAntigravityFetchAt: Date?
    private var lastAntigravity: ProviderUsage?
    private var lastConfigAuditAt: Date?
    private var lastConfigAudit: ConfigAuditReport?
    private var lastCodexLocalScanAt: Date?
    private var lastCodexLocal: ProviderLocalStats?
    private static let accountFloor: TimeInterval = 60
    private static let codexLocalFloor: TimeInterval = 120
    private static let configAuditFloor: TimeInterval = 10 * 60
    /// How long a last-good account value may be served after a FAILED fetch
    /// before degrading to local-only. Bounded so a dead session (401 → nil)
    /// can't show stale numbers forever, while a transient blip (offline, 5xx,
    /// decode hiccup) doesn't blank the UI and reset burn baselines.
    private static let accountStaleTTL: TimeInterval = 30 * 60

    public init(
        configuration: EngineConfiguration = EngineConfiguration(),
        recordStore: UsageStore = UsageStore(),
        statusStore: StatusStore = StatusStore(),
        statusClient: any StatusClient = LiveStatusClient(),
        accountClient: any AccountUsageClient = LocalOnlyAccountUsageClient(),
        chatGPTClient: any ProviderUsageClient = LocalOnlyProviderUsageClient(provider: .chatgpt),
        antigravityClient: any ProviderUsageClient = LocalOnlyProviderUsageClient(provider: .antigravity),
        enableConfigAudit: Bool = false,
        enableCodexLocalScan: Bool = false,
        codexDirectoryProvider: @escaping @Sendable () -> URL? = {
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
        },
        pricing: Pricing = .loadFromMainBundle(),
        calendar: Calendar = .current,
        claudeCodeSource: ClaudeCodeSource? = nil
    ) {
        self.configuration = configuration
        self.statusStore = statusStore
        self.statusClient = statusClient
        self.accountClient = accountClient
        self.chatGPTClient = chatGPTClient
        self.antigravityClient = antigravityClient
        self.enableConfigAudit = enableConfigAudit
        self.enableCodexLocalScan = enableCodexLocalScan
        self.codexDirectoryProvider = codexDirectoryProvider
        self.claudeCode = claudeCodeSource
            ?? LocalClaudeCodeSource(store: recordStore, pricing: pricing, calendar: calendar)
        self.lastStatus = statusStore.load()
    }

    public var currentConfiguration: EngineConfiguration { configuration }

    public func updateConfiguration(_ newValue: EngineConfiguration) {
        configuration = newValue
    }

    /// Immediate snapshot from caches (cheap; no scan or network). Call on launch
    /// so the menu bar shows last-known values instantly.
    public func cachedSnapshot() -> EngineSnapshot {
        let stats = claudeCode.cachedStats(now: Date())
        return EngineSnapshot(
            claudeCode: stats,
            status: lastStatus,
            account: nil,
            lastUpdated: claudeCode.lastUpdated
        )
    }

    /// Incrementally rescan Source B.
    public func refreshClaudeCode() -> ClaudeCodeStats {
        claudeCode.refresh(roots: configuration.projectRoots, now: Date())
    }

    /// Refresh Source C. On failure, keep (and return) the last good status.
    @discardableResult
    public func refreshStatus() async -> ServiceStatus? {
        do {
            let status = try await statusClient.fetch()
            lastStatus = status
            statusStore.save(status)
            return status
        } catch {
            return lastStatus
        }
    }

    /// Refresh Source A. `nil` → local-only mode (never throws to the caller).
    /// Floor-guarded: within `accountFloor` of the last successful fetch it returns
    /// the cached value without touching the network, so any number of event
    /// triggers stays polite (≤ 1 endpoint hit per minute). On a failed fetch the
    /// last good value is served for up to `accountStaleTTL` — carrying its real
    /// `fetchedAt` so the UI can show how old it is — and the floor is NOT
    /// stamped, so the next trigger retries immediately.
    public func refreshAccount(now: Date = Date()) async -> AccountUsage? {
        if let last = lastAccountFetchAt, now.timeIntervalSince(last) < Self.accountFloor {
            return lastAccount
        }
        let fetched = (try? await accountClient.currentUsage()) ?? nil
        guard var usage = fetched else {
            if let lastGood = lastAccount, let fetchedAt = lastGood.fetchedAt,
               now.timeIntervalSince(fetchedAt) < Self.accountStaleTTL {
                return lastGood
            }
            lastAccount = nil
            return nil
        }
        usage.fetchedAt = now             // real fetch time → honest freshness in the UI
        lastAccount = usage
        lastAccountFetchAt = now
        return usage
    }

    /// Refresh ChatGPT usage limits. Floor-guarded + stale-TTL resilient, decoupled
    /// from Claude and AGY so a failure here never affects other sources.
    public func refreshChatGPT(now: Date = Date()) async -> ProviderUsage? {
        if let last = lastChatGPTFetchAt, now.timeIntervalSince(last) < Self.accountFloor {
            return lastChatGPT
        }
        let fetched = (try? await chatGPTClient.currentUsage()) ?? nil
        guard var usage = fetched else {
            if let lastGood = lastChatGPT, let fetchedAt = lastGood.fetchedAt,
               now.timeIntervalSince(fetchedAt) < Self.accountStaleTTL {
                return lastGood
            }
            lastChatGPT = nil
            return nil
        }
        usage.fetchedAt = now
        lastChatGPT = usage
        lastChatGPTFetchAt = now
        return usage
    }

    /// Refresh AGY (Antigravity) usage limits. Floor-guarded + stale-TTL resilient.
    public func refreshAntigravity(now: Date = Date()) async -> ProviderUsage? {
        if let last = lastAntigravityFetchAt, now.timeIntervalSince(last) < Self.accountFloor {
            return lastAntigravity
        }
        let fetched = (try? await antigravityClient.currentUsage()) ?? nil
        guard var usage = fetched else {
            if let lastGood = lastAntigravity, let fetchedAt = lastGood.fetchedAt,
               now.timeIntervalSince(fetchedAt) < Self.accountStaleTTL {
                return lastGood
            }
            lastAntigravity = nil
            return nil
        }
        usage.fetchedAt = now
        lastAntigravity = usage
        lastAntigravityFetchAt = now
        return usage
    }

    /// Refresh local Codex session stats (at most every 2 minutes).
    public func refreshCodexLocal(now: Date = Date()) -> ProviderLocalStats? {
        guard enableCodexLocalScan, let codexDir = codexDirectoryProvider() else { return nil }
        if let last = lastCodexLocalScanAt, now.timeIntervalSince(last) < Self.codexLocalFloor {
            return lastCodexLocal
        }
        let stats = CodexLocalUsageScanner.scan(codexDir: codexDir, now: now)
        lastCodexLocal = stats
        lastCodexLocalScanAt = now
        return stats
    }

    /// Refresh MCP & Skills context audit (at most every 10 minutes; disabled in App Store build).
    public func refreshConfigAudit(now: Date = Date()) -> ConfigAuditReport? {
        guard enableConfigAudit else { return nil }
        if let last = lastConfigAuditAt, now.timeIntervalSince(last) < Self.configAuditFloor {
            return lastConfigAudit
        }
        let report = ConfigAuditScanner.scan(now: now)
        lastConfigAudit = report
        lastConfigAuditAt = now
        return report
    }

    /// Full refresh of all sources, returning a unified snapshot. Network/CLI
    /// sources run concurrently; Source B is local/fast and runs inline.
    public func refreshAll() async -> EngineSnapshot {
        async let statusTask = refreshStatus()
        async let accountTask = refreshAccount()
        async let chatGPTTask = refreshChatGPT()
        async let antigravityTask = refreshAntigravity()
        let stats = refreshClaudeCode()
        let codexStats = refreshCodexLocal()
        let audit = refreshConfigAudit()
        // Capture synchronously BEFORE suspending so actor reentrancy during the
        // awaits cannot make the returned snapshot internally inconsistent.
        let updated = claudeCode.lastUpdated
        let status = await statusTask
        let account = await accountTask
        let chatGPT = await chatGPTTask
        let antigravity = await antigravityTask
        return EngineSnapshot(
            claudeCode: stats,
            codexLocal: codexStats,
            status: status,
            account: account,
            chatGPT: chatGPT,
            antigravity: antigravity,
            configAudit: audit,
            lastUpdated: updated
        )
    }

    /// Drop the account (Source A) throttle cache so the next refresh fetches
    /// immediately. Call on logout so a stale account can't be served during the
    /// 60s window, and so re-login shows fresh numbers at once.
    public func clearAccountCache() {
        lastAccount = nil
        lastAccountFetchAt = nil
    }

    public func clearChatGPTCache() {
        lastChatGPT = nil
        lastChatGPTFetchAt = nil
    }

    public func clearAntigravityCache() {
        lastAntigravity = nil
        lastAntigravityFetchAt = nil
    }

    /// Clear all cached state.
    public func resetCache() {
        claudeCode.reset()
        statusStore.clear()
        lastStatus = nil
        clearAccountCache()
        clearChatGPTCache()
        clearAntigravityCache()
    }
}
