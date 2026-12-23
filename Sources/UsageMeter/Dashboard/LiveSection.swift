import SwiftUI
import Charts
import UsageMeterKit

/// Sums over the live events.
enum LiveUsage {
    /// Tokens per minute over the last ten minutes.
    static func rate(_ events: [LiveEvent], now: Date) -> Int {
        UsageTotals(events.filter { $0.at >= now.addingTimeInterval(-600) }).usage.totalTokens / 10
    }

    static func since(_ interval: TimeInterval, _ events: [LiveEvent], now: Date) -> [LiveEvent] {
        events.filter { $0.at >= now.addingTimeInterval(-interval) }
    }

    /// Projects that got a reply in the last ten minutes, busiest first.
    static func active(_ events: [LiveEvent], now: Date) -> [UsageGroup] {
        since(600, events, now: now).grouped(by: .project)
    }
}

/// One line on the main screen: what is running now.
struct LiveStrip: View {
    @EnvironmentObject private var model: AppModel
    let open: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let active = LiveUsage.active(model.live, now: context.date)
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill").foregroundStyle(active.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Theme.ok))
                    if active.isEmpty {
                        Text("Nothing running right now").foregroundStyle(.secondary)
                    } else {
                        Text("Right now").fontWeight(.semibold)
                        Text(active.prefix(3).map(\.item.name).joined(separator: ", ") + (active.count > 3 ? " +\(active.count - 3)" : ""))
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if !active.isEmpty {
                        Text("\(Formatting.tokens(LiveUsage.rate(model.live, now: context.date)))/min").fontWeight(.semibold).monospacedDigit()
                    }
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }
                .font(.callout)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .card()
        }
    }
}

/// Where tokens are going at this moment.
struct LiveSection: View {
    @EnvironmentObject private var model: AppModel
    let colors: ItemColors
    @Bindable var state: DashboardState
    @State private var span: Span = .hour

