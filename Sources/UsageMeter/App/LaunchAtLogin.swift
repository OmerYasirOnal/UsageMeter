import Foundation
import ServiceManagement

/// Thin wrapper over `SMAppService` for launch-at-login. Requires a real `.app`
/// bundle (a bundle identifier); during an unbundled `swift run` it no-ops so dev
/// builds don't error.
enum LaunchAtLogin {
    static var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    static var isEnabled: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    /// Registration is parked pending user approval in System Settings › General
    /// › Login Items (the user blocked it there earlier). Without surfacing this,
    /// the toggle shows ON now and silently reverts on the next launch.
    static var requiresApproval: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .requiresApproval
    }

    static func setEnabled(_ enabled: Bool) throws {
        guard isAvailable else { return }
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    /// Jump straight to System Settings › General › Login Items.
    static func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
