import SwiftUI
import Charts
import UsageMeterKit

/// The main screen: which day, which project, how much. Click a day to see it.
struct UsageSection: View {
    let ledger: LedgerView
    @Bindable var state: DashboardState
    let visible: [AIProvider]

    @State private var selectedDay: String?
    @State private var open: Set<String> = []

    /// The selection, unless a filter moved it out of the period.
    private var day: String? { selectedDay.flatMap { ledger.window.contains($0) ? $0 : nil } }

    var body: some View {
        let current = ledger.current
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                LiveStrip { state.section = .live }
                DayChart(ledger: ledger, measure: state.measure, rangeLabel: state.range.proseLabel,
                         dimension: $state.dimension, selectedDay: $selectedDay)
                tiles(current)
                InsightPreview(state: state, visible: visible)
            }
            .frame(maxWidth: .infinity)
            breakdown(day.map { day in current.filter { $0.day == day } } ?? current)
                .frame(width: 320)
        }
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
                dayStepper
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

    /// The same as clicking a bar, for the keyboard and VoiceOver.
    private var dayStepper: some View {
        HStack(spacing: 2) {
            Button("Previous day", systemImage: "chevron.left") { selectedDay = ledger.activeDay(from: day, by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .help("Previous day (⌘←)")
            Button("Next day", systemImage: "chevron.right") { selectedDay = ledger.activeDay(from: day, by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .help("Next day (⌘→)")
        }
        .labelStyle(.iconOnly).buttonStyle(.borderless).controlSize(.small)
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
        let byDay = Dictionary(grouping: entries, by: \.day).mapValues { UsageTotals($0) }
        let days = ledger.window.days.compactMap { byDay[$0] }
        let sum = days.reduce(0) { $0 + $1.value(state.measure) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            StatTile(value: Formatting.tokens(days.isEmpty ? 0 : sum / days.count), label: "per active day")
            StatTile(value: "\(days.count) of \(ledger.window.days.count)", label: "days active")
            StatTile(value: Formatting.tokens(totals.contextPerResponse), label: "read per reply",
                     trend: days.map { Double($0.contextPerResponse) })
            StatTile(value: Formatting.tokens(totals.outputPerResponse), label: "written per reply",
                     trend: days.map { Double($0.outputPerResponse) })
        }
    }
}

/// Stacked days. Apart from the section, so opening a row beside it doesn't redraw it.
struct DayChart: View {
    let ledger: LedgerView
    let measure: UsageMeasure
    let rangeLabel: String
    @Binding var dimension: UsageDimension
    @Binding var selectedDay: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Day → the items in it, folded into the seven colors and "Other".
        let days = Dictionary(grouping: ledger.current, by: \.day)
        let order = ledger.colors.items + [ItemColors.other]
        let columns = ledger.window.days.compactMap { key -> (x: Date, values: [UsageItem: Int])? in
            guard let date = DayWindow.date(key), let entries = days[key] else { return nil }
            var values: [UsageItem: Int] = [:]
            for group in entries.grouped(by: dimension, measure: measure) {
                values[ledger.colors.stacked(group.item), default: 0] += group.totals.value(measure)
            }
            return (date, values)
        }
        let segments = StackSegment.stack(columns, order: order)
        let shown = Set(segments.map(\.item))
        let sums = columns.map { $0.values.values.reduce(0, +) }.filter { $0 > 0 }
        let average = sums.isEmpty ? 0 : sums.reduce(0, +) / sums.count

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                CardTitle(title: "\(measure.label) per day", subtitle: "Click a day to see what it was spent on.")
                Spacer()
                if sums.count > 2 {
                    HStack(spacing: 5) {
                        Line().stroke(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])).frame(width: 18, height: 1)
                        Text("Average \(Formatting.tokens(average))").monospacedDigit()
                    }
                    .font(.caption).foregroundStyle(.secondary).fixedSize().padding(.top, 5).padding(.trailing, 6)
                }
                DimensionPicker(dimension: $dimension)
            }
            Chart {
                ForEach(segments) { segment in
                    BarMark(x: .value("Day", segment.x, unit: .day), yStart: .value(measure.label, segment.from),
                            yEnd: .value(measure.label, segment.to), width: .ratio(0.74))
                        .foregroundStyle(ledger.colors.color(segment.item))
                        .cornerRadius(2)
                        .opacity(isDimmed(segment.x) ? 0.3 : 1)
                }
                if sums.count > 2 {
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartXScale(domain: xDomain)
            .dayAxis(ledger.window)
            .tokenAxis()
            .chartOverlay { proxy in
                DayHoverLayer(proxy: proxy, window: ledger.window, onTap: { selectedDay = $0 == selectedDay ? nil : $0 }) { key in
                    tooltip(key, days[key] ?? [])
                }
            }
            .frame(height: 250)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: selectedDay)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(measure.label) per day, \(rangeLabel)")
            .accessibilityValue(spoken(days, average: average))
            .accessibilityAdjustableAction { direction in
                selectedDay = ledger.activeDay(from: selectedDay, by: direction == .increment ? 1 : -1)
            }
            ColorLegend(items: order.filter(shown.contains).map { ($0, ledger.colors.color($0)) })
        }
        .card()
    }

    /// What the bars show, in words: the selected day, or the whole range.
    private func spoken(_ days: [String: [UsageEntry]], average: Int) -> String {
        if let selectedDay, ledger.window.contains(selectedDay) {
            let groups = (days[selectedDay] ?? []).grouped(by: dimension, measure: measure)
            let parts = groups.prefix(5).map { "\($0.item.name) \(Formatting.tokens($0.totals.value(measure)))" }
            return "\(UsageSection.title(selectedDay)): " + (parts.isEmpty ? "nothing" : parts.joined(separator: ", "))
        }
        let totals = days.mapValues { UsageTotals($0).value(measure) }
        guard let peak = totals.max(by: { $0.value < $1.value }) else { return "No usage" }
        return "Average \(Formatting.tokens(average)) per active day, most on \(UsageSection.title(peak.key)) with \(Formatting.tokens(peak.value))"
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }

    private func tooltip(_ key: String, _ entries: [UsageEntry]) -> some View {
        let groups = entries.grouped(by: dimension, measure: measure)
        return ChartTooltip(
            title: key == ledger.window.last ? "Today so far" : UsageSection.title(key),
            total: Formatting.tokens(groups.reduce(0) { $0 + $1.totals.value(measure) }),
            rows: groups.prefix(5).map { .init(color: ledger.colors.color($0.item), name: $0.item.name, value: Formatting.tokens($0.totals.value(measure))) },
            more: max(0, groups.count - 5))
    }

    private var xDomain: ClosedRange<Date> {
        let start = DayWindow.date(ledger.window.first) ?? Date()
        let end = DayWindow.date(ledger.window.last).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? Date()
        return start...max(start, end)
    }

    private func isDimmed(_ date: Date) -> Bool {
        selectedDay.map { ledger.window.contains($0) && $0 != DayWindow.key(date) } ?? false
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
