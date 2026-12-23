import Foundation
import UsageMeterKit

/// Connects UsageMeter to Claude Code through its documented status line hook.
///
/// Claude Code pipes a JSON payload to the user's `statusLine.command`; for
/// Pro/Max accounts it includes `rate_limits` (5-hour and 7-day percentages and
/// reset times — https://code.claude.com/docs/en/statusline). The bridge is a
/// small shell script that saves ONLY that object to a local file and then runs
/// whatever status line the user already had. No credentials, no network.
///
/// Installation edits the user's `~/.claude/settings.json`, so it is always an
/// explicit user action, touches the `statusLine` key only, keeps a backup, and
/// `uninstall()` restores the previous command.
public struct StatusLineBridge: Sendable {
    static let limitsFileName = LocalClaudeLimitsClient.statusLineFileName
    static let scriptName = "usagemeter-statusline.sh"
    static let originalName = "usagemeter-statusline-original"
    static let backupName = "settings.json.usagemeter-backup"

    public enum State: Equatable, Sendable {
        /// `~/.claude` does not exist: Claude Code has not been used on this Mac.
        case claudeCodeMissing
        case notInstalled(hasExistingStatusLine: Bool)
        case installed
        /// settings.json exists but isn't a JSON object we can safely edit.
        case settingsUnreadable
    }

    public enum BridgeError: Error, LocalizedError, Equatable {
        case claudeCodeMissing
        case settingsUnreadable
        case writeFailed(String)

        public var errorDescription: String? {
            switch self {
            case .claudeCodeMissing:
                return "Claude Code hasn't been set up on this Mac yet. Install it, run it once, then connect again."
            case .settingsUnreadable:
                return "Your Claude Code settings file (~/.claude/settings.json) isn't valid JSON, so UsageMeter left it untouched. Fix the file, then try again."
            case .writeFailed(let reason):
                return "Couldn't update Claude Code's settings: \(reason)"
            }
        }
    }

    private let claudeDirectory: URL

    public init(claudeDirectory: URL) {
        self.claudeDirectory = claudeDirectory
    }

    public var state: State {
        guard directoryExists else { return .claudeCodeMissing }
        guard let settings = readSettings() else { return .settingsUnreadable }
        let command = Self.command(in: settings.object)
        if let command, isOurs(command) {
            return FileManager.default.isExecutableFile(atPath: scriptURL.path)
                ? .installed
                : .notInstalled(hasExistingStatusLine: false)
        }
        return .notInstalled(hasExistingStatusLine: command != nil)
    }

