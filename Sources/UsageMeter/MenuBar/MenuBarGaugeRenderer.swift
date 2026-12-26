import AppKit
import UsageMeterKit

/// Renders the gauge to an `NSImage`. A live SwiftUI `Canvas` does not work inside
/// a `MenuBarExtra` label: AppKit snapshots the label and `Canvas` draws blank.
/// Without a fill color the image is a template, which macOS tints to suit the menu bar.
///
/// The same dial as in the popover, three quarters of a circle. The mark inside it
/// says how urgent the limit is without color: a dot, a triangle from 75%, an
/// exclamation mark from 90%. It is drawn once per change and never animated.
enum MenuBarGaugeRenderer {
    /// `level` nil leaves the dial empty inside: it then shows time, not a limit.
    static func render(fraction: Double?, level: LimitLevel?, fillColor: NSColor?, pointSize: CGFloat = 16) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            draw(in: rect, fraction: fraction, level: level, fillColor: fillColor)
            return true
        }
        image.isTemplate = fillColor == nil
        return image
    }

    private static func draw(in rect: NSRect, fraction: Double?, level: LimitLevel?, fillColor: NSColor?) {
        let px = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY - px * 0.04)
        let radius = px * 0.40
        let lineWidth = px * 0.12

        let track = arcPath(center: center, radius: radius, fraction: 1)
        track.lineWidth = lineWidth
        track.lineCapStyle = .round
        (fillColor == nil ? NSColor.black.withAlphaComponent(0.3) : NSColor(white: 0.55, alpha: 0.4)).setStroke()
        track.stroke()

        let ink = fillColor ?? .black
        if let fraction, fraction > 0 {
            let fill = arcPath(center: center, radius: radius, fraction: min(1, fraction))
            fill.lineWidth = lineWidth
            fill.lineCapStyle = .round
            ink.setStroke()
            fill.stroke()
        }

        ink.setFill()
        switch level {
        case nil:
            break
        case .normal:
            circle(center, radius: px * 0.125).fill()
        case .warning:
            let triangle = NSBezierPath()
            triangle.move(to: CGPoint(x: center.x, y: center.y + px * 0.20))
            triangle.line(to: CGPoint(x: center.x + px * 0.20, y: center.y - px * 0.15))
            triangle.line(to: CGPoint(x: center.x - px * 0.20, y: center.y - px * 0.15))
            triangle.close()
            triangle.fill()
        case .critical:
            NSBezierPath(rect: NSRect(x: center.x - px * 0.065, y: center.y - px * 0.04,
                                      width: px * 0.13, height: px * 0.28)).fill()
            circle(CGPoint(x: center.x, y: center.y - px * 0.15), radius: px * 0.075).fill()
        }
    }

    private static func circle(_ center: CGPoint, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// Clockwise from bottom left over the top, sampled as a path: `NSBezierPath.appendArc`'s
    /// direction flag is easy to get backwards. Degrees, math convention (0 = 3 o'clock).
    private static func arcPath(center: CGPoint, radius: CGFloat, fraction: Double) -> NSBezierPath {
        let path = NSBezierPath()
        let steps = 36
        for i in 0...steps {
            let rad = (225 - 270 * fraction * Double(i) / Double(steps)) * .pi / 180
            let point = CGPoint(x: center.x + radius * CGFloat(cos(rad)), y: center.y + radius * CGFloat(sin(rad)))
            if i == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        return path
    }
}
