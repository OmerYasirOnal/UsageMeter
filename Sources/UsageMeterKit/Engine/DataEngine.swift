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

    /// A limits source: its last good reading and when it was last asked. Asked at
    /// most once per `limitsFloor`, however many triggers fire (timer, popover, wake),
    /// and less often while it keeps failing: each question starts a command.
    private struct Source<Value: Sendable> {
        private(set) var reading: (value: Value, readAt: Date)?
        private var attemptedAt: Date?
        private var failures = 0
        private(set) var generation = 0

        func isDue(_ now: Date) -> Bool {
            guard let attemptedAt else { return true }
            let wait = failures < 2 ? limitsFloor : [300, 900, 1800][min(failures - 2, 2)]
            return now.timeIntervalSince(attemptedAt) >= wait
        }

        mutating func begin(_ now: Date) -> Int {
            attemptedAt = now
            return generation
        }

        /// Ignored when the source was cleared while it was being read.
        mutating func finish(_ value: Value?, started: Int, now: Date) {
            guard started == generation else { return }
            if let value {
                reading = (value, now)
                failures = 0
            } else {
                failures += 1
                if let reading, now.timeIntervalSince(reading.readAt) >= staleTTL { self.reading = nil }
            }
        }

        mutating func clear() {
            reading = nil
            attemptedAt = nil
            failures = 0
            generation += 1
        }

        mutating func forgetFailures() {
            guard failures > 0 else { return }
            failures = 0
            attemptedAt = nil
        }
    }
    private var account = Source<AccountUsage>()
    private var providers: [AIProvider: Source<ProviderUsage>] = [:]
    private var statusAttemptedAt: Date?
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
            ?? LocalClaudeCodeSource(store: recordStore, calendar: calendar))
        self.lastStatus = statusStore.load()
    }

    public func updateConfiguration(_ newValue: EngineConfiguration) {
        configuration = newValue
    }

    /// Immediate snapshot from caches (no scan or network). Call on launch so the
    /// menu bar shows last-known values instantly.
    public func cachedSnapshot() async -> EngineSnapshot {
        if isEnabled(.claude) { lastClaude = await claudeScanner.cached(now: Date()) }
        return snapshot(now: Date())
    }

    /// Refresh every enabled source. When the log scan or the limits take noticeably
    /// longer than the other, `onPartial` delivers what is already in.
    public func refreshAll(
        now: Date = Date(),
        onPartial: (@Sendable (EngineSnapshot) async -> Void)? = nil
    ) async -> EngineSnapshot {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await self.refreshLogs(now: now); return true }
            group.addTask { await self.refreshOnlineSources(now: now); return true }
            _ = await group.next()
            if let onPartial {
                group.addTask { try? await Task.sleep(for: .milliseconds(400)); return false }
                if await group.next() == false {
                    await onPartial(snapshot(now: now))
                    _ = await group.next()
                }
                group.cancelAll()
            }
        }
        Self.returnUnusedMemory()
        return snapshot(now: now)
    }

    /// Reading logs leaves freed memory that the allocator keeps for later, although a
    /// menu bar app then sits idle for minutes. Give it back to the system.
    public static func returnUnusedMemory() { malloc_zone_pressure_relief(nil, 0) }

    private func refreshLogs(now: Date) async {
        async let claude: Void = refreshClaudeCode(now: now)
        async let codex: Void = refreshCodexLocal(now: now)
        _ = await (claude, codex)
    }

    private func refreshOnlineSources(now: Date) async {
        async let status = refreshStatus(now: now)
        async let account = refreshAccount(now: now)
        async let chatGPT = refreshProvider(.chatgpt, now: now)
        async let antigravity = refreshProvider(.antigravity, now: now)
        _ = await (status, account, chatGPT, antigravity)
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
    public func refreshStatus(now: Date = Date()) async -> ServiceStatus? {
        if let statusAttemptedAt, now.timeIntervalSince(statusAttemptedAt) < Self.limitsFloor { return lastStatus }
        statusAttemptedAt = now
        if let status = try? await statusClient.fetch() {
            lastStatus = status
            statusStore.save(status)
        }
        return lastStatus
    }

    // MARK: - Limits

    /// Claude limits, or nil when none are known. Never throws to the caller.
    @discardableResult
    public func refreshAccount(now: Date = Date()) async -> AccountUsage? {
        guard isEnabled(.claude) else { return nil }
        if account.isDue(now) {
            let started = account.begin(now)
            var usage = (try? await accountClient.currentUsage()) ?? nil
            // The client knows when the numbers were measured; only fill a gap.
            if usage != nil, usage?.fetchedAt == nil { usage?.fetchedAt = now }
            account.finish(usage, started: started, now: now)
        }
        return currentAccount(now)
    }

    /// One extra provider's limits (ChatGPT, AGY), or nil when none are known.
    @discardableResult
    public func refreshProvider(_ provider: AIProvider, now: Date = Date()) async -> ProviderUsage? {
        guard isEnabled(provider), let client = providerClients[provider] else { return nil }
        if providers[provider, default: Source()].isDue(now) {
            let started = providers[provider, default: Source()].begin(now)
            var usage = (try? await client.currentUsage()) ?? nil
            if usage != nil, usage?.fetchedAt == nil { usage?.fetchedAt = now }
            providers[provider, default: Source()].finish(usage, started: started, now: now)
        }
        return currentLimits(provider, now)
    }

    /// Forget one provider's limits so the next refresh asks its source at once
    /// (after connecting, disconnecting, or changing folder access).
    public func clearLimits(for provider: AIProvider) {
        if provider == .claude { account.clear() } else { providers[provider, default: Source()].clear() }
    }

    /// Ask failing sources again at once: the user pressed refresh, or the network is back.
    public func retryFailedSources() {
        account.forgetFailures()
        for provider in providers.keys { providers[provider]?.forgetFailures() }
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
        account.clear()
        for provider in providers.keys { providers[provider]?.clear() }
        statusAttemptedAt = nil
    }

    // MARK: - Private

    private func isEnabled(_ provider: AIProvider) -> Bool {
        configuration.enabledProviders.contains(provider)
    }

    private func currentAccount(_ now: Date) -> AccountUsage? {
        isEnabled(.claude) ? account.reading?.value.droppingExpiredWindows(now: now) : nil
    }

    private func currentLimits(_ provider: AIProvider, _ now: Date) -> ProviderUsage? {
        isEnabled(provider) ? providers[provider]?.reading?.value.droppingExpiredWindows(now: now) : nil
    }

    private func snapshot(now: Date) -> EngineSnapshot {
        EngineSnapshot(
            claudeCode: lastClaude?.stats ?? .empty,
            codexLocal: lastCodex,
            status: lastStatus,
            account: currentAccount(now),
            chatGPT: currentLimits(.chatgpt, now),
            antigravity: currentLimits(.antigravity, now),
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
