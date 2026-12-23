import Foundation
import os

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

/// The records stay in memory in a compact form (about 100 bytes each), so a refresh
/// reads only what the logs gained and never decodes the cache file again.
///
/// `@unchecked Sendable`: mutable state is serialized by the owning actor.
public final class LocalClaudeCodeSource: ClaudeCodeSource, @unchecked Sendable {
    private let store: UsageStore
    private let scanner: ProjectScanner
    private let parser: JSONLParser
    private let calendar: Calendar

    private var cache: CacheData?
    private var stamps: [String: FileStamp] = [:]
    private var lastStats: ClaudeCodeStats?
    private var lastAggregatedDayKey: String?
    private var lastUpdatedDate: Date?
    /// The file is rewritten as a whole, so during active work only every
    /// `saveInterval`. A lost write is harmless: the next launch reads on from the
    /// stored offsets.
    private var isSaved = true
    private var savedAt: Date?
    static let saveInterval: TimeInterval = 10 * 60

    public init(
        store: UsageStore = UsageStore(),
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.store = store
        self.scanner = ProjectScanner()
        self.parser = JSONLParser()
        self.calendar = calendar
    }

    public var lastUpdated: Date? {
        if cache == nil { _ = loadFromDisk(now: Date()) }
        return lastUpdatedDate
    }

    public func cachedStats(now: Date) -> ClaudeCodeStats {
        if let stats = lastStats, lastAggregatedDayKey == dayKey(for: now) {
            return Self.droppingExpiredBlock(stats, now: now)
        }
        return loadFromDisk(now: now)
    }

    public func refresh(roots: [URL], now: Date) -> ClaudeCodeStats {
        if cache == nil { _ = loadFromDisk(now: now) }
        let known = stamps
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
            if !isSaved { save(now: now) }   // idle
            return Self.droppingExpiredBlock(stats, now: now)
        }

        return autoreleasepool { rebuild(diff, roots: roots, now: now) }
    }

    private func rebuild(_ found: ScanDiff, roots: [URL], now: Date) -> ClaudeCodeStats {
        var cache = cache ?? .empty
        self.cache = nil   // changed in place instead of copied
        var diff = found
        // A file that is gone or was rewritten may have owned responses that other
        // files repeat. Those files are read again; the rest stays.
        let rewritten = diff.changed.filter { ($0.size, 0) < (cache.files[$0.path]?.stamp.size ?? 0, 0) }.map(\.path)
        if !diff.removedPaths.isEmpty || !rewritten.isEmpty {
            let gone = Set(diff.removedPaths + rewritten)
            isSaved = false
            cache.files = cache.files.filter { !gone.contains($0.key) && !$0.value.hasCopies }
            diff = scanner.diff(roots: roots, against: cache.stamps)
        }

        cache.lastUpdated = now
        guard !diff.changed.isEmpty else {
            return captureSummary(from: cache, now: now)   // day rollover only
        }

        let changedPaths = Set(diff.changed.map(\.path))
        var ownedIDs = Set<ResponseID>()
        for (path, cached) in cache.files where !changedPaths.contains(path) {
            for record in cached.records { ownedIDs.insert(record.id) }
        }

        // Sorted-path order → deterministic duplicate ownership.
        let files = diff.changed.sorted { $0.path < $1.path }
        for (file, (previous, parsed)) in zip(files, parse(files, known: cache.files)) {
            guard parsed.isComplete else {
                // Not readable right now: keep what is known and try again next time.
                for record in cache.files[file.path]?.records ?? [] { ownedIDs.insert(record.id) }
                continue
            }
            let own = ((previous?.records ?? []) + parsed.records).uniqued()
            let kept = own.filter { !ownedIDs.contains($0.id) }
            for record in kept { ownedIDs.insert(record.id) }
            cache.files[file.path] = CachedFile(
                stamp: FileStamp(modifiedAt: file.modifiedAt, size: file.size),
                projectID: file.projectID,
                records: kept,
                parsedBytes: parsed.parsedBytes,
                parsedLines: parsed.parsedLines,
                hasCopies: kept.count < own.count || previous?.hasCopies == true
            )
        }

        let stats = captureSummary(from: cache, now: now)
        isSaved = false
        if savedAt.map({ now.timeIntervalSince($0) >= Self.saveInterval }) ?? true { save(now: now) }
        return stats
    }

    public func reset() {
        store.clear()
        isSaved = true
        savedAt = nil
        cache = .empty
        stamps = [:]
        lastStats = .empty
        lastAggregatedDayKey = nil
        lastUpdatedDate = nil
    }

    // MARK: - Private

    /// Reads what each file gained since `known`, several files at a time: the first
    /// scan of a long history is gigabytes.
    private func parse(_ files: [ScannedFile],
                       known: [String: CachedFile]) -> [(previous: CachedFile?, parsed: IncrementalParseResult)] {
        let results = OSAllocatedUnfairLock<[Int: (CachedFile?, IncrementalParseResult)]>(initialState: [:])
        let next = OSAllocatedUnfairLock(initialState: 0)
        let workers = min(files.count, max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 2)))
        DispatchQueue.concurrentPerform(iterations: workers) { [parser] _ in
            while true {
                let index = next.withLock { value in defer { value += 1 }; return value }
                guard index < files.count else { return }
                let file = files[index]
                let previous = known[file.path].flatMap { cached in
                    cached.parsedBytes > 0 && JSONLines.canResume(file.url, at: cached.parsedBytes) ? cached : nil
                }
                // Session logs only grow: resume after the last complete line.
                let parsed = autoreleasepool {
                    parser.parseIncremental(fileAt: file.url, projectID: file.projectID,
                                            fromByteOffset: previous?.parsedBytes ?? 0,
                                            lineIndexBase: previous?.parsedLines ?? 0)
                }
                results.withLock { $0[index] = (previous, parsed) }
            }
        }
        return results.withLock { all in files.indices.map { all[$0]! } }
    }

    private func save(now: Date) {
        guard let cache else { return }
        isSaved = store.save(cache)
        savedAt = now
    }

    /// The aggregate is reused while no file changes, but a 5-hour block still
    /// ends on the clock.
    private static func droppingExpiredBlock(_ stats: ClaudeCodeStats, now: Date) -> ClaudeCodeStats {
        guard let block = stats.activeBlock, now >= block.end else { return stats }
        var live = stats
        live.activeBlock = nil
        return live
    }

    private func loadFromDisk(now: Date) -> ClaudeCodeStats {
        autoreleasepool { captureSummary(from: cache ?? store.load(), now: now) }
    }

    private func captureSummary(from cache: CacheData, now: Date) -> ClaudeCodeStats {
        // Session counts come from the discovered files (so zero-record sessions
        // count too); subagent transcripts belong to their parent session.
        let sessions = cache.files.keys.count { !ScannedFile.isSubagentPath($0) }
        // Built per pass so a time-zone change is picked up without a relaunch.
        let stats = DailyAggregator(calendar: calendar).aggregate(
            unique: cache.allRecords,
            now: now,
            totalSessions: sessions
        )
        self.cache = cache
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
