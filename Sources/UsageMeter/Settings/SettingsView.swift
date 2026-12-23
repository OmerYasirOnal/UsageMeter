import SwiftUI
import AppKit
import UserNotifications
import UsageMeterKit

/// Tabbed settings, standard macOS anatomy. Each tab is its own focused Form;
/// the window (the `Settings` scene) hugs the active tab's content height.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            DataSettingsTab()
                .tabItem { Label("Data", systemImage: "folder") }
            NotificationSettingsTab()
                .tabItem { Label("Notifications", systemImage: "bell.badge") }
            #if !APPSTORE
            AccountSettingsTab()
                .tabItem { Label("Accounts", systemImage: "person.crop.circle") }
            #endif
            AboutSettingsTab()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .tint(Theme.accent)
        .managesActivationPolicy()
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $model.settings.appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Applies everywhere — popover, dashboard, and this window.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Menu bar") {
                Picker("Next to icon", selection: $model.settings.menuBarReadout) {
                    ForEach(MenuBarReadout.availableCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                #if !APPSTORE
                Text("The ring shows all three providers at once (violet: Claude, green: ChatGPT, blue: AGY).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif
            }

            Section {
                Toggle("Launch at login", isOn: $model.settings.launchAtLogin)
                    .disabled(!LaunchAtLogin.isAvailable)
                if !LaunchAtLogin.isAvailable {
                    Text("Launch at login requires the bundled app (build with `make app`).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if LaunchAtLogin.requiresApproval {
                    // Registration is parked until the user approves it in System
                    // Settings — without this row the toggle silently reverts.
                    HStack(spacing: 8) {
                        Text("Approve UsageMeter in System Settings › General › Login Items.")
                            .font(.caption).foregroundStyle(Theme.warning)
                        Button("Open Login Items") { LaunchAtLogin.openSystemSettingsLoginItems() }
                            .controlSize(.small)
                    }
                } else if let issue = model.launchAtLoginIssue {
                    Text("Launch at login couldn't be changed: \(issue)")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
                Toggle("Show sample data (preview)", isOn: $model.settings.showSampleData)
                Text("Displays synthetic example usage so you can preview UsageMeter before you have Claude Code history.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Data (Source B folders + refresh)

private struct DataSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    /// Raw editor text — the user types freely; we normalize into settings only on
    /// commit (Apply / focus loss / folder pick), never per keystroke. This avoids
    /// the lossy round-trip that resets the insertion point and the per-keystroke
    /// engine rescans.
    @State private var rootsText = ""
    @FocusState private var rootsFocused: Bool
    @State private var folderGranted = ClaudeFolderAccess.isGranted
    @State private var codexFolderGranted = CodexFolderAccess.isGranted

    var body: some View {
        Form {
            Section("Claude Code logs") {
                Text("Folders scanned for Claude Code session logs (one path per line). Leave empty to use the defaults (~/.claude/projects and the Xcode CodingAssistant path).")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextEditor(text: $rootsText)
                    .focused($rootsFocused)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 64, maxHeight: 96)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))
                    .onChange(of: rootsFocused) { _, focused in
                        if !focused { commitRoots() }
                    }

                HStack {
                    Button("Add Folder…") { chooseFolder() }
                    Button("Apply") { commitRoots() }
                    Button("Reset to Defaults") {
                        rootsText = ""
                        commitRoots()
                    }
                    Spacer()
                }

                // Sandbox grant row — App Store build only. The direct-download
                // build reads ~/.claude without a grant, so showing the button
                // there just asks users to reason about distribution channels.
                #if APPSTORE
                HStack {
                    if folderGranted {
                        // Show WHICH folder is granted — a wrong pick used to hide
                        // behind a bare "granted" label with no way out.
                        Label(ClaudeFolderAccess.grantedPathDisplay ?? "Folder access granted",
                              systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Theme.ok).font(.caption)
                        Button("Change…") {
                            Task { await model.changeClaudeFolderAccess(); folderGranted = ClaudeFolderAccess.isGranted }
                        }
                    } else {
                        Button("Grant Access to ~/.claude…") {
                            Task { await model.grantClaudeFolderAccess(); folderGranted = ClaudeFolderAccess.isGranted }
                        }
                    }
                    Spacer()
                }
                Text("UsageMeter needs one-time permission to read your Claude folder (token counts only — never messages).")
                    .font(.caption2).foregroundStyle(.secondary)
                #endif
            }

            #if APPSTORE
            Section("Codex / ChatGPT logs (optional)") {
                HStack {
                    if codexFolderGranted {
                        Label(CodexFolderAccess.grantedPathDisplay ?? "Folder access granted",
                              systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Theme.ok).font(.caption)
                        Button("Change…") {
                            Task { await model.changeCodexFolderAccess(); codexFolderGranted = CodexFolderAccess.isGranted }
                        }
                    } else {
                        Button("Grant Access to ~/.codex…") {
                            Task { await model.grantCodexFolderAccess(); codexFolderGranted = CodexFolderAccess.isGranted }
                        }
                    }
                    Spacer()
                }
                Text("Reads local Codex session logs (`rate_limits` and model token counts only) — no Keychain, no network, never messages.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            #endif

            Section("Refresh") {
                Stepper(value: $model.settings.refreshIntervalMinutes, in: 1...60, step: 1) {
                    Text("Every \(Int(model.settings.refreshIntervalMinutes)) min")
                }
                #if APPSTORE
                Text("Claude's service status refreshes on its own schedule as well; the popover also refreshes when opened.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #else
                Text("Account usage and Claude's service status refresh on their own schedule as well; the popover also refreshes when opened.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif
            }
        }
        .formStyle(.grouped)
        .onAppear {
            rootsText = model.settings.projectRootPaths.joined(separator: "\n")
            // Returning to the tab must reflect a grant made elsewhere (popover
            // CTA, welcome window) — the seed at init happens only once.
            folderGranted = ClaudeFolderAccess.isGranted
            codexFolderGranted = CodexFolderAccess.isGranted
        }
        .onDisappear { commitRoots() }   // leaving the tab commits, like focus loss
    }

    /// Normalize the raw editor text into the settings array (only if changed).
    private func commitRoots() {
        let parsed = rootsText
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if parsed != model.settings.projectRootPaths {
            model.settings.projectRootPaths = parsed
        }
    }

    private func chooseFolder() {
        // Accessory (LSUIElement) apps aren't frontmost; activate so the panel
        // comes to the front and takes key focus.
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            // Persist security-scoped bookmarks so the sandboxed build keeps
            // access to these folders across relaunches — the panel's own grant
            // dies with the process.
            panel.urls.forEach { ClaudeFolderAccess.rememberExtraFolder($0) }
            var lines = rootsText.isEmpty ? [] : rootsText.components(separatedBy: "\n")
            lines.append(contentsOf: panel.urls.map { $0.path })
            rootsText = lines.joined(separator: "\n")
            commitRoots()
        }
    }
}

// MARK: - Notifications

private struct NotificationSettingsTab: View {
    @EnvironmentObject private var model: AppModel
    /// Keeps the Picker on "Custom" after the user chooses it — before a number
    /// is typed, the stored budget alone can't distinguish Custom from a preset.
    @State private var customBudget = false
    /// System permission is .denied — without this row the toggle looks
    /// functional while alerts silently never arrive.
    @State private var permissionDenied = false

    /// Preset daily token budgets; anything else is entered via "Custom".
    private static let budgetPresets = [10_000_000, 25_000_000, 50_000_000, 100_000_000]
    /// Picker tag for the "Custom" choice (real budgets are never negative).
    private static let customTag = -1

    var body: some View {
        Form {
            Section("Alerts") {
                Toggle("Alert me near my limits", isOn: $model.settings.notificationsEnabled)
                if model.settings.notificationsEnabled && permissionDenied {
                    // The toggle alone can't deliver anything after a system-level
                    // denial — say so and hand over the only fix.
                    HStack(spacing: 8) {
                        Label("Notifications are turned off in System Settings.", systemImage: "bell.slash")
                            .font(.caption).foregroundStyle(Theme.warning)
                        Button("Open System Settings…") { Self.openNotificationSystemSettings() }
                            .controlSize(.small)
                    }
                }
                #if APPSTORE
                Text("Notifies you when today's Claude Code tokens cross your daily budget. (Requires notification permission.)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #else
                Text("Notifies you at 75% and 90% of your session and weekly limits, when your current pace would hit a limit before it resets, and when today's Claude Code tokens cross your daily budget. (Account alerts require signing in; all alerts require notification permission.)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif
            }

            Section("Daily budget") {
                Picker("Daily token budget", selection: budgetSelection) {
                    Text("Off").tag(0)
                    ForEach(Self.budgetPresets, id: \.self) { preset in
                        Text(Formatting.axisTokens(preset)).tag(preset)
                    }
                    Text("Custom").tag(Self.customTag)
                }
                .disabled(!model.settings.notificationsEnabled)
                if budgetSelection.wrappedValue == Self.customTag {
                    HStack {
                        Text("Custom budget")
                        Spacer()
                        TextField("0", value: customMillions,
                                  format: .number.precision(.fractionLength(0...1)))
                            .frame(width: 90)
                            .multilineTextAlignment(.trailing)
                            .disabled(!model.settings.notificationsEnabled)
                        Text("M tokens").foregroundStyle(.secondary)
                    }
                }
                Text("Alerts once per day when today's Claude Code tokens cross this amount.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshPermissionStatus() }
        .onChange(of: model.settings.notificationsEnabled) { _, enabled in
            // Toggle-on triggers the (possibly no-op after a prior denial)
            // system request — re-read so the denied row appears right away.
            if enabled { refreshPermissionStatus() }
        }
    }

    /// Re-read the system permission (on appear and toggle-on) so a denial or a
    /// grant made in System Settings shows up here without a relaunch.
    private func refreshPermissionStatus() {
        guard Bundle.main.bundleIdentifier != nil else { return }   // unbundled `swift run`
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let denied = settings.authorizationStatus == .denied
            Task { @MainActor in permissionDenied = denied }
        }
    }

    private static func openNotificationSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Picker selection: 0 = Off, a preset's token count, or `customTag`.
    private var budgetSelection: Binding<Int> {
        Binding(
            get: {
                if customBudget { return Self.customTag }
                let budget = model.settings.dailyBudgetTokens
                if budget == 0 || Self.budgetPresets.contains(budget) { return budget }
                return Self.customTag
            },
            set: { selection in
                customBudget = (selection == Self.customTag)
                if selection >= 0 { model.settings.dailyBudgetTokens = selection }
            }
        )
    }

    /// Custom budget in millions of tokens — friendlier to type than 50000000.
    private var customMillions: Binding<Double> {
        Binding(
            get: { Double(model.settings.dailyBudgetTokens) / 1_000_000 },
            set: { model.settings.dailyBudgetTokens = max(0, Int(($0 * 1_000_000).rounded())) }
        )
    }
}

// MARK: - Account (Source A) — compiled out of the local-only App Store build.

#if !APPSTORE
private struct AccountSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            if let notice = model.authNotice {
                Section {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill").foregroundStyle(Theme.accent)
                        Text(notice).font(.caption)
                        Spacer()
                        Button("Dismiss") { model.authNotice = nil }
                            .controlSize(.small)
                    }
                }
            }

            providerSection(
                title: "Claude (claude.ai / Claude Code)",
                provider: .claude,
                connected: model.hasLocalClaudeLimits || model.snapshot.account?.hasAnyMetric == true,
                connectedLabel: "Connected via ~/.claude",
                description: "Reads local limits from `~/.claude/.statusline-limits.json` with zero Keychain prompts. Sign In in Browser opens your default browser via `claude auth login`."
            )

            providerSection(
                title: "ChatGPT (Codex CLI)",
                provider: .chatgpt,
                connected: model.hasLocalCodexAuth || model.snapshot.chatGPT?.hasAnyMetric == true,
                connectedLabel: "Connected via Codex CLI",
                description: "Opens your own default browser via `codex login`. Reads only 5-hour and weekly usage limits — never conversations."
            )

            providerSection(
                title: "AGY (Antigravity)",
                provider: .antigravity,
                connected: model.snapshot.antigravity?.hasAnyMetric == true,
                connectedLabel: model.isAntigravityCLIInstalled ? "Connected via AGY CLI" : "Connected",
                description: "Opens your own default browser via `agy login` and reads quotas via `agy usage --json`. Zero embedded WebViews."
            )
        }
        .formStyle(.grouped)
    }

    private func providerSection(
        title: String,
        provider: AIProvider,
        connected: Bool,
        connectedLabel: String,
        description: String
    ) -> some View {
        Section(title) {
            HStack(spacing: 8) {
                if connected {
                    Label(connectedLabel, systemImage: "checkmark.seal.fill")
                        .foregroundStyle(Theme.ok)
                    Spacer()
                    Button("Refresh") { Task { await model.refresh() } }
                    Button("Sign Out") { Task { await model.signOut(provider) } }
                        .disabled(model.signingInProvider != nil)
                } else {
                    Label("Not signed in", systemImage: "lock.open")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await model.signInInBrowser(provider) }
                    } label: {
                        if model.signingInProvider == provider {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Opening Browser…")
                            }
                        } else {
                            Text("Sign In in Browser")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(model.signingInProvider != nil)
                }
            }
            Text(description)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
#endif

// MARK: - About

private struct AboutSettingsTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var checking = false
    @State private var checkedOnce = false

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (s?, b?): return "\(s) (\(b))"
        case let (s?, nil): return s
        default: return "dev build (swift run)"
        }
    }

    var body: some View {
        Form {
            Section("UsageMeter") {
                LabeledContent("Version", value: version)
                // App Store builds update through the store — no self-check there.
                #if !APPSTORE
                HStack {
                    if let update = model.availableUpdate {
                        Link("Update available — v\(update.version)", destination: update.url)
                            .foregroundStyle(Theme.accent)
                    } else if checkedOnce && !checking {
                        Label("Up to date", systemImage: "checkmark.circle")
                            .foregroundStyle(Theme.ok).font(.callout)
                    }
                    Spacer()
                    Button(checking ? "Checking…" : "Check for Updates") {
                        checking = true
                        Task { @MainActor in
                            await model.checkForUpdatesNow()
                            checking = false
                            checkedOnce = true
                        }
                    }
                    .disabled(checking)
                }
                Text("Checks the public GitHub releases page — one anonymous request, nothing about you is sent.")
                    .font(.caption2).foregroundStyle(.secondary)
                #endif
            }
            Section("Privacy") {
                Label("Local logs: UsageMeter reads only token counts, model names, and timestamps — never message content.",
                      systemImage: "lock.shield")
                    .font(.caption)
                #if !APPSTORE
                Label("Connected accounts (Claude, ChatGPT, AGY): UsageMeter reads only your usage percentages and reset times — never conversation content. Signing out wipes stored cookies.",
                      systemImage: "lock.shield")
                    .font(.caption)
                #endif
                Text("Everything stays on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Text("UsageMeter is an independent tool, not affiliated with Anthropic, OpenAI, or Google.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
