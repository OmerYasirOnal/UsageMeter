import Foundation
import AppKit

/// Manages sandbox-safe access to the user's `~/.claude` folder via a
/// **security-scoped bookmark**. Required for the Mac App Store (sandboxed) build,
/// where the app cannot read arbitrary home-directory paths without a user grant.
///
/// In the non-sandboxed (direct-download) build, `~/.claude/projects` is readable
/// directly, so this is purely additive — `scanRoots()` returns `[]` until the user
/// grants access, and the engine falls back to its default roots.
@MainActor
enum ClaudeFolderAccess {
    private static let bookmarkKey = "access.claudeFolderBookmark.v1"
    private static let extraBookmarksKey = "access.extraFolderBookmarks.v1"

    /// Thread-safe active URL mirror readable from `DataEngine`.
    nonisolated static let activeURLBox = FolderGrantBox()

    /// The granted `~/.claude` URL with its security scope currently open (or nil).
    private(set) static var activeURL: URL? {
        didSet { activeURLBox.set(activeURL) }
    }

    static var isGranted: Bool { activeURL != nil }

    /// How a grant attempt ended — cancel and failure need different UI
    /// (a gentle reassurance vs. an error alert).
    enum GrantOutcome {
        case granted
        case cancelled
        case failed(String)
    }

    /// The user's REAL home directory. In the sandboxed build
    /// `homeDirectoryForCurrentUser` is the *container* home
    /// (`~/Library/Containers/<bundle-id>/Data`), which would aim the grant
    /// panel somewhere useless — `getpwuid` resolves the actual one.
    static var realHomeDirectory: URL {
        if let pw = getpwuid(getuid()), let home = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: home), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// The granted folder for display in Settings, home-abbreviated ("~/.claude").
    static var grantedPathDisplay: String? {
        guard let url = activeURL else { return nil }
        let home = realHomeDirectory.path
        let path = url.path
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Restore previously-granted bookmarks and start accessing. Call once on launch.
    static func restore() {
        restoreExtraFolders()
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data,
                                 options: [.withSecurityScope],
                                 relativeTo: nil,
                                 bookmarkDataIsStale: &isStale) else { return }
        if url.startAccessingSecurityScopedResource() {
            activeURL = url
        }
        if isStale, let fresh = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
    }

    /// Prompt the user to grant access to their `~/.claude` folder. Validates the
    /// pick — an unvalidated wrong folder used to silently brick the store
    /// build's core feature — and loops back to the panel on "Choose Again".
    static func requestAccess() -> GrantOutcome {
        NSApp.activate(ignoringOtherApps: true)
        while true {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.showsHiddenFiles = true   // ~/.claude is a hidden dotfile dir
            panel.prompt = "Grant Access"
            panel.message = "Choose your “.claude” folder so UsageMeter can read Claude Code usage logs. (Nothing leaves your Mac.)"
            // The panel needs an EXISTING directory or it falls back somewhere
            // arbitrary; the sandbox often can't even stat ~/.claude, so land on
            // the real home and let the user click the (visible) dotfolder.
            let claude = realHomeDirectory.appendingPathComponent(".claude", isDirectory: true)
            panel.directoryURL = FileManager.default.fileExists(atPath: claude.path)
                ? claude
                : realHomeDirectory

            guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
            if !looksLikeClaudeFolder(url), !confirmUseAnyway(url) { continue }

            let data: Data
            do {
                data = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
            } catch {
                // A thrown bookmark is a real failure, not a cancel — the caller
                // shows an alert instead of ending the grant moment in silence.
                return .failed(error.localizedDescription)
            }
            UserDefaults.standard.set(data, forKey: bookmarkKey)
            activeURL?.stopAccessingSecurityScopedResource()
            activeURL = url.startAccessingSecurityScopedResource() ? url : nil
            return isGranted ? .granted : .failed("macOS didn't allow access to the selected folder.")
        }
    }

    /// Revoke the grant (Settings › Data › Remove).
    static func revoke() {
        activeURL?.stopAccessingSecurityScopedResource()
        activeURL = nil
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }

