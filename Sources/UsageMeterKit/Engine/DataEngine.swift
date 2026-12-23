import Foundation

/// The data engine: an actor that orchestrates the decoupled sources off the
/// main thread and returns immutable `EngineSnapshot`s.
///
/// Decoupling guarantee: a failure in any one source never breaks the others.
///   • Local logs (Claude Code, Codex): no auth; scanned on their own actors, so
///     a long first scan never delays limits or status.
///   • Status page: a failure keeps the last good status.
///   • Limits (Claude, ChatGPT, AGY): `nil`/throw → that provider shows no limits;
///     everything else still renders.
public actor DataEngine {
    private var configuration: EngineConfiguration

    private let claudeScanner: ClaudeScanner
    private let codexScanner: CodexScanner?
    private let statusClient: any StatusClient
    private let accountClient: any AccountUsageClient
    private let providerClients: [AIProvider: any ProviderUsageClient]
    private let codexDirectory: @Sendable () -> URL?
    private let statusStore: StatusStore
    private let resolver: ProjectResolver
    private let live = LiveUsageTracker()

    /// Last good status, seeded from disk so launch shows it instantly.
    private var lastStatus: ServiceStatus?
    private var lastClaude: (stats: ClaudeCodeStats, updated: Date?)?
    private var lastCodex: ProviderLocalStats?
    private var completedScan = false

    /// The last reading of a limits source. Sources are asked at most once per
    /// `limitsFloor`, however many triggers fire (timer, popover, wake, button).
    private struct Reading<Value: Sendable> {
        var value: Value
        var readAt: Date
    }
    private var account: Reading<AccountUsage>?
    private var providers: [AIProvider: Reading<ProviderUsage>] = [:]
    static let limitsFloor: TimeInterval = 60
    /// How long the last good reading is served after a FAILED one. Bounded so a
    /// dead source can't show old numbers forever, while a blip (offline, CLI
    /// timeout) doesn't blank the UI.
    static let staleTTL: TimeInterval = 30 * 60

    public init(
        configuration: EngineConfiguration = EngineConfiguration(),
        recordStore: UsageStore = UsageStore(),
        statusStore: StatusStore = StatusStore(),
        statusClient: any StatusClient = LiveStatusClient(),
        accountClient: any AccountUsageClient = LocalOnlyAccountUsageClient(),
        providerClients: [any ProviderUsageClient] = [],
        codexTracker: CodexUsageTracker? = nil,
        codexDirectory: @escaping @Sendable () -> URL? = { nil },
        pricing: Pricing = .loadFromMainBundle(),
        calendar: Calendar = .autoupdatingCurrent,
        claudeCodeSource: ClaudeCodeSource? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.configuration = configuration
        self.statusStore = statusStore
        self.resolver = ProjectResolver(home: homeDirectory)
        self.statusClient = statusClient
        self.accountClient = accountClient
        self.providerClients = Dictionary(providerClients.map { ($0.provider, $0) }, uniquingKeysWith: { $1 })
        self.codexScanner = codexTracker.map(CodexScanner.init)
        self.codexDirectory = codexDirectory
        self.claudeScanner = ClaudeScanner(source: claudeCodeSource
            ?? LocalClaudeCodeSource(store: recordStore, pricing: pricing, calendar: calendar))
        self.lastStatus = statusStore.load()
    }

    public var currentConfiguration: EngineConfiguration { configuration }

    public func updateConfiguration(_ newValue: EngineConfiguration) {
        configuration = newValue
    }

    /// Immediate snapshot from caches (no scan or network). Call on launch so the
    /// menu bar shows last-known values instantly.
    public func cachedSnapshot() async -> EngineSnapshot {
        if isEnabled(.claude) { lastClaude = await claudeScanner.cached(now: Date()) }
        return snapshot(account: nil, providers: [:])
    }

    /// Refresh every enabled source. While the first log scan is still running
    /// (minutes of history can take a while), `onPartial` delivers limits and
    /// status as soon as they are in.
    public func refreshAll(
        onPartial: (@Sendable (EngineSnapshot) async -> Void)? = nil
    ) async -> EngineSnapshot {
        async let claudeTask: Void = refreshClaudeCode()
        async let codexTask: Void = refreshCodexLocal()
        async let statusTask = refreshStatus()
        async let accountTask = refreshAccount()
        async let chatGPTTask = refreshProvider(.chatgpt)
        async let antigravityTask = refreshProvider(.antigravity)

        _ = await statusTask
        let account = await accountTask
        var usages: [AIProvider: ProviderUsage] = [:]
        usages[.chatgpt] = await chatGPTTask
        usages[.antigravity] = await antigravityTask

        if !completedScan, let onPartial {
            await onPartial(snapshot(account: account, providers: usages))
        }
        await claudeTask
        await codexTask
        completedScan = true
        return snapshot(account: account, providers: usages)
    }

    // MARK: - Local logs

    func refreshClaudeCode(now: Date = Date()) async {
        guard isEnabled(.claude) else { lastClaude = nil; return }
        lastClaude = await claudeScanner.refresh(roots: configuration.projectRoots, now: now)
    }

    func refreshCodexLocal(now: Date = Date()) async {
        guard isEnabled(.chatgpt), let codexScanner, let directory = codexDirectory() else {
            lastCodex = nil
            return
        }
        lastCodex = await codexScanner.refresh(directory, now: now)
    }

    /// The last few hours, message by message. Reads only what the logs gained
    /// since the previous call, so a visible view can ask every few seconds.
    public func refreshLive(now: Date = Date()) async -> [LiveEvent] {
        let events = await live.refresh(
            claudeRoots: isEnabled(.claude) ? configuration.projectRoots : [],
            codexDirectory: isEnabled(.chatgpt) ? codexDirectory() : nil, now: now)
        return events.map { event in
            LiveEvent(at: event.at, provider: event.provider,
                      project: event.provider == .claude ? resolver.project(forSlug: event.folder) : resolver.project(forPath: event.folder),
                      modelID: event.modelID, usage: event.usage)
        }
    }

    // MARK: - Status

    @discardableResult
    public func refreshStatus() async -> ServiceStatus? {
        if let status = try? await statusClient.fetch() {
            lastStatus = status
            statusStore.save(status)
        }
        return lastStatus
    }

    // MARK: - Limits

    /// Claude limits, or nil when none are known. Never throws to the caller.
    public func refreshAccount(now: Date = Date()) async -> AccountUsage? {
        guard isEnabled(.claude) else { return nil }
        if !isFresh(account?.readAt, now: now) {
            if var usage = (try? await accountClient.currentUsage()) ?? nil {
                // The client knows when the numbers were measured; only fill a gap.
                usage.fetchedAt = usage.fetchedAt ?? now
                account = Reading(value: usage, readAt: now)
            } else if isPastTTL(account?.readAt, now: now) {
                account = nil
            }
        }
        return account?.value.droppingExpiredWindows(now: now)
    }

    /// One extra provider's limits (ChatGPT, AGY), or nil when none are known.
    public func refreshProvider(_ provider: AIProvider, now: Date = Date()) async -> ProviderUsage? {
        guard isEnabled(provider), let client = providerClients[provider] else { return nil }
        if !isFresh(providers[provider]?.readAt, now: now) {
            if var usage = (try? await client.currentUsage()) ?? nil {
                usage.fetchedAt = usage.fetchedAt ?? now
                providers[provider] = Reading(value: usage, readAt: now)
            } else if isPastTTL(providers[provider]?.readAt, now: now) {
                providers[provider] = nil
            }
        }
        return providers[provider]?.value.droppingExpiredWindows(now: now)
    }

    /// Forget one provider's limits so the next refresh asks its source at once
    /// (after connecting, disconnecting, or changing folder access).
    public func clearLimits(for provider: AIProvider) {
        if provider == .claude { account = nil } else { providers[provider] = nil }
    }

    // MARK: - Reset

    /// Clear every cache, on disk and in memory.
    public func resetCache() async {
        await claudeScanner.reset()
        await codexScanner?.reset()
        statusStore.clear()
        lastStatus = nil
        lastClaude = nil
        lastCodex = nil
        account = nil
        providers = [:]
        completedScan = false
    }

    // MARK: - Private

    private func isEnabled(_ provider: AIProvider) -> Bool {
        configuration.enabledProviders.contains(provider)
    }

    private func isFresh(_ readAt: Date?, now: Date) -> Bool {
        readAt.map { now.timeIntervalSince($0) < Self.limitsFloor } ?? false
    }

    private func isPastTTL(_ readAt: Date?, now: Date) -> Bool {
        readAt.map { now.timeIntervalSince($0) >= Self.staleTTL } ?? true
    }

    private func snapshot(account: AccountUsage?, providers: [AIProvider: ProviderUsage]) -> EngineSnapshot {
        EngineSnapshot(
            claudeCode: lastClaude?.stats ?? .empty,
            codexLocal: lastCodex,
            status: lastStatus,
            account: account,
            chatGPT: providers[.chatgpt],
            antigravity: providers[.antigravity],
            lastUpdated: lastClaude?.updated,
            ledger: UsageLedger.build(claude: lastClaude?.stats.dailyByFolder ?? [], codex: lastCodex?.dailyByFolder ?? [],
                                      resolver: resolver)
        )
    }
}

/// Serializes the (non-thread-safe) Claude Code source off the engine actor.
private actor ClaudeScanner {
    private let source: ClaudeCodeSource

    init(source: ClaudeCodeSource) { self.source = source }

    func cached(now: Date) -> (stats: ClaudeCodeStats, updated: Date?) {
        (source.cachedStats(now: now), source.lastUpdated)
    }

    func refresh(roots: [URL], now: Date) -> (stats: ClaudeCodeStats, updated: Date?) {
        (source.refresh(roots: roots, now: now), source.lastUpdated)
    }

    func reset() { source.reset() }
}

private actor CodexScanner {
    private let tracker: CodexUsageTracker

    init(_ tracker: CodexUsageTracker) { self.tracker = tracker }

    func refresh(_ directory: URL, now: Date) -> ProviderLocalStats? {
        tracker.refresh(codexDirectory: directory, now: now)
    }

    func reset() { tracker.reset() }
}
