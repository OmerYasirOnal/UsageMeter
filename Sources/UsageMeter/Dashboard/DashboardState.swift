import SwiftUI
import UsageMeterKit

enum DashboardSection: String, CaseIterable, Identifiable {
    case usage = "Daily Log"
    case live = "Live"
    case heatmap = "Heatmap"
    case compare = "Compare"
    case insights = "Insights"
    case limits = "Limits"
    case setup = "MCP & Skills"
    case team = "Team"

    var id: String { rawValue }

    /// The sandboxed store build can't read the settings files Setup needs.
    static var available: [DashboardSection] {
        #if APPSTORE
        allCases.filter { $0 != .setup }
        #else
        allCases
        #endif
    }

    /// Off until switched on, so the sidebar starts with what everyone needs.
    var isExtra: Bool { [.heatmap, .compare, .setup, .team].contains(self) }

    static var extras: [DashboardSection] { available.filter(\.isExtra) }

    var icon: String {
        switch self {
        case .usage: return "chart.bar.fill"
        case .live: return "bolt.fill"
        case .heatmap: return "square.grid.3x3.fill"
        case .compare: return "arrow.left.arrow.right"
        case .insights: return "lightbulb.fill"
        case .limits: return "gauge.with.needle"
        case .setup: return "wrench.and.screwdriver"
        case .team: return "person.2"
        }
    }

    /// Whether the period, measure and provider filters apply.
    var usesFilters: Bool { [.usage, .heatmap, .compare].contains(self) }
}

extension UsageMeasure {
    var label: String {
        switch self {
        case .total: return "All tokens"
        case .new: return "New tokens"
        case .output: return "Output"
        case .responses: return "Replies"
        }
    }

    var help: String {
        switch self {
        case .total: return "Everything, including earlier context read back from the cache."
        case .new: return "Leaves out context that was read back from the cache."
        case .output: return "Only what the models wrote."
        case .responses: return "How many replies the models gave."
        }
    }
}

extension UsageDimension {
    var label: String { self == .project ? "Projects" : "Models" }
}

extension AIProvider {
    /// AGY keeps no token counts on this Mac.
    static let withHistory: [AIProvider] = [.claude, .chatgpt]
}

/// The filters shared by the dashboard's sections, so a choice survives a switch.
@MainActor @Observable
final class DashboardState {
    var section: DashboardSection = .usage
    var range: DashboardRange = .days30
    var measure: UsageMeasure = .total
    var provider: AIProvider?
    var dimension: UsageDimension = .project
    /// Up to two items picked under Compare.
    var picked: [UsageItem] = []

    @ObservationIgnored private var cached: (key: LedgerKey, view: LedgerView)?

    /// Filtering and grouping the whole history is only redone when something in it changed.
    func ledger(_ entries: [UsageEntry], visible: [AIProvider], now: Date = Date()) -> LedgerView {
        let key = LedgerKey(today: DayWindow.key(now), range: range, provider: provider, dimension: dimension,
                            visible: visible, entries: entries)
        if let cached, cached.key == key { return cached.view }
        let view = LedgerView(entries, self, visible: visible, now: now)
        cached = (key, view)
        return view
    }

    func compare(_ item: UsageItem, with other: UsageItem? = nil, in dimension: UsageDimension) {
        self.dimension = dimension
        picked = [item] + (other.map { [$0] } ?? [])
        section = .compare
    }
}

private struct LedgerKey: Equatable {
    var today: String
    var range: DashboardRange
    var provider: AIProvider?
    var dimension: UsageDimension
    var visible: [AIProvider]
    var entries: [UsageEntry]
}

/// The ledger as the current filters see it.
struct LedgerView {
    var entries: [UsageEntry]
    var window: DayWindow
    /// The same number of days right before; nil for all time.
    var previous: DayWindow?
    /// The logs reach back over the whole previous period.
    var previousIsComplete: Bool
    var oldestDay: String?
    var colors: ItemColors

    /// Only the current period.
    var current: [UsageEntry]

    @MainActor
    init(_ ledger: [UsageEntry], _ state: DashboardState, visible: [AIProvider], now: Date = Date()) {
        let known = ledger.filter { visible.contains($0.provider) }
        entries = state.provider.map { provider in known.filter { $0.provider == provider } } ?? known
        let oldest = entries.map(\.day).min()
        oldestDay = oldest
        if let count = state.range.dayCount {
            window = DayWindow(count: count, now: now)
            let before = DayWindow(count: count, endingDaysAgo: count, now: now)
            previous = before
            previousIsComplete = oldest.map { $0 <= before.first } ?? false
        } else {
            let start = oldest.flatMap { DayWindow.date($0) } ?? now
            let days = Calendar.current.dateComponents([.day], from: start, to: now).day ?? 0
            window = DayWindow(count: max(1, days + 1), now: now)
            previous = nil
            previousIsComplete = false
        }
        current = entries.within(window)
        // Unfiltered, so a filter never repaints what stays on screen.
        colors = ItemColors(known, dimension: state.dimension, now: now)
    }
}

