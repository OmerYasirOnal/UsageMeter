import SwiftUI
import AppKit
import UsageMeterKit

/// One-time first-launch gate. A menu-bar-only (`LSUIElement`) app is otherwise
/// invisible on first open — no Dock icon, no window — the classic "nothing
/// happened" moment. The flag is set when the window opens (not when it closes)
/// so a user who quits mid-welcome isn't nagged on every launch.
enum WelcomeGate {
    private static let key = "onboarding.didShowWelcome.v1"

    /// Demo/screenshot runs skip the welcome so automation isn't interrupted.
    static var shouldShow: Bool {
        !UserDefaults.standard.bool(forKey: key) && !DemoData.isEnabled
    }

    static func markShown() {
        UserDefaults.standard.set(true, forKey: key)
    }
}

/// The single-screen welcome (deliberately not a wizard): where the app lives,
/// the one setup step that matters for this build, and launch-at-login in
/// context.
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: welcomeIcon)
                    .renderingMode(.original)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to UsageMeter").font(.title2.bold())
                    Text("See where your AI tokens go, privately on this Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            // The one thing every new user must learn: there is no Dock icon.
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "menubar.arrow.up.rectangle")
                    .font(.title3).foregroundStyle(Theme.accent)
                Text("UsageMeter lives in your menu bar: look for a small round gauge near the clock. Click there anytime for your limits and today's tokens.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            primaryStep

            Toggle("Launch at login", isOn: $model.settings.launchAtLogin)
                .disabled(!LaunchAtLogin.isAvailable)

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .tint(Theme.accent)
        .managesActivationPolicy()
    }

    private var welcomeIcon: NSImage {
        MenuBarGaugeRenderer.render(fraction: 0.65, level: .normal, fillColor: NSColor(Theme.data), pointSize: 30)
    }

    /// The one setup step that matters: folder access in the store build, the
    /// status line connection (optional) in the direct one.
    @ViewBuilder
    private var primaryStep: some View {
        #if APPSTORE
        VStack(alignment: .leading, spacing: 8) {
            ForEach(AppModel.supportedProviders.filter { !model.ungrantedProviders.contains($0) }) { provider in
                Label("\(provider == .claude ? "Claude Code" : "Codex") is connected", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Theme.ok)
            }
            GrantButtons()
            Text("Choose the tools you use. macOS asks once per folder, and UsageMeter reads token counts from the session logs, never your messages.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        #else
        VStack(alignment: .leading, spacing: 10) {
            Text("Token usage from Claude Code and Codex appears automatically.")
                .fixedSize(horizontal: false, vertical: true)
            if case .live = model.state(of: .claude) {
                Label("Claude limits are coming in", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.ok)
            } else {
                if model.tools.bridge == .installed {
                    Label("Claude Code is connected", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.ok)
                }
                ProviderSetupView(provider: .claude)
            }
            ProviderNoticeView()
            Text("You can change what is shown in Settings › Accounts.")
                .font(.caption).foregroundStyle(.secondary)
        }
        #endif
    }
}
