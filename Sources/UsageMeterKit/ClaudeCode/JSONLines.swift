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

    private static let chunkSize = 1 << 20
    /// Longer lines are skipped instead of being held in memory.
    static let maxLineLength = 64 << 20

    /// - Parameter body: `(line, lineIndex, isTerminated)`. The trailing partial
    ///   line is offered too (`isTerminated == false`) but never consumed.
    /// - Returns: nil when the file can't be opened or a read fails part-way;
    ///   whatever `body` received is then incomplete.
    static func scan(
        _ url: URL,
        fromByteOffset offset: Int = 0,
        lineIndexBase: Int = 0,
        containingAny patterns: [String],
        maxLineLength: Int = JSONLines.maxLineLength,
        body: (Data, Int, Bool) -> Void
    ) -> Progress? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: UInt64(offset))) != nil else { return nil }

        let descriptor = handle.fileDescriptor
        let needles = patterns.map { Array($0.utf8) }
        var progress = Progress(consumedBytes: offset, consumedLines: lineIndexBase)
        // One buffer for the whole file. It grows only for a line longer than itself.
        var capacity = chunkSize
        var buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16)
        defer { buffer.deallocate() }
        var filled = 0    // bytes of the current, unfinished line plus what was read after it
        var skipped = 0   // bytes already dropped from the current oversized line
        while true {
            if filled == capacity {
                let larger = UnsafeMutableRawPointer.allocate(byteCount: capacity * 2, alignment: 16)
                larger.copyMemory(from: buffer, byteCount: filled)
                buffer.deallocate()
                buffer = larger
                capacity *= 2
            }
            let received = Darwin.read(descriptor, buffer + filled, capacity - filled)
            if received < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if received == 0 { break }
            // Search for newlines in the new bytes only, so one very long line
            // spanning many reads stays linear.
            var searchFrom = filled
            filled += received
            var lineStart = 0
            autoreleasepool {
                while searchFrom < filled, let hit = memchr(buffer + searchFrom, 0x0A, filled - searchFrom) {
                    let end = UnsafeRawPointer(hit) - UnsafeRawPointer(buffer)
                    let line = UnsafeRawBufferPointer(start: buffer + lineStart, count: end - lineStart)
                    if skipped == 0, contains(line, anyOf: needles) {
                        body(Data(line), progress.consumedLines, true)
                    }
                    progress.consumedBytes += skipped + end + 1 - lineStart
                    skipped = 0
                    progress.consumedLines += 1
                    lineStart = end + 1
                    searchFrom = lineStart
                }
            }
            filled -= lineStart
            if lineStart > 0, filled > 0 { memmove(buffer, buffer + lineStart, filled) }
            if filled > maxLineLength || skipped > 0 {
                skipped += filled
                filled = 0
            }
        }
        let rest = UnsafeRawBufferPointer(start: buffer, count: filled)
        if skipped == 0, contains(rest, anyOf: needles) {
            body(Data(rest), progress.consumedLines, false)
        }
        return progress
    }

    /// Whether a file can be resumed at `offset`: consumed lines end with a newline,
    /// so anything else there means the file was replaced, not appended to.
    static func canResume(_ url: URL, at offset: Int) -> Bool {
        guard offset > 0 else { return true }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: UInt64(offset - 1))) != nil else { return false }
        return (try? handle.read(upToCount: 1)) == Data([0x0A])
    }

    private static func contains(_ line: UnsafeRawBufferPointer, anyOf needles: [[UInt8]]) -> Bool {
        guard let base = line.baseAddress, line.count > 0 else { return false }
        return needles.contains { memmem(base, line.count, $0, $0.count) != nil }
    }
}
