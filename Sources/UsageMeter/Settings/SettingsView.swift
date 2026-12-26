import SwiftUI
import AppKit
import UserNotifications
import UsageMeterKit
#if !APPSTORE
import UsageMeterDirect
#endif

/// Tabbed settings, standard macOS anatomy. Each tab is its own focused Form;
/// the window (the `Settings` scene) hugs the active tab's content height.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            PopoverSettingsTab()
                .tabItem { Label("Popover", systemImage: "gauge.with.needle") }
            DataSettingsTab()
                .tabItem { Label("Data", systemImage: "folder") }
            NotificationSettingsTab()
                .tabItem { Label("Notifications", systemImage: "bell.badge") }
            AccountSettingsTab()
                .tabItem { Label("Accounts", systemImage: "person.crop.circle") }
            AboutSettingsTab()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .tint(Theme.accent)
        .comesToFront()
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
                Text("Applies to the popover, dashboard, and this window.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Menu bar") {
                Picker("Show", selection: $model.settings.menuBarReadout) {
                    ForEach(MenuBarReadout.allCases.filter {
                        $0 == model.settings.menuBarReadout || !$0.showsLimits || !model.limitProviders.isEmpty
                    }, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                if model.settings.menuBarReadout == .limits {
                    ForEach(model.limitProviders) { provider in
                        Toggle(provider.displayName, isOn: Binding(
                            get: { !model.settings.menuBarHiddenProviders.contains(provider) },
                            set: { if $0 { model.settings.menuBarHiddenProviders.remove(provider) } else { model.settings.menuBarHiddenProviders.insert(provider) } }
                        ))
                    }
                }
                Text(model.settings.menuBarReadout.showsLimits
                     ? "Each number is that account's fullest limit, 5-hour or weekly. A colored gauge joins from 75%. If macOS hides the item because the menu bar is full, show fewer names."
                     : "The gauge fills to your fullest limit. From 75% it turns amber with a triangle inside, from 90% red with an exclamation mark. With no limits it shows how much of the 5-hour window has passed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("More dashboard sections") {
                ExtraSectionToggles()
            }

            Section {
                Toggle("Launch at login", isOn: $model.settings.launchAtLogin)
                    .disabled(!LaunchAtLogin.isAvailable)
                if !LaunchAtLogin.isAvailable {
                    Text("Available in the installed app.")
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

// MARK: - Popover

private struct PopoverSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    private var usages: [ProviderUsage] {
        model.limitProviders.compactMap { model.snapshot.limits(for: $0) }
    }

    var body: some View {
        Form {
            if usages.isEmpty {
                Text("No limits yet. They can be chosen here once a provider reports them.").foregroundStyle(.secondary)
            } else {
                Section("Limits beside the closest one") {
                    Toggle("Choose automatically", isOn: Binding(
                        get: { model.settings.popoverLimits == nil },
                        set: { model.settings.popoverLimits = $0 ? nil : LimitFocus.automaticChoice(usages) }
                    ))
                    if let chosen = model.settings.popoverLimits {
                        ForEach(usages, id: \.provider) { usage in
                            ForEach(usage.metrics) { item in
                                Toggle("\(usage.provider.displayName) \(item.label)", isOn: Binding(
                                    get: { chosen.contains(item.id) },
                                    set: { model.settings.popoverLimits = $0 ? chosen.union([item.id]) : chosen.subtracting([item.id]) }
                                ))
                            }
                        }
                    }
                    Text("The limit closest to full, 5-hour or weekly, is always on the large gauge. The others appear as cards under it. One over 75% that you leave out still shows as a warning.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Data (Source B folders + refresh)

private struct DataSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    #if !APPSTORE
    /// Raw editor text — the user types freely; we normalize into settings only on
    /// commit (Apply / focus loss / folder pick), never per keystroke. This avoids
    /// the lossy round-trip that resets the insertion point and the per-keystroke
    /// engine rescans.
    @State private var rootsText = ""
    @FocusState private var rootsFocused: Bool
    #endif

    var body: some View {
        Form {
            #if APPSTORE
            Section("Folders UsageMeter can read") {
                folderRow("Claude Code", path: ClaudeFolderAccess.grantedPathDisplay, granted: ClaudeFolderAccess.isGranted, provider: .claude)
                folderRow("Codex", path: CodexFolderAccess.grantedPathDisplay, granted: CodexFolderAccess.isGranted, provider: .chatgpt)
                ForEach(model.settings.projectRootPaths, id: \.self) { path in
                    LabeledContent {
                        Button("Remove") { removeFolder(path) }
                    } label: {
                        Text((path as NSString).lastPathComponent)
                        Text(path).lineLimit(1).truncationMode(.middle)
                    }
                }
                HStack {
                    Text("More Claude Code logs, for example from Xcode's coding assistant.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Add Folder…") { chooseFolder() }
                }
                Text("Read-only. UsageMeter takes token counts, model names, project folders and limits from the logs, never your messages.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #else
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
            }
            #endif

            Section("Refresh") {
                Stepper(value: $model.settings.refreshIntervalMinutes, in: 1...60, step: 1) {
                    Text("Every \(Int(model.settings.refreshIntervalMinutes)) min")
                }
                Text("More often when a limit is close, less often when usage is low. The popover also refreshes when opened.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        #if !APPSTORE
        .onAppear {
            rootsText = model.settings.projectRootPaths.joined(separator: "\n")
        }
        .onDisappear { commitRoots() }   // leaving the tab commits, like focus loss
        #endif
    }

    #if !APPSTORE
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
    #endif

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
            #if APPSTORE
            let known = Set(model.settings.projectRootPaths)
            model.settings.projectRootPaths += panel.urls.map(\.path).filter { !known.contains($0) }
            #else
            // An empty list means "the defaults": spell them out so the new folder
            // is added to them instead of replacing them.
            var lines = rootsText.isEmpty
                ? ProjectScanner.defaultRoots().map(\.path)
                : rootsText.components(separatedBy: "\n")
            lines.append(contentsOf: panel.urls.map { $0.path })
            rootsText = lines.joined(separator: "\n")
            commitRoots()
            #endif
        }
    }

    #if APPSTORE
    private func folderRow(_ name: String, path: String?, granted: Bool, provider: AIProvider) -> some View {
        LabeledContent {
            HStack {
                Button(granted ? "Change…" : "Grant Access…") {
                    Task { await model.grantAccess(to: provider) }   // the old grant stays until a new one works
                }
                if granted { Button("Remove") { Task { await model.revokeAccess(to: provider) } } }
            }
        } label: {
            Text(name)
            if granted {
                Label(path ?? "Access granted", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.ok)
            } else {
                Text("No access yet")
            }
        }
    }

    private func removeFolder(_ path: String) {
        ClaudeFolderAccess.forgetExtraFolder(URL(fileURLWithPath: path, isDirectory: true))
        model.settings.projectRootPaths.removeAll { $0 == path }
    }
    #endif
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
                Text("At 75% and 90% of each limit shown, when your pace would reach a limit before it resets, and when today's Claude Code tokens cross your daily budget.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
            set: { model.settings.dailyBudgetTokens = Int(min(max($0, 0), 1_000_000) * 1_000_000) }
        )
    }
}

// MARK: - Accounts

private struct AccountSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            if model.providerNotice != nil { Section { ProviderNoticeView() } }
            ForEach(AppModel.supportedProviders) { provider in
                Section {
                    Toggle(isOn: visibility(of: provider)) {
                        Label {
                            Text("Show \(provider.displayName)")
                        } icon: {
                            Circle().fill(Theme.providerColor(provider)).frame(width: 9, height: 9)
                        }
                    }
                    if model.isVisible(provider) { details(provider) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func visibility(of provider: AIProvider) -> Binding<Bool> {
        Binding(get: { model.isVisible(provider) },
                set: { model.settings.providerVisibility[provider] = $0 })
    }

    @ViewBuilder
    private func details(_ provider: AIProvider) -> some View {
        if case .live(let usage) = model.state(of: provider) {
            LabeledContent("Limits") {
                HStack(spacing: 8) {
                    ReadingAge(date: usage.fetchedAt)
                    Label("Receiving", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ok)
                }
            }
        } else {
            ProviderSetupView(provider: provider)
        }
        Text(source(of: provider))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        #if !APPSTORE
        if provider == .claude, model.tools.bridge == .installed {
            Button("Remove from Claude Code's Status Line") { Task { await model.setClaudeConnected(false) } }
        }
        #endif
    }

    private func source(of provider: AIProvider) -> String {
        switch provider {
        case .claude:
            #if APPSTORE
            return "Tokens come from Claude Code's session logs on this Mac."
            #else
            return "Limits come from Claude Code itself and tokens from its session logs on this Mac. Your Claude sign-in is never read."
            #endif
        case .chatgpt:
            #if APPSTORE
            return "Limits and tokens come from Codex's session logs on this Mac, so they are as recent as your last Codex use."
            #else
            return "Limits come from Codex itself and tokens from its session logs on this Mac. Your ChatGPT sign-in is never read."
            #endif
        case .antigravity:
            #if APPSTORE
            return ""
            #else
            return "Limits come from the agy command (agy usage)."
            #endif
        }
    }
}

// MARK: - About

private struct AboutSettingsTab: View {
    @EnvironmentObject private var model: AppModel
    #if !APPSTORE
    @State private var checking = false
    @State private var outcome: UpdateChecker.Outcome?
    #endif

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
                        Link("Update available: v\(update.version)", destination: update.url)
                            .foregroundStyle(Theme.accent)
                    } else if !checking, outcome == .upToDate {
                        Label("Up to date", systemImage: "checkmark.circle")
                            .foregroundStyle(Theme.ok).font(.callout)
                    } else if !checking, outcome == .failed {
                        Label("Couldn't check. Try again later.", systemImage: "wifi.exclamationmark")
                            .foregroundStyle(.secondary).font(.callout)
                    }
                    Spacer()
                    Button(checking ? "Checking…" : "Check for Updates") {
                        checking = true
                        Task { @MainActor in
                            outcome = await model.checkForUpdates()
                            checking = false
                        }
                    }
                    .disabled(checking)
                }
                Text("Checks the public GitHub releases page once a day. Nothing about you is sent.")
                    .font(.caption2).foregroundStyle(.secondary)
                #endif
            }
            Section("Privacy") {
                Label("From the logs on this Mac, UsageMeter takes token counts, model names, project folders, timestamps, message IDs and limits, never message content.",
                      systemImage: "lock.shield")
                    .font(.caption)
                Text("Your usage data stays on this Mac. There is no analytics and no account.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("Privacy Policy", destination: AppLinks.privacy)
            }
            Section {
                Link("Help and Support", destination: AppLinks.support)
                Link("Source Code (MIT License)", destination: AppLinks.source)
                if let copyright = Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String {
                    Text(copyright).font(.caption2).foregroundStyle(.secondary)
                }
                Text("UsageMeter is an independent tool, not affiliated with Anthropic, OpenAI, or Google.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
