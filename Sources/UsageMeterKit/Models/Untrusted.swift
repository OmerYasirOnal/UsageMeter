import Foundation

/// Limits for values that come from outside: logs, command output, shared files.
/// Gateways and damaged lines can hold any number or text, and an absurd one must
/// not trap an `Int` conversion, overflow a sum or stall a scan.
enum Untrusted {
    /// Far above any real response, and small enough that sums and percentages stay in range.
    static let maxTokens = 10_000_000_000
    static let maxNameLength = 200
    static let maxPathLength = 1_024

    static func tokens(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        let double = number.doubleValue
        guard double.isFinite else { return 0 }
        return double >= Double(maxTokens) ? maxTokens : max(0, number.intValue)
    }

    /// Without control characters and cut to a sane length.
    static func text(_ value: String, max length: Int = maxNameLength) -> String {
        if value.utf8.count <= length, !value.utf8.contains(where: { $0 < 0x20 || $0 == 0x7F }) { return value }
        return String(String.UnicodeScalarView(value.unicodeScalars.prefix(length).filter { $0.properties.generalCategory != .control }))
    }
}
