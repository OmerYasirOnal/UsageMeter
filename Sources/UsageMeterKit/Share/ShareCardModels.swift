import Foundation

/// Visual card themes available when publishing an anonymized UsageMeter share snapshot.
public enum ShareCardTheme: String, Codable, Sendable, CaseIterable, Identifiable {
    case dailyPulse = "daily_pulse"
    case weeklyFlex = "weekly_flex"
    case modelClash = "model_clash"
    case efficiencyScore = "efficiency_score"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dailyPulse: return "Daily Pulse"
        case .weeklyFlex: return "Weekly Flex"
        case .modelClash: return "Model Clash"
        case .efficiencyScore: return "Efficiency Score"
        }
    }

    public var subtitle: String {
        switch self {
        case .dailyPulse: return "Today's live limits & momentum"
        case .weeklyFlex: return "7-day volume, streak & sparkline"
        case .modelClash: return "Exact model version comparison"
        case .efficiencyScore: return "Cache hit rate & optimization grade"
        }
    }
}

/// Sanitized per-model aggregate included in a public share snapshot.
/// Never carries project names, file paths, or conversation text.
public struct SharedModelStat: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }

    public let name: String
    public let provider: String
    public let tokens: Int
    public let sharePercent: Int
    public let cacheHitPercent: Int

    public init(
        name: String,
        provider: String,
        tokens: Int,
        sharePercent: Int,
        cacheHitPercent: Int
    ) {
        self.name = name
        self.provider = provider
        self.tokens = tokens
        self.sharePercent = sharePercent
        self.cacheHitPercent = cacheHitPercent
    }
}

/// Privacy-safe public snapshot uploaded to Firestore when a user explicitly shares a card.
///
/// Privacy hard rule: contains only aggregate token counts, model display names,
/// percentages, provider utilization percentages, and a sanitized highlight summary.
/// It has no field capable of holding project names, file paths, or conversation text.
public struct ShareSnapshotPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let maxTopModels = 6
    public static let maxSparklinePoints = 14
    public static let maxInsightLength = 160
    public static let maxDisplayNameLength = 40

    public let schemaVersion: Int
    public let theme: ShareCardTheme
    public let displayName: String
    public let createdAt: String
    public let periodLabel: String
    public let totalTokens: Int
    public let todayTokens: Int
    public let cacheHitPercent: Int
    public let efficiencyScore: Int
    public let activeDays: Int
    public let sessions: Int
    public let providers: [String: Int]
    public let topModels: [SharedModelStat]
    public let insightHighlight: String
    public let dailySparkline: [Int]

    public init(
        schemaVersion: Int = ShareSnapshotPayload.currentSchemaVersion,
        theme: ShareCardTheme,
        displayName: String,
        createdAt: String,
        periodLabel: String,
        totalTokens: Int,
        todayTokens: Int,
        cacheHitPercent: Int,
        efficiencyScore: Int,
        activeDays: Int,
        sessions: Int,
        providers: [String: Int],
        topModels: [SharedModelStat],
        insightHighlight: String,
        dailySparkline: [Int]
    ) {
        self.schemaVersion = schemaVersion
        self.theme = theme
        self.displayName = displayName
        self.createdAt = createdAt
        self.periodLabel = periodLabel
        self.totalTokens = totalTokens
        self.todayTokens = todayTokens
        self.cacheHitPercent = cacheHitPercent
        self.efficiencyScore = efficiencyScore
        self.activeDays = activeDays
        self.sessions = sessions
        self.providers = providers
        self.topModels = topModels
        self.insightHighlight = insightHighlight
        self.dailySparkline = dailySparkline
    }
}

/// Pure transformer from an `EngineSnapshot` to a strictly sanitized `ShareSnapshotPayload`.
public enum ShareSnapshotBuilder {
    public static func build(
        from snapshot: EngineSnapshot,
        theme: ShareCardTheme,
        displayName: String = "Anonymous",
        now: Date = Date()
    ) -> ShareSnapshotPayload {
        let safeDisplayName = sanitizeDisplayName(displayName)

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]
        let createdAt = isoFormatter.string(from: now)

        let combinedTotal = snapshot.claudeCode.total + (snapshot.codexLocal?.total ?? .zero)
        let combinedToday = snapshot.claudeCode.today + (snapshot.codexLocal?.today ?? .zero)

