#if !APPSTORE
import Foundation
import Security
import UsageMeterKit

/// Reads Claude Code's OAuth access token from the macOS Login Keychain
/// (`Claude Code-credentials`). Kept strictly in memory for the usage request.
struct ClaudeKeychainTokenProvider: ClaudeOAuthTokenProviding {
    private static let serviceName = "Claude Code-credentials"

    func accessToken() async -> String? {
        Self.readTokenSync()
    }

    static func hasCredentials() -> Bool {
        readTokenSync() != nil
    }

    private static func readTokenSync() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String,
              !token.isEmpty else {
            return nil
        }
        return token
    }
}

/// Reads Codex CLI's local OAuth credentials (`~/.codex/auth.json`) for live
/// `chatgpt.com/backend-api/wham/usage` queries, with an offline fallback to the
/// latest `rate_limits` event in `~/.codex/sessions`.
///
/// Privacy hard rule: never reads prompts or assistant text — only `rate_limits`
/// numbers and reset timestamps.
struct CodexLocalAuthProvider: CodexAuthProviding {
    private let codexDir: URL

    init(codexDir: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)) {
        self.codexDir = codexDir
    }

    static func hasLocalAuth(codexDir: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)) -> Bool {
        FileManager.default.fileExists(atPath: codexDir.appendingPathComponent("auth.json").path)
    }

    func credentials() async -> CodexAuthCredentials? {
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
    }

    func fallbackSessionUsage() async -> ProviderUsage? {
        Self.scanFallbackSessionUsage(codexDir: codexDir)
    }

    private static func scanFallbackSessionUsage(codexDir: URL) -> ProviderUsage? {
        let sessionsDir = codexDir.appendingPathComponent("sessions", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: sessionsDir,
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
#endif
