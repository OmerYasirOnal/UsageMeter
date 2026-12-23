import Foundation

/// Streams newline-delimited files in fixed-size chunks and hands over only the
/// lines containing one of the given byte patterns. Session logs reach tens of
/// MB and are mostly message content; lines without a pattern are never decoded
/// (cheaper, and the content is never turned into a string).
enum JSONLines {
    struct Progress: Equatable {
        /// Absolute offset just past the last newline-terminated line.
        var consumedBytes: Int
        /// Absolute count of newline-terminated lines before that offset.
        var consumedLines: Int
    }

    private static let chunkSize = 4 << 20

    /// - Parameter body: `(line, lineIndex, isTerminated)`. The trailing partial
    ///   line is offered too (`isTerminated == false`) but never consumed.
    /// - Returns: nil when the file can't be opened.
    static func scan(
        _ url: URL,
        fromByteOffset offset: Int = 0,
        lineIndexBase: Int = 0,
        containingAny patterns: [String],
        body: (Data, Int, Bool) -> Void
    ) -> Progress? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var progress = Progress(consumedBytes: offset, consumedLines: lineIndexBase)
        guard (try? handle.seek(toOffset: UInt64(offset))) != nil else { return progress }

        let needles = patterns.map { Array($0.utf8) }
        var carry = Data()
        while true {
            let reachedEnd: Bool = autoreleasepool {
                guard let chunk = try? handle.read(upToCount: chunkSize), !chunk.isEmpty else { return true }
                // Search for newlines in the new chunk only, so one very long
                // line spanning many chunks stays linear.
                var searchFrom = carry.count
                carry.append(chunk)
                var lineStart = 0
                carry.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                    guard let base = raw.baseAddress else { return }
                    while searchFrom < raw.count,
                          let hit = memchr(base + searchFrom, 0x0A, raw.count - searchFrom) {
                        let end = UnsafeRawPointer(hit) - base
                        let line = UnsafeRawBufferPointer(start: base + lineStart, count: end - lineStart)
                        if contains(line, anyOf: needles) {
                            body(Data(line), progress.consumedLines, true)
                        }
                        progress.consumedBytes += end + 1 - lineStart
                        progress.consumedLines += 1
                        lineStart = end + 1
                        searchFrom = lineStart
                    }
                }
                carry = Data(carry.dropFirst(lineStart))
                return false
            }
            if reachedEnd { break }
        }
        if !carry.isEmpty, carry.withUnsafeBytes({ contains($0, anyOf: needles) }) {
            body(carry, progress.consumedLines, false)
        }
        return progress
    }

    private static func contains(_ line: UnsafeRawBufferPointer, anyOf needles: [[UInt8]]) -> Bool {
        guard let base = line.baseAddress, line.count > 0 else { return false }
        return needles.contains { memmem(base, line.count, $0, $0.count) != nil }
    }
}
