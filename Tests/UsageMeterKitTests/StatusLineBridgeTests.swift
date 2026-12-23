import Foundation
import Testing
@testable import UsageMeterKit
@testable import UsageMeterDirect

@Suite struct StatusLineBridgeTests {
    private func makeDir(settings: String? = nil) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("um bridge's \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let settings { try Data(settings.utf8).write(to: dir.appendingPathComponent("settings.json")) }
        return dir
    }

    private func settings(_ dir: URL) throws -> String {
        try String(contentsOf: dir.appendingPathComponent("settings.json"), encoding: .utf8)
    }

    /// Runs the configured statusLine command the way Claude Code does.
    private func runStatusLine(_ dir: URL, input: String) throws -> (out: String, code: Int32) {
        let object = try JSONSerialization.jsonObject(with: Data(try settings(dir).utf8)) as? [String: Any]
        let command = try #require((object?["statusLine"] as? [String: Any])?["command"] as? String)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        try process.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        let out = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (out, process.terminationStatus)
    }

    private let payload = #"{"model":{"display_name":"Opus"},"note":null,"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":4102444800},"seven_day":{"used_percentage":41,"resets_at":4102444800}}}"#

    @Test func installChainsExistingStatusLineAndUninstallRestoresItByteForByte() throws {
        let original = "{\n  \"zeta\": 0.1,\n  \"statusLine\": {\"command\":\"cat >/dev/null; echo mine\",\"padding\":0,\"type\":\"command\"},\n  \"alpha\": [1, {\"statusLine\": \"}\"}]\n}\n"
        let dir = try makeDir(settings: original)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bridge = StatusLineBridge(claudeDirectory: dir)
        #expect(bridge.state == .notInstalled(hasExistingStatusLine: true))

        try bridge.install()
        try bridge.install()   // idempotent: must not chain to itself
        #expect(bridge.state == .installed)
        #expect(try settings(dir).contains("\"padding\":0"))

        let result = try runStatusLine(dir, input: payload)
        #expect(result.out == "mine\n")
        let saved = try Data(contentsOf: dir.appendingPathComponent(StatusLineBridge.limitsFileName))
        let object = try JSONSerialization.jsonObject(with: saved) as? [String: Any]
        #expect(Set(object?.keys.map { $0 } ?? []) == ["five_hour", "seven_day"])

        try bridge.uninstall()
        #expect(try settings(dir) == original)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(StatusLineBridge.scriptName).path))
    }

    @Test func installWithoutExistingStatusLinePrintsLimitsAndIsReversible() throws {
        let original = "{\n  \"model\": \"opus\"\n}\n"
        let dir = try makeDir(settings: original)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bridge = StatusLineBridge(claudeDirectory: dir)
        try bridge.install()
        #expect(try runStatusLine(dir, input: payload).out == "5h 24% · 7d 41%\n")
        // API-key sessions carry no rate_limits: no output, no error text, exit 0.
        let none = try runStatusLine(dir, input: #"{"model":{}}"#)
        #expect(none.out.isEmpty && none.code == 0)
        try bridge.uninstall()
        let restored = try JSONSerialization.jsonObject(with: Data(try settings(dir).utf8)) as? [String: String]
        #expect(restored == ["model": "opus"])
    }

    @Test func missingSettingsFileIsCreated() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let bridge = StatusLineBridge(claudeDirectory: dir)
        try bridge.install()
        #expect(bridge.state == .installed)
    }

    @Test func invalidSettingsAreNeverTouched() throws {
        let broken = "{ // comment\n \"a\": 1 }"
        let dir = try makeDir(settings: broken)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bridge = StatusLineBridge(claudeDirectory: dir)
        #expect(bridge.state == .settingsUnreadable)
        #expect(throws: StatusLineBridge.BridgeError.settingsUnreadable) { try bridge.install() }
        #expect(try settings(dir) == broken)
    }

    @Test func missingClaudeFolderIsReported() {
        let bridge = StatusLineBridge(claudeDirectory: URL(fileURLWithPath: "/nonexistent/.claude"))
        #expect(bridge.state == .claudeCodeMissing)
        #expect(throws: StatusLineBridge.BridgeError.claudeCodeMissing) { try bridge.install() }
    }

    @Test func symlinkedSettingsStayALink() throws {
        let dir = try makeDir()
        let dotfiles = try makeDir(settings: "{\"a\": 1}")
        defer { [dir, dotfiles].forEach { try? FileManager.default.removeItem(at: $0) } }
        let link = dir.appendingPathComponent("settings.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dotfiles.appendingPathComponent("settings.json"))
        try StatusLineBridge(claudeDirectory: dir).install()
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
        #expect(try settings(dotfiles).contains(StatusLineBridge.scriptName))
    }

    @Test func userChangedCommandSurvivesUninstall() throws {
        let dir = try makeDir(settings: "{}")
        defer { try? FileManager.default.removeItem(at: dir) }
        let bridge = StatusLineBridge(claudeDirectory: dir)
        try bridge.install()
        let theirs = #"{"statusLine":{"type":"command","command":"echo new"}}"#
        try Data(theirs.utf8).write(to: dir.appendingPathComponent("settings.json"))
        try bridge.uninstall()
        #expect(try settings(dir) == theirs)
    }

    @Test func copiesAreReadableByTheUserOnlyAndRemovedOnUninstall() throws {
        let dir = try makeDir(settings: #"{"statusLine":{"type":"command","command":"echo secret"},"env":{"KEY":"x"}}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bridge = StatusLineBridge(claudeDirectory: dir)
        try bridge.install()
        for name in [StatusLineBridge.originalName, StatusLineBridge.backupName] {
            let attributes = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(name).path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
        }
        try bridge.uninstall()
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["settings.json"])
    }
}
