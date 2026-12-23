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
    @State private var folderGranted = ClaudeFolderAccess.isGranted

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: welcomeIcon)
                    .renderingMode(.original)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to UsageMeter").font(.title2.bold())
                    #if APPSTORE
                    Text("Keep an eye on your Claude usage — privately, on this Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                    #else
                    Text("Track your Claude, ChatGPT, and AGY limits — privately, on this Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                    #endif
                }
            }

            // The one thing every new user must learn: there is no Dock icon.
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "menubar.arrow.up.rectangle")
                    .font(.title3).foregroundStyle(Theme.accent)
                Text("UsageMeter lives in your menu bar — look for the small gauge near the clock. Click it anytime for today's usage.")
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
        #if APPSTORE
        MenuBarGaugeRenderer.render(fraction: 0.65, fillColor: NSColor(Theme.data), pointSize: 30)
        #else
        MenuBarGaugeRenderer.render(segments: [
            .init(fraction: 0.72, color: NSColor(Theme.providerColor(.claude))),
            .init(fraction: 0.55, color: NSColor(Theme.providerColor(.chatgpt))),
            .init(fraction: 0.38, color: NSColor(Theme.providerColor(.antigravity)))
        ], pointSize: 30)
        #endif
    }

    /// Per-build primary CTA: the store build needs the ~/.claude grant to show
    /// anything at all; the full build works immediately and only offers the
    /// optional claude.ai sign-in for live limit %.
    @ViewBuilder
    private var primaryStep: some View {
        #if APPSTORE
        VStack(alignment: .leading, spacing: 8) {
            if folderGranted {
                Label("Folder access granted — you're all set.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Theme.ok)
            } else {
                Button {
                    Task {
                        await model.grantClaudeFolderAccess()
                        folderGranted = ClaudeFolderAccess.isGranted
                    }
                } label: {
                    Label("Grant access to ~/.claude…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
            }
            Text("One-time permission so UsageMeter can read Claude Code's session logs — token counts only, never your messages.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        #else
        VStack(alignment: .leading, spacing: 8) {
            Text("Your Claude Code usage appears automatically — nothing to set up.")
                .fixedSize(horizontal: false, vertical: true)
            Button(model.signingInProvider == .claude ? "Opening Browser…" : "Sign in to Claude in Browser") {
                Task { await model.signInInBrowser(.claude) }
            }
            .disabled(model.signingInProvider != nil)
            Text("Uses your own default browser (Chrome/Safari) via local CLI OAuth — zero embedded login windows.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        #endif
    }
}
