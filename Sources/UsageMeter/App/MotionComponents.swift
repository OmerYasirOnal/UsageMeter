import SwiftUI
import UsageMeterKit

// MARK: - AnimatedArcGauge

/// A compact circular progress gauge with a smooth spring fill and numeric roll
/// transition. Respects `accessibilityReduceMotion` and uses no timers.
struct AnimatedArcGauge: View {
    let percent: Double
    let color: Color
    var size: CGFloat = 68
    var lineWidth: CGFloat = 7
    var label: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedFraction: Double = 0

    private var clampedPercent: Double {
        guard percent.isFinite else { return 0 }
        return max(0, percent)
    }

    private var displayPercent: Int {
        Int(clampedPercent.rounded())
    }

    private var targetFraction: Double {
        guard percent.isFinite else { return 0 }
        return GaugeGeometry.fillFraction(percent: percent)
    }

    private var fillAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.82)
    }

    private var arcGradient: AngularGradient {
        AngularGradient(
            gradient: Gradient(colors: [
                color.opacity(0.72),
                color.opacity(0.92),
                color
            ]),
            center: .center,
            startAngle: .degrees(-10),
            endAngle: .degrees(350)
        )
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.16), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: animatedFraction)
                .stroke(
                    arcGradient,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .opacity(animatedFraction > 0.001 ? 1 : 0)

            VStack(spacing: 1) {
                Text("\(displayPercent)%")
                    .font(.system(size: max(11, size * 0.24), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(fillAnimation, value: displayPercent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                if let label, !label.isEmpty {
                    Text(label)
                        .font(.system(size: max(8, size * 0.13), weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(.horizontal, lineWidth + 4)
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .onAppear {
            syncFraction(targetFraction)
        }
        .onChange(of: targetFraction) { _, newValue in
            syncFraction(newValue)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.map { "\($0), \(displayPercent) percent" } ?? "\(displayPercent) percent")
        .accessibilityValue("\(displayPercent)%")
    }

    private func syncFraction(_ value: Double) {
        if reduceMotion {
            animatedFraction = value
        } else {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.82)) {
                animatedFraction = value
            }
        }
    }
}

// MARK: - MultiProviderRingView

/// Ring summarizing each visible provider's binding limit, one arc per provider.
struct MultiProviderRingView: View {
    struct Entry: Equatable {
        let provider: AIProvider
        let percent: Double?
    }

    let entries: [Entry]
    var size: CGFloat = 112

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedFractions: [AIProvider: Double] = [:]
    @State private var hoveredProvider: AIProvider?

    private var providers: [AIProvider] { entries.map(\.provider) }
    private var percents: [Double?] { entries.map { sanitized($0.percent) } }
    private var spans: [GaugeGeometry.SegmentSpan] {
        GaugeGeometry.segmentSpans(count: entries.count, gapDegrees: entries.count > 1 ? 20 : 0)
    }

    private var lineWidth: CGFloat {
        max(6, size * 0.09)
    }

    private var hoverExpansion: CGFloat {
        2
    }

    private var ringRadius: CGFloat {
        max(1, (size - (lineWidth + hoverExpansion)) / 2)
    }

    private var activePercents: [Double] {
        percents.compactMap { $0 }
    }

    private var peakPercent: Double? {
        activePercents.max()
    }

    var body: some View {
        ZStack {
            ForEach(Array(providers.enumerated()), id: \.element.id) { index, provider in
                let span = spans[index]
                let color = Theme.providerColor(provider)
                let isHovered = hoveredProvider == provider
                let isDimmed = hoveredProvider != nil && !isHovered
                let strokeWidth = isHovered ? lineWidth + hoverExpansion : lineWidth

                RingArcShape(startDeg: span.startDeg, endDeg: span.endDeg, fraction: 1)
                    .stroke(
                        color.opacity(isHovered ? 0.28 : 0.16),
                        style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                    )
                    .opacity(isDimmed ? 0.45 : 1)

                RingArcShape(
                    startDeg: span.startDeg,
                    endDeg: span.endDeg,
                    fraction: animatedFractions[provider] ?? 0
                )
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                )
                .shadow(
                    color: isHovered ? color.opacity(0.35) : .clear,
                    radius: isHovered ? 5 : 0
                )
                .opacity(isDimmed ? 0.4 : 1)
            }

            centerReadout
                .padding(lineWidth + hoverExpansion + 8)
                .allowsHitTesting(false)
        }
        .padding((lineWidth + hoverExpansion) / 2)
        .frame(width: size, height: size)
        .contentShape(Circle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            handleHover(phase)
        }
        .onAppear {
            syncAllFractions()
        }
        .onChange(of: entries) { _, _ in syncAllFractions() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    @ViewBuilder
    private var centerReadout: some View {
        let readout = currentReadout

        VStack(spacing: 1) {
            HStack(spacing: 3) {
                if let dotColor = readout.accent {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 5, height: 5)
                }
                Text(readout.title)
                    .font(.system(size: max(8, size * 0.088), weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(readout.accent ?? .secondary)
                    .lineLimit(1)
            }

            Text(readout.valueText)
                .font(.system(size: max(14, size * 0.23), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            if let subtitle = readout.subtitle {
                Text(subtitle)
                    .font(.system(size: max(8, size * 0.082), weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hoveredProvider)
    }

    private var currentReadout: (title: String, valueText: String, subtitle: String?, accent: Color?) {
        if let hovered = hoveredProvider,
           let index = providers.firstIndex(of: hovered) {
            let value = percents[index]
            let color = Theme.providerColor(hovered)
            return (
                title: hovered.displayName.uppercased(),
                valueText: value.map { "\(Int($0.rounded()))%" } ?? "--",
                subtitle: value == nil ? "NO DATA" : "USED",
                accent: color
            )
        }

        guard let peak = peakPercent else {
            return (title: "HIGHEST", valueText: "--", subtitle: "NO DATA", accent: nil)
        }

        return (
            title: "HIGHEST",
            valueText: "\(Int(peak.rounded()))%",
            subtitle: nil,
            accent: nil
        )
    }

    private func sanitized(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return max(0, value)
    }

    private func syncAllFractions() {
        for (index, entry) in entries.enumerated() {
            let target = sanitized(entry.percent).map(GaugeGeometry.fillFraction(percent:)) ?? 0
            withAnimation(reduceMotion ? nil : .spring(response: 0.72, dampingFraction: 0.8).delay(Double(index) * 0.08)) {
                animatedFractions[entry.provider] = target
            }
        }
    }

    private func handleHover(_ phase: HoverPhase) {
        let next: AIProvider?
        switch phase {
        case .active(let location):
            next = provider(at: location)
        case .ended:
            next = nil
        }
        guard next != hoveredProvider else { return }
        if reduceMotion {
            hoveredProvider = next
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                hoveredProvider = next
            }
        }
    }

    private func provider(at location: CGPoint) -> AIProvider? {
        let center = CGPoint(x: size / 2, y: size / 2)
        let dx = location.x - center.x
        let dy = location.y - center.y
        let distance = hypot(dx, dy)
        let halfStroke = (lineWidth + hoverExpansion) / 2
        let minHitRadius = max(12, ringRadius - halfStroke - 8)
        let maxHitRadius = ringRadius + halfStroke + 8

        guard !providers.isEmpty, distance >= minHitRadius, distance <= maxHitRadius else {
            return nil
        }

        // Convert SwiftUI Y-down offset to math angle (90 deg = 12 o'clock, decreasing clockwise).
        let mathDeg = atan2(-dy, dx) * 180.0 / .pi
        var clockwiseOffset = (90.0 - mathDeg).truncatingRemainder(dividingBy: 360.0)
        if clockwiseOffset < 0 {
            clockwiseOffset += 360.0
        }
        let slotIndex = min(providers.count - 1, max(0, Int(clockwiseOffset / (360.0 / Double(max(1, providers.count))))))
        return providers[slotIndex]
    }

    private var accessibilitySummary: String {
        let parts = zip(providers, percents).map { provider, value in
            if let value {
                return "\(provider.displayName) \(Int(value.rounded())) percent"
            }
            return "\(provider.displayName) no data"
        }
        return "Provider usage ring. " + parts.joined(separator: ", ")
    }
}

private struct RingArcShape: Shape {
    let startDeg: Double
    let endDeg: Double
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(1, max(0, fraction))
        guard clamped > 0.001 else { return Path() }
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let filledEndDeg = startDeg + (endDeg - startDeg) * clamped
        var path = Path()
        // SwiftUI's Y-axis points downward, so negating math degrees and passing
        // clockwise: false traces the arc clockwise from 12 o'clock.
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(-startDeg),
            endAngle: .degrees(-filledEndDeg),
            clockwise: false
        )
        return path
    }
}
