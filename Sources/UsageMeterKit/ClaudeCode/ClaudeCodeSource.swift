import Foundation

/// Source B behind a protocol — mirroring `StatusClient` (C) and
/// `AccountUsageClient` (A) so all three sources are decoupled and mockable.
public protocol ClaudeCodeSource: Sendable {
    /// Stats from whatever is already cached (cheap; no disk scan). For launch.
    func cachedStats(now: Date) -> ClaudeCodeStats
    /// Incrementally rescan the given roots and return fresh stats.
    func refresh(roots: [URL], now: Date) -> ClaudeCodeStats
    /// Drop all cached data.
    func reset()
    /// When the cache was last refreshed (nil if never).
    var lastUpdated: Date? { get }
}

/// Low-memory implementation: keeps only file stamps (~KB) and the aggregated
/// `ClaudeCodeStats` (~KB) in RAM between refreshes. The heavy `CacheData`
/// (tens of thousands of raw `UsageRecord` structs) is loaded inside an
/// `autoreleasepool` ONLY when files actually change or on day rollover, then
/// released immediately after aggregation.
///
/// `@unchecked Sendable`: mutable state is serialized by the `DataEngine` actor.
public final class LocalClaudeCodeSource: ClaudeCodeSource, @unchecked Sendable {
    private let store: UsageStore
    private let scanner: ProjectScanner
    private let parser: JSONLParser
    private let aggregator: DailyAggregator
    private let calendar: Calendar

    /// Lightweight metadata retained in RAM (~few KB) instead of the full
    /// `UsageRecord` graph (tens of MB for large histories).
    private var stamps: [String: FileStamp]?
    private var lastStats: ClaudeCodeStats?
    private var lastAggregatedDayKey: String?
    private var lastUpdatedDate: Date?

    public init(
        store: UsageStore = UsageStore(),
        pricing: Pricing = .defaults,
        calendar: Calendar = .current
    ) {
        self.store = store
        self.scanner = ProjectScanner()
        self.parser = JSONLParser()
        self.calendar = calendar
        self.aggregator = DailyAggregator(calculator: CostCalculator(pricing: pricing), calendar: calendar)
    }

    public var lastUpdated: Date? {
        if stamps == nil { _ = loadFromDisk(now: Date()) }
        return lastUpdatedDate
    }

    public func cachedStats(now: Date) -> ClaudeCodeStats {
        let key = dayKey(for: now)
        if let stats = lastStats, lastAggregatedDayKey == key {
            return stats
        }
        return loadFromDisk(now: now)
    }

    public func refresh(roots: [URL], now: Date) -> ClaudeCodeStats {
        if stamps == nil {
            _ = loadFromDisk(now: now)
        }
        let currentStamps = stamps ?? [:]
        var diff = scanner.diff(roots: roots, against: currentStamps)

        // Wipe guard: if roots are temporarily unreachable while we have cached
        // data, serve the cached aggregate instead of wiping history.
        if diff.changed.isEmpty, diff.unchanged.isEmpty, !currentStamps.isEmpty {
            return cachedStats(now: now)
        }

        let key = dayKey(for: now)
        // Fast path: nothing changed on disk → 0 disk I/O, 0 JSON decode, 0 re-aggregation.
        if diff.changed.isEmpty, diff.removedPaths.isEmpty {
            lastUpdatedDate = now
            if let stats = lastStats, lastAggregatedDayKey == key {
                return stats
            }
            return loadFromDisk(now: now)
        }

        // Slow path (only when files actually grew/added/removed): load raw
        // cache inside an autoreleasepool, update incrementally, persist,
        // aggregate, and let the heavy record graph deallocate immediately.
        return autoreleasepool {
            var cache = store.load()

            if !diff.removedPaths.isEmpty {
                cache.files.removeAll()
                diff = scanner.diff(roots: roots, against: [:])
            }

            let changedPaths = Set(diff.changed.map(\.path))
            var ownedIDs = Set<String>()
            for (path, cached) in cache.files where !changedPaths.contains(path) {
                for record in cached.records { ownedIDs.insert(record.id) }
            }

            for file in diff.changed.sorted(by: { $0.path < $1.path }) {
                let previous = cache.files[file.path]
                var kept: [UsageRecord]
                let parsed: IncrementalParseResult
                if let previous, previous.parsedBytes > 0, file.size > previous.stamp.size {
                    parsed = parser.parseIncremental(
                        fileAt: file.url, projectID: file.projectID,
                        fromByteOffset: previous.parsedBytes, lineIndexBase: previous.parsedLines)
                    kept = previous.records
                } else {
                    parsed = parser.parseIncremental(fileAt: file.url, projectID: file.projectID)
                    kept = []
                }
                for record in kept { ownedIDs.insert(record.id) }
                for record in parsed.records where ownedIDs.insert(record.id).inserted {
                    kept.append(record)
                }
                cache.files[file.path] = CachedFile(
                    stamp: FileStamp(modifiedAt: file.modifiedAt, size: file.size),
                    projectID: file.projectID,
                    records: kept,
                    parsedBytes: parsed.parsedBytes,
                    parsedLines: parsed.parsedLines
                )
            }

            cache.lastUpdated = now
            store.save(cache)
            return captureSummary(from: cache, now: now)
        }
    }

    public func reset() {
        store.clear()
        stamps = [:]
        lastStats = .empty
        lastAggregatedDayKey = nil
        lastUpdatedDate = nil
    }

    // MARK: - Private

    private func loadFromDisk(now: Date) -> ClaudeCodeStats {
        autoreleasepool {
            let cache = store.load()
            return captureSummary(from: cache, now: now)
        }
    }

    private func captureSummary(from cache: CacheData, now: Date) -> ClaudeCodeStats {
        var sessionCountByProject: [String: Int] = [:]
        for cached in cache.files.values {
            sessionCountByProject[cached.projectID, default: 0] += 1
        }
        let stats = aggregator.aggregate(
            records: cache.allRecords,
            now: now,
            sessionCountByProject: sessionCountByProject,
            totalSessions: cache.files.count
        )
        stamps = cache.stamps
        lastStats = stats
        lastAggregatedDayKey = dayKey(for: now)
        lastUpdatedDate = cache.lastUpdated
        return stats
    }

    private func dayKey(for date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}
