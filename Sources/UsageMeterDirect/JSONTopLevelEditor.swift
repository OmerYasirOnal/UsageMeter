import Foundation

/// Surgical edits to ONE top-level key of a JSON object, leaving every other
/// byte (key order, indentation, number formatting) exactly as the user wrote it.
///
/// `settings.json` belongs to the user and Claude Code, so a decode/re-encode
/// round trip (which reorders keys and can rewrite numbers) is not acceptable.
/// Every edit is verified: the result must parse, and must differ from the input
/// in the requested key only — otherwise `nil` is returned and nothing is written.
enum JSONTopLevelEditor {
    private struct Member {
        let key: String
        let keyStart: Int
        let value: Range<Int>
    }

    static func setting(_ key: String, toRawJSON raw: String, in data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard let (open, members) = scan(bytes) else { return nil }
        var out = bytes
        if let member = members.last(where: { $0.key == key }) {
            out.replaceSubrange(member.value, with: Array(raw.utf8))
        } else {
            let separator = members.isEmpty ? "\n" : ","
            out.insert(contentsOf: Array("\n  \"\(key)\": \(raw)\(separator)".utf8), at: open + 1)
        }
        return verified(out, original: data, key: key)
    }

    static func removing(_ key: String, from data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard let (open, members) = scan(bytes) else { return nil }
        guard let index = members.lastIndex(where: { $0.key == key }) else { return data }
        let range: Range<Int>
        if index + 1 < members.count {
            // Through the start of the next key: takes the comma and whitespace.
            range = members[index].keyStart..<members[index + 1].keyStart
        } else {
            // Last member: also drop the comma that preceded it.
            range = (index > 0 ? members[index - 1].value.upperBound : open + 1)..<members[index].value.upperBound
        }
        var out = bytes
        out.removeSubrange(range)
        return verified(out, original: data, key: key)
    }

    // MARK: - Private

    private static func verified(_ bytes: [UInt8], original: Data, key: String) -> Data? {
        let result = Data(bytes)
        guard var before = (try? JSONSerialization.jsonObject(with: original)) as? [String: Any],
              var after = (try? JSONSerialization.jsonObject(with: result)) as? [String: Any] else { return nil }
        before[key] = nil
        after[key] = nil
        return NSDictionary(dictionary: before).isEqual(to: after) ? result : nil
    }

    /// Byte ranges of the root object's members. Only called on input that
    /// `verified` re-checks, so this stays a tokenizer rather than a validator.
    private static func scan(_ b: [UInt8]) -> (open: Int, members: [Member])? {
        guard (try? JSONSerialization.jsonObject(with: Data(b))) is [String: Any] else { return nil }
        var i = b.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0

        func skipSpace() {
            while i < b.count, [0x20, 0x09, 0x0A, 0x0D].contains(b[i]) { i += 1 }
        }
        func skipString() -> Bool {
            guard i < b.count, b[i] == UInt8(ascii: "\"") else { return false }
            i += 1
            while i < b.count {
                if b[i] == UInt8(ascii: "\\") { i += 2; continue }
                if b[i] == UInt8(ascii: "\"") { i += 1; return true }
                i += 1
            }
            return false
        }
        func skipValue() -> Bool {
            guard i < b.count else { return false }
            if b[i] == UInt8(ascii: "\"") { return skipString() }
            if b[i] == UInt8(ascii: "{") || b[i] == UInt8(ascii: "[") {
                var depth = 0
                while i < b.count {
                    switch b[i] {
                    case UInt8(ascii: "\""):
                        guard skipString() else { return false }
                        continue
                    case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                    case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
                    default: break
                    }
                    i += 1
                    if depth == 0 { return true }
                }
                return false
            }
            let start = i
            while i < b.count, ![0x2C, 0x7D, 0x5D, 0x20, 0x09, 0x0A, 0x0D].contains(b[i]) { i += 1 }
            return i > start
        }

        skipSpace()
        guard i < b.count, b[i] == UInt8(ascii: "{") else { return nil }
        let open = i
        i += 1
        var members: [Member] = []
        while true {
            skipSpace()
            guard i < b.count else { return nil }
            if b[i] == UInt8(ascii: "}") { return (open, members) }
            if b[i] == UInt8(ascii: ",") { i += 1; continue }
            let keyStart = i
            guard skipString(),
                  let key = (try? JSONSerialization.jsonObject(with: Data(b[keyStart..<i]),
                                                               options: .fragmentsAllowed)) as? String
            else { return nil }
            skipSpace()
            guard i < b.count, b[i] == UInt8(ascii: ":") else { return nil }
            i += 1
            skipSpace()
            let valueStart = i
            guard skipValue() else { return nil }
            members.append(Member(key: key, keyStart: keyStart, value: valueStart..<i))
        }
    }
}
