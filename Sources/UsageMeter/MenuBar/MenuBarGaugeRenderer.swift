import AppKit
import UsageMeterKit

/// Renders the menu-bar gauge: either a single full-ring track (App Store
/// local-only build) or a 3-segment multi-provider ring where each provider
/// (Claude, ChatGPT, AGY) owns a distinct colored arc that fills proportionally
/// to its utilization.
///
/// Unlike the template (alpha-only) image this replaced, the result is a
/// **colored, non-template** image so each segment keeps its color instead of
/// being recolored monochrome by the menu-bar tint.
///
/// A live SwiftUI `Canvas` does NOT render inside a `MenuBarExtra` label —
/// AppKit snapshots the label and `Canvas` draws blank (documented in
/// docs/STATUS.md). That's why this is pre-rendered to an `NSImage`.
enum MenuBarGaugeRenderer {
    struct Segment {
        /// 0...1 fill fraction, or `nil` when this provider has no data (empty track).
        let fraction: Double?
        let color: NSColor
    }

    /// Single-ring render (used by the local-only App Store build).
    static func render(fraction: Double?, fillColor: NSColor, pointSize: CGFloat = 16) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            drawSingle(in: rect, fraction: fraction, fillColor: fillColor)
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Multi-segment ring render: divides the circle into `segments.count` equal
    /// arcs with crisp gaps; each arc draws its own faint track and fills
    /// clockwise according to its `fraction` in its own `color`.
    static func render(segments: [Segment], pointSize: CGFloat = 16) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            drawSegmented(in: rect, segments: segments)
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func drawSingle(in rect: NSRect, fraction: Double?, fillColor: NSColor) {
        let px = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = px * 0.36
        let lineWidth = px * 0.14

        let track = arcPath(center: center, radius: radius, startDeg: 90, endDeg: 90 - 360)
        track.lineWidth = lineWidth
        track.lineCapStyle = .round
        NSColor(white: 0.55, alpha: 0.4).setStroke()
        track.stroke()

        guard let fraction, fraction > 0 else { return }

        let fill = arcPath(center: center, radius: radius, startDeg: 90, endDeg: 90 - fraction * 360)
        fill.lineWidth = lineWidth
        fill.lineCapStyle = .round
        fillColor.setStroke()
        fill.stroke()
    }

    private static func drawSegmented(in rect: NSRect, segments: [Segment]) {
        let px = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = px * 0.38
        let lineWidth = px * 0.15

        let spans = GaugeGeometry.segmentSpans(count: segments.count, gapDegrees: 24)
        for (segment, span) in zip(segments, spans) {
            // Faint track for this provider's third of the ring.
            let track = arcPath(center: center, radius: radius, startDeg: span.startDeg, endDeg: span.endDeg)
            track.lineWidth = lineWidth
            track.lineCapStyle = .round
            segment.color.withAlphaComponent(0.24).setStroke()
            track.stroke()

            guard let fraction = segment.fraction, fraction > 0 else { continue }
            let endDeg = span.filledEndDeg(fraction: fraction)
            let fill = arcPath(center: center, radius: radius, startDeg: span.startDeg, endDeg: endDeg)
            fill.lineWidth = lineWidth
            fill.lineCapStyle = .round
            segment.color.setStroke()
            fill.stroke()
        }
    }

    /// Samples an arc as a path by linear angle interpolation — sidesteps
    /// `NSBezierPath.appendArc`'s easily-inverted direction flag, which is what
    /// caused this arc to sweep the wrong way originally. Degrees, math
    /// convention (0 = +x/3 o'clock, 90 = +y/12 o'clock, increasing =
    /// counterclockwise) — mirrors Scripts/icon/render.swift's `arcPath`.
    private static func arcPath(center: CGPoint, radius: CGFloat, startDeg: Double, endDeg: Double) -> NSBezierPath {
        let path = NSBezierPath()
        let steps = 36
        for i in 0...steps {
            let deg = startDeg + (endDeg - startDeg) * Double(i) / Double(steps)
            let rad = deg * .pi / 180
            let point = CGPoint(x: center.x + radius * CGFloat(cos(rad)), y: center.y + radius * CGFloat(sin(rad)))
            if i == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        return path
    }
}