    public func install() throws {
        guard directoryExists else { throw BridgeError.claudeCodeMissing }
        guard let settings = readSettings() else { throw BridgeError.settingsUnreadable }

        var statusLine = settings.object["statusLine"] as? [String: Any] ?? [:]
        let previous = Self.command(in: settings.object)
        statusLine["type"] = "command"
        statusLine["command"] = Self.shellQuoted(scriptURL.path)
        guard let raw = Self.rawJSON(statusLine),
              let updated = JSONTopLevelEditor.setting("statusLine", toRawJSON: raw, in: settings.data) else {
            throw BridgeError.settingsUnreadable
        }

        do {
            // Script and saved command first, settings last: a failure part-way
            // never leaves Claude Code pointing at a missing script.
            if let previous, !isOurs(previous) {
                try Self.writePrivately(Data(previous.utf8), to: originalURL)
            } else if previous == nil {
                try? FileManager.default.removeItem(at: originalURL)
            }
            try Data(Self.script.utf8).write(to: scriptURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            if settings.existed {
                try Self.writePrivately(settings.data, to: backupURL)
            }
            try writeSettings(updated)
        } catch {
            throw BridgeError.writeFailed(error.localizedDescription)
        }
    }

    /// Restores the user's previous status line. If they changed the command
    /// themselves since installing, their settings are left alone.
    public func uninstall() throws {
        guard directoryExists else { return }
        guard let settings = readSettings() else { throw BridgeError.settingsUnreadable }
        do {
            if let command = Self.command(in: settings.object), isOurs(command) {
                let original = (try? String(contentsOf: originalURL, encoding: .utf8)) ?? ""
                let updated: Data?
                if original.isEmpty {
                    updated = JSONTopLevelEditor.removing("statusLine", from: settings.data)
                } else {
                    var statusLine = settings.object["statusLine"] as? [String: Any] ?? [:]
                    statusLine["command"] = original
                    updated = Self.rawJSON(statusLine).flatMap {
                        JSONTopLevelEditor.setting("statusLine", toRawJSON: $0, in: settings.data)
                    }
                }
                guard let updated else { throw BridgeError.settingsUnreadable }
                try writeSettings(updated)
            }
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError.writeFailed(error.localizedDescription)
        }
        // The settings are restored, so the backup (it can hold keys) goes too.
        for url in [scriptURL, originalURL, backupURL, claudeDirectory.appendingPathComponent(Self.limitsFileName)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Files

    /// Readable by the user only, from the first byte.
    private static func writePrivately(_ data: Data, to url: URL) throws {
        let temporary = url.appendingPathExtension(UUID().uuidString)
        guard FileManager.default.createFile(atPath: temporary.path, contents: data,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(temporary.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private var settingsURL: URL { claudeDirectory.appendingPathComponent("settings.json") }
    private var scriptURL: URL { claudeDirectory.appendingPathComponent(Self.scriptName) }
    private var originalURL: URL { claudeDirectory.appendingPathComponent(Self.originalName) }
    private var backupURL: URL { claudeDirectory.appendingPathComponent(Self.backupName) }

    private var directoryExists: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: claudeDirectory.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    private func readSettings() -> (data: Data, object: [String: Any], existed: Bool)? {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else {
            return (Data("{}\n".utf8), [:], false)
        }
        guard let data = try? Data(contentsOf: settingsURL),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return (data, object, true)
    }

    /// Atomic write that follows a symlinked settings.json (dotfile managers)
    /// instead of replacing the link, and keeps the file's permissions.
    private func writeSettings(_ data: Data) throws {
        let target = settingsURL.resolvingSymlinksInPath()
        let mode = (try? FileManager.default.attributesOfItem(atPath: target.path))?[.posixPermissions]
        try data.write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: target.path)
    }

    private func isOurs(_ command: String) -> Bool { command.contains(Self.scriptName) }

    private static func command(in settings: [String: Any]) -> String? {
        guard let command = (settings["statusLine"] as? [String: Any])?["command"] as? String,
              !command.isEmpty else { return nil }
        return command
    }

    private static func rawJSON(_ object: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// Uses only tools that ship with macOS (`plutil` reads JSON); never prints
    /// an error into the user's status line.
    static let script = #"""
    #!/bin/sh
    # Installed by UsageMeter (Settings > Accounts > Claude). Remove it there.
    # Saves Claude Code's rate limits (percentages and reset times only) for the
    # menu bar, then runs the status line you had before.
    dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || exit 0
    input=$(cat)
    tmp="$dir/.usagemeter-limits.$$"
    trap 'rm -f "$tmp"' EXIT
    trap 'exit 0' HUP INT TERM

    if limits=$(printf '%s' "$input" | /usr/bin/plutil -extract rate_limits json -o - - 2>/dev/null); then
      case $limits in
        "{"*) (umask 077; printf '%s' "$limits" >"$tmp") 2>/dev/null &&
                mv -f "$tmp" "$dir/usagemeter-limits.json" 2>/dev/null ;;
        *) limits= ;;
      esac
    else
      limits=
    fi

    if [ -s "$dir/usagemeter-statusline-original" ]; then
      printf '%s' "$input" | /bin/sh -c "$(cat "$dir/usagemeter-statusline-original")"
      exit $?
    fi

    percent() {
      value=$(printf '%s' "$limits" | /usr/bin/plutil -extract "$1.used_percentage" raw -o - - 2>/dev/null) &&
        printf '%s %.0f%%' "$2" "$value" 2>/dev/null
    }
    if [ -n "$limits" ]; then
      session=$(percent five_hour 5h)
      weekly=$(percent seven_day 7d)
      printf '%s%s%s\n' "$session" "${session:+${weekly:+ · }}" "$weekly"
    fi
    exit 0

    """#
}
