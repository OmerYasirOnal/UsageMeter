import Foundation

/// ChatGPT limits from the rate-limit snapshot Codex writes into its own session
/// logs. Reads only `rate_limits` numbers and the event timestamp, which is kept
/// as `fetchedAt` so old readings show their real age.
public enum CodexRateLimitReader {
    private static let tailBytes = 256 * 1024
    private static let filesToInspect = 5

    public static func latest(in codexDirectory: URL) -> ProviderUsage? {
        CodexUsageTracker.sessionRoots(for: codexDirectory)
            .flatMap(CodexUsageTracker.files(under:))
            .filter { $0.url.pathExtension == "jsonl" }
            .sorted { $0.modifiedAt > $1.modifiedAt }
            .prefix(filesToInspect)
            .compactMap { latest(inFile: $0.url, size: $0.size) }
            .max { ($0.fetchedAt ?? .distantPast) < ($1.fetchedAt ?? .distantPast) }
    }

    static func latest(inFile url: URL, size: Int) -> ProviderUsage? {
        var main: ProviderUsage?
        // Limits specific to one model carry their own `limit_id`.
        var extras: [String: ProviderUsage] = [:]
        let timestamps = TimestampParser()
        _ = JSONLines.scan(url, fromByteOffset: max(0, size - tailBytes),
                           containingAny: ["\"rate_limits\""]) { line, _, _ in
            guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let limits = (object["payload"] as? [String: Any])?["rate_limits"] as? [String: Any],
                  let measuredAt = timestamps.date(from: object["timestamp"] as? String),
                  let data = try? JSONSerialization.data(withJSONObject: limits),
                  var usage = ChatGPTUsageDecoder.decode(data, now: measuredAt) else { return }
            let id = limits["limit_id"] as? String ?? "codex"
            if id == "codex" {
                main = usage
            } else {
                let name = limits["limit_name"] as? String ?? id
                usage.metrics = usage.metrics.map {
                    ProviderLimitMetric(id: "\($0.id)-\(id)", label: "\(name) \($0.label)", metric: $0.metric)
                }
                extras[id] = usage
            }
        }
        guard var result = main else { return nil }
        result.metrics += extras.sorted { $0.key < $1.key }.flatMap(\.value.metrics)
        return result
    }
}

/// ChatGPT limits: an optional live source (direct-download build, only after
/// the user turns it on), otherwise the local Codex snapshot.
public struct CodexUsageClient: ProviderUsageClient {
    public let provider: AIProvider = .chatgpt
    private let codexDirectory: @Sendable () -> URL?
    private let live: @Sendable () async -> ProviderUsage?

    public init(codexDirectory: @escaping @Sendable () -> URL?,
                live: @escaping @Sendable () async -> ProviderUsage? = { nil }) {
        self.codexDirectory = codexDirectory
        self.live = live
    }

    public var isAvailable: Bool {
        get async { codexDirectory().map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    }

    public func currentUsage() async throws -> ProviderUsage? {
        if let usage = await live(), usage.hasAnyMetric { return usage }
        return codexDirectory().flatMap(CodexRateLimitReader.latest(in:))
    }
}
