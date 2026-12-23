import SwiftUI
import UsageMeterKit

/// Projects (or models) down, days across: when each one was worked on.
struct HeatmapSection: View {
    let ledger: LedgerView
    @Bindable var state: DashboardState
    @State private var selection: Selection?

    private struct Selection: Equatable { var item: UsageItem; var column: Int }

    /// One column: a day, or a week in long periods.
    private struct Column { var days: [String]; var label: String; var title: String }

    private var columns: [Column] {
        let days = ledger.window.days
        let size = days.count <= 31 ? 1 : max(7, Int((Double(days.count) / 7 / 26).rounded(.up)) * 7)
        // Counted back from today so the newest column is always complete.
        return stride(from: days.count, to: 0, by: -size).reversed().map { end in
            let slice = Array(days[max(0, end - size)..<end])
            let first = DayWindow.date(slice[0]) ?? Date()
            let start = first.formatted(.dateTime.month(.abbreviated).day())
            let last = DayWindow.date(slice[slice.count - 1])?.formatted(.dateTime.month(.abbreviated).day()) ?? ""
            return Column(days: slice, label: size == 1 ? first.formatted(.dateTime.day()) : start,
                          title: size == 1 ? first.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) : "\(start) to \(last)")
        }
    }

    var body: some View {
        let current = ledger.current
        let groups = Array(current.grouped(by: state.dimension, measure: state.measure).prefix(20))
        let daily = current.daily(by: state.dimension)
        let columns = columns
        let cells = groups.map { group in
            columns.map { column in column.days.reduce(0) { $0 + (daily[group.id]?[$1]?.value(state.measure) ?? 0) } }
        }
        let peak = max(1, cells.joined().max() ?? 1)
        let labelEvery = max(1, columns.count / 8)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                CardTitle(title: "\(state.measure.label) by \(state.dimension == .project ? "project" : "model") and \(columns.first?.days.count == 1 ? "day" : "week")",
                          subtitle: "Darker means more. Click a square for its details.")
                Spacer()
                DimensionPicker(dimension: $state.dimension)
            }
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                GridRow {
                    Text("")
                    ForEach(columns.indices, id: \.self) { index in
                        Text(index % labelEvery == 0 ? columns[index].label : "")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize().frame(maxWidth: .infinity).frame(width: nil, height: 12)
                    }
                    Text("Total").font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(Array(groups.enumerated()), id: \.element.id) { row, group in
                    GridRow {
                        Text(group.item.name).font(.caption).lineLimit(1).truncationMode(.middle)
                            .frame(width: 130, alignment: .leading)
                        ForEach(columns.indices, id: \.self) { index in
                            cell(group.item, column: index, title: columns[index].title, value: cells[row][index], peak: peak)
                        }
                        Text(Formatting.tokens(group.totals.value(state.measure))).font(.caption.weight(.semibold)).monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }
            }
            legend
        }
        .card()

        if let selection, selection.column < columns.count, groups.contains(where: { $0.item == selection.item }) {
            detail(selection.item, columns[selection.column], current)
        }
    }

    private func cell(_ item: UsageItem, column: Int, title: String, value: Int, peak: Int) -> some View {
        let here = Selection(item: item, column: column)
        let isSelected = selection == here
        return Button { selection = isSelected ? nil : here } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(color(value, peak))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.primary, lineWidth: isSelected ? 1.5 : 0))
                .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(value == 0)
        .help("\(item.name), \(title): \(Formatting.tokens(value))")
        .accessibilityLabel("\(item.name), \(title)")
        .accessibilityValue(Formatting.tokens(value))
    }

    /// Four steps; the lower ones are narrow so small days stay visible.
    private func color(_ value: Int, _ peak: Int) -> Color {
        guard value > 0 else { return Theme.heatEmpty }
        let share = Double(value) / Double(peak)
        return Theme.heat[share < 0.08 ? 0 : share < 0.25 ? 1 : share < 0.55 ? 2 : 3]
    }

    private var legend: some View {
        HStack(spacing: 4) {
            Text("Less")
            ForEach(Theme.heat.indices, id: \.self) { RoundedRectangle(cornerRadius: 2).fill(Theme.heat[$0]).frame(width: 12, height: 12) }
            Text("More")
        }
        .font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
    }

    private func detail(_ item: UsageItem, _ column: Column, _ entries: [UsageEntry]) -> some View {
        let own = entries.filter { state.dimension.item(of: $0) == item && column.days.contains($0.day) }
        let totals = UsageTotals(own)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardTitle(title: "\(item.name), \(column.title)",
                          subtitle: "\(Formatting.tokens(totals.usage.totalTokens)) tokens in \(totals.responses) replies, \(Formatting.tokens(totals.contextPerResponse)) read per reply")
                Spacer()
                Button("Compare") { state.compare(item, in: state.dimension) }
            }
            ForEach(own.grouped(by: state.dimension.other, measure: state.measure)) { part in
                HStack {
                    Text(part.item.name)
                    Spacer()
                    Text(Formatting.tokens(part.totals.value(state.measure))).monospacedDigit().fontWeight(.semibold)
                }
                .font(.callout)
            }
        }
        .card()
    }
}