        let totalTokens = max(0, combinedTotal.totalTokens)
        let todayTokens = max(0, combinedToday.totalTokens)
        let sessions = max(0, snapshot.claudeCode.sessionCount + (snapshot.codexLocal?.sessionCount ?? 0))
        let cacheHitPercent = computeCacheHitPercent(for: combinedTotal)

        let (activeDays, dailySparkline) = buildSparkline(from: snapshot)
        let providers = buildProviders(from: snapshot)
        let topModels = buildTopModels(from: snapshot, totalTokens: totalTokens)
        let efficiencyScore = computeEfficiencyScore(
            cacheHitPercent: cacheHitPercent,
            providers: providers,
            totalTokens: totalTokens
        )
        let insightHighlight = buildInsightHighlight(
            theme: theme,
            cacheHitPercent: cacheHitPercent,
            efficiencyScore: efficiencyScore,
            providers: providers,
            topModels: topModels,
            todayTokens: todayTokens,
            totalTokens: totalTokens,
            activeDays: activeDays
        )

        return ShareSnapshotPayload(
            schemaVersion: ShareSnapshotPayload.currentSchemaVersion,
            theme: theme,
            displayName: safeDisplayName,
            createdAt: createdAt,
            periodLabel: periodLabel(for: theme),
            totalTokens: totalTokens,
            todayTokens: todayTokens,
            cacheHitPercent: cacheHitPercent,
            efficiencyScore: efficiencyScore,
            activeDays: activeDays,
            sessions: sessions,
            providers: providers,
            topModels: topModels,
            insightHighlight: truncate(insightHighlight, maxLength: ShareSnapshotPayload.maxInsightLength),
            dailySparkline: dailySparkline
        )
    }

    // MARK: - Calculations

    private static func periodLabel(for theme: ShareCardTheme) -> String {
        switch theme {
        case .dailyPulse: return "Today"
        case .weeklyFlex: return "Last 7 Days"
        case .modelClash: return "All Time"
        case .efficiencyScore: return "Efficiency Snapshot"
        }
    }

    private static func computeCacheHitPercent(for usage: TokenUsage) -> Int {
        let input = max(0, usage.inputTokens)
        let cacheCreation = max(0, usage.cacheCreationTokens)
        let cacheRead = max(0, usage.cacheReadTokens)
        let denominator = input + cacheCreation + cacheRead
        guard denominator > 0 else { return 0 }
        return clampPercent(Int((Double(cacheRead) / Double(denominator) * 100.0).rounded()))
    }

    private static func buildSparkline(from snapshot: EngineSnapshot) -> (activeDays: Int, sparkline: [Int]) {
        var tokensByDay: [String: Int] = [:]
        for entry in snapshot.claudeCode.byDay {
            tokensByDay[entry.day, default: 0] += max(0, entry.usage.totalTokens)
        }
        if let codexDays = snapshot.codexLocal?.byDay {
            for entry in codexDays {
                tokensByDay[entry.day, default: 0] += max(0, entry.usage.totalTokens)
            }
        }
        let sorted = tokensByDay.sorted { $0.key < $1.key }
        let activeDays = sorted.reduce(0) { $0 + ($1.value > 0 ? 1 : 0) }
        let sparkline = sorted.suffix(ShareSnapshotPayload.maxSparklinePoints).map { max(0, $0.value) }
        return (activeDays, sparkline)
    }

    private static func buildProviders(from snapshot: EngineSnapshot) -> [String: Int] {
        var result: [String: Int] = [:]
        if let account = snapshot.account, account.hasAnyMetric {
            result[AIProvider.claude.rawValue] = clampPercent(Int(account.peakPercent.rounded()))
        }
        if let chatGPT = snapshot.chatGPT, chatGPT.hasAnyMetric {
            result[AIProvider.chatgpt.rawValue] = clampPercent(Int(chatGPT.peakPercent.rounded()))
        }
        if let antigravity = snapshot.antigravity, antigravity.hasAnyMetric {
            result[AIProvider.antigravity.rawValue] = clampPercent(Int(antigravity.peakPercent.rounded()))
        }
        return result
    }

    private static func buildTopModels(from snapshot: EngineSnapshot, totalTokens: Int) -> [SharedModelStat] {
        struct Bucket {
            let name: String
            let provider: String
            var usage: TokenUsage
        }

        var buckets: [String: Bucket] = [:]

        func merge(name rawName: String, fallbackID: String, provider: AIProvider, usage: TokenUsage) {
            let tokens = max(0, usage.totalTokens)
            guard tokens > 0 else { return }
            let safeName = sanitizeModelName(rawName, fallbackID: fallbackID)
            let key = "\(provider.rawValue):\(safeName.lowercased())"
            if var existing = buckets[key] {
                existing.usage += usage
                buckets[key] = existing
            } else {
                buckets[key] = Bucket(name: safeName, provider: provider.rawValue, usage: usage)
            }
        }

        // Deliberately ignore ExactModelUsage.topProjects to enforce strict privacy.
        let exactModels = snapshot.claudeCode.byExactModel + (snapshot.codexLocal?.byExactModel ?? [])
        for model in exactModels {
            merge(
                name: model.displayName,
                fallbackID: model.modelID,
                provider: model.provider,
                usage: model.usage
            )
        }

        // Fallback to family-level aggregates if exact model rows are absent.
        if snapshot.claudeCode.byExactModel.isEmpty {
            for model in snapshot.claudeCode.byModel {
                merge(
                    name: model.family.displayName,
                    fallbackID: model.family.rawValue,
                    provider: .claude,
                    usage: model.usage
                )
            }
        }

        let sorted = buckets.values.sorted { lhs, rhs in
            let lTokens = max(0, lhs.usage.totalTokens)
            let rTokens = max(0, rhs.usage.totalTokens)
            if lTokens != rTokens { return lTokens > rTokens }
            return lhs.name < rhs.name
        }

        let modelTotal = sorted.reduce(0) { $0 + max(0, $1.usage.totalTokens) }
        let shareDenominator = max(totalTokens, modelTotal)

        return sorted.prefix(ShareSnapshotPayload.maxTopModels).map { entry in
            let tokens = max(0, entry.usage.totalTokens)
            let sharePercent: Int
            if shareDenominator > 0 {
                sharePercent = clampPercent(Int((Double(tokens) / Double(shareDenominator) * 100.0).rounded()))
            } else {
                sharePercent = 0
            }
            return SharedModelStat(
                name: entry.name,
                provider: entry.provider,
                tokens: tokens,
                sharePercent: sharePercent,
                cacheHitPercent: computeCacheHitPercent(for: entry.usage)
            )
        }
    }

    private static func computeEfficiencyScore(
        cacheHitPercent: Int,
        providers: [String: Int],
        totalTokens: Int
    ) -> Int {
        guard totalTokens > 0 || !providers.isEmpty else { return 0 }

        // 70% weight on prompt cache hit rate.
        let cacheComponent = Double(clampPercent(cacheHitPercent)) * 0.70

        // 30% weight on balanced provider utilization and remaining headroom.
        let balanceComponent: Double
        if providers.isEmpty {
            // Neutral baseline for local-only users without connected live limits.
            balanceComponent = 15.0
        } else if providers.count == 1, let single = providers.values.first {
            let headroomRatio = 1.0 - Double(clampPercent(single)) / 100.0
            balanceComponent = 10.0 + 12.0 * headroomRatio
        } else {
            let values = providers.values.map { Double(clampPercent($0)) }
            let spread = (values.max() ?? 0) - (values.min() ?? 0)
            let balanceRatio = max(0.0, 1.0 - spread / 100.0)
            let averageUtilization = values.reduce(0.0, +) / Double(values.count)
            let headroomRatio = max(0.0, 1.0 - averageUtilization / 100.0)
            balanceComponent = 30.0 * (0.75 * balanceRatio + 0.25 * headroomRatio)
        }

        return clampPercent(Int((cacheComponent + balanceComponent).rounded()))
    }

    /// Generates a deterministic summary strictly from sanitized numeric metrics,
    /// provider labels, and sanitized model display names. Never reads project names
    /// or `OptimizationAdvisor` project-concentration strings.
    private static func buildInsightHighlight(
        theme: ShareCardTheme,
        cacheHitPercent: Int,
        efficiencyScore: Int,
        providers: [String: Int],
        topModels: [SharedModelStat],
        todayTokens: Int,
        totalTokens: Int,
        activeDays: Int
    ) -> String {
        switch theme {
        case .dailyPulse:
            if providers.count >= 2,
               let busiest = providers.max(by: { $0.value < $1.value }),
               let freest = providers.min(by: { $0.value < $1.value }),
               busiest.key != freest.key,
               busiest.value >= 75,
               freest.value <= 55 {
                let headroom = max(0, 100 - freest.value)
                return "\(providerDisplayName(busiest.key)) is at \(busiest.value)% while \(providerDisplayName(freest.key)) has \(headroom)% headroom."
            }
            if todayTokens > 0 {
                return "Logged \(compactTokens(todayTokens)) tokens today with \(cacheHitPercent)% cache efficiency."
            }
            if let top = providers.max(by: { $0.value < $1.value }) {
                return "\(providerDisplayName(top.key)) peak usage is at \(top.value)% with \(max(0, 100 - top.value))% headroom left."
            }
            return "Ready for today's session with UsageMeter."

        case .weeklyFlex:
            if totalTokens > 0 && activeDays > 0 {
                let dayWord = activeDays == 1 ? "day" : "days"
                return "\(activeDays) active \(dayWord) with \(compactTokens(totalTokens)) tokens and \(cacheHitPercent)% cache hit rate."
            }
            return "Start a session to build your weekly streak and volume sparkline."

        case .modelClash:
            if topModels.count >= 2 {
                let first = topModels[0]
                let second = topModels[1]
                return "\(first.name) leads at \(first.sharePercent)%, ahead of \(second.name) at \(second.sharePercent)%."
            }
            if let first = topModels.first {
                return "\(first.name) drives \(first.sharePercent)% of tracked token volume."
            }
            return "Track sessions across models to compare exact version share."

        case .efficiencyScore:
            if totalTokens > 0 || !providers.isEmpty {
                let grade = efficiencyGrade(for: efficiencyScore)
                return "Grade \(grade) (\(efficiencyScore)/100): \(cacheHitPercent)% prompt cache hit rate across active tools."
            }
            return "Record usage to unlock your cache and load-balance efficiency grade."
        }
    }

    // MARK: - Formatting & Sanitization

    private static func efficiencyGrade(for score: Int) -> String {
        switch score {
        case 85...100: return "A"
        case 70..<85: return "B"
        case 50..<70: return "C"
        default: return "D"
        }
    }

    private static func providerDisplayName(_ key: String) -> String {
        if let provider = AIProvider(rawValue: key) {
            return provider.displayName
        }
        return key.capitalized
    }

    private static func compactTokens(_ count: Int) -> String {
        let clamped = max(0, count)
        if clamped >= 1_000_000_000 {
            return String(format: "%.1fB", Double(clamped) / 1_000_000_000.0)
        }
        if clamped >= 1_000_000 {
            return String(format: "%.1fM", Double(clamped) / 1_000_000.0)
        }
        if clamped >= 1_000 {
            return String(format: "%.1fK", Double(clamped) / 1_000.0)
        }
        return "\(clamped)"
    }

    private static func sanitizeDisplayName(_ raw: String) -> String {
        let collapsed = collapseWhitespace(stripControlCharacters(raw))
        guard !collapsed.isEmpty else { return "Anonymous" }
        return truncate(collapsed, maxLength: ShareSnapshotPayload.maxDisplayNameLength)
    }

    private static func sanitizeModelName(_ raw: String, fallbackID: String) -> String {
        let cleaned = collapseWhitespace(stripControlCharacters(raw))
        let candidate = cleaned.isEmpty ? ModelDisplayName.format(fallbackID) : cleaned
        guard !looksLikePath(candidate) else { return "Other" }
        return truncate(candidate, maxLength: 60)
    }

    private static func looksLikePath(_ value: String) -> Bool {
        if value.hasPrefix("/") || value.hasPrefix("~/") || value.contains("\\") {
            return true
        }
        let lower = value.lowercased()
        let pathMarkers = ["/users/", "/home/", "/var/", "/private/", "/library/", "c:/"]
        if pathMarkers.contains(where: { lower.contains($0) }) {
            return true
        }
        // Reject raw path-like strings with multiple slashes.
        return value.filter({ $0 == "/" }).count >= 2
    }

    private static func stripControlCharacters(_ value: String) -> String {
        String(value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
    }

    private static func collapseWhitespace(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func truncate(_ value: String, maxLength: Int) -> String {
        guard maxLength > 0, value.count > maxLength else { return value }
        return String(value.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    private static func clampPercent(_ value: Int) -> Int {
        min(100, max(0, value))
    }
}
