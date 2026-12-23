import Foundation
import Combine
import AppKit
import Network
import UsageMeterKit
#if !APPSTORE
import UsageMeterDirect
#endif

@MainActor @Observable
final class LiveFeed {
    var events: [LiveEvent] = []
}

/// The single source of truth for the UI. Lives on the main actor, owns the
/// `DataEngine` actor, and republishes immutable snapshots.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: EngineSnapshot = .empty
    @Published private(set) var isRefreshing = false
    /// The last five hours, response by response. Updated while a view shows it.
    /// Kept apart from the published values: only views that read it redraw when it changes.
    var live: [LiveEvent] { liveFeed.events }
    private let liveFeed = LiveFeed()
    @Published private(set) var hasLoadedOnce = false
    /// True once the first REAL refresh (full log scan) has landed — the empty
    /// states key off this, not `hasLoadedOnce`, which flips right after the
    /// instant (possibly empty) cached paint and made "Scanning session logs…"
    /// unreachable during the first big parse.
    @Published private(set) var hasCompletedFirstRefresh = false
    /// The user dismissed the grant panel without granting — the popover appends
    /// a one-line reassurance instead of ending the permission moment in silence.
    @Published private(set) var lastGrantDeclinedAt: Date?
    /// Launch-at-login registration threw — shown inline in Settings › General
    /// instead of just snapping the toggle back.
    @Published private(set) var launchAtLoginIssue: String?
    /// A newer GitHub release than the running build (direct-download only).
    #if !APPSTORE
    @Published private(set) var availableUpdate: UpdateChecker.Release?
    #endif
    @Published var settings: AppSettings {
        didSet { applySettings(previous: oldValue) }
    }

    /// MCP/skill audit for the dashboard's Context tab; scanned when it opens.
    @Published private(set) var configAudit: ConfigAuditReport?
    /// Which providers' tools exist on this Mac and how far they are set up.
    @Published private(set) var tools = ToolStatus()
    /// Claude Code is installed but nobody is signed in to it.
    @Published private(set) var claudeSignedOut = false
    /// Actionable message from the last connect or sign-in attempt.
    @Published var providerNotice: String?
    /// Provider whose browser sign-in is in progress, if any.
    @Published private(set) var signingInProvider: AIProvider?

    private let engine: DataEngine
    private let claudeDirectory: @Sendable () -> URL?
    private let codexDirectory: @Sendable () -> URL?
    private let notifier = UsageNotifier()
    private var autoRefreshTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var didFinishInit = false
    /// Coalescing flag: a refresh requested while one is in flight runs exactly once
    /// more when it finishes (never silently dropped, never a queue).
    private var pendingRefresh = false
    private var signInCheckedAt: Date?
    /// Network reachability: refresh on the offline→online edge (floor-guarded).
    private let pathMonitor = NWPathMonitor()
    private var lastPathSatisfied = true
    /// First observation seen this reset-cycle per metric, for the burn projection
    /// ("when will you run out"). In-memory: re-gathers ~15 min after a relaunch.
    private var cycleObs: [String: (cycleKey: String, pct: Double, date: Date)] = [:]
    #if !APPSTORE
    /// Last silent update check (in-memory: at most once per 24h per run).
    private var lastUpdateCheckAt: Date?
    #endif

    init() {
        ClaudeFolderAccess.restore()   // sandbox: reopen a previously-granted ~/.claude
        CodexFolderAccess.restore()    // sandbox: reopen a previously-granted ~/.codex
        let loaded = AppSettings.load()

        #if APPSTORE
        // Sandboxed: only the folders the user granted, and no provider network access.
        let claudeDirectory: @Sendable () -> URL? = { ClaudeFolderAccess.activeURLBox.get() }
        let codexDirectory: @Sendable () -> URL? = { CodexFolderAccess.activeURLBox.get() }
        let providerClients: [any ProviderUsageClient] = [CodexUsageClient(codexDirectory: codexDirectory)]
        let claudeLimits = LocalClaudeLimitsClient(claudeDirectory: claudeDirectory)
        #else
        let home = ClaudeFolderAccess.realHomeDirectory
        let claudeDirectory: @Sendable () -> URL? = { home.appendingPathComponent(".claude", isDirectory: true) }
        let codexDirectory: @Sendable () -> URL? = { home.appendingPathComponent(".codex", isDirectory: true) }
        let claudeLive = ClaudeCLILimits()
        let claudeLimits = LocalClaudeLimitsClient(claudeDirectory: claudeDirectory, live: { await claudeLive.fetch() })
        let providerClients: [any ProviderUsageClient] = [
            CodexUsageClient(codexDirectory: codexDirectory, live: { await CodexAppServer.fetchLimits() }),
            LiveAntigravityUsageClient(runner: AntigravityCLIRunner())
        ]
        #endif
        self.claudeDirectory = claudeDirectory
        self.codexDirectory = codexDirectory
        self.engine = DataEngine(
            accountClient: claudeLimits,
            providerClients: providerClients,
            codexTracker: CodexUsageTracker(),
            codexDirectory: codexDirectory,
            homeDirectory: ClaudeFolderAccess.realHomeDirectory
        )

        var initial = loaded
        if LaunchAtLogin.isAvailable {
            initial.launchAtLogin = LaunchAtLogin.isEnabled
        }
        self.settings = initial

        // Demo: populate synchronously so the UI (and screenshot renderer) has data immediately.
        if DemoData.isEnabled {
            self.snapshot = DemoData.snapshot()
            self.hasLoadedOnce = true
        }

        didFinishInit = true

        // Applied once here (NSApp exists by @NSApplicationDelegateAdaptor time);
        // subsequent changes flow through applySettings.
        applyAppearance()

        // Notification permission is deliberately NOT requested here: a
        // context-free system dialog was the only thing a new user saw on first
        // launch. The ask now happens just-in-time — on the Settings toggle flip
        // (applySettings) or when the first alert is actually due
        // (UsageNotifier.evaluate).

        // The Mac's data goes stale while it sleeps — refresh as soon as it wakes
        // so the popover is current the moment the user looks (event-driven, not polling).
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in Task { await self?.refresh() } }
            .store(in: &cancellables)

        // While a forced Light/Dark theme is active the status-bar window is
        // pinned to the SYSTEM appearance — re-pin when the system flips so the
        // glyph keeps matching the actual menu bar.
        DistributedNotificationCenter.default()
            .publisher(for: .init("AppleInterfaceThemeChangedNotification"))
            .sink { [weak self] _ in Task { @MainActor in self?.pinStatusBarAppearance() } }
            .store(in: &cancellables)

        // Refresh the instant the network comes back (offline→online edge only).
        // The engine's 60s floor keeps this polite regardless of flapping.
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let cameOnline = satisfied && !self.lastPathSatisfied
                self.lastPathSatisfied = satisfied
                if cameOnline { await self.refreshNow() }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.usagemeter.network-monitor"))

        Task { await bootstrap() }
    }

    /// Show cached values instantly, then do a live refresh and start the timer.
    /// The auto-refresh timer starts even in demo mode: `refresh()` no-ops to
    /// synthetic data while the toggle is on, and keeps ticking with real data
    /// the moment it's turned off (previously the early return left the app
    /// permanently stale after demo → off).
    func bootstrap() async {
        startAutoRefresh()
        #if !APPSTORE
        await LegacySessionCleanup.runOnce()
        #endif
        if DemoData.isEnabled {
            snapshot = DemoData.snapshot(); hasLoadedOnce = true; hasCompletedFirstRefresh = true
            return
        }
        await detectTools()
        await engine.updateConfiguration(engineConfiguration)
        snapshot = await engine.cachedSnapshot()
        hasLoadedOnce = true
        await refresh()
    }

    /// On-demand full refresh (also called when the popover opens / after login).
    func refresh() async {
        if DemoData.isEnabled {
            snapshot = DemoData.snapshot(); hasLoadedOnce = true; hasCompletedFirstRefresh = true
            updateCycleObservations(snapshot)
            return
        }
        // Coalesce: if a refresh is already running, mark one trailing re-run and
        // return — so the freshness-critical triggers (popover open, after login,
        // wake, reconnect, manual) are never silently dropped by a busy guard.
        if isRefreshing { pendingRefresh = true; return }
        isRefreshing = true
        repeat {
            pendingRefresh = false
            await detectTools()
            // Always the current settings: no separate update can race a scan.
            await engine.updateConfiguration(engineConfiguration)
            let startedAt = Date()
            let result = await engine.refreshAll(now: startedAt) { [weak self] partial in
                await self?.show(partial)
            }
            // Sample data may have been switched on while this was running.
            if DemoData.isEnabled { pendingRefresh = false; snapshot = DemoData.snapshot(); break }
            show(result)
            #if !APPSTORE
            // Only worth asking when nothing arrived, and not every time.
            if result.account != nil || !tools.claudeCLI || !isVisible(.claude) {
                claudeSignedOut = false
                signInCheckedAt = nil
            } else if signInCheckedAt.map({ startedAt.timeIntervalSince($0) > 15 * 60 }) ?? true {
                claudeSignedOut = await !ClaudeCLILimits.isSignedIn()
                signInCheckedAt = startedAt
            }
            #endif
            hasCompletedFirstRefresh = true
            await notifier.evaluate(visibleProviders.compactMap(snapshot.limits(for:)),
                                    todayTokens: snapshot.claudeCode.today.totalTokens,
                                    dailyBudgetTokens: settings.dailyBudgetTokens,
                                    enabled: settings.notificationsEnabled,
                                    now: startedAt)   // the day the totals belong to
        } while pendingRefresh
        isRefreshing = false
        #if !APPSTORE
        await maybeCheckForUpdates()
        #endif
    }

    /// The refresh button: also asks sources that have been failing.
    func refreshNow() async {
        await engine.retryFailedSources()
        signInCheckedAt = nil
        await refresh()
    }

    /// Keeps `live` current for as long as the calling view is on screen.
    func followLive() async {
        let changes = NotificationCenter.default
            .notifications(named: NSWindow.didChangeOcclusionStateNotification).map { _ in () }
        var iterator = changes.makeAsyncIterator()
        while !Task.isCancelled {
            // A closed, covered or minimized window needs no updates: sleep until one shows.
            guard NSApp.windows.contains(where: {
                $0.isVisible && $0.occlusionState.contains(.visible) && !$0.className.contains("NSStatusBarWindow")
            }) else { _ = await iterator.next(); continue }
            let events = DemoData.isEnabled ? DemoData.live() : await engine.refreshLive()
            if events != liveFeed.events { liveFeed.events = events }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    private func show(_ new: EngineSnapshot) {
        guard !DemoData.isEnabled else { return }
        snapshot = new
        hasLoadedOnce = true
        updateCycleObservations(new)
    }

    // MARK: - Update check (direct-download build only)

    #if !APPSTORE
    /// The running app's marketing version; nil for `swift run` (no bundle).
    nonisolated static var currentVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    /// Silent daily check piggybacking on the refresh cadence. App Store builds
    /// update through the store; unbundled dev runs have no version to compare.
    private func maybeCheckForUpdates() async {
        if let last = lastUpdateCheckAt, Date().timeIntervalSince(last) < UpdateChecker.minInterval { return }
        _ = await checkForUpdates()
    }

    /// Also the About tab's "Check for Updates", which bypasses the daily throttle.
    func checkForUpdates() async -> UpdateChecker.Outcome {
        guard let current = Self.currentVersion else { return .failed }
        let outcome = await UpdateChecker().check(current: current)
        switch outcome {
        case .newer(let release): availableUpdate = release; lastUpdateCheckAt = Date()
        case .upToDate: availableUpdate = nil; lastUpdateCheckAt = Date()
        case .failed: break   // keep what we know and try again on the next refresh
        }
        return outcome
    }
    #endif

    // MARK: - Burn projection ("when will you run out")

    /// Record the first % seen in the current reset-cycle for each metric, so the
    /// projection has a smoothed baseline. Keeps the earliest sample per cycle.
    private func updateCycleObservations(_ snapshot: EngineSnapshot, now: Date = Date()) {
        for item in AIProvider.allCases.compactMap(snapshot.limits(for:)).flatMap(\.metrics) {
            let (name, metric) = (item.id, item.metric)
            let key = NotificationPolicy.cycleKey(for: metric.resetsAt)
            if DemoData.isEnabled {
                // Seed a synthetic baseline so the demo shows a live projection now
                // (real mode gathers ~15 min of real observation first).
                cycleObs[name] = (key, max(0, metric.percent - (metric.resetsAt.map { $0.timeIntervalSince(now) > 86_400 } ?? false ? 0.4 : 14)), now.addingTimeInterval(-90 * 60))
                continue
            }
            if !(cycleObs[name].map { NotificationPolicy.isSameCycle($0.cycleKey, key) } ?? false) {
                cycleObs[name] = (key, metric.percent, now)   // new cycle → new baseline
            }
        }
    }

    /// The burn projection for a limit (by its id) at `now` — drive from a
    /// `TimelineView` so the "time to limit" ticks down live.
    func projection(for name: String, _ metric: UsageMetric, now: Date = Date()) -> UsageProjection {
        let obs = cycleObs[name]
        return UsageProjection.compute(
            percent: metric.percent, resetsAt: metric.resetsAt,
            startPercent: obs?.pct, startDate: obs?.date, now: now)
    }

    /// Prompt for sandbox access to `~/.claude`, then reconfigure + refresh.
    /// Cancel and failure diverge: a cancel gets a quiet reassurance line in the
    /// popover; a failed bookmark gets an alert (it used to look identical).
    func grantClaudeFolderAccess() async {
        switch ClaudeFolderAccess.requestAccess() {
        case .granted:
            lastGrantDeclinedAt = nil
            await limitsSourceChanged(.claude)
        case .cancelled:
            lastGrantDeclinedAt = Date()
        case .failed(let reason):
            let alert = NSAlert()
            alert.messageText = "Couldn't save folder access"
            alert.informativeText = reason
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    /// Prompt for sandbox access to `~/.codex`, then clear cache and refresh.
    func grantCodexFolderAccess() async {
        switch CodexFolderAccess.requestAccess() {
        case .granted:
            await limitsSourceChanged(.chatgpt)
        case .cancelled:
            break
        case .failed(let reason):
            let alert = NSAlert()
            alert.messageText = "Couldn't save Codex folder access"
            alert.informativeText = reason
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    #if APPSTORE
    /// Give a folder back: close access to it and forget what was read from it.
    func revokeAccess(to provider: AIProvider) async {
        if provider == .claude { ClaudeFolderAccess.revoke() } else { CodexFolderAccess.revoke() }
        await engine.resetCache()
        await refresh()
    }
    #endif

    /// Granted folder (if any) + configured or default folders, de-duplicated.
    private var engineConfiguration: EngineConfiguration {
        var seen = Set<String>()
        let roots = (ClaudeFolderAccess.scanRoots() + settings.projectRoots)
            .filter { seen.insert($0.standardizedFileURL.path).inserted }
        return EngineConfiguration(projectRoots: roots, refreshInterval: settings.refreshInterval,
                                   enabledProviders: Set(visibleProviders))
    }

    // MARK: - Provider tools

    private func detectTools() async {
        let (claude, codex) = (claudeDirectory(), codexDirectory())
        let status = await Task.detached(priority: .utility) {
            Self.readToolStatus(claude: claude, codex: codex)
        }.value
        if status != tools { tools = status }
    }

    /// Ask a provider's source again at once (after connecting or signing in).
    func limitsSourceChanged(_ provider: AIProvider) async {
        await engine.clearLimits(for: provider)
        signInCheckedAt = nil
        await detectTools()
        await refresh()
    }

    func setSigningIn(_ provider: AIProvider?) { signingInProvider = provider }

    /// Scan MCP servers and skills (names and counts only) off the main thread.
    func refreshConfigAudit() async {
        #if !APPSTORE
        if DemoData.isEnabled { configAudit = DemoData.configAudit; return }
        configAudit = await Task.detached(priority: .utility) { ConfigAuditScanner.scan() }.value
        #endif
    }

    // MARK: - Settings application

    private func applySettings(previous: AppSettings) {
        guard didFinishInit else { return }
        settings.save()

        let intervalChanged = settings.refreshIntervalMinutes != previous.refreshIntervalMinutes
        if settings.projectRootPaths != previous.projectRootPaths
            || settings.providerVisibility != previous.providerVisibility {
            Task { await refresh() }
        }
        // Sample-data toggle: `settings.save()` above already wrote the flag the
        // `DemoData.isEnabled` gate reads, so a refresh now swaps synthetic ↔ real
        // data straight away.
        if settings.showSampleData != previous.showSampleData {
            Task { await refresh() }
        }
        if intervalChanged {
            startAutoRefresh()
        }
        if settings.launchAtLogin != previous.launchAtLogin {
            do {
                try LaunchAtLogin.setEnabled(settings.launchAtLogin)
                launchAtLoginIssue = nil
            } catch {
                if settings.launchAtLogin {
                    settings.launchAtLogin = false   // recurses once; the issue is set after
                }
                launchAtLoginIssue = error.localizedDescription
            }
        }
        if settings.notificationsEnabled && !previous.notificationsEnabled {
            notifier.requestAuthorizationIfNeeded()
        }
        if settings.appearance != previous.appearance {
            applyAppearance()
        }
    }

    /// App-level appearance override — recolors EVERYTHING (window chrome, the
    /// MenuBarExtra popover material, menus), which per-view
    /// `preferredColorScheme` could not.
    func applyAppearance() {
        NSApp.appearance = settings.appearance.nsAppearance
        pinStatusBarAppearance()
    }

    /// The menu-bar glyph must match the ACTUAL menu bar, which follows the
    /// system no matter what the in-app theme says — inherited, the NSApp
    /// override renders the status item near-invisible whenever the forced
    /// theme opposes the system (e.g. app Light on a dark menu bar). A `nil`
    /// window appearance would inherit that same override, so the pin is an
    /// explicit system appearance; the System theme clears it. Re-applied from
    /// `MenuBarLabel.onAppear` (the window doesn't exist yet at init) and on
    /// system theme flips.
    func pinStatusBarAppearance() {
        let pin = settings.appearance == .system ? nil : Self.systemAppearance
        for window in NSApp.windows where window.className.contains("NSStatusBarWindow") {
            // Idempotent: re-assigning a fresh NSAppearance instance dirties the
            // window and this is called from the label's onAppear.
            if window.appearance?.name != pin?.name {
                window.appearance = pin
            }
        }
    }

    /// The system's own light/dark, read from the global domain — the only
    /// anchor that survives an `NSApp.appearance` override
    /// (`effectiveAppearance` follows the override).
    private static var systemAppearance: NSAppearance? {
        let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        return NSAppearance(named: dark ? .darkAqua : .aqua)
    }

    // MARK: - Auto refresh (adaptive, polite)

    private func startAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let interval = AccountRefreshPolicy.interval(peakPercent: self.snapshot.peakLimitPercent,
                                                             base: self.settings.refreshInterval)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                await self.refresh()
            }
        }
    }

    deinit {
        autoRefreshTask?.cancel()
        pathMonitor.cancel()
    }
}
