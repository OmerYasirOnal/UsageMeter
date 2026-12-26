import SwiftUI
import Charts
import UsageMeterKit

/// One piece of a stacked column, with its place in the stack already worked out.
struct StackSegment: Identifiable {
    var x: Date
    var item: UsageItem
    var value: Int
    var from: Double
    var to: Double
    var id: String { "\(x.timeIntervalSince1970)|\(item.id)" }

    /// Stacks each column in `order` and leaves a hairline between pieces.
    static func stack(_ columns: [(x: Date, values: [UsageItem: Int])], order: [UsageItem]) -> [StackSegment] {
        let peak = columns.map { $0.values.values.reduce(0, +) }.max() ?? 0
        let gap = Double(peak) * 0.006
        return columns.flatMap { column in
            var base = 0.0
            return order.compactMap { item -> StackSegment? in
                guard let value = column.values[item], value > 0 else { return nil }
                let start = base
                base += Double(value)
                // A piece too thin for the gap keeps its full height.
                let inset = start > 0 && Double(value) > gap * 2 ? gap : 0
                return StackSegment(x: column.x, item: item, value: value, from: start + inset, to: base)
            }
        }
    }
}

extension View {
    /// Quiet grid lines and short token labels.
    func tokenAxis() -> some View {
        chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color(nsColor: .separatorColor))
                AxisValueLabel {
                    if let n = value.as(Double.self) { Text(Formatting.axisTokens(Int(n))).foregroundStyle(Color.secondary) }
                }
            }
        }
    }
}

extension View {
    /// About seven dates, each under the middle of its own day, counted back from today.
    func dayAxis(_ window: DayWindow) -> some View {
        let days = window.days, step = max(1, Int((Double(days.count) / 7).rounded(.up)))
        // The last label needs half a label of room on its right.
        let last = days.count - 1 - (days.count > 14 ? max(1, days.count / 30) : 0)
        let noons = stride(from: last, through: 0, by: -step).compactMap { DayWindow.date(days[$0])?.addingTimeInterval(12 * 3600) }
        return chartXAxis {
            AxisMarks(values: noons) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), anchor: .top)
            }
        }
    }
}

/// What a chart says about the place under the pointer.
struct ChartTooltip: View {
    struct Row: Identifiable {
        var color: Color
        var name: String
        var value: String
        var id: String { name }
    }

    static let width: CGFloat = 210
    let title: String
    var total: String?
    let rows: [Row]
    var more: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let total { Text(total).fontWeight(.bold) }
            }
            ForEach(rows) { row in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(row.color).frame(width: 8, height: 8)
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(row.value).fontWeight(.medium)
                }
            }
            if more > 0 { Text("and \(more) more").foregroundStyle(.secondary) }
        }
        .font(.caption).monospacedDigit()
        .padding(9)
        .frame(width: Self.width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.14), radius: 8, y: 2)
        .accessibilityHidden(true)
    }
}

/// Follows the pointer over a chart of days. It keeps the pointer to itself, so
/// moving the mouse redraws this layer and not the chart below.
struct DayHoverLayer<Tooltip: View>: View {
    let proxy: ChartProxy
    let window: DayWindow
    /// Bars fill the whole day; a line marks its middle.
    var highlightsColumn = true
    var onTap: ((String) -> Void)?
    @ViewBuilder let tooltip: (String) -> Tooltip
    @State private var day: String?

    var body: some View {
        GeometryReader { geo in
            let plot = proxy.plotFrame.map { geo[$0] } ?? .zero
            ZStack(alignment: .topLeading) {
                if let day, let span = span(of: day) {
                    let middle = plot.minX + (span.lowerBound + span.upperBound) / 2
                    if highlightsColumn {
                        Rectangle().fill(.primary.opacity(0.07))
                            .frame(width: max(2, span.upperBound - span.lowerBound), height: plot.height)
                            .offset(x: plot.minX + span.lowerBound, y: plot.minY)
                    } else {
                        Rectangle().fill(.secondary.opacity(0.5)).frame(width: 1, height: plot.height)
                            .offset(x: middle, y: plot.minY)
                    }
                    tooltip(day)
                        // Beside the pointer, on whichever side has room.
                        .offset(x: middle + 14 + ChartTooltip.width > geo.size.width ? max(0, middle - 14 - ChartTooltip.width) : middle + 14,
                                y: plot.minY)
                }
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { if let key = key(at: $0, plot) { onTap?(key) } }
                    .onContinuousHover { phase in
                        var key: String?
                        if case .active(let location) = phase { key = self.key(at: location, plot) }
                        if key != day { day = key }
                    }
            }
        }
    }

    private func span(of key: String) -> ClosedRange<CGFloat>? {
        guard let start = DayWindow.date(key), let end = Calendar.current.date(byAdding: .day, value: 1, to: start),
              let a = proxy.position(forX: start), let b = proxy.position(forX: end), a <= b else { return nil }
        return a...b
    }

    private func key(at location: CGPoint, _ plot: CGRect) -> String? {
        guard plot.contains(location), let date: Date = proxy.value(atX: location.x - plot.minX) else { return nil }
        let key = DayWindow.key(date)
        return window.contains(key) ? key : nil
    }
}

/// The shape of a number over time, without axes. The value beside it is the label.
struct Sparkline: View {
    let values: [Double]
    var color: Color = Theme.accent

    var body: some View {
        GeometryReader { geo in
            let points = points(in: geo.size)
            if let first = points.first, let last = points.last, points.count > 1 {
                Path { path in
                    path.addLines(points)
                    path.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                    path.addLine(to: CGPoint(x: first.x, y: geo.size.height))
                }
                .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { $0.addLines(points) }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                Circle().fill(color).frame(width: 5, height: 5).position(last)
            }
        }
        .accessibilityHidden(true)
    }

    private func points(in size: CGSize) -> [CGPoint] {
        let peak = max(values.max() ?? 0, .leastNonzeroMagnitude)
        let step = (size.width - 5) / CGFloat(max(1, values.count - 1))
        return values.enumerated().map { CGPoint(x: CGFloat($0) * step, y: 3 + (size.height - 4) * (1 - $1 / peak)) }
    }
}

/// Two numbers as bars that grow away from the label between them.
struct DuelRow: View {
    let label: String
    let left: (value: Double, text: String)
    let right: (value: Double, text: String)
    let colors: [Color]

    var body: some View {
        let peak = max(left.value, right.value, .leastNonzeroMagnitude)
        HStack(spacing: 10) {
            Text(left.text).fontWeight(.semibold).frame(width: 62, alignment: .trailing)
            bar(left.value / peak, colors[0], .trailing)
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 116)
            bar(right.value / peak, colors[1], .leading)
            Text(right.text).fontWeight(.semibold).frame(width: 62, alignment: .leading)
        }
        .font(.callout).monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(left.text) against \(right.text)")
    }

    private func bar(_ share: Double, _ color: Color, _ side: Alignment) -> some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: max(share > 0 ? 2 : 0, geo.size.width * share))
                .frame(maxWidth: .infinity, alignment: side)
        }
        .frame(height: 10)
    }
}
