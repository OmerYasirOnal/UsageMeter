import Foundation

/// Pure percent → fill-fraction math for the menu-bar gauge glyph. Kept
/// AppKit-free so it's testable like the rest of UsageMeterKit; the actual
/// CoreGraphics drawing lives in the app target's `MenuBarGaugeRenderer`.
public enum GaugeGeometry {
    /// Clamps `percent` to 0...100 and returns the fraction (0...1) of the ring
    /// that should be filled.
    public static func fillFraction(percent: Double) -> Double {
        min(100, max(0, percent)) / 100.0
    }

    /// Elapsed-time fraction (0...1) of a `start..<end` window at `now` — the
    /// local-only ring fill when there's no account session %. Time progress,
    /// not quota. Clamped to 0...1 at both ends; a zero- or negative-length
    /// window returns 0 rather than dividing by zero.
    public static func blockFraction(start: Date, end: Date, now: Date) -> Double {
        let length = end.timeIntervalSince(start)
        guard length > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / length))
    }

    /// Angular span (in math degrees: 90 = 12 o'clock, decreasing = clockwise)
    /// for one slot in a multi-segment ring gauge.
    public struct SegmentSpan: Sendable, Equatable {
        public let startDeg: Double
        public let endDeg: Double

        public init(startDeg: Double, endDeg: Double) {
            self.startDeg = startDeg
            self.endDeg = endDeg
        }

        /// The filled sub-arc for a 0...1 fraction inside this segment.
        public func filledEndDeg(fraction: Double) -> Double {
            let clamped = min(1, max(0, fraction))
            return startDeg + (endDeg - startDeg) * clamped
        }
    }

    /// Divides the 360° ring into `count` equal clockwise segments starting near
    /// 12 o'clock, separated by `gapDegrees` between neighboring segments.
    public static func segmentSpans(count: Int, gapDegrees: Double = 22) -> [SegmentSpan] {
        guard count > 0 else { return [] }
        let slot = 360.0 / Double(count)
        let arc = max(1, slot - gapDegrees)
        let halfGap = gapDegrees / 2.0
        return (0..<count).map { index in
            let start = 90.0 - Double(index) * slot - halfGap
            let end = start - arc
            return SegmentSpan(startDeg: start, endDeg: end)
        }
    }
}