/// A fixed color for the seven items used most in the last 30 days; the rest are
/// gray and share "Other" in stacked charts.
struct ItemColors {
    // The dataviz skill's validated categorical order. Never color alone: every
    // chart has names beside it.
    private static let slots: [Color] = [
        Color(light: 0x257DE0, dark: 0x338CED), Color(light: 0xF47230, dark: 0xE76624),
        Color(light: 0x00B894, dark: 0x00A888), Color(light: 0xF2A600, dark: 0xD28E05),
        Color(light: 0xEE7FAC, dark: 0xE24D8B), Color(light: 0x008A17, dark: 0x0AAC23),
        Color(light: 0x6A4CE2, dark: 0x9887EF)
    ]
    static let other = UsageItem(id: "other", name: "Other")
    static let otherColor = Color(light: 0xB4B2BD, dark: 0x5E5C68)

    /// In slot order.
    private(set) var items: [UsageItem]
    private var slot: [String: Int]

    init(_ entries: [UsageEntry], dimension: UsageDimension, now: Date = Date()) {
        let recent = entries.within(DayWindow(count: 30, now: now))
        let ranked = (recent.isEmpty ? entries : recent).grouped(by: dimension).map(\.item)
        items = Array(ranked.prefix(Self.slots.count))
        slot = Dictionary(items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func color(_ item: UsageItem) -> Color { slot[item.id].map { Self.slots[$0] } ?? Self.otherColor }
    func stacked(_ item: UsageItem) -> UsageItem { slot[item.id] == nil ? Self.other : item }
}

// MARK: - Shared pieces

struct EmptyCard: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 30)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(text).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .card()
    }
}

struct CardTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            if let subtitle {
                Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String
    /// The same number over the period, oldest first.
    var trend: [Double] = []

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.title3.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if trend.count > 2 { Sparkline(values: trend).frame(maxWidth: 64).frame(height: 26) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// Usage that went up or down: neither is good or bad in itself, so no color.
struct ChangeLabel: View {
    let change: Double?
    let isNew: Bool

    var body: some View {
        if let change {
            Label(String(format: "%.0f%%", abs(change) * 100),
                  systemImage: change > 0.005 ? "arrow.up.right" : change < -0.005 ? "arrow.down.right" : "equal")
                .accessibilityLabel(String(format: "%.0f percent %@", abs(change) * 100, change >= 0 ? "more" : "less"))
        } else if isNew {
            Text("New")
        }
    }
}

/// A name, a number and a proportional bar; opens to show what is inside.
struct BreakdownRow: View {
    let group: UsageGroup
    let measure: UsageMeasure
    let total: Int
    let largest: Int
    let color: Color
    /// The same usage by the other dimension.
    let inside: [UsageGroup]
    @Binding var isOpen: Bool

    private var value: Int { group.totals.value(measure) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { isOpen.toggle() } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text(group.item.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0))
                        Spacer(minLength: 6)
                        Text(Formatting.tokens(value)).font(.callout.weight(.semibold))
                        Text(Formatting.percent(Double(value) / Double(max(1, total)) * 100))
                            .font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                    }
                    .monospacedDigit()
                    UsageBar(percent: Double(value) / Double(max(1, largest)) * 100, color: color, height: 5, showsThresholdTicks: false)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Closes the details" : "Shows the details")
            if isOpen {
                VStack(spacing: 4) {
                    ForEach(inside) { part in
                        HStack {
                            Text(part.item.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(Formatting.tokens(part.totals.value(measure)))
                        }
                    }
                    HStack {
                        Text("Read per reply \(Formatting.tokens(group.totals.contextPerResponse))")
                        Spacer()
                        Text("Written per reply \(Formatting.tokens(group.totals.outputPerResponse))")
                    }
                    .foregroundStyle(.secondary)
                }
                .font(.caption).monospacedDigit()
                .padding(.leading, 14).padding(.vertical, 2)
            }
        }
    }
}

/// Names for a chart's colors.
struct ColorLegend: View {
    let items: [(item: UsageItem, color: Color)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 4) {
            ForEach(items, id: \.item.id) { entry in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(entry.color).frame(width: 9, height: 9)
                    Text(entry.item.name).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
        }
    }
}

extension LedgerView {
    /// The next day with usage in either direction. With no day chosen, the latest one.
    func activeDay(from day: String?, by step: Int) -> String? {
        let days = Set(current.map(\.day)).sorted()
        guard let day, let index = days.firstIndex(of: day) else { return days.last }
        return days[min(max(index + step, 0), days.count - 1)]
    }
}
