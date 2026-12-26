#if !APPSTORE
import Foundation
import os
import UsageMeterKit

/// Finds the providers' command-line tools. GUI apps inherit a minimal PATH, so
/// the usual install locations (native installer, Homebrew, npm, bun, version
/// managers) are checked directly instead of launching a login shell.
enum CommandLineTool {
    static func locate(_ name: String) -> URL? {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser.path
        var directories = [
            "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local",
            "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.npm-global/bin", "\(home)/.asdf/shims",
            "\(home)/.local/share/mise/shims", "\(home)/Library/pnpm"
        ]
        let nvm = "\(home)/.nvm/versions/node"
        let nodeVersions = (try? fileManager.contentsOfDirectory(atPath: nvm)) ?? []
        directories += nodeVersions
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { "\(nvm)/\($0)/bin" }
        directories += (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return directories.lazy
            .map { "\($0)/\(name)" }
            .first(where: fileManager.isExecutableFile(atPath:))
            .map { URL(fileURLWithPath: $0) }
    }

    struct Conversation: Sendable {
        var lines: [String]
        var until: String
    }

    enum Outcome: Sendable {
        case exited(status: Int32, output: Data, errorOutput: Data)
        case timedOut
        case launchFailed(String)
    }

    /// Runs a tool to completion. Output is drained while it runs: a child that
    /// writes more than the 64 KB pipe buffer would otherwise block forever.
    ///
    /// With `conversation`, those lines are written to the tool's input, which stays
    /// open until a line of output contains `until`; the tool is then stopped.
    static func run(_ binary: URL, _ arguments: [String], timeout: TimeInterval,
                    conversation: Conversation? = nil, environment: [String: String] = [:]) async -> Outcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runBlocking(binary, arguments, timeout: timeout,
                                                           conversation: conversation, extra: environment))
            }
        }
    }

    private static func runBlocking(_ binary: URL, _ arguments: [String], timeout: TimeInterval,
                                    conversation: Conversation?, extra: [String: String]) -> Outcome {
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        // Never the user's folders: a tool may treat its working folder as a project.
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let input = Pipe()
        process.standardInput = conversation == nil ? FileHandle.nullDevice : input
        // Script-based CLIs need their interpreter (node, bun), which sits next to them.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = [binary.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin",
                               environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"].joined(separator: ":")
        environment.merge(extra) { $1 }
        process.environment = environment

        let output = PipeCollector(), errorOutput = PipeCollector()
        process.standardOutput = output.pipe
        process.standardError = errorOutput.pipe
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        // Rate limits take a few KB. A tool that prints endlessly is stopped.
        for collector in [output, errorOutput] { collector.onOverflow { process.terminate() } }

        do { try process.run() } catch {
            output.stop(); errorOutput.stop()
            return .launchFailed(error.localizedDescription)
        }
        if let conversation {
            _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? input.fileHandleForWriting.write(contentsOf: Data((conversation.lines.joined(separator: "\n") + "\n").utf8))
            let deadline = Date().addingTimeInterval(timeout)
            var answer: Data?
            while answer == nil, process.isRunning, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
                answer = output.line(containing: conversation.until)
            }
            try? input.fileHandleForWriting.close()
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            output.stop(); errorOutput.stop()
            return answer.map { .exited(status: 0, output: $0, errorOutput: Data()) } ?? .timedOut
        }
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            output.stop(); errorOutput.stop()
            return .timedOut
        }
        if output.overflowed || errorOutput.overflowed {
            output.stop(); errorOutput.stop()
            return .launchFailed("It printed far more than expected.")
        }
        return .exited(status: process.terminationStatus, output: output.finish(), errorOutput: errorOutput.finish())
    }
}

/// Collects a child's output as it arrives.
private final class PipeCollector: Sendable {
    let pipe = Pipe()
    private static let limit = 8 << 20
    private let buffer = OSAllocatedUnfairLock(initialState: Data())
    private let overflow = OSAllocatedUnfairLock<(happened: Bool, handler: (@Sendable () -> Void)?)>(initialState: (false, nil))
    private let ended = DispatchSemaphore(value: 0)

    init() {
        pipe.fileHandleForReading.readabilityHandler = { [buffer, overflow, ended] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                ended.signal()
                return
            }
            let isFull = buffer.withLock { data in
                if data.count < Self.limit { data.append(chunk) }
                return data.count >= Self.limit
            }
            // Keep draining, so the tool can't block on a full pipe while it stops.
            guard isFull else { return }
            let handler = overflow.withLock { state in
                defer { state = (true, nil) }
                return state.handler
            }
            handler?()
        }
    }

    var overflowed: Bool { overflow.withLock { $0.happened } }

    func onOverflow(_ handler: @escaping @Sendable () -> Void) {
        overflow.withLock { $0.handler = handler }
    }

    /// Everything written so far. Waits briefly for end-of-file; a helper the
    /// tool left behind may keep the pipe open, so never indefinitely.
    func finish() -> Data {
        _ = ended.wait(timeout: .now() + 1)
        stop()
        return buffer.withLock { $0 }
    }

    /// The first complete line containing `text`, if it has arrived.
    func line(containing text: String) -> Data? {
        let lines = buffer.withLock { $0 }.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        return lines.dropLast().first { $0.range(of: Data(text.utf8)) != nil }.map { Data($0) }
    }

    func stop() { pipe.fileHandleForReading.readabilityHandler = nil }
}

/// `agy usage --json`.
struct AntigravityCLIRunner: AntigravityCommandRunning {
    var isInstalled: Bool {
        get async { CommandLineTool.locate("agy") != nil }
    }

    func runUsageJSON() async throws -> Data? {
        guard let binary = CommandLineTool.locate("agy"),
              case .exited(0, let output, _) = await CommandLineTool.run(binary, ["usage", "--json"], timeout: 15),
              !output.isEmpty else { return nil }
        return output
    }
}

/// Starts a provider's own browser sign-in through its command-line tool
/// (`claude auth login`, `codex login`, `agy login`). UsageMeter never sees the credentials.
enum BrowserSignIn {
    /// Returns nil on success, otherwise a message for the user.
    static func run(_ provider: AIProvider) async -> String? {
        guard let name = provider.commandLineTool, let binary = CommandLineTool.locate(name) else {
            return "\(provider.displayName)'s command-line tool wasn't found on this Mac."
        }
        switch await CommandLineTool.run(binary, provider == .claude ? ["auth", "login"] : ["login"], timeout: 180) {
        case .exited(0, _, _):
            return nil
        case .timedOut:
            return "\(provider.displayName) sign-in timed out. Try again and finish it in your browser."
        case .launchFailed(let reason):
            return "Couldn't start \(provider.displayName) sign-in: \(reason)"
        case .exited(let status, _, let errorOutput):
            let lastLine = String(decoding: errorOutput, as: UTF8.self)
                .split(whereSeparator: \.isNewline).last.map(String.init) ?? "exit code \(status)"
            return "\(provider.displayName) sign-in didn't complete: \(lastLine.prefix(160))"
        }
    }
}

extension AIProvider {
    /// The tool that can sign the user in, if this provider uses one.
    var commandLineTool: String? {
        switch self {
        case .claude: return "claude"
        case .chatgpt: return "codex"
        case .antigravity: return "agy"
        }
    }
}
#endif
