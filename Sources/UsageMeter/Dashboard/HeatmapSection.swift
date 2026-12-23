import SwiftUI
import UsageMeterKit

/// Projects (or models) down, days across: when each one was worked on.
struct HeatmapSection: View {
    let ledger: LedgerView
    @Bindable var state: DashboardState
    @State private var selection: Selection?
    @State private var pointer = Pointer()

    /// What is under the mouse. Only the caption reads it, so the grid isn't redrawn.
    @Observable
    final class Pointer { var text: String? }

    private struct PointerCaption: View {
        let pointer: Pointer
        var body: some View {
            Text(pointer.text ?? "Point at a square for its number.").monospacedDigit()
        }
    }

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
            return Column(days: slice, label: start,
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
        let labelEvery = max(1, Int((Double(columns.count) / 8).rounded(.up)))
        let sums = columns.indices.map { index in cells.reduce(0) { $0 + $1[index] } }
        let highest = max(1, sums.max() ?? 1)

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
                            .font(.caption2).foregroundStyle(.secondary).fixedSize()
                            .frame(width: 0, height: 12, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text("Total").font(.caption2).foregroundStyle(.secondary)
                }
                // The columns' sums, so a busy day stands out before its colors are read.
                GridRow(alignment: .bottom) {
                    Text("All shown").font(.caption).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                    ForEach(columns.indices, id: \.self) { index in
                        UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2).fill(Theme.dataMuted)
                            .frame(maxWidth: .infinity).frame(height: max(sums[index] > 0 ? 2 : 0, 34 * CGFloat(sums[index]) / CGFloat(highest)))
                            .frame(height: 34, alignment: .bottom)
                            .contentShape(Rectangle())
                            .onHover { pointer.text = $0 ? "\(columns[index].title): \(Formatting.tokens(sums[index])) in all" : nil }
                            .accessibilityLabel("All shown, \(columns[index].title)").accessibilityValue(Formatting.tokens(sums[index]))
                    }
                    Text(Formatting.tokens(sums.reduce(0, +))).font(.caption.weight(.semibold)).monospacedDigit()
                        .frame(width: 54, alignment: .trailing)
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
            RoundedRectangle(cornerRadius: 4)
                .fill(color(value, peak))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.primary, lineWidth: isSelected ? 1.5 : 0))
                .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(value == 0)
        .onHover { pointer.text = $0 ? "\(item.name), \(title): \(Formatting.tokens(value))" : nil }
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
            Spacer()
            PointerCaption(pointer: pointer)
        }
        .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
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
