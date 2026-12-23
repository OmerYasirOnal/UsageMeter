import Foundation
import Combine
import AppKit
import Network
import UsageMeterKit

/// The single source of truth for the UI. Lives on the main actor, owns the
/// `DataEngine` actor, and republishes immutable snapshots.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: EngineSnapshot = .empty
    @Published private(set) var isRefreshing = false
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
    @Published private(set) var availableUpdate: UpdateChecker.Release?
    @Published var settings: AppSettings {
        didSet { applySettings(previous: oldValue) }
    }

    /// Whether Claude's local limits file (`~/.claude/.statusline-limits.json`) exists.
    var hasLocalClaudeLimits: Bool {
        if let dir = ClaudeFolderAccess.activeURL {
            return FileManager.default.fileExists(atPath: dir.appendingPathComponent(".statusline-limits.json").path)
        }
        #if APPSTORE
        return false
        #else
        let home = ClaudeFolderAccess.realHomeDirectory
        return FileManager.default.fileExists(
            atPath: home.appendingPathComponent(".claude/.statusline-limits.json").path
        )
        #endif
    }
    #if !APPSTORE
    /// Provider currently undergoing default-browser OAuth login, if any.
    @Published private(set) var signingInProvider: AIProvider?
    /// Actionable message from the last browser login attempt (nil when clear).
    @Published var authNotice: String?
    /// Whether the local `agy` CLI binary is installed on this Mac.
    var isAntigravityCLIInstalled: Bool { AntigravityCLIRunner.resolveBinaryPath() != nil }
    /// Whether Codex CLI's local OAuth file (`~/.codex/auth.json`) is present (zero-Keychain).
    var hasLocalCodexAuth: Bool {
        let dir = CodexFolderAccess.activeURL
            ?? ClaudeFolderAccess.realHomeDirectory.appendingPathComponent(".codex", isDirectory: true)
        return CodexLocalAuthProvider.hasLocalAuth(in: dir)
    }
    #endif

    private let engine: DataEngine
    private let notifier = UsageNotifier()
    private var autoRefreshTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var didFinishInit = false
    /// Coalescing flag: a refresh requested while one is in flight runs exactly once
    /// more when it finishes (never silently dropped, never a queue).
    private var pendingRefresh = false
    /// Network reachability: refresh on the offline→online edge (floor-guarded).
    private let pathMonitor = NWPathMonitor()
    private var lastPathSatisfied = true
    /// First observation seen this reset-cycle per metric, for the burn projection
    /// ("when will you run out"). In-memory: re-gathers ~15 min after a relaunch.
    private var cycleObs: [String: (cycleKey: String, pct: Double, date: Date)] = [:]
    /// Last silent update check (in-memory: at most once per 24h per run).
    private var lastUpdateCheckAt: Date?

    init() {
        ClaudeFolderAccess.restore()   // sandbox: reopen a previously-granted ~/.claude
        CodexFolderAccess.restore()    // sandbox: reopen a previously-granted ~/.codex
        let loaded = AppSettings.load()
        let realHome = ClaudeFolderAccess.realHomeDirectory

        #if APPSTORE
        // Mac App Store sandboxed build: zero Keychain prompts and zero unofficial
        // network endpoints. Reads only user-granted local folders (~/.claude, ~/.codex).
        let claudeDirProvider: @Sendable () -> URL? = {
            ClaudeFolderAccess.activeURLBox.get()
        }
        let codexDirProvider: @Sendable () -> URL? = {
            CodexFolderAccess.activeURLBox.get()
        }
        let accountClient: any AccountUsageClient = LocalClaudeLimitsClient(claudeDirectory: claudeDirProvider)
        let chatGPTClient: any ProviderUsageClient = CodexOAuthChatGPTClient(
            authProvider: CodexLocalAuthProvider(directoryProvider: codexDirProvider, allowNetworkCredentials: false)
        )
        let antigravityClient: any ProviderUsageClient = LocalOnlyProviderUsageClient(provider: .antigravity)
        let enableConfigAudit = false
        #else
        // Direct build: zero Keychain prompts. Claude limits come from the local
        // `.statusline-limits.json` file; ChatGPT uses plain-file `~/.codex/auth.json`
        // (with local session fallback); AGY uses `agy usage --json`.
        let claudeDirProvider: @Sendable () -> URL? = {
            ClaudeFolderAccess.activeURLBox.get()
                ?? realHome.appendingPathComponent(".claude", isDirectory: true)
        }
        let codexDirProvider: @Sendable () -> URL? = {
            CodexFolderAccess.activeURLBox.get()
                ?? realHome.appendingPathComponent(".codex", isDirectory: true)
        }
        let accountClient: any AccountUsageClient = LocalClaudeLimitsClient(claudeDirectory: claudeDirProvider)
        let chatGPTClient: any ProviderUsageClient = CodexOAuthChatGPTClient(
            authProvider: CodexLocalAuthProvider(directoryProvider: codexDirProvider, allowNetworkCredentials: true)
        )
        let antigravityClient: any ProviderUsageClient = LiveAntigravityUsageClient(runner: AntigravityCLIRunner())
        let enableConfigAudit = true
        #endif
        self.engine = DataEngine(
            configuration: Self.mergedConfig(for: loaded),
            accountClient: accountClient,
            chatGPTClient: chatGPTClient,
            antigravityClient: antigravityClient,
            enableConfigAudit: enableConfigAudit,
            enableCodexLocalScan: true,
            codexDirectoryProvider: codexDirProvider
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
                if cameOnline { await self.refresh() }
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
        if DemoData.isEnabled {
            snapshot = DemoData.snapshot(); hasLoadedOnce = true; hasCompletedFirstRefresh = true
            return
        }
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
            snapshot = await engine.refreshAll()
            hasLoadedOnce = true
            hasCompletedFirstRefresh = true
            updateCycleObservations(snapshot)
            await notifier.evaluate(snapshot.account,
                                    chatGPT: snapshot.chatGPT,
                                    antigravity: snapshot.antigravity,
                                    todayTokens: snapshot.claudeCode.today.totalTokens,
                                    dailyBudgetTokens: settings.dailyBudgetTokens,
                                    enabled: settings.notificationsEnabled)
        } while pendingRefresh
        isRefreshing = false
        await maybeCheckForUpdates()
    }

    // MARK: - Update check (direct-download build only)

    /// The running app's marketing version; nil for `swift run` (no bundle).
    static var currentVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    /// Silent daily check piggybacking on the refresh cadence. App Store builds
    /// update through the store; unbundled dev runs have no version to compare.
    private func maybeCheckForUpdates(force: Bool = false) async {
        #if APPSTORE
        return
        #else
        guard let current = Self.currentVersion else { return }
        let now = Date()
        if !force, let last = lastUpdateCheckAt,
           now.timeIntervalSince(last) < UpdateChecker.minInterval { return }
        lastUpdateCheckAt = now
        let release = await UpdateChecker().latestRelease()
        if let release, UpdateChecker.isNewer(release.version, than: current) {
            availableUpdate = release
        } else {
            availableUpdate = nil
        }
        #endif
    }

    /// About-tab "Check for Updates" — bypasses the daily throttle.
    func checkForUpdatesNow() async {
        await maybeCheckForUpdates(force: true)
    }

    // MARK: - Burn projection ("when will you run out")

    /// Record the first % seen in the current reset-cycle for each metric, so the
    /// projection has a smoothed baseline. Keeps the earliest sample per cycle.
    private func updateCycleObservations(_ snapshot: EngineSnapshot, now: Date = Date()) {
        var metrics: [(String, UsageMetric?)] = [
            ("Session", snapshot.account?.session),
            ("Weekly", snapshot.account?.weekly),
            ("Weekly Opus", snapshot.account?.weeklyOpus)
        ]
        for provider in [snapshot.chatGPT, snapshot.antigravity].compactMap({ $0 }) {
            for item in provider.metrics {
                metrics.append((item.id, item.metric))
            }
        }
        for (name, metric) in metrics {
            guard let metric else { cycleObs[name] = nil; continue }
            let key = NotificationPolicy.cycleKey(for: metric.resetsAt)
            if DemoData.isEnabled {
                // Seed a synthetic baseline so the demo shows a live projection now
                // (real mode gathers ~15 min of real observation first).
                cycleObs[name] = (key, max(0, metric.percent - 14), now.addingTimeInterval(-90 * 60))
                continue
            }
            if cycleObs[name]?.cycleKey != key {
                cycleObs[name] = (key, metric.percent, now)   // new cycle → new baseline
            }
        }
    }

    /// The burn projection for a named account metric at `now` — drive from a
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
            await engine.updateConfiguration(Self.mergedConfig(for: settings))
            await refresh()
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

    /// Settings › Data "Change…" — drop the current grant, then re-prompt. Even
    /// a cancelled re-pick leaves a recoverable state: the grant CTA returns.
    func changeClaudeFolderAccess() async {
        ClaudeFolderAccess.revoke()
        await engine.updateConfiguration(Self.mergedConfig(for: settings))
        await grantClaudeFolderAccess()
    }

    /// Prompt for sandbox access to `~/.codex`, then clear cache and refresh.
    func grantCodexFolderAccess() async {
        switch CodexFolderAccess.requestAccess() {
        case .granted:
            await engine.clearChatGPTCache()
            await refresh()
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

    func changeCodexFolderAccess() async {
        CodexFolderAccess.revoke()
        await engine.clearChatGPTCache()
        await grantCodexFolderAccess()
    }

    /// Engine roots = the security-scoped grant (if any) + the user's configured /
    /// default roots, de-duplicated.
    @MainActor
    private static func mergedConfig(for settings: AppSettings) -> EngineConfiguration {
        var roots = ClaudeFolderAccess.scanRoots()
        roots.append(contentsOf: settings.engineConfiguration.projectRoots)
        var seen = Set<String>()
        roots = roots.filter { seen.insert($0.standardizedFileURL.path).inserted }
        return EngineConfiguration(projectRoots: roots,
                                   refreshInterval: settings.engineConfiguration.refreshInterval)
    }

    #if !APPSTORE
    func signInInBrowser(_ provider: AIProvider) async {
        guard signingInProvider == nil else { return }
        signingInProvider = provider
        authNotice = nil
        let result = await BrowserAuthLauncher.signIn(provider: provider)
        signingInProvider = nil
        switch result {
        case .success:
            switch provider {
            case .claude:      await engine.clearAccountCache()
            case .chatgpt:     await engine.clearChatGPTCache()
            case .antigravity: await engine.clearAntigravityCache()
            }
            await refresh()
        case .failure(let error):
            authNotice = error.localizedDescription
        }
    }

    func signOut(_ provider: AIProvider) async {
        await BrowserAuthLauncher.signOut(provider: provider)
        var snap = snapshot
        switch provider {
        case .claude:
            await engine.clearAccountCache()
            snap.account = nil
            notifier.reset()
        case .chatgpt:
            await engine.clearChatGPTCache()
            snap.chatGPT = nil
        case .antigravity:
            await engine.clearAntigravityCache()
            snap.antigravity = nil
        }
        snapshot = snap
        await refresh()
    }
    #endif

    // MARK: - Settings application

    private func applySettings(previous: AppSettings) {
        guard didFinishInit else { return }
        settings.save()

        let newConfig = Self.mergedConfig(for: settings)
        let previousConfig = Self.mergedConfig(for: previous)
        let rootsChanged = newConfig.projectRoots != previousConfig.projectRoots
        let intervalChanged = settings.refreshIntervalMinutes != previous.refreshIntervalMinutes

        if newConfig != previousConfig {
            // One ordered task: the refresh must not race the config update,
            // or it can scan the OLD roots.
            Task {
                await engine.updateConfiguration(newConfig)
                if rootsChanged { await self.refresh() }
            }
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
                let base = self.settings.engineConfiguration.refreshInterval
                let interval = AccountRefreshPolicy.interval(for: self.snapshot.account, base: base)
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
