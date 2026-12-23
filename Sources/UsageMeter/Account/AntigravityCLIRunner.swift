#if !APPSTORE
import Foundation
import UsageMeterKit

/// Executes the local `agy usage --json` CLI off the main thread with a bounded
/// timeout. Compiled out of the sandboxed Mac App Store build.
struct AntigravityCLIRunner: AntigravityCommandRunning {
    private let timeoutSeconds: TimeInterval

    init(timeoutSeconds: TimeInterval = 12) {
        self.timeoutSeconds = timeoutSeconds
    }

    var isInstalled: Bool {
        get async { Self.resolveBinaryPath() != nil }
    }

    func runUsageJSON() async throws -> Data? {
        guard let binary = Self.resolveBinaryPath() else { return nil }
        let timeout = timeoutSeconds
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let data = Self.execute(binary: binary, timeout: timeout)
                continuation.resume(returning: data)
            }
        }
    }

    /// Locate `agy` in standard install locations without relying on an
    /// interactive login shell PATH (GUI apps inherit a minimal PATH).
    static func resolveBinaryPath(fileManager: FileManager = .default) -> String? {
        let home = fileManager.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "/usr/bin/agy"
        ]
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return path
        }
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":") {
                let candidate = "\(dir)/agy"
                if fileManager.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func execute(binary: String, timeout: TimeInterval) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["usage", "--json"]
        // Ensure ~/.local/bin and Homebrew are on PATH for any child helpers.
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin"
        env["PATH"] = env["PATH"].map { "\(extra):\($0)" } ?? "\(extra):/usr/bin:/bin"
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }

        do {
            try process.run()
        } catch {
            return nil
        }

        let waitResult = done.wait(timeout: .now() + timeout)
        if waitResult == .timedOut {
            process.terminate()
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        return data.isEmpty ? nil : data
    }
}
#endif
