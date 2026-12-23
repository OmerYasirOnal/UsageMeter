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

/// Hero 3-segment circular ring summarizing Claude, ChatGPT, and AGY usage via
/// `GaugeGeometry.segmentSpans(count: 3, gapDegrees: 20)`. Each arc animates in
/// with a staggered spring delay and responds smoothly to hover.
struct MultiProviderRingView: View {
    let claudePercent: Double?
    let chatGPTPercent: Double?
    let agyPercent: Double?
    var size: CGFloat = 112

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedFractions: [Double] = [0, 0, 0]
    @State private var hoveredProvider: AIProvider?

    private static let providers: [AIProvider] = [.claude, .chatgpt, .antigravity]
    private static let staggerDelays: [Double] = [0.0, 0.08, 0.16]
    private static let gapDegrees: Double = 20
    private static let spans = GaugeGeometry.segmentSpans(count: 3, gapDegrees: gapDegrees)

    private var percents: [Double?] {
        [sanitized(claudePercent), sanitized(chatGPTPercent), sanitized(agyPercent)]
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

    private var averagePercent: Double? {
        guard !activePercents.isEmpty else { return nil }
        return activePercents.reduce(0, +) / Double(activePercents.count)
    }

    var body: some View {
        ZStack {
            ForEach(Array(Self.providers.enumerated()), id: \.element.id) { index, provider in
                let span = Self.spans[index]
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
                    fraction: animatedFractions[index]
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
        .onChange(of: claudePercent) { _, _ in syncFraction(at: 0, value: claudePercent) }
        .onChange(of: chatGPTPercent) { _, _ in syncFraction(at: 1, value: chatGPTPercent) }
        .onChange(of: agyPercent) { _, _ in syncFraction(at: 2, value: agyPercent) }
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
           let index = Self.providers.firstIndex(of: hovered) {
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
            return (title: "PEAK", valueText: "--", subtitle: "NO DATA", accent: nil)
        }

        let avgSubtitle: String? = (activePercents.count >= 2 && size >= 92)
            ? averagePercent.map { "AVG \(Int($0.rounded()))%" }
            : nil

        return (
            title: "PEAK",
            valueText: "\(Int(peak.rounded()))%",
            subtitle: avgSubtitle,
            accent: nil
        )
    }

    private func sanitized(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return max(0, value)
    }

    private func syncAllFractions() {
        for index in Self.providers.indices {
            syncFraction(at: index, value: percents[index])
        }
    }

    private func syncFraction(at index: Int, value: Double?) {
        let target = sanitized(value).map(GaugeGeometry.fillFraction(percent:)) ?? 0
        if reduceMotion {
            animatedFractions[index] = target
        } else {
            let delay = Self.staggerDelays[index]
            withAnimation(.spring(response: 0.72, dampingFraction: 0.8).delay(delay)) {
                animatedFractions[index] = target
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

        guard distance >= minHitRadius, distance <= maxHitRadius else {
            return nil
        }

        // Convert SwiftUI Y-down offset to math angle (90 deg = 12 o'clock, decreasing clockwise).
        let mathDeg = atan2(-dy, dx) * 180.0 / .pi
        var clockwiseOffset = (90.0 - mathDeg).truncatingRemainder(dividingBy: 360.0)
        if clockwiseOffset < 0 {
            clockwiseOffset += 360.0
        }
        let slotIndex = min(Self.providers.count - 1, max(0, Int(clockwiseOffset / 120.0)))
        return Self.providers[slotIndex]
    }

    private var accessibilitySummary: String {
        let parts = zip(Self.providers, percents).map { provider, value in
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

// MARK: - AnimatedStackedBar

/// Proportional stacked horizontal bar with spring reveal, hover focus dimming,
/// and a compact inline pill caption displaying `label · detail`.
struct AnimatedStackedBar: View {
    struct Segment: Identifiable, Sendable, Equatable {
        let id: String
        let label: String
        let value: Double
        let color: Color
        let detail: String

        init(id: String, label: String, value: Double, color: Color, detail: String) {
            self.id = id
            self.label = label
            self.value = value
            self.color = color
            self.detail = detail
        }
    }

    let segments: [Segment]
    var height: CGFloat = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var hoveredID: String?

    private var visibleSegments: [Segment] {
        segments.filter { $0.value.isFinite && $0.value > 0 }
    }

    private var totalValue: Double {
        visibleSegments.reduce(0) { $0 + $1.value }
    }

    private var hoveredSegment: Segment? {
        guard let hoveredID else { return nil }
        return visibleSegments.first { $0.id == hoveredID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            barTrack

            captionRow
        }
        .onAppear {
            if reduceMotion {
                revealed = true
            } else {
                withAnimation(.spring(response: 0.65, dampingFraction: 0.84)) {
                    revealed = true
                }
            }
        }
        .onChange(of: visibleSegments.map(\.id)) { _, ids in
            if let hoveredID, !ids.contains(hoveredID) {
                self.hoveredID = nil
            }
        }
    }

    private var barTrack: some View {
        GeometryReader { geo in
            let active = visibleSegments
            let total = totalValue
            let spacing: CGFloat = active.count > 1 ? 2 : 0
            let usableWidth = max(0, geo.size.width - CGFloat(max(0, active.count - 1)) * spacing)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.heatEmpty)

                if total > 0 {
                    HStack(spacing: spacing) {
                        ForEach(active) { segment in
                            let share = segment.value / total
                            let targetWidth = max(0, usableWidth * share)
                            let isHovered = hoveredID == segment.id
                            let isDimmed = hoveredID != nil && !isHovered

                            RoundedRectangle(cornerRadius: min(3, height / 3), style: .continuous)
                                .fill(segment.color)
                                .overlay {
                                    if isHovered {
                                        Color.white.opacity(0.14)
                                    }
                                }
                                .frame(width: revealed ? targetWidth : 0, height: height)
                                .opacity(isDimmed ? 0.45 : 1)
                                .contentShape(Rectangle())
                                .onHover { hovering in
                                    updateHover(segmentID: hovering ? segment.id : nil, currentID: segment.id)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(segment.label), \(segment.detail)")
                        }
                    }
                    .clipShape(Capsule())
                    .animation(reduceMotion ? nil : .spring(response: 0.65, dampingFraction: 0.84), value: active)
                }
            }
        }
        .frame(height: height)
    }

    private var captionRow: some View {
        ZStack(alignment: .leading) {
            if let segment = hoveredSegment {
                HStack(spacing: 5) {
                    Circle()
                        .fill(segment.color)
                        .frame(width: 6, height: 6)

                    Text("\(segment.label) · \(segment.detail)")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    segment.color.opacity(0.14),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(segment.color.opacity(0.28), lineWidth: 1)
                )
                .id(segment.id)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.96, anchor: .leading))
                )
            }
        }
        .frame(height: 20, alignment: .leading)
        .allowsHitTesting(false)
    }

    private func updateHover(segmentID: String?, currentID: String) {
        let next: String?
        if let segmentID {
            next = segmentID
        } else if hoveredID == currentID {
            next = nil
        } else {
            return
        }
        if reduceMotion {
            hoveredID = next
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                hoveredID = next
            }
        }
    }
}

// MARK: - BreathingDot

/// Live status indicator dot with a gentle expanding halo ring driven strictly
/// by SwiftUI's `repeatForever` animation (zero `Timer` instances).
struct BreathingDot: View {
    let color: Color
    var size: CGFloat = 7
    var active: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    private var shouldAnimate: Bool {
        active && !reduceMotion
    }

    var body: some View {
        ZStack {
            if shouldAnimate {
                Circle()
                    .stroke(color, lineWidth: max(1, size * 0.2))
                    .frame(width: size, height: size)
                    .scaleEffect(isPulsing ? 2.2 : 1.0)
                    .opacity(isPulsing ? 0 : 0.65)
                    .animation(
                        .easeOut(duration: 1.8).repeatForever(autoreverses: false),
                        value: isPulsing
                    )
                    .onAppear {
                        isPulsing = true
                    }
                    .onDisappear {
                        isPulsing = false
                    }
                    .allowsHitTesting(false)
            }

            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - InteractiveCardModifier

/// Matches UsageMeter's `.card()` styling and adds a crisp hover border tint,
/// subtle inner wash, and soft shadow lift.
struct InteractiveCardModifier: ViewModifier {
    var accent: Color? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var tint: Color {
        accent ?? Theme.accent
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)

        content
            .padding(12)
            .background {
                shape
                    .fill(Color(nsColor: .quaternarySystemFill))
                    .overlay {
                        shape.fill(tint.opacity(isHovered ? 0.03 : 0))
                    }
                    .shadow(
                        color: isHovered ? tint.opacity(0.16) : .clear,
                        radius: isHovered ? 10 : 0,
                        x: 0,
                        y: isHovered ? 4 : 0
                    )
            }
            .overlay(
                shape.strokeBorder(
                    isHovered ? tint.opacity(0.35) : Color(nsColor: .separatorColor).opacity(0.6),
                    lineWidth: 1
                )
            )
            .onHover { hovering in
                if reduceMotion {
                    isHovered = hovering
                } else {
                    withAnimation(.easeOut(duration: 0.18)) {
                        isHovered = hovering
                    }
                }
            }
    }
}

extension View {
    func interactiveCard(accent: Color? = nil) -> some View {
        modifier(InteractiveCardModifier(accent: accent))
    }
}
