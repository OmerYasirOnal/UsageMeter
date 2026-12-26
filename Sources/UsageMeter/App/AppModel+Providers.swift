import AppKit
import UsageMeterKit
#if !APPSTORE
import UsageMeterDirect
#endif

/// What exists on this Mac for each provider. Refreshed with every data refresh;
/// checks file presence only, never contents of credential files.
struct ToolStatus: Equatable {
    #if !APPSTORE
    var bridge: StatusLineBridge.State = .claudeCodeMissing
    #endif
    /// Some status line (ours or the user's own) already saves Claude's limits.
    var claudeLimitsFile = false
    var claudeCLI = false
    var codexFolder = false
    var codexSignedIn = false
    var codexCLI = false
    var antigravityCLI = false
}

/// What to show for one provider: numbers, or the one thing standing in the way.
enum ProviderState: Equatable {
    case live(ProviderUsage)
    case loading
    /// Claude: the status line isn't connected yet.
    case needsConnection(replacesStatusLine: Bool)
    case needsFolderAccess
    case needsSignIn
    case notInstalled
    /// Set up, but there is no reading for the current window yet.
    case waiting
    case settingsUnreadable
    /// The store build has no way to ask for Claude's limits; it shows tokens only.
    case noLimitsInThisVersion
}

extension AppModel {
    static var supportedProviders: [AIProvider] {
        #if APPSTORE
        [.claude, .chatgpt]   // the sandbox can't run the `agy` command
        #else
        AIProvider.allCases
        #endif
    }

    /// Providers on screen, in the menu bar and in the engine. Until the user
    /// chooses, a provider appears when its tool is found.
    var visibleProviders: [AIProvider] {
        Self.supportedProviders.filter(isVisible)
    }

    /// Visible providers whose limits this build can show.
    var limitProviders: [AIProvider] {
        visibleProviders.filter { state(of: $0) != .noLimitsInThisVersion }
    }

    #if APPSTORE
    /// Folders the user could still open to UsageMeter.
    var ungrantedProviders: [AIProvider] {
        Self.supportedProviders.filter {
            !Self.isGranted($0) && settings.providerVisibility[$0] != false && !DemoData.isEnabled
        }
    }

    static func isGranted(_ provider: AIProvider) -> Bool {
        provider == .claude ? ClaudeFolderAccess.isGranted : CodexFolderAccess.isGranted
    }

    func grantAccess(to provider: AIProvider) async {
        if provider == .claude { await grantClaudeFolderAccess() } else { await grantCodexFolderAccess() }
    }
    #endif

    func isVisible(_ provider: AIProvider) -> Bool {
        if DemoData.isEnabled { return snapshot.limits(for: provider) != nil || provider == .claude }
        return settings.providerVisibility[provider] ?? isDetected(provider)
    }

    private func isDetected(_ provider: AIProvider) -> Bool {
        switch provider {
        case .claude: return true
        case .chatgpt:
            #if APPSTORE
            // A saved grant that no longer opens must ask again, not disappear.
            return tools.codexFolder || CodexFolderAccess.hasSavedGrant
            #else
            return tools.codexFolder
            #endif
        case .antigravity: return tools.antigravityCLI
        }
    }

    func state(of provider: AIProvider) -> ProviderState {
        if let usage = snapshot.limits(for: provider) { return .live(usage) }
        #if APPSTORE
        if !DemoData.isEnabled, !Self.isGranted(provider) { return .needsFolderAccess }
        return provider == .claude ? .noLimitsInThisVersion : .waiting
        #else
        switch provider {
        case .claude:
            if !hasCompletedFirstRefresh, tools.claudeCLI || tools.claudeLimitsFile { return .loading }
            if claudeSignedOut { return .needsSignIn }
            // Signed in but Claude Code gave no limits (older version, API key): the
            // status line is the remaining way.
            switch tools.bridge {
            case .claudeCodeMissing: return .notInstalled
            case .settingsUnreadable: return .settingsUnreadable
            case .notInstalled(let existing): return .needsConnection(replacesStatusLine: existing)
            case .installed: return .waiting
            }
        case .chatgpt:
            if !tools.codexFolder { return tools.codexCLI ? .needsSignIn : .notInstalled }
            if !hasCompletedFirstRefresh { return .loading }
            return tools.codexSignedIn || snapshot.codexLocal?.hasData == true || !tools.codexCLI ? .waiting : .needsSignIn
        case .antigravity:
            if !tools.antigravityCLI { return .notInstalled }
            return hasCompletedFirstRefresh ? .needsSignIn : .loading
        }
        #endif
    }

    #if !APPSTORE
    private var bridge: StatusLineBridge {
        StatusLineBridge(claudeDirectory: ClaudeFolderAccess.realHomeDirectory
            .appendingPathComponent(".claude", isDirectory: true))
    }

    /// Adds UsageMeter to Claude Code's status line (keeping the user's own), or
    /// removes it again. Only ever runs from an explicit click.
    func setClaudeConnected(_ connected: Bool) async {
        providerNotice = nil
        do {
            if connected { try bridge.install() } else { try bridge.uninstall() }
        } catch {
            providerNotice = error.localizedDescription
        }
        await limitsSourceChanged(.claude)
    }

    func signIn(_ provider: AIProvider) async {
        guard signingInProvider == nil else { return }
        providerNotice = nil
        setSigningIn(provider)
        providerNotice = await BrowserSignIn.run(provider)
        setSigningIn(nil)
        if providerNotice == nil { await limitsSourceChanged(provider) }
    }
    #endif

    nonisolated static func readToolStatus(claude: URL?, codex: URL?) -> ToolStatus {
        let fileManager = FileManager.default
        func exists(_ url: URL?, _ name: String = "") -> Bool {
            url.map { fileManager.fileExists(atPath: name.isEmpty ? $0.path : $0.appendingPathComponent(name).path) } ?? false
        }
        var status = ToolStatus()
        status.claudeLimitsFile = LocalClaudeLimitsClient.fileNames.contains { exists(claude, $0) }
        status.codexFolder = exists(codex)
        #if !APPSTORE
        if let claude { status.bridge = StatusLineBridge(claudeDirectory: claude).state }
        status.claudeCLI = CommandLineTool.locate("claude") != nil
        status.codexSignedIn = exists(codex, "auth.json")
        status.codexCLI = CommandLineTool.locate("codex") != nil
        status.antigravityCLI = CommandLineTool.locate("agy") != nil
        #endif
        return status
    }
}
