import Foundation

/// The cache file: a small binary format, because decoding the same history from JSON
/// took over 100 MB of memory. Little-endian; counts are variable-length integers and
/// repeated texts (models, projects) are stored once.
enum CacheCoding {
    private static let magic: [UInt8] = Array("UMCACHE".utf8)

    static func encode(_ cache: CacheData) -> Data {
        var texts: [String: Int] = [:]
        var table: [String] = []
        func index(_ text: String) -> Int {
            if let known = texts[text] { return known }
            texts[text] = table.count
            table.append(text)
            return table.count - 1
        }

        var body = Writer()
        body.reserve(cache.files.reduce(64) { $0 + 160 + $1.value.records.count * 44 })
        body.double(cache.lastUpdated?.timeIntervalSinceReferenceDate ?? .nan)
        body.count(cache.files.count)
        for (path, file) in cache.files {
            body.text(path)
            body.count(index(file.projectID))
            body.double(file.stamp.modifiedAt.timeIntervalSinceReferenceDate)
            body.count(file.stamp.size)
            body.count(file.parsedBytes)
            body.count(file.parsedLines)
            body.count(file.hasCopies ? 1 : 0)
            body.count(file.records.count)
            for record in file.records {
                body.fixed(record.id.high)
                body.fixed(record.id.low)
                body.double(record.timestamp.timeIntervalSinceReferenceDate)
                body.count(index(record.model))
                body.count(index(record.projectID))
                body.count(record.usage.inputTokens)
                body.count(record.usage.cacheCreationTokens)
                body.count(record.usage.cacheReadTokens)
                body.count(record.usage.outputTokens)
            }
        }

        var file = Writer()
        file.bytes(magic)
        file.count(cache.version)
        file.count(table.count)
        for text in table { file.text(text) }
        file.data.append(body.data)
        file.bytes(magic)
        return file.data
    }

    /// nil for anything that isn't a complete cache of the current version.
    static func decode(_ data: Data) -> CacheData? {
        data.withUnsafeBytes { raw in
            var reader = Reader(raw: raw)
            return try? decode(&reader)
        }
    }

    private static func decode(_ reader: inout Reader) throws -> CacheData {
        guard try reader.matches(magic), try reader.count() == CacheData.currentVersion else { throw Damaged() }
        let table = try (0..<reader.items(ofAtLeast: 1)).map { _ in try reader.text() }
        func text(_ index: Int) throws -> String {
            guard table.indices.contains(index) else { throw Damaged() }
            return table[index]
        }

        let updated = try reader.double()
        var cache = CacheData(lastUpdated: updated.isNaN ? nil : Date(timeIntervalSinceReferenceDate: updated))
        let files = try reader.items(ofAtLeast: 1)
        cache.files.reserveCapacity(files)
        for _ in 0..<files {
            let path = try reader.text()
            let project = try text(reader.count())
            let stamp = FileStamp(modifiedAt: Date(timeIntervalSinceReferenceDate: try reader.double()), size: try reader.count())
            let parsedBytes = try reader.count(), parsedLines = try reader.count(), hasCopies = try reader.count() == 1
            var records: [UsageRecord] = []
            let recordCount = try reader.items(ofAtLeast: 31)
            records.reserveCapacity(recordCount)
            for _ in 0..<recordCount {
                records.append(UsageRecord(
                    id: ResponseID(high: try reader.fixed(), low: try reader.fixed()),
                    timestamp: Date(timeIntervalSinceReferenceDate: try reader.double()),
                    model: try text(reader.count()), projectID: try text(reader.count()),
                    usage: TokenUsage(inputTokens: try reader.count(), cacheCreationTokens: try reader.count(),
                                      cacheReadTokens: try reader.count(),
                                      outputTokens: try reader.count())))
            }
            cache.files[path] = CachedFile(stamp: stamp, projectID: project, records: records, parsedBytes: parsedBytes,
                                           parsedLines: parsedLines, hasCopies: hasCopies)
        }
        guard try reader.matches(magic) else { throw Damaged() }
        return cache
    }

    struct Damaged: Error {}

    private struct Writer {
        var data = Data()

        mutating func reserve(_ size: Int) { data.reserveCapacity(size) }
        mutating func bytes(_ bytes: [UInt8]) { data.append(contentsOf: bytes) }
        mutating func fixed(_ value: UInt64) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        mutating func double(_ value: Double) { fixed(value.bitPattern) }

        mutating func count(_ value: Int) {
            var rest = UInt64(max(0, value))
            while rest >= 0x80 { data.append(UInt8(rest & 0x7F) | 0x80); rest >>= 7 }
            data.append(UInt8(rest))
        }

        mutating func text(_ text: String) {
            count(text.utf8.count)
            data.append(contentsOf: text.utf8)
        }
    }

    private struct Reader {
        let raw: UnsafeRawBufferPointer
        var position = 0

        private mutating func advance(_ length: Int) throws -> Int {
            guard length >= 0, length <= raw.count - position else { throw Damaged() }
            defer { position += length }
            return position
        }

        mutating func matches(_ expected: [UInt8]) throws -> Bool {
            let start = try advance(expected.count)
            return raw[start..<start + expected.count].elementsEqual(expected)
        }

        mutating func fixed() throws -> UInt64 {
            UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: try advance(8), as: UInt64.self))
        }

        mutating func double() throws -> Double { Double(bitPattern: try fixed()) }

        mutating func count() throws -> Int {
            var value: UInt64 = 0
            for shift in stride(from: 0, to: 63, by: 7) {
                let byte = raw[try advance(1)]
                value |= UInt64(byte & 0x7F) << UInt64(shift)
                if byte < 0x80 { return Int(value) }
            }
            throw Damaged()
        }

        /// How many items follow. More than the rest of the file can hold is damage, and
        /// must not become a huge allocation.
        mutating func items(ofAtLeast size: Int) throws -> Int {
            let items = try count()
            guard items <= (raw.count - position) / size else { throw Damaged() }
            return items
        }

        mutating func text() throws -> String {
            let length = try count()
            let start = try advance(length)
            return String(decoding: raw[start..<start + length], as: UTF8.self)
        }
    }
}
