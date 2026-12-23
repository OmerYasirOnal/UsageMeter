#if !APPSTORE
import Foundation
import UsageMeterKit

/// Optional live ChatGPT limits, off by default (Settings › Accounts).
///
/// ⚠️ Uses the sign-in token Codex keeps in `~/.codex/auth.json` to ask
/// chatgpt.com for the account's usage percentages. The endpoint is unofficial,
/// so this runs only after the user turned it on, talks to that one host, and
/// falls back to the local Codex snapshot whenever anything is off. The token is
/// read per request and never stored or logged.
struct LiveChatGPTLimits: Sendable {
    static let defaultsKey = "settings.liveChatGPTLimits"
    private static let endpoint = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    private static let maxResponseBytes = 1_000_000

    let codexDirectory: @Sendable () -> URL?

    func fetch() async -> ProviderUsage? {
        guard UserDefaults.standard.bool(forKey: Self.defaultsKey),
              let file = codexDirectory()?.appendingPathComponent("auth.json"),
              let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = root["tokens"] as? [String: Any],
              let accessToken = tokens["access_token"] as? String, !accessToken.isEmpty else { return nil }

        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("UsageMeter/\(AppModel.currentVersion ?? "dev")", forHTTPHeaderField: "User-Agent")
        if let account = tokens["account_id"] as? String, !account.isEmpty {
            request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id")
        }

        // Ephemeral: no cookies or responses are kept.
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (body, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              body.count <= Self.maxResponseBytes else { return nil }
        return ChatGPTUsageDecoder.decode(body)
    }
}

/// The token must never follow a redirect to another address.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
#endif
