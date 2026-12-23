import Foundation
import UsageMeterKit

/// Reads Codex CLI's local session logs (`rate_limits` events) — and in the
/// non-App-Store build optionally its plain-file OAuth token (`~/.codex/auth.json`)
/// for live `wham/usage` queries.
///
/// Zero macOS Keychain access anywhere. Privacy hard rule: never reads prompts
/// or assistant text — only `rate_limits` numbers and reset timestamps.
struct CodexLocalAuthProvider: CodexAuthProviding {
    private let directoryProvider: @Sendable () -> URL?
    private let allowNetworkCredentials: Bool

    init(
        directoryProvider: @escaping @Sendable () -> URL?,
        allowNetworkCredentials: Bool
    ) {
        self.directoryProvider = directoryProvider
        self.allowNetworkCredentials = allowNetworkCredentials
    }

    static func hasLocalAuth(in codexDir: URL?) -> Bool {
        #if APPSTORE
        return false
        #else
        guard let codexDir else { return false }
        return FileManager.default.fileExists(atPath: codexDir.appendingPathComponent("auth.json").path)
        #endif
    }

    func credentials() async -> CodexAuthCredentials? {
        #if APPSTORE
        return nil
        #else
        guard allowNetworkCredentials,
              let codexDir = directoryProvider() else {
            return nil
        }
        let authURL = codexDir.appendingPathComponent("auth.json", isDirectory: false)
        guard let data = try? Data(contentsOf: authURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = root["tokens"] as? [String: Any],
              let accessToken = tokens["access_token"] as? String,
              !accessToken.isEmpty else {
            return nil
        }
        let accountID = tokens["account_id"] as? String
        return CodexAuthCredentials(accessToken: accessToken, accountID: accountID)
        #endif
    }

    func fallbackSessionUsage() async -> ProviderUsage? {
        guard let codexDir = directoryProvider() else { return nil }
        return Self.scanFallbackSessionUsage(codexDir: codexDir)
    }

    private static func scanFallbackSessionUsage(codexDir: URL) -> ProviderUsage? {
        let base = codexDir.lastPathComponent == "sessions"
            ? codexDir
            : codexDir.appendingPathComponent("sessions", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var candidates: [(url: URL, mtime: Date)] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            candidates.append((fileURL, values?.contentModificationDate ?? .distantPast))
        }

        // Inspect only the 5 most recently modified session files for speed.
        for candidate in candidates.sorted(by: { $0.mtime > $1.mtime }).prefix(5) {
            if let usage = latestRateLimits(in: candidate.url) {
                return usage
            }
        }
        return nil
    }

    private static func latestRateLimits(in fileURL: URL) -> ProviderUsage? {
        // Read only the trailing 128 KB so multi-MB session files never spike RAM.
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        let tailBytes: UInt64 = 128 * 1024
        if fileSize > tailBytes {
            try? handle.seek(toOffset: fileSize - tailBytes)
        } else {
            try? handle.seek(toOffset: 0)
        }
        guard let data = try? handle.readToEnd(),
              let content = String(data: data, encoding: .utf8) else { return nil }
        var lastUsage: ProviderUsage?
        for line in content.split(separator: "\n") {
            guard line.contains("\"rate_limits\"") else { continue }
            guard let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  let rateLimits = payload["rate_limits"] as? [String: Any],
                  let rlData = try? JSONSerialization.data(withJSONObject: rateLimits),
                  let decoded = ChatGPTUsageDecoder.decode(rlData) else {
                continue
            }
            lastUsage = decoded
        }
        return lastUsage
    }
}
