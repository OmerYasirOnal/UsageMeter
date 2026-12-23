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

/// Low-memory implementation: between refreshes only file stamps and the
/// aggregated `ClaudeCodeStats` stay in RAM. The record cache is loaded only
/// when files changed or the day rolled over, then released.
///
/// `@unchecked Sendable`: mutable state is serialized by the owning actor.
public final class LocalClaudeCodeSource: ClaudeCodeSource, @unchecked Sendable {
    private let store: UsageStore
    private let scanner: ProjectScanner
    private let parser: JSONLParser
    private let calculator: CostCalculator
    private let calendar: Calendar

    private var stamps: [String: FileStamp]?
    private var lastStats: ClaudeCodeStats?
    private var lastAggregatedDayKey: String?
    private var lastUpdatedDate: Date?
    /// Set only while the cache can't be written (disk full, no permission):
    /// without it every tick would start over from an empty or outdated file.
    private var unsavedCache: CacheData?

    public init(
        store: UsageStore = UsageStore(),
        pricing: Pricing = .loadFromMainBundle(),
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.store = store
        self.scanner = ProjectScanner()
        self.parser = JSONLParser()
        self.calendar = calendar
        self.calculator = CostCalculator(pricing: pricing)
    }

    public var lastUpdated: Date? {
        if stamps == nil { _ = loadFromDisk(now: Date()) }
        return lastUpdatedDate
    }

    public func cachedStats(now: Date) -> ClaudeCodeStats {
        if let stats = lastStats, lastAggregatedDayKey == dayKey(for: now) {
            return Self.droppingExpiredBlock(stats, now: now)
        }
        return loadFromDisk(now: now)
    }

    public func refresh(roots: [URL], now: Date) -> ClaudeCodeStats {
        if stamps == nil { _ = loadFromDisk(now: now) }
        let known = stamps ?? [:]
        let diff = scanner.diff(roots: roots, against: known)

        // Wipe guard: if roots are temporarily unreachable while we have cached
        // data, serve the cached aggregate instead of wiping history.
        if diff.changed.isEmpty, diff.unchanged.isEmpty, !known.isEmpty {
            return cachedStats(now: now)
        }

        // Fast path: nothing changed on disk → no decode, no re-aggregation.
        if diff.changed.isEmpty, diff.removedPaths.isEmpty,
           let stats = lastStats, lastAggregatedDayKey == dayKey(for: now) {
            lastUpdatedDate = now
            return Self.droppingExpiredBlock(stats, now: now)
        }

        return autoreleasepool { rebuild(roots: roots, now: now) }
    }

    private func rebuild(roots: [URL], now: Date) -> ClaudeCodeStats {
        var cache = unsavedCache ?? store.load()
        // Diff against the cache actually loaded, not the stamps in RAM: if the
        // file was deleted or replaced underneath us, its records are gone too.
        var diff = scanner.diff(roots: roots, against: cache.stamps)
        if !diff.removedPaths.isEmpty {
            // Records are deduped globally, so a removed file may have owned
            // records whose copies live in surviving files: start over.
            cache.files.removeAll()
            diff = scanner.diff(roots: roots, against: [:])
        }

        cache.lastUpdated = now
        guard !diff.changed.isEmpty else {
            return captureSummary(from: cache, now: now)   // day rollover only
        }

        let changedPaths = Set(diff.changed.map(\.path))
        var ownedIDs = Set<String>()
        for (path, cached) in cache.files where !changedPaths.contains(path) {
            for record in cached.records { ownedIDs.insert(record.id) }
        }

        // Sorted-path order → deterministic duplicate ownership.
        for file in diff.changed.sorted(by: { $0.path < $1.path }) {
            let previous = cache.files[file.path]
            var kept: [UsageRecord] = []
            let parsed: IncrementalParseResult
            if let previous, previous.parsedBytes > 0, file.size > previous.stamp.size {
                // Append-only fast path: session logs only grow.
                parsed = parser.parseIncremental(
                    fileAt: file.url, projectID: file.projectID,
                    fromByteOffset: previous.parsedBytes, lineIndexBase: previous.parsedLines)
                kept = previous.records
            } else {
                parsed = parser.parseIncremental(fileAt: file.url, projectID: file.projectID)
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

        unsavedCache = store.save(cache) ? nil : cache
        return captureSummary(from: cache, now: now)
    }

    public func reset() {
        store.clear()
        unsavedCache = nil
        stamps = [:]
        lastStats = .empty
        lastAggregatedDayKey = nil
        lastUpdatedDate = nil
    }

    // MARK: - Private

    /// The aggregate is reused while no file changes, but a 5-hour block still
    /// ends on the clock.
    private static func droppingExpiredBlock(_ stats: ClaudeCodeStats, now: Date) -> ClaudeCodeStats {
        guard let block = stats.activeBlock, now >= block.end else { return stats }
        var live = stats
        live.activeBlock = nil
        return live
    }

    private func loadFromDisk(now: Date) -> ClaudeCodeStats {
        autoreleasepool { captureSummary(from: unsavedCache ?? store.load(), now: now) }
    }

    private func captureSummary(from cache: CacheData, now: Date) -> ClaudeCodeStats {
        // Session counts come from the discovered files (so zero-record sessions
        // count too); subagent transcripts belong to their parent session.
        var sessionCountByProject: [String: Int] = [:]
        var sessions = 0
        for (path, cached) in cache.files where !ScannedFile.isSubagentPath(path) {
            sessionCountByProject[cached.projectID, default: 0] += 1
            sessions += 1
        }
        // Built per pass so a time-zone change is picked up without a relaunch.
        let stats = DailyAggregator(calculator: calculator, calendar: calendar).aggregate(
            records: cache.allRecords,
            now: now,
            sessionCountByProject: sessionCountByProject,
            totalSessions: sessions
        )
        stamps = cache.stamps
        lastStats = stats
        lastAggregatedDayKey = dayKey(for: now)
        lastUpdatedDate = cache.lastUpdated
        return stats
    }

    private func dayKey(for date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)@\(calendar.timeZone.identifier)"
    }
}
