import SwiftUI
import Charts
import UsageMeterKit

/// The main screen: which day, which project, how much. Click a day to see it.
struct UsageSection: View {
    let ledger: LedgerView
    @Bindable var state: DashboardState
    let insights: [OptimizationInsight]

    @State private var selectedDay: String?
    @State private var hoveredDay: String?
    @State private var open: Set<String> = []

    private struct Segment: Identifiable {
        var day: Date
        var item: UsageItem
        var value: Int
        var id: String { "\(day.timeIntervalSince1970)|\(item.id)" }
    }

    /// The selection, unless a filter moved it out of the period.
    private var day: String? { selectedDay.flatMap { ledger.window.contains($0) ? $0 : nil } }

    var body: some View {
        let current = ledger.current
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                LiveStrip { state.section = .live }
                chartCard(current)
                tiles(current)
                ForEach(insights.prefix(2)) { InsightRow(insight: $0, state: state).card() }
                if insights.count > 2 {
                    Button("All \(insights.count) insights") { state.section = .insights }.buttonStyle(.link)
                }
            }
            .frame(maxWidth: .infinity)
            breakdown(day.map { day in current.filter { $0.day == day } } ?? current)
                .frame(width: 320)
        }
    }

    // MARK: - Chart

    private func segments(_ entries: [UsageEntry]) -> [Segment] {
        var totals: [String: [UsageItem: UsageTotals]] = [:]
        for entry in entries {
            let item = ledger.colors.stacked(state.dimension.item(of: entry))
            totals[entry.day, default: [:]][item, default: UsageTotals()].add(entry)
        }
        let order = ledger.colors.items + [ItemColors.other]
        return ledger.window.days.flatMap { key -> [Segment] in
            guard let date = DayWindow.date(key), let items = totals[key] else { return [] }
            return order.compactMap { item in
                items[item].map { Segment(day: date, item: item, value: $0.value(state.measure)) }
            }
        }
    }

    private func chartCard(_ entries: [UsageEntry]) -> some View {
        let segments = segments(entries)
        let shown = Set(segments.map(\.item))
        let legend = (ledger.colors.items + [ItemColors.other]).filter(shown.contains)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                CardTitle(title: "\(state.measure.label) per day", subtitle: "Click a day to see what it was spent on.")
                Spacer()
                DimensionPicker(dimension: $state.dimension)
            }
            Chart(segments) { segment in
                BarMark(x: .value("Day", segment.day, unit: .day), y: .value(state.measure.label, segment.value))
                    .foregroundStyle(ledger.colors.color(segment.item))
                    .opacity(isDimmed(segment.day) ? 0.35 : 1)
            }
            .chartXScale(domain: xDomain)
            .chartXAxis {
                AxisMarks(values: axisDays) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel { if let n = value.as(Int.self) { Text(Formatting.axisTokens(n)) } }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { location in
                            let key = dayKey(at: location, proxy, geo)
                            selectedDay = key == day ? nil : key
                        }
                        .onContinuousHover { phase in
                            if case .active(let location) = phase { hoveredDay = dayKey(at: location, proxy, geo) } else { hoveredDay = nil }
                        }
                }
            }
            .frame(height: 230)
            .accessibilityLabel("\(state.measure.label) per day, \(state.range.proseLabel)")
            Text(hoverText(entries)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            ColorLegend(items: legend.map { ($0, ledger.colors.color($0)) })
        }
        .card()
    }

    /// About seven labels, none so close to the edge that it would be cut off.
    private var axisDays: [Date] {
        let days = ledger.window.days, step = max(1, days.count / 7)
        return stride(from: 0, to: max(1, days.count - (step > 1 ? step / 2 : 0)), by: step).compactMap { DayWindow.date(days[$0]) }
    }

    private var xDomain: ClosedRange<Date> {
        let start = DayWindow.date(ledger.window.first) ?? Date()
        let end = DayWindow.date(ledger.window.last).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? Date()
        return start...max(start, end)
    }

    private func isDimmed(_ date: Date) -> Bool { day.map { $0 != DayWindow.key(date) } ?? false }

    private func dayKey(at location: CGPoint, _ proxy: ChartProxy, _ geo: GeometryProxy) -> String? {
        guard let anchor = proxy.plotFrame else { return nil }
        let frame = geo[anchor]
        guard frame.contains(location), let date: Date = proxy.value(atX: location.x - frame.minX) else { return nil }
        let key = DayWindow.key(date)
        return ledger.window.contains(key) ? key : nil
    }

    private func hoverText(_ entries: [UsageEntry]) -> String {
        guard let hoveredDay else { return "Point at a day for its total." }
        let groups = entries.filter { $0.day == hoveredDay }.grouped(by: state.dimension, measure: state.measure)
        let total = groups.reduce(0) { $0 + $1.totals.value(state.measure) }
        let top = groups.first.map { ", most on \($0.item.name)" } ?? ""
        return "\(Self.title(hoveredDay)): \(Formatting.tokens(total))\(top)"
    }

    static func title(_ day: String) -> String {
        DayWindow.date(day)?.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) ?? day
    }

    // MARK: - Side panel

    private func breakdown(_ entries: [UsageEntry]) -> some View {
        let groups = entries.grouped(by: state.dimension, measure: state.measure)
        let total = groups.reduce(0) { $0 + $1.totals.value(state.measure) }
        let largest = groups.first?.totals.value(state.measure) ?? 1
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.map(Self.title) ?? state.range.proseLabel.capitalized).font(.headline)
                Spacer()
                if day != nil { Button("Show all days") { selectedDay = nil }.buttonStyle(.link).font(.caption) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Formatting.tokens(total)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                HStack(spacing: 4) {
                    Text(state.measure.label.lowercased())
                    if day == nil { periodChange }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if groups.isEmpty { Text("Nothing was logged.").font(.callout).foregroundStyle(.secondary) }
            ForEach(groups.prefix(14)) { group in
                BreakdownRow(
                    group: group, measure: state.measure, total: total, largest: largest,
                    color: ledger.colors.color(group.item),
                    inside: open.contains(group.id)
                        ? entries.filter { state.dimension.item(of: $0) == group.item }.grouped(by: state.dimension.other, measure: state.measure) : [],
                    isOpen: Binding { open.contains(group.id) } set: { if $0 { open.insert(group.id) } else { open.remove(group.id) } })
            }
            if groups.count > 14 {
                let rest = groups.dropFirst(14).reduce(0) { $0 + $1.totals.value(state.measure) }
                Text("\(groups.count - 14) more, \(Formatting.tokens(rest)) together").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private var periodChange: some View {
        if let previous = ledger.previous, ledger.previousIsComplete {
            let change = UsageChange(item: ItemColors.other, current: UsageTotals(ledger.current),
                                     previous: UsageTotals(ledger.entries.within(previous)))
            Text("·")
            ChangeLabel(change: change.change(state.measure), isNew: false)
            Text("vs the \(previous.days.count) days before")
        }
    }

    private func tiles(_ entries: [UsageEntry]) -> some View {
        let totals = UsageTotals(entries)
        let days = Dictionary(grouping: entries, by: \.day).mapValues { UsageTotals($0).value(state.measure) }
        let sum = days.values.reduce(0, +)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            StatTile(value: Formatting.tokens(days.isEmpty ? 0 : sum / days.count), label: "per active day")
            StatTile(value: "\(days.count) of \(ledger.window.days.count)", label: "days active")
            StatTile(value: Formatting.tokens(totals.contextPerResponse), label: "read per reply")
            StatTile(value: Formatting.tokens(totals.outputPerResponse), label: "written per reply")
        }
    }
}

struct DimensionPicker: View {
    @Binding var dimension: UsageDimension

    var body: some View {
        Picker("Break down by", selection: $dimension) {
            ForEach(UsageDimension.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
}
