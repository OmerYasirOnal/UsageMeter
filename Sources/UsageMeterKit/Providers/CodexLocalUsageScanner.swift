import Foundation

/// Scans local Codex CLI session logs (`~/.codex/sessions/**/*.jsonl`) to build
/// per-day and per-exact-model token analytics for ChatGPT.
///
/// Privacy hard rule: reads ONLY `turn_context.model`, `timestamp`, and numeric
/// `event_msg` (`token_count.info.last_token_usage` / `total_token_usage`) fields.
/// Never reads prompts, tool arguments, or message content.
public enum CodexLocalUsageScanner {
    public static func scan(
        codexDir: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true),
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> ProviderLocalStats? {
        let sessionsDir = codexDir.appendingPathComponent("sessions", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: sessionsDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let todayKey = dayFormatter.string(from: now)

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        var total = TokenUsage.zero
        var today = TokenUsage.zero
        var byDay: [String: TokenUsage] = [:]
        var byModelUsage: [String: TokenUsage] = [:]
        var byModelCount: [String: Int] = [:]
        var sessionCount = 0
        var recordCount = 0

        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            let isFile = (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            guard isFile else { continue }
            sessionCount += 1

            autoreleasepool {
                guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else { return }
                let text = String(decoding: data, as: UTF8.self)
                var currentModel = "codex"
                var lastSeenTotalTokens = -1

                text.enumerateLines { line, _ in
                    guard line.contains("\"turn_context\"") || line.contains("\"token_count\"") else { return }
                    guard let lineData = line.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                          let type = obj["type"] as? String,
                          let payload = obj["payload"] as? [String: Any] else { return }

                    if type == "turn_context", let model = payload["model"] as? String, !model.isEmpty {
                        currentModel = model
                        return
                    }

                    guard type == "event_msg",
                          payload["type"] as? String == "token_count",
                          let info = payload["info"] as? [String: Any] else { return }

                    // Deduplicate repeated status snapshots that carry the exact same cumulative total.
                    if let cum = info["total_token_usage"] as? [String: Any],
                       let cumTotal = intVal(cum["total_tokens"]) {
                        if cumTotal == lastSeenTotalTokens { return }
                        lastSeenTotalTokens = cumTotal
                    }

                    guard let lastUsage = info["last_token_usage"] as? [String: Any] else { return }
                    let cachedRead = intVal(lastUsage["cached_input_tokens"]) ?? 0
                    let cacheWrite = intVal(lastUsage["cache_write_input_tokens"]) ?? 0
                    let rawInput = intVal(lastUsage["input_tokens"]) ?? 0
                    // In OpenAI usage payloads, `input_tokens` includes `cached_input_tokens`.
                    let freshInput = max(0, rawInput - cachedRead)
                    let output = intVal(lastUsage["output_tokens"]) ?? 0

                    let usage = TokenUsage(
                        inputTokens: freshInput,
                        cacheCreationTokens: cacheWrite,
                        cacheCreation1hTokens: 0,
                        cacheReadTokens: cachedRead,
                        outputTokens: output
                    )
                    guard usage.totalTokens > 0 else { return }

                    recordCount += 1
                    total += usage

                    let normModel = ModelDisplayName.normalizeID(currentModel)
                    byModelUsage[normModel, default: .zero] += usage
                    byModelCount[normModel, default: 0] += 1

                    if let ts = obj["timestamp"] as? String,
                       let date = isoFrac.date(from: ts) ?? isoPlain.date(from: ts) {
                        let day = dayFormatter.string(from: date)
                        byDay[day, default: .zero] += usage
                        if day == todayKey { today += usage }
                    }
                }
            }
        }

        guard sessionCount > 0 || recordCount > 0 else { return nil }

        let dailyUsages = byDay
            .map { DailyUsage(day: $0.key, usage: $0.value, estimatedCost: nil) }
            .sorted { $0.day < $1.day }

        let exactModels = byModelUsage
            .map { (modelID, usage) in
                ExactModelUsage(
                    provider: .chatgpt,
                    modelID: modelID,
                    displayName: ModelDisplayName.format(modelID),
                    usage: usage,
                    recordCount: byModelCount[modelID] ?? 0
                )
            }
            .sorted { $0.usage.totalTokens > $1.usage.totalTokens }

        return ProviderLocalStats(
            provider: .chatgpt,
            total: total,
            today: today,
            byDay: dailyUsages,
            byExactModel: exactModels,
            sessionCount: sessionCount,
            recordCount: recordCount
        )
    }

    private static func intVal(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }
}
