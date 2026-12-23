#if !APPSTORE
import AppKit
import Foundation
import UsageMeterKit

/// Errors returned when launching a provider's default-browser OAuth flow.
enum BrowserAuthError: Error, LocalizedError, Sendable, Equatable {
    case cliNotInstalled(AIProvider)
    case timedOut(AIProvider)
    case failed(AIProvider, String)

    var errorDescription: String? {
        switch self {
        case .cliNotInstalled(let provider):
            switch provider {
            case .claude:
                return "Claude Code CLI not found. Opened claude.ai in your browser; install Claude Code to sync limits automatically."
            case .chatgpt:
                return "Codex CLI not found. Opened chatgpt.com in your browser; install Codex CLI to sync limits automatically."
            case .antigravity:
                return "AGY CLI not found. Opened antigravity.google in your browser; install `agy` to sync limits automatically."
            }
        case .timedOut(let provider):
            return "\(provider.displayName) browser sign-in timed out. Try again and finish signing in in your browser."
        case .failed(let provider, let message):
            return message.isEmpty
                ? "\(provider.displayName) sign-in did not complete."
                : "\(provider.displayName) sign-in failed: \(message)"
        }
    }
}

/// Launches official default-browser OAuth login flows via local provider CLIs
/// (`claude auth login`, `codex login`, `agy login`). Zero embedded WebViews and
/// zero cookie scraping — uses the user's already-authenticated system browser.
enum BrowserAuthLauncher {
    static func binaryPath(for provider: AIProvider, fileManager: FileManager = .default) -> String? {
        let home = fileManager.homeDirectoryForCurrentUser.path
        switch provider {
        case .claude:
            return firstExecutable(
                candidates: [
                    "\(home)/.local/bin/claude",
                    "/opt/homebrew/bin/claude",
                    "/usr/local/bin/claude"
                ],
                binaryName: "claude",
                fileManager: fileManager
            )
        case .chatgpt:
            return firstExecutable(
                candidates: [
                    "/opt/homebrew/bin/codex",
                    "\(home)/.local/bin/codex",
                    "/usr/local/bin/codex"
                ],
                binaryName: "codex",
                fileManager: fileManager
            )
        case .antigravity:
            return AntigravityCLIRunner.resolveBinaryPath(fileManager: fileManager)
        }
    }

    static func isCLIInstalled(for provider: AIProvider, fileManager: FileManager = .default) -> Bool {
        binaryPath(for: provider, fileManager: fileManager) != nil
    }

    static func signIn(provider: AIProvider) async -> Result<Void, BrowserAuthError> {
        guard let binary = binaryPath(for: provider) else {
            _ = await MainActor.run {
                NSWorkspace.shared.open(fallbackURL(for: provider))
            }
            return .failure(.cliNotInstalled(provider))
        }

        let arguments: [String]
        switch provider {
        case .claude:      arguments = ["auth", "login"]
        case .chatgpt:     arguments = ["login"]
        case .antigravity: arguments = ["login"]
        }

        let outcome = await runProcess(binary: binary, arguments: arguments, timeout: 180)
        switch outcome {
        case .exited(0, _):
            return .success(())
        case .timedOut:
            return .failure(.timedOut(provider))
        case .exited(let code, let stderr):
            let trimmed = stderr
                .split(separator: "\n")
                .last
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            let detail = trimmed.isEmpty ? "exit code \(code)" : String(trimmed.prefix(160))
            return .failure(.failed(provider, detail))
        case .launchFailed(let message):
            return .failure(.failed(provider, message))
        }
    }

    static func signOut(provider: AIProvider) async {
        guard let binary = binaryPath(for: provider) else { return }
        let arguments: [String]
        switch provider {
        case .claude:      arguments = ["auth", "logout"]
        case .chatgpt:     arguments = ["logout"]
        case .antigravity: arguments = ["logout"]
        }
        _ = await runProcess(binary: binary, arguments: arguments, timeout: 15)
    }

    // MARK: - Private helpers

    private static func fallbackURL(for provider: AIProvider) -> URL {
        switch provider {
        case .claude:      return URL(string: "https://claude.ai/settings/usage")!
        case .chatgpt:     return URL(string: "https://chatgpt.com")!
        case .antigravity: return URL(string: "https://antigravity.google")!
        }
    }

    private static func firstExecutable(
        candidates: [String],
        binaryName: String,
        fileManager: FileManager
    ) -> String? {
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return path
        }
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":") {
                let candidate = "\(dir)/\(binaryName)"
                if fileManager.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    private enum ProcessOutcome: Sendable {
        case exited(Int32, String)
        case timedOut
        case launchFailed(String)
    }

    private static func runProcess(binary: String, arguments: [String], timeout: TimeInterval) async -> ProcessOutcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: binary)
                process.arguments = arguments

                var env = ProcessInfo.processInfo.environment
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                let extra = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin"
                env["PATH"] = env["PATH"].map { "\(extra):\($0)" } ?? "\(extra):/usr/bin:/bin"
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice

                let done = DispatchSemaphore(value: 0)
                process.terminationHandler = { _ in done.signal() }

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: .launchFailed(error.localizedDescription))
                    return
                }

                let waitResult = done.wait(timeout: .now() + timeout)
                if waitResult == .timedOut {
                    process.terminate()
                    continuation.resume(returning: .timedOut)
                    return
                }

                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8) ?? ""
                continuation.resume(returning: .exited(process.terminationStatus, errText))
            }
        }
    }
}
#endif
