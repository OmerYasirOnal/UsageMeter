import SwiftUI
import UsageMeterKit

@main
struct UsageMeterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        // The menu-bar item (Source B/C live here in M1; account % arrives in M2).
        MenuBarExtra {
            MenuBarContentView()
                .environmentObject(model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        // Preferences.
        Settings {
            SettingsView()
                .environmentObject(model)
        }

        Window("UsageMeter Dashboard", id: AppWindowID.dashboard) {
            DashboardView()
                .environmentObject(model)
        }
        .defaultSize(width: 1200, height: 800)

        // One-time welcome (first launch only) — a menu-bar-only app is
        // otherwise invisible the first time it opens. See WelcomeGate.
        Window("Welcome to UsageMeter", id: AppWindowID.welcome) {
            WelcomeView()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)

        // Notification permission is requested just-in-time.
    }
}

enum AppWindowID {
    static let dashboard = "dashboard"
    static let welcome = "welcome"
}
