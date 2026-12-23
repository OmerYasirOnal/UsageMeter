import CryptoKit
import Foundation

/// A response's identity as 16 bytes. The log's own ids are long strings, and tens of
/// thousands of them would take more memory than the numbers they belong to. Only
/// equality is ever needed.
public struct ResponseID: Hashable, Sendable, ExpressibleByStringLiteral {
    let high: UInt64
    let low: UInt64

    init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    public init(_ text: String) {
        var text = text
        let digest = text.withUTF8 { SHA256.hash(data: UnsafeRawBufferPointer($0)) }
        (high, low) = digest.withUnsafeBytes {
            ($0.loadUnaligned(fromByteOffset: 0, as: UInt64.self).littleEndian,
             $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self).littleEndian)
        }
    }

    public init(stringLiteral value: String) { self.init(value) }
}
