import SwiftUI
import Charts
import UsageMeterKit

/// This period against the one before, and any two projects or models side by side.
struct CompareSection: View {
    let ledger: LedgerView
    @Bindable var state: DashboardState
    /// Only the usage where both sides worked on the same thing.
    @State private var sharedOnly = false

    // Two series, so the first two categorical slots; names are always shown.
    private static let sides = [Color(light: 0x257DE0, dark: 0x338CED), Color(light: 0xF47230, dark: 0xE76624)]

    private var changes: [UsageChange] {
        ledger.entries.changes(by: state.dimension, from: ledger.previous ?? DayWindow(days: []), to: ledger.window, measure: state.measure)
    }

    /// The user's picks; the two largest until there are any.
    private func sides(_ changes: [UsageChange]) -> [UsageItem] {
        let picked = state.picked.filter { item in changes.contains { $0.item == item } }
        let rest = changes.map(\.item).filter { !picked.contains($0) }
        return Array((picked + rest).prefix(2))
    }

    var body: some View {
        let changes = changes
        let sides = sides(changes)
        periods(changes, sides)
        if sides.count == 2 { headToHead(sides[0], sides[1]) }
    }

    // MARK: - Periods

    private func periods(_ changes: [UsageChange], _ sides: [UsageItem]) -> some View {
        let largest = max(1, changes.map { max($0.current.value(state.measure), $0.previous.value(state.measure)) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                CardTitle(title: ledger.previous == nil ? "All time" : "\(state.range.proseLabel.capitalized) against the \(ledger.window.days.count) days before",
                          subtitle: "Click two rows to put them side by side below.")
                Spacer()
                DimensionPicker(dimension: $state.dimension)
            }
            if ledger.previous != nil, !ledger.previousIsComplete, let oldest = ledger.oldestDay.flatMap({ DayWindow.date($0) }) {
                Label("The logs start on \(oldest.formatted(.dateTime.month(.abbreviated).day())), so the earlier period is incomplete.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if ledger.previous != nil {
                HStack(spacing: 12) {
                    swatch(Theme.accent, "This period")
                    swatch(ItemColors.otherColor, "Before")
                }
            }
            ForEach(changes.prefix(15)) { change in
                periodRow(change, largest: largest, side: sides.firstIndex(of: change.item))
            }
            if changes.count > 15 { Text("\(changes.count - 15) smaller ones not shown").font(.caption).foregroundStyle(.secondary) }
        }
        .card()
    }

    private func swatch(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func periodRow(_ change: UsageChange, largest: Int, side: Int?) -> some View {
        let now = change.current.value(state.measure), before = change.previous.value(state.measure)
        return Button { pick(change.item) } label: {
            HStack(spacing: 10) {
                Circle().fill(side.map { Self.sides[$0] } ?? .clear)
                    .overlay(Circle().strokeBorder(.secondary.opacity(side == nil ? 0.4 : 0))).frame(width: 9, height: 9)
                Text(change.item.name).font(.callout.weight(side == nil ? .regular : .semibold)).lineLimit(1).truncationMode(.middle)
                    .frame(width: 150, alignment: .leading)
                VStack(spacing: 2) {
                    UsageBar(percent: Double(now) / Double(largest) * 100, color: Theme.accent, height: 6, showsThresholdTicks: false)
                    if ledger.previous != nil {
                        UsageBar(percent: Double(before) / Double(largest) * 100, color: ItemColors.otherColor, height: 4, showsThresholdTicks: false)
                    }
                }
                .accessibilityHidden(true)
                Text(Formatting.tokens(now)).font(.callout.weight(.semibold)).frame(width: 62, alignment: .trailing)
                if ledger.previous != nil {
                    Text(Formatting.tokens(before)).font(.caption).foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
                    ChangeLabel(change: change.change(state.measure), isNew: ledger.previousIsComplete)
                        .font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                }
            }
            .monospacedDigit()
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(side == nil ? [] : .isSelected)
    }

    private func pick(_ item: UsageItem) {
        if state.picked.contains(item) { state.picked.removeAll { $0 == item } }
        else { state.picked = Array((state.picked + [item]).suffix(2)) }
    }

    // MARK: - Side by side

    private struct Point: Identifiable {
        var day: Date
        var side: Int
        var value: Int
        var id: String { "\(side)|\(day.timeIntervalSince1970)" }
    }

    private func headToHead(_ a: UsageItem, _ b: UsageItem) -> some View {
        let other = state.dimension.other
        var parts = [a, b].map { item in ledger.current.filter { state.dimension.item(of: $0) == item } }
        let shared = Set(parts[0].map { other.item(of: $0) }).intersection(parts[1].map { other.item(of: $0) })
        if sharedOnly { parts = parts.map { $0.filter { shared.contains(other.item(of: $0)) } } }
        let totals = parts.map { UsageTotals($0) }
        let daily = parts.map { Dictionary(grouping: $0, by: \.day).mapValues { UsageTotals($0).value(state.measure) } }
        let points = daily.enumerated().flatMap { side, days in
            ledger.window.days.compactMap { key in DayWindow.date(key).map { Point(day: $0, side: side, value: days[key] ?? 0) } }
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                CardTitle(title: "\(a.name) and \(b.name)", subtitle: state.range.proseLabel.capitalized)
                Spacer()
                Toggle(state.dimension == .model ? "Only projects both worked on" : "Only models used in both", isOn: $sharedOnly)
                    .toggleStyle(.checkbox).font(.caption)
                    .help("Makes the comparison fairer: usage that has no counterpart is left out.")
            }
            HStack(spacing: 14) { swatch(Self.sides[0], a.name); swatch(Self.sides[1], b.name) }
            Chart(points) { point in
                LineMark(x: .value("Day", point.day, unit: .day), y: .value(state.measure.label, point.value),
                         series: .value("Side", point.side))
                    .foregroundStyle(Self.sides[point.side])
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .dayAxis(ledger.window)
            .tokenAxis()
            .chartOverlay { proxy in
                DayHoverLayer(proxy: proxy, window: ledger.window, highlightsColumn: false) { key in
                    ChartTooltip(title: UsageSection.title(key), rows: [a, b].enumerated().map { side, item in
                        .init(color: Self.sides[side], name: item.name, value: Formatting.tokens(daily[side][key] ?? 0))
                    })
                }
            }
            .frame(height: 190)
            .accessibilityLabel("\(state.measure.label) per day for \(a.name) and \(b.name)")

            Divider()
            VStack(spacing: 9) {
                duel("All tokens", totals) { $0.value(.total) }
                duel("New tokens", totals) { $0.value(.new) }
                duel("Output", totals) { $0.value(.output) }
                duel("Replies", totals) { $0.responses }
                duel("Read per reply", totals) { $0.contextPerResponse }
                duel("Written per reply", totals) { $0.outputPerResponse }
                DuelRow(label: "Context from cache", left: cache(totals[0]), right: cache(totals[1]), colors: Self.sides)
                duel("Days active", parts.map { Set($0.map(\.day)).count }) { $0 }
                HStack(alignment: .top, spacing: 10) {
                    top(parts[0], other, .trailing)
                    Text(state.dimension == .model ? "Top projects" : "Top models").foregroundStyle(.secondary).frame(width: 116)
                    top(parts[1], other, .leading)
                }
                .font(.caption).padding(.top, 3)
            }
            Text("Different tasks need different amounts, so read these as hints, not as a score."
                + (Set(parts.joined().map(\.provider)).count > 1 ? " Codex also logs replies in smaller steps than Claude Code, which lowers its per-reply numbers." : ""))
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private func duel<Side>(_ label: String, _ sides: [Side], _ value: (Side) -> Int) -> some View {
        let values = sides.map(value)
        return DuelRow(label: label, left: (Double(values[0]), Formatting.tokens(values[0])),
                       right: (Double(values[1]), Formatting.tokens(values[1])), colors: Self.sides)
    }

    private func cache(_ totals: UsageTotals) -> (value: Double, text: String) {
        (totals.reusedPercent ?? 0, totals.reusedPercent.map(Formatting.percent) ?? "None")
    }

    private func top(_ entries: [UsageEntry], _ dimension: UsageDimension, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            ForEach(entries.grouped(by: dimension, measure: state.measure).prefix(3)) { group in
                Text("\(group.item.name)  \(Text(Formatting.tokens(group.totals.value(state.measure))).foregroundStyle(.secondary))")
                    .lineLimit(1).truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: side, vertical: .top))
    }
}
