import Foundation

/// Groups usage records into rolling 5-hour blocks (a *local* Claude Code burn
/// estimate, never the authoritative account number).
///
/// Algorithm (a simplified version of the widely-used ccusage approach):
///   - Block start is floored to the hour, in UTC.
///   - A new block begins when either the running block has spanned ≥ 5h since its
///     start, or there has been a ≥ 5h gap since the last activity.
public struct BlockBuilder: Sendable {
    public static let blockDuration: TimeInterval = 5 * 60 * 60

    private let utcCalendar: Calendar

    public init() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        self.utcCalendar = cal
    }

    /// Build all blocks from (already de-duplicated) records, oldest first.
    public func buildBlocks(from records: [UsageRecord], now: Date) -> [UsageBlock] {
        guard !records.isEmpty else { return [] }
        let sorted = records.sorted { $0.timestamp < $1.timestamp }

        var blocks: [UsageBlock] = []
        var blockStart: Date = floorToHourUTC(sorted[0].timestamp)
        var blockEnd: Date = blockStart.addingTimeInterval(Self.blockDuration)
        var lastActivity: Date = sorted[0].timestamp
        var blockUsage = TokenUsage.zero
        var hasRecords = false

        func closeBlock() {
            guard hasRecords else { return }
            let isActive = (blockStart <= now) && (now < blockEnd)
            blocks.append(
                UsageBlock(start: blockStart, end: blockEnd, usage: blockUsage, isActive: isActive)
            )
            hasRecords = false
            blockUsage = .zero
        }

        for record in sorted {
            let spannedTooLong = record.timestamp >= blockStart.addingTimeInterval(Self.blockDuration)
            let gapTooLong = record.timestamp.timeIntervalSince(lastActivity) >= Self.blockDuration
            if spannedTooLong || gapTooLong {
                closeBlock()
                blockStart = floorToHourUTC(record.timestamp)
                blockEnd = blockStart.addingTimeInterval(Self.blockDuration)
            }
            blockUsage += record.usage
            hasRecords = true
            lastActivity = record.timestamp
        }
        closeBlock()
        return blocks
    }

    /// The block containing `now`, if usage is recent enough to have one. The same as
    /// `buildBlocks`, but only times are sorted: this runs over the whole history.
    public func activeBlock(from records: some Collection<UsageRecord>, now: Date) -> UsageBlock? {
        let times = records.map(\.timestamp).sorted()
        var start: (first: Date, floor: Date)?
        for (index, time) in times.enumerated() {
            if let current = start, time < current.floor.addingTimeInterval(Self.blockDuration),
               time.timeIntervalSince(times[index - 1]) < Self.blockDuration { continue }
            let floor = floorToHourUTC(time)
            start = (time, floor)
            let end = floor.addingTimeInterval(Self.blockDuration)
            guard floor <= now, now < end else { continue }
            return buildBlocks(from: records.filter { $0.timestamp >= time && $0.timestamp < end }, now: now).first { $0.isActive }
        }
        return nil
    }

    func floorToHourUTC(_ date: Date) -> Date {
        let comps = utcCalendar.dateComponents([.year, .month, .day, .hour], from: date)
        return utcCalendar.date(from: comps) ?? date
    }
}
