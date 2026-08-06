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
}
