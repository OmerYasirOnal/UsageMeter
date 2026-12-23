import Foundation

/// Adaptive refresh cadence: more often as any limit fills up, relaxed while
/// usage is low.
public enum AccountRefreshPolicy {
    /// - Parameters:
    ///   - peakPercent: highest current limit (nil when no limits are known).
    ///   - base: the user's configured refresh interval (seconds).
    public static func interval(
        peakPercent: Double?,
        base: TimeInterval,
        minimum: TimeInterval = 60,
        maximum: TimeInterval = 1800
    ) -> TimeInterval {
        let factor: Double
        switch peakPercent {
        case nil:                    factor = 1
        case let peak? where peak >= 90: factor = 0.25
        case let peak? where peak >= 75: factor = 0.5
        case let peak? where peak >= 50: factor = 1
        default:                     factor = 1.5
        }
        return min(maximum, max(minimum, base * factor))
    }
}