    /// Scan roots derived from the grant. The bookmark is the `~/.claude` folder;
    /// the logs live under `projects/`. Returns `[]` when no grant exists.
    static func scanRoots() -> [URL] {
        guard let base = activeURL else { return [] }
        // If the user happened to pick `.../projects` directly, use it as-is.
        if base.lastPathComponent == "projects" { return [base] }
        return [base.appendingPathComponent("projects", isDirectory: true)]
    }

    // MARK: - Pick validation

    /// Heuristic sanity check: a real Claude folder is `.claude` itself, a
    /// `projects` folder, or something holding `.jsonl` session logs (directly
    /// or one project-folder level down). The panel's own grant makes the
    /// listing readable even in the sandbox.
    private static func looksLikeClaudeFolder(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        if name == ".claude" || name == "projects" { return true }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: url.appendingPathComponent("projects", isDirectory: true).path,
                         isDirectory: &isDirectory), isDirectory.boolValue { return true }
        guard let entries = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else {
            return false
        }
        for entry in entries {
            if entry.pathExtension == "jsonl" { return true }
            if let nested = try? fm.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil),
               nested.contains(where: { $0.pathExtension == "jsonl" }) { return true }
        }
        return false
    }

    /// "This doesn't look like your Claude folder" — a wrong pick used to be
    /// accepted silently. Returns true when the user insists ("Use Anyway").
    private static func confirmUseAnyway(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = "This doesn't look like your Claude folder"
        alert.informativeText = "“\(url.lastPathComponent)” doesn't contain Claude Code session logs. Claude Code keeps them in the hidden “.claude” folder in your home folder."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Choose Again")
        alert.addButton(withTitle: "Use Anyway")
        return alert.runModal() == .alertSecondButtonReturn
    }

    // MARK: - Extra scan folders (Settings › Data "Add Folder…")

    /// Additional scan folders with their security scopes open. The scan *paths*
    /// live in `AppSettings.projectRootPaths`; these bookmarks exist so the
    /// sandboxed build keeps access to them across relaunches (the open panel's
    /// own grant dies with the process).
    private(set) static var extraURLs: [URL] = []

    /// Persist + open access to a folder picked via "Add Folder…". Consuming the
    /// bookmark extends the process sandbox, so the engine's path-based scan of
    /// that folder keeps working after a relaunch.
    static func rememberExtraFolder(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard !extraURLs.contains(where: { $0.standardizedFileURL.path == path }),
              let data = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) else { return }
        var stored = UserDefaults.standard.array(forKey: extraBookmarksKey) as? [Data] ?? []
        stored.append(data)
        UserDefaults.standard.set(stored, forKey: extraBookmarksKey)
        if url.startAccessingSecurityScopedResource() {
            extraURLs.append(url)
        }
    }

    /// Close access to an extra folder and forget its bookmark.
    static func forgetExtraFolder(_ url: URL) {
        let path = url.standardizedFileURL.path
        extraURLs.removeAll { extra in
            guard extra.standardizedFileURL.path == path else { return false }
            extra.stopAccessingSecurityScopedResource()
            return true
        }
        let stored = UserDefaults.standard.array(forKey: extraBookmarksKey) as? [Data] ?? []
        UserDefaults.standard.set(stored.filter { data in
            var isStale = false
            let saved = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                 relativeTo: nil, bookmarkDataIsStale: &isStale)
            return saved?.standardizedFileURL.path != path
        }, forKey: extraBookmarksKey)
    }

    /// Reopen every "Add Folder…" bookmark; refreshes stale ones in place and
    /// keeps unresolvable ones on disk (e.g. an unmounted volume may come back).
    private static func restoreExtraFolders() {
        guard var stored = UserDefaults.standard.array(forKey: extraBookmarksKey) as? [Data],
              !stored.isEmpty else { return }
        var rewrite = false
        for (index, data) in stored.enumerated() {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: data,
                                     options: [.withSecurityScope],
                                     relativeTo: nil,
                                     bookmarkDataIsStale: &isStale),
                  url.startAccessingSecurityScopedResource() else { continue }
            extraURLs.append(url)
            if isStale, let fresh = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) {
                stored[index] = fresh
                rewrite = true
            }
        }
        if rewrite { UserDefaults.standard.set(stored, forKey: extraBookmarksKey) }
    }
}
