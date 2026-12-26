import AppKit
import Foundation
import os

/// Thread-safe mirror for security-scoped folder URLs so background engine
/// tasks can read granted directories without crossing onto `@MainActor`.
final class FolderGrantBox: Sendable {
    private let storage = OSAllocatedUnfairLock<URL?>(initialState: nil)

    init(_ initial: URL? = nil) {
        storage.withLock { $0 = initial }
    }

    func get() -> URL? {
        storage.withLock { $0 }
    }

    func set(_ url: URL?) {
        storage.withLock { $0 = url }
    }
}

/// Manages sandbox-safe access to the user's `~/.codex` folder via a
/// **security-scoped bookmark**. Lets the Mac App Store (sandboxed) build read
/// local Codex/ChatGPT session logs (`rate_limits` and exact model analytics)
/// with zero Keychain prompts and zero network requests.
@MainActor
enum CodexFolderAccess {
    private static let bookmarkKey = "access.codexFolderBookmark.v1"

    /// Thread-safe active URL mirror readable from `DataEngine`.
    nonisolated static let activeURLBox = FolderGrantBox()

    /// The granted `~/.codex` URL with its security scope currently open (or nil).
    private(set) static var activeURL: URL? {
        didSet { activeURLBox.set(activeURL) }
    }

    static var isGranted: Bool { activeURL != nil }

    /// A grant was given before, whether or not it still opens.
    static var hasSavedGrant: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }

    /// Granted folder formatted with `~` prefix for Settings display.
    static var grantedPathDisplay: String? {
        guard let url = activeURL else { return nil }
        let home = ClaudeFolderAccess.realHomeDirectory.path
        let path = url.path
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Restore a previously-granted `~/.codex` bookmark on launch.
    static func restore() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return }
        if url.startAccessingSecurityScopedResource() {
            activeURL = url
        }
        if isStale, let fresh = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
    }

    /// Prompt the user to grant access to `~/.codex` (hidden folder).
    static func requestAccess() -> ClaudeFolderAccess.GrantOutcome {
        NSApp.activate(ignoringOtherApps: true)
        while true {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.showsHiddenFiles = true
            panel.prompt = "Grant Access"
            panel.message = "Choose your “.codex” folder so UsageMeter can read local ChatGPT/Codex usage logs. (Nothing leaves your Mac.)"

            let codex = ClaudeFolderAccess.realHomeDirectory.appendingPathComponent(".codex", isDirectory: true)
            panel.directoryURL = FileManager.default.fileExists(atPath: codex.path)
                ? codex
                : ClaudeFolderAccess.realHomeDirectory

            guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
            if !looksLikeCodexFolder(url), !confirmUseAnyway(url) { continue }

            let data: Data
            do {
                data = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
            } catch {
                return .failed(error.localizedDescription)
            }
            UserDefaults.standard.set(data, forKey: bookmarkKey)
            activeURL?.stopAccessingSecurityScopedResource()
            activeURL = url.startAccessingSecurityScopedResource() ? url : nil
            return isGranted ? .granted : .failed("macOS didn't allow access to the selected folder.")
        }
    }

    static func revoke() {
        activeURL?.stopAccessingSecurityScopedResource()
        activeURL = nil
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }

    private static func looksLikeCodexFolder(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        if name == ".codex" || name == "sessions" { return true }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: url.appendingPathComponent("sessions", isDirectory: true).path,
                         isDirectory: &isDirectory), isDirectory.boolValue {
            return true
        }
        return false
    }

    private static func confirmUseAnyway(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = "This doesn't look like your Codex folder"
        alert.informativeText = "“\(url.lastPathComponent)” doesn't contain Codex session logs. Codex keeps them in the hidden “.codex” folder in your home folder."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Choose Again")
        alert.addButton(withTitle: "Use Anyway")
        return alert.runModal() == .alertSecondButtonReturn
    }
}