    enum Span: String, CaseIterable, Identifiable {
        case quarter = "15 min", hour = "1 hour", five = "5 hours"
        var id: String { rawValue }
        var prose: String { self == .hour ? "hour" : self == .quarter ? "15 minutes" : rawValue }
        var seconds: TimeInterval { self == .quarter ? 900 : self == .hour ? 3600 : 5 * 3600 }
        var bucket: TimeInterval { self == .quarter ? 60 : self == .hour ? 120 : 600 }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            let now = context.date
            let events = LiveUsage.since(span.seconds, model.live, now: now)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Picker("Period", selection: $span) { ForEach(Span.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    DimensionPicker(dimension: $state.dimension)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    StatTile(value: Formatting.tokens(LiveUsage.rate(model.live, now: now)), label: "tokens per minute now")
                    StatTile(value: Formatting.tokens(UsageTotals(events).usage.totalTokens), label: "in the last \(span.prose)")
                    StatTile(value: "\(events.count)", label: "replies")
                    StatTile(value: "\(LiveUsage.active(model.live, now: now).count)", label: "projects active now")
                }
                if events.isEmpty {
                    EmptyCard(icon: "bolt.slash", title: "Nothing in the last \(span.prose)",
                              text: "Replies from Claude Code\(model.isVisible(.chatgpt) ? " and Codex" : "") show up here within seconds.")
                } else {
                    chart(events, now: now)
                    rows(events, now: now)
                }
            }
        }
    }

    private func chart(_ events: [LiveEvent], now: Date) -> some View {
        let origin = (now.timeIntervalSince1970 / span.bucket).rounded(.down) * span.bucket
        var totals: [Date: [UsageItem: Int]] = [:]
        for event in events {
            let start = Date(timeIntervalSince1970: (event.at.timeIntervalSince1970 / span.bucket).rounded(.down) * span.bucket)
            totals[start, default: [:]][colors.stacked(state.dimension.item(of: event)), default: 0] += event.usage.totalTokens
        }
        let order = colors.items + [ItemColors.other]
        let buckets = StackSegment.stack(totals.sorted { $0.key < $1.key }.map { (x: $0.key, values: $0.value) }, order: order)
        let shown = Set(buckets.map(\.item))
        let end = Date(timeIntervalSince1970: origin + span.bucket)
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "Tokens every \(Int(span.bucket / 60)) \(span.bucket == 60 ? "minute" : "minutes")")
            Chart(buckets) { bucket in
                RectangleMark(xStart: .value("From", bucket.x.addingTimeInterval(span.bucket * 0.12)),
                              xEnd: .value("To", bucket.x.addingTimeInterval(span.bucket * 0.88)),
                              yStart: .value("Tokens", bucket.from),
                              yEnd: .value("Tokens", bucket.to))
                    .foregroundStyle(colors.color(bucket.item))
                    .cornerRadius(2)
            }
            .chartXScale(domain: end.addingTimeInterval(-span.seconds - span.bucket)...end)
            .chartXAxis {
                AxisMarks(values: clockMarks(until: end)) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute(), anchor: .top)
                }
            }
            .tokenAxis()
            .frame(height: 200)
            .accessibilityLabel("Tokens over the last \(span.prose)")
            ColorLegend(items: order.filter(shown.contains).map { ($0, colors.color($0)) })
        }
        .card()
    }

    /// Round clock times: every 5 or 15 minutes, or every hour.
    private func clockMarks(until end: Date) -> [Date] {
        let step: TimeInterval = span == .quarter ? 300 : span == .hour ? 900 : 3600
        // Half-hour time zones still get whole local hours.
        let offset = TimeInterval(TimeZone.current.secondsFromGMT(for: end))
        let last = ((end.timeIntervalSince1970 + offset) / step).rounded(.down) * step - offset
        return stride(from: last, to: end.timeIntervalSince1970 - span.seconds, by: -step).map { Date(timeIntervalSince1970: $0) }
            .filter { end.timeIntervalSince($0) > span.seconds * 0.03 }
    }

    private func rows(_ events: [LiveEvent], now: Date) -> some View {
        let groups = events.grouped(by: state.dimension)
        let total = UsageTotals(events).usage.totalTokens
        let largest = max(1, groups.first?.totals.usage.totalTokens ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: state.dimension == .project ? "By project" : "By model")
            ForEach(groups) { group in
                let own = events.filter { state.dimension.item(of: $0) == group.item }
                let last = own.map(\.at).max() ?? now
                let isActive = now.timeIntervalSince(last) < 600
                HStack(spacing: 10) {
                    Circle().fill(colors.color(group.item)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(group.item.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                        Text(own.grouped(by: state.dimension.other).prefix(3).map(\.item.name).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(width: 210, alignment: .leading)
                    UsageBar(percent: Double(group.totals.usage.totalTokens) / Double(largest) * 100, color: colors.color(group.item),
                             height: 6, showsThresholdTicks: false)
                        .accessibilityHidden(true)
                    Text(isActive ? "active" : Formatting.relativeUpdated(last, now: now))
                        .font(.caption.weight(isActive ? .semibold : .regular)).foregroundStyle(isActive ? Theme.ok : .secondary)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(isActive ? Theme.ok.opacity(0.13) : .clear, in: Capsule())
                        .frame(width: 64)
                    Text("\(group.totals.responses) \(group.totals.responses == 1 ? "reply" : "replies")").font(.caption).foregroundStyle(.secondary).frame(width: 76, alignment: .trailing)
                    Text(Formatting.percent(Double(group.totals.usage.totalTokens) / Double(max(1, total)) * 100))
                        .font(.caption).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                    Text(Formatting.tokens(group.totals.usage.totalTokens)).font(.callout.weight(.semibold)).frame(width: 64, alignment: .trailing)
                }
                .monospacedDigit()
            }
        }
        .card()
    }
}
