import Foundation

/// One cached session file: its fingerprint, the owning project, plus the
/// privacy-safe records parsed from it. Caching parsed records (not raw lines) is
/// what makes re-scans incremental — unchanged files are never re-read. Storing
/// `projectID` here means even zero-record session files are counted per project.
public struct CachedFile: Sendable, Equatable {
    public var stamp: FileStamp
    public var projectID: String
    public var records: [UsageRecord]
    /// Byte offset of the first unparsed byte — the append-only fast path
    /// resumes here instead of re-reading the whole (possibly 60 MB) file.
    public var parsedBytes: Int
    /// Complete lines consumed up to `parsedBytes` (keeps synthetic ids stable).
    public var parsedLines: Int
    /// Some of its responses are counted in another file (a resumed session repeats
    /// earlier ones). It must be read again when a file goes away.
    public var hasCopies: Bool

    public init(stamp: FileStamp, projectID: String, records: [UsageRecord],
                parsedBytes: Int = 0, parsedLines: Int = 0, hasCopies: Bool = false) {
        self.hasCopies = hasCopies
        self.stamp = stamp
        self.projectID = projectID
        self.records = records
        self.parsedBytes = parsedBytes
        self.parsedLines = parsedLines
    }
}

/// The Source-B cache, on disk in the format of `CacheCoding`. It holds ONLY local Claude
/// Code data (paths, fingerprints, token records) — never message content. The
/// service status (Source C) has its own `StatusStore`, keeping the sources
/// decoupled in persistence too.
public struct CacheData: Sendable, Equatable {
    /// Raise this whenever the format or the counting changes: an older cache is then
    /// dropped and built again. (8: no separate count of 1-hour cache writes.)
    public static let currentVersion = 8

    public var version: Int
    /// path -> cached file.
    public var files: [String: CachedFile]
    /// When the cache was last refreshed.
    public var lastUpdated: Date?

    public init(
        version: Int = CacheData.currentVersion,
        files: [String: CachedFile] = [:],
        lastUpdated: Date? = nil
    ) {
        self.version = version
        self.files = files
        self.lastUpdated = lastUpdated
    }

    public static let empty = CacheData()

    /// Path -> fingerprint view used by `ProjectScanner.diff`.
    public var stamps: [String: FileStamp] {
        files.mapValues { $0.stamp }
    }

    /// All cached records across every file, without copying them.
    public var allRecords: some Collection<UsageRecord> {
        files.values.lazy.map(\.records).joined()
    }
}

/// Loads/saves the cache. Pure file IO; the `DataEngine` actor owns the
/// single instance so there is no concurrent access.
///
/// `@unchecked Sendable`: the only stored state is a thread-safe `FileManager`.
public struct UsageStore: @unchecked Sendable {
    public let fileURL: URL
    /// Up to version 1.3; removed once the new file is written.
    private let oldFileURL: URL
    private let fileManager: FileManager

    /// - Parameter directory: where to keep `usage.cache`. Defaults to
    ///   `~/Library/Application Support/UsageMeter`. Tests inject a temp dir.
    public init(directory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let dir = directory ?? UsageStore.defaultDirectory(fileManager: fileManager)
        self.fileURL = dir.appendingPathComponent("usage.cache", isDirectory: false)
        self.oldFileURL = dir.appendingPathComponent("cache.json", isDirectory: false)
    }

    public static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let base = (try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                         appropriateFor: nil, create: true))
            ?? fileManager.temporaryDirectory
        return base.appendingPathComponent("UsageMeter", isDirectory: true)
    }

    /// Load the cache, returning `.empty` on any failure (missing/corrupt/old version).
    public func load() -> CacheData {
        guard let data = try? Data(contentsOf: fileURL) else { return .empty }
        return CacheCoding.decode(data) ?? .empty
    }

    /// Atomically persist the cache. Failures are swallowed (cache is best-effort).
    @discardableResult
    public func save(_ cache: CacheData) -> Bool {
        do {
            try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
            try CacheCoding.encode(cache).write(to: fileURL, options: [.atomic])
            try? fileManager.removeItem(at: oldFileURL)
            return true
        } catch {
            return false
        }
    }

    /// Remove the cache file (used by a future "reset" action).
    public func clear() {
        try? fileManager.removeItem(at: fileURL)
        try? fileManager.removeItem(at: oldFileURL)
    }
}
