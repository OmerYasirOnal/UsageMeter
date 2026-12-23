import Foundation
import UsageMeterKit

/// What text (if any) appears next to the menu-bar gauge icon.
enum MenuBarReadout: String, CaseIterable, Equatable {
    case highest        // highest active provider % across Claude / ChatGPT / AGY
    case claude         // Claude session %
    case chatgpt        // ChatGPT primary limit %
    case antigravity    // AGY primary limit %
    case tokens         // today's Claude Code tokens
    case iconOnly       // gauge ring only

    var label: String {
        switch self {
        case .highest:     return "Highest limit %"
        case .claude:      return "Claude %"
        case .chatgpt:     return "ChatGPT %"
        case .antigravity: return "AGY %"
        case .tokens:      return "Today's tokens"
        case .iconOnly:    return "Icon only"
        }
    }

    /// Cases available in the current build variant.
    static var availableCases: [MenuBarReadout] {
        #if APPSTORE
        [.tokens, .iconOnly]
        #else
        allCases
        #endif
    }
}

/// User-facing settings, persisted in `UserDefaults`.
struct AppSettings: Equatable {
    /// Override scan roots. Empty → use `ProjectScanner.defaultRoots()`.
    var projectRootPaths: [String]
    /// Refresh cadence in minutes (clamped to a polite minimum).
    var refreshIntervalMinutes: Double
    var launchAtLogin: Bool
    /// What text appears next to the menu-bar gauge icon.
    var menuBarReadout: MenuBarReadout
    /// Notify at 75/90% and when on track to hit a limit before reset.
    var notificationsEnabled: Bool
    /// Alert once per day when today's Claude Code usage crosses this many
    /// tokens. Works from local logs alone — no account needed. 0 = off.
    var dailyBudgetTokens: Int
    /// Color-scheme override.
    var appearance: AppAppearance
    /// Show synthetic sample usage so the app can be previewed before there's any
    /// real Claude Code history. Backs `DemoData.isEnabled` together with the
    /// `USAGEMETER_DEMO` env var.
    var showSampleData: Bool

    static let `default` = AppSettings(
        projectRootPaths: [],
        refreshIntervalMinutes: 3,
        launchAtLogin: false,
        menuBarReadout: defaultMenuBarReadout,
        notificationsEnabled: true,
        dailyBudgetTokens: 0,
        appearance: .system,
        showSampleData: false
    )

    private static var defaultMenuBarReadout: MenuBarReadout {
        #if APPSTORE
        .tokens
        #else
        .highest
        #endif
    }

    /// Minimum polite refresh interval (seconds) regardless of the chosen minutes.
    static let minimumIntervalSeconds: TimeInterval = 60

    var engineConfiguration: EngineConfiguration {
        let roots: [URL]
        if projectRootPaths.isEmpty {
            roots = ProjectScanner.defaultRoots()
        } else {
            roots = projectRootPaths.map {
                URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true)
            }
        }
        let interval = max(Self.minimumIntervalSeconds, refreshIntervalMinutes * 60)
        return EngineConfiguration(projectRoots: roots, refreshInterval: interval)
    }

    // MARK: - Persistence

    private enum Keys {
        static let projectRoots = "settings.projectRootPaths"
        static let refreshMinutes = "settings.refreshIntervalMinutes"
        static let launchAtLogin = "settings.launchAtLogin"
        static let menuBarReadout = "settings.menuBarReadout"
        static let notifications = "settings.notificationsEnabled"
        static let dailyBudgetTokens = "settings.dailyBudgetTokens"
        static let appearance = "settings.appearance"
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
        if let raw = defaults.string(forKey: Keys.menuBarReadout),
           let mode = MenuBarReadout(rawValue: raw),
           MenuBarReadout.availableCases.contains(mode) {
            settings.menuBarReadout = mode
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
        return settings
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(projectRootPaths, forKey: Keys.projectRoots)
        defaults.set(refreshIntervalMinutes, forKey: Keys.refreshMinutes)
        defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
        defaults.set(menuBarReadout.rawValue, forKey: Keys.menuBarReadout)
        defaults.set(notificationsEnabled, forKey: Keys.notifications)
        defaults.set(dailyBudgetTokens, forKey: Keys.dailyBudgetTokens)
        defaults.set(appearance.rawValue, forKey: Keys.appearance)
        defaults.set(showSampleData, forKey: Keys.showSampleData)
    }
}
