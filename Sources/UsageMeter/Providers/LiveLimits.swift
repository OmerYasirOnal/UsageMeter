#if !APPSTORE
import Foundation
import UsageMeterKit

/// Claude limits from Claude Code itself (see `ClaudeUsageReport`). Claude Code does
/// the request with its own sign-in; UsageMeter only sees percentages and reset times.
/// Works whichever way the user runs Claude Code (terminal, desktop app, editor).
actor ClaudeCLILimits {
    private var checked: (binary: URL, modified: Date?, supported: Bool)?

    func fetch() async -> AccountUsage? {
        guard let binary = CommandLineTool.locate("claude"), await isSupported(binary) else { return nil }
        // No settings, tools, MCP servers or saved session, no update check, no telemetry.
        // Not CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: with it Claude Code (2.1.358) never
        // asks for the limits and answers with the copy it saved last, or with nothing.
        let outcome = await CommandLineTool.run(binary, [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--no-session-persistence", "--setting-sources", "", "--strict-mcp-config", "--tools", ""
        ], timeout: 30, conversation: .init(lines: [ClaudeUsageReport.request], until: ClaudeUsageReport.answerMarker),
        environment: ["DISABLE_TELEMETRY": "1", "DISABLE_ERROR_REPORTING": "1", "DISABLE_AUTOUPDATER": "1"])
        guard case .exited(_, let answer, _) = outcome else { return nil }
        return ClaudeUsageReport.decode(answer)
    }

    /// Checked again only when the tool was updated.
    private func isSupported(_ binary: URL) async -> Bool {
        let file = binary.resolvingSymlinksInPath()
        let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        if let checked, checked.binary == file, checked.modified == modified { return checked.supported }
        guard case .exited(0, let output, _) = await CommandLineTool.run(binary, ["--version"], timeout: 15) else { return false }
        let supported = ClaudeUsageReport.isSupported(version: String(decoding: output, as: UTF8.self))
        checked = (file, modified, supported)
        return supported
    }

    static func isSignedIn() async -> Bool {
        guard let binary = CommandLineTool.locate("claude"),
              case .exited(_, let output, _) = await CommandLineTool.run(binary, ["auth", "status"], timeout: 15),
              let status = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any] else { return false }
        return status["loggedIn"] as? Bool ?? false
    }
}

/// ChatGPT limits from Codex's own app server, which asks OpenAI with Codex's
/// sign-in. UsageMeter never reads the token.
enum CodexAppServer {
    static func fetchLimits() async -> ProviderUsage? {
        guard let binary = CommandLineTool.locate("codex") else { return nil }
        let version = AppModel.currentVersion ?? "dev"
        let outcome = await CommandLineTool.run(binary, ["app-server"], timeout: 20, conversation: .init(lines: [
            #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"usagemeter","title":"UsageMeter","version":"\#(version)"}}}"#,
            #"{"method":"initialized"}"#,
            #"{"id":2,"method":"account/rateLimits/read"}"#
        ], until: #""id":2"#))
        guard case .exited(0, let output, _) = outcome else { return nil }
        return ChatGPTUsageDecoder.decodeAppServerReply(output)
    }
}
#endif
