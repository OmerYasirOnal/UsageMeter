import Foundation

/// Turns a flat list of parsed `UsageRecord`s into the `ClaudeCodeStats` the UI
/// consumes. Performs the global de-duplication (Section 4.3 rule 3) and the
/// (model, day, project) accumulation (rule 4).
///
/// `@unchecked Sendable`: holds a configured `DateFormatter`, which Apple
/// documents as thread-safe for formatting on macOS 10.9+. It is only ever read.
public struct DailyAggregator: @unchecked Sendable {
    private let calendar: Calendar
    private let dayFormatter: DateFormatter

    /// - Parameters:
    ///   - calendar: calendar used for "today" and per-day grouping. Defaults to
    ///     the current calendar (local time), which matches what a user means by
    ///     "today". Tests pin this for determinism.
    public init(calendar: Calendar = .autoupdatingCurrent) {
        self.calendar = calendar
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        self.dayFormatter = formatter
    }

    /// Aggregate de-duplicated records into stats.
    /// - Parameters:
    ///   - records: parsed records across all files (may contain cross-file dupes).
    ///   - now: reference "now" for the today bucket and the active block.
    ///   - totalSessions: optional total session-file count.
    public func aggregate(
        records: [UsageRecord],
        now: Date,
        totalSessions: Int = 0
    ) -> ClaudeCodeStats {
        aggregate(unique: records.uniqued(), now: now, totalSessions: totalSessions)
    }

    /// For records that are known to hold each response once.
    func aggregate(
        unique: some Collection<UsageRecord>,
        now: Date,
        totalSessions: Int
    ) -> ClaudeCodeStats {

        let todayString = dayFormatter.string(from: now)

        var total = TokenUsage.zero
        var today = TokenUsage.zero
        // By the logged name first: working out the family for every record is slow.
        var byName: [String: TokenUsage] = [:]
        var byDay: [String: TokenUsage] = [:]
        var byDayFolder = DayFolderAccumulator()
        var recent = RecentSpend()
        let recentStart = now.addingTimeInterval(-RecentSpend.reach)

        var currentDay: Range<Date>?
        var day = ""
        for record in unique {
            total += record.usage
            byName[record.model, default: .zero] += record.usage

            // Records come in runs of the same day, and formatting a date is slow.
            if !(currentDay?.contains(record.timestamp) ?? false) {
                currentDay = calendar.dateInterval(of: .day, for: record.timestamp).map { $0.start..<$0.end }
                day = dayFormatter.string(from: record.timestamp)
            }
            byDay[day, default: .zero] += record.usage
            byDayFolder.add(day: day, folder: record.projectID,
                            modelID: ModelDisplayName.normalizeID(record.model), usage: record.usage)
            if day == todayString { today += record.usage }
            if record.timestamp >= recentStart { recent.add(record.usage.totalTokens, at: record.timestamp) }
        }

        var byModel: [ModelFamily: TokenUsage] = [:]
        for (name, usage) in byName { byModel[ModelFamily(modelIdentifier: name), default: .zero] += usage }

        return ClaudeCodeStats(
            total: total,
            today: today,
            byModel: byModel.map { ModelUsage(family: $0.key, usage: $0.value) }
                .sorted { $0.usage.totalTokens > $1.usage.totalTokens },
            byDay: byDay.map { DailyUsage(day: $0.key, usage: $0.value) }.sorted { $0.day < $1.day },
            sessionCount: totalSessions,
            recordCount: unique.count,
            activeBlock: BlockBuilder().activeBlock(from: unique, now: now),
            intradayProfile: IntradayProfile.compute(records: unique, now: now, calendar: calendar),
            dailyByFolder: byDayFolder.buckets,
            recentSpend: recent
        )
    }
}
