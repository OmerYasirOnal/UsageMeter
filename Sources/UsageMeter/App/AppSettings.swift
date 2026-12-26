import Foundation
import UsageMeterKit

extension MenuBarReadout {
    var label: String {
        switch self {
        case .iconOnly: return "Gauge only"
        case .highest:  return "Highest limit"
        case .limits:   return "Names and percentages"
        case .tokens:   return "Today's tokens"
        }
    }
}

/// User-facing settings, persisted in `UserDefaults`.
struct AppSettings: Equatable {
    /// Extra scan roots in the store build; elsewhere they replace `ProjectScanner.defaultRoots()`.
    var projectRootPaths: [String] = []
    /// Refresh cadence in minutes (clamped to a polite minimum).
    var refreshIntervalMinutes: Double = 3
    var launchAtLogin = false
    /// What the menu-bar item shows.
    var menuBarReadout: MenuBarReadout = .iconOnly
    /// Providers left out of the menu bar, though still shown everywhere else.
    var menuBarHiddenProviders: Set<AIProvider> = []
    /// Limits the popover shows beside the closest one, by id; nil for the automatic choice.
    var popoverLimits: Set<String>?
    /// Dashboard sections that are off until the user asks for them.
    var extraSections: Set<DashboardSection> = []
    /// Notify at 75/90% and when on track to hit a limit before reset.
    var notificationsEnabled = true
    /// Alert once per day when today's Claude Code usage crosses this many
    /// tokens. Works from local logs alone — no account needed. 0 = off.
    var dailyBudgetTokens = 0
    /// Color-scheme override.
    var appearance: AppAppearance = .system
    /// Show synthetic sample usage so the app can be previewed before there's any
    /// real Claude Code history. Backs `DemoData.isEnabled` together with the
    /// `USAGEMETER_DEMO` env var.
    var showSampleData = false
    /// Providers the user switched on or off. Absent → shown when its tool is
    /// found on this Mac.
    var providerVisibility: [AIProvider: Bool] = [:]

    static let `default` = AppSettings()

    /// Minimum polite refresh interval (seconds) regardless of the chosen minutes.
    static let minimumIntervalSeconds: TimeInterval = 60

    var projectRoots: [URL] {
        #if APPSTORE
        let defaults: [URL] = []   // the sandbox only opens folders the user picked
        #else
        let defaults = ProjectScanner.defaultRoots()
        #endif
        return projectRootPaths.isEmpty
            ? defaults
            : projectRootPaths.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
    }

    var refreshInterval: TimeInterval {
        max(Self.minimumIntervalSeconds, refreshIntervalMinutes * 60)
    }

    // MARK: - Persistence

    private enum Keys {
        static let projectRoots = "settings.projectRootPaths"
        static let refreshMinutes = "settings.refreshIntervalMinutes"
        static let launchAtLogin = "settings.launchAtLogin"
        static let menuBarReadout = "settings.menuBarReadout"
        static let menuBarHiddenProviders = "settings.menuBarHiddenProviders"
        static let popoverLimits = "settings.popoverLimits"
        static let extraSections = "settings.extraDashboardSections"
        /// Set once `highest` has been read as the old default; see `MenuBarReadout.restored`.
        static let ringIsDefault = "migration.menuBarRing.v1"
        static let notifications = "settings.notificationsEnabled"
        static let dailyBudgetTokens = "settings.dailyBudgetTokens"
        static let appearance = "settings.appearance"
        static let providerVisibility = "settings.providerVisibility"
        static let showSampleData = DemoData.defaultsKey   // shared with the demo gate
    }

    /// Keys retired by earlier versions — migrated once on load.
    private enum LegacyKeys {
        static let showCost = "settings.showCostInMenuBar"
        static let showApiValue = "settings.showApiValue"
        static let dailyBudgetUSD = "settings.dailyBudgetUSD"
        static let showTokens = "settings.showTokensInMenuBar"
        static let showPercent = "settings.showPercentInMenuBar"
    }

