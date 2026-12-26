import AppKit
import SwiftUI

/// The popover's three-quarter dial, filled to what is left of a limit, with marks where
/// the warning (one) and critical (two) steps begin and a dot at the end of the filled part.
///
/// Drawn with Core Animation layers on purpose: the sweep then runs in the system's
/// render server, while a SwiftUI animation recomputes the view on every frame.
struct FocusDial: NSViewRepresentable {
    var fraction: Double
    var color: Color
    var animated: Bool

    func makeNSView(context: Context) -> DialView { DialView() }

    func updateNSView(_ view: DialView, context: Context) {
        view.animated = animated
        view.show(min(1, max(0, fraction)), color: NSColor(color))
    }

    final class DialView: VisibilityTrackingView {
        var animated = true

        private static let lineWidth: CGFloat = 13
        private static let startDegrees: CGFloat = 225   // bottom left, math convention
        private static let sweepDegrees: CGFloat = 270   // clockwise from there

        private let track = CAShapeLayer()
        private let fill = CAShapeLayer()
        private let pointer = CALayer()                  // turns about the center
        private let dot = CAShapeLayer()
        private let warningMark = CAShapeLayer()
        private let criticalMarks = CAShapeLayer()

        private var fraction: Double = 0
        private var color = NSColor.clear

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for shape in [track, fill] {
                shape.fillColor = nil
                shape.lineWidth = Self.lineWidth
                shape.lineCap = .round
            }
            for marks in [warningMark, criticalMarks] { marks.lineWidth = 2 }
            dot.path = CGPath(ellipseIn: CGRect(x: -3.5, y: -3.5, width: 7, height: 7), transform: nil)
            dot.fillColor = NSColor.white.cgColor
            pointer.addSublayer(dot)
            for part in [track, fill, pointer, warningMark, criticalMarks] { layer?.addSublayer(part) }
        }

        required init?(coder: NSCoder) { fatalError("not used from a nib") }

        func show(_ new: Double, color newColor: NSColor) {
            let old = fraction
            (fraction, color) = (new, newColor)
            applyColors()
            place(new)
            if animated, old != new, window?.isVisible == true { sweep(from: old, to: new) }
        }

        /// Fills from empty each time the popover opens.
        override func visibilityChanged(_ visible: Bool) {
            guard animated else { return place(fraction) }
            if visible {
                place(fraction)
                sweep(from: 0, to: fraction)
            } else {
                place(0)
            }
        }

        override func layout() {
            super.layout()
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let radius = (min(bounds.width, bounds.height) - Self.lineWidth) / 2 - 5
            guard radius > 0 else { return }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let arc = CGMutablePath()
            arc.addArc(center: center, radius: radius, startAngle: radians(at: 0), endAngle: radians(at: 1), clockwise: true)
            for shape in [track, fill] {
                shape.frame = bounds
                shape.path = arc
            }
            // Not `frame`: it is undefined once the layer is turned.
            pointer.bounds = bounds
            pointer.position = center
            dot.position = point(at: 0, center: center, radius: radius)

            func marks(_ fractions: [Double]) -> CGPath {
                let path = CGMutablePath()
                for fraction in fractions {
                    path.move(to: point(at: fraction, center: center, radius: radius + Self.lineWidth / 2 + 3))
                    path.addLine(to: point(at: fraction, center: center, radius: radius + Self.lineWidth / 2 + 9))
                }
                return path
            }
            warningMark.path = marks([0.25])
            criticalMarks.path = marks([0.09, 0.11])
            CATransaction.commit()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            applyColors()
        }

        private func applyColors() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                track.strokeColor = NSColor.quaternaryLabelColor.cgColor
                fill.strokeColor = color.cgColor
                warningMark.strokeColor = NSColor(Theme.warning).cgColor
                criticalMarks.strokeColor = NSColor(Theme.danger).cgColor
                CATransaction.commit()
            }
        }

        /// The resting state for a value; `sweep` animates on top of it.
        private func place(_ value: Double) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.strokeEnd = value
            fill.isHidden = value <= 0.001
            pointer.isHidden = value <= 0.001
            pointer.setValue(turn(for: value), forKeyPath: "transform.rotation.z")
            CATransaction.commit()
        }

        private func sweep(from old: Double, to new: Double) {
            func spring(_ keyPath: String, from: CGFloat, to: CGFloat) -> CASpringAnimation {
                let animation = CASpringAnimation(perceptualDuration: 0.6, bounce: 0.15)
                animation.keyPath = keyPath
                animation.fromValue = from
                animation.toValue = to
                animation.duration = animation.settlingDuration
                return animation
            }
            fill.isHidden = false
            pointer.isHidden = false
            fill.add(spring("strokeEnd", from: old, to: new), forKey: "sweep")
            pointer.add(spring("transform.rotation.z", from: turn(for: old), to: turn(for: new)), forKey: "sweep")
        }

        private func turn(for fraction: Double) -> CGFloat {
            -Self.sweepDegrees * CGFloat(fraction) * .pi / 180
        }

        private func radians(at fraction: Double) -> CGFloat {
            (Self.startDegrees - Self.sweepDegrees * CGFloat(fraction)) * .pi / 180
        }

        private func point(at fraction: Double, center: CGPoint, radius: CGFloat) -> CGPoint {
            CGPoint(x: center.x + radius * cos(radians(at: fraction)), y: center.y + radius * sin(radians(at: fraction)))
        }
    }
}