    private static func migrateLegacyKeys(defaults: UserDefaults) {
        if defaults.object(forKey: Keys.menuBarReadout) == nil {
            if defaults.object(forKey: LegacyKeys.showPercent) != nil || defaults.object(forKey: LegacyKeys.showTokens) != nil {
                let showPct = defaults.object(forKey: LegacyKeys.showPercent) == nil ? true : defaults.bool(forKey: LegacyKeys.showPercent)
                let showTok = defaults.bool(forKey: LegacyKeys.showTokens)
                let migrated: MenuBarReadout
                #if APPSTORE
                migrated = showTok ? .tokens : .iconOnly
                #else
                if showPct { migrated = .highest }
                else if showTok { migrated = .tokens }
                else { migrated = .iconOnly }
                #endif
                defaults.set(migrated.rawValue, forKey: Keys.menuBarReadout)
            }
        }
        for key in [LegacyKeys.showCost, LegacyKeys.showApiValue, LegacyKeys.dailyBudgetUSD,
                    LegacyKeys.showTokens, LegacyKeys.showPercent] {
            defaults.removeObject(forKey: key)
        }
    }

    static func load(defaults: UserDefaults = .standard) -> AppSettings {
        migrateLegacyKeys(defaults: defaults)
        var settings = AppSettings.default
        if let roots = defaults.array(forKey: Keys.projectRoots) as? [String] {
            settings.projectRootPaths = roots
        }
        if defaults.object(forKey: Keys.refreshMinutes) != nil {
            settings.refreshIntervalMinutes = defaults.double(forKey: Keys.refreshMinutes)
        }
        settings.launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)
        if let hidden = defaults.stringArray(forKey: Keys.menuBarHiddenProviders) {
            settings.menuBarHiddenProviders = Set(hidden.compactMap(AIProvider.init))
        }
        if let raw = defaults.string(forKey: Keys.menuBarReadout), let (mode, only) = MenuBarReadout.restored(from: raw, ringIsDefault: defaults.bool(forKey: Keys.ringIsDefault)) {
            settings.menuBarReadout = mode
            if let only { settings.menuBarHiddenProviders = Set(AIProvider.allCases).subtracting([only]) }
        }
        if !defaults.bool(forKey: Keys.ringIsDefault) {
            defaults.set(settings.menuBarReadout.rawValue, forKey: Keys.menuBarReadout)
            defaults.set(settings.menuBarHiddenProviders.map(\.rawValue).sorted(), forKey: Keys.menuBarHiddenProviders)
            defaults.set(true, forKey: Keys.ringIsDefault)
        }
        settings.popoverLimits = defaults.stringArray(forKey: Keys.popoverLimits).map(Set.init)
        if let extra = defaults.stringArray(forKey: Keys.extraSections) {
            settings.extraSections = Set(extra.compactMap(DashboardSection.init))
        }
        if defaults.object(forKey: Keys.notifications) != nil {
            settings.notificationsEnabled = defaults.bool(forKey: Keys.notifications)
        }
        if defaults.object(forKey: Keys.dailyBudgetTokens) != nil {
            settings.dailyBudgetTokens = defaults.integer(forKey: Keys.dailyBudgetTokens)
        }
        if let raw = defaults.string(forKey: Keys.appearance), let a = AppAppearance(rawValue: raw) {
            settings.appearance = a
        }
        settings.showSampleData = defaults.bool(forKey: Keys.showSampleData)
        for (raw, shown) in defaults.dictionary(forKey: Keys.providerVisibility) as? [String: Bool] ?? [:] {
            if let provider = AIProvider(rawValue: raw) { settings.providerVisibility[provider] = shown }
        }
        return settings
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(projectRootPaths, forKey: Keys.projectRoots)
        defaults.set(refreshIntervalMinutes, forKey: Keys.refreshMinutes)
        defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
        defaults.set(menuBarReadout.rawValue, forKey: Keys.menuBarReadout)
        defaults.set(menuBarHiddenProviders.map(\.rawValue).sorted(), forKey: Keys.menuBarHiddenProviders)
        defaults.set(popoverLimits?.sorted(), forKey: Keys.popoverLimits)   // nil removes it
        defaults.set(extraSections.map(\.rawValue).sorted(), forKey: Keys.extraSections)
        defaults.set(notificationsEnabled, forKey: Keys.notifications)
        defaults.set(dailyBudgetTokens, forKey: Keys.dailyBudgetTokens)
        defaults.set(appearance.rawValue, forKey: Keys.appearance)
        defaults.set(showSampleData, forKey: Keys.showSampleData)
        defaults.set(Dictionary(uniqueKeysWithValues: providerVisibility.map { ($0.key.rawValue, $0.value) }),
                     forKey: Keys.providerVisibility)
    }
}
