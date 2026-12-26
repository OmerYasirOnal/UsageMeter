import Foundation

/// How urgent a limit is, at the same steps everywhere: the popover, the menu-bar glyph.
public enum LimitLevel: Int, Sendable, Comparable {
    case normal, warning, critical

    public init(percent: Double) {
        switch percent {
        case 90...: self = .critical
        case 75..<90: self = .warning
        default: self = .normal
        }
    }

    public static func < (lhs: LimitLevel, rhs: LimitLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What the popover shows: the limit closest to full large, 5-hour or weekly, the limits
/// the user chose small, and nothing at or near a limit left out.
public struct LimitFocus: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public var usage: ProviderUsage
        public var metric: ProviderLimitMetric
        public var id: String { metric.id }
        public var provider: AIProvider { usage.provider }
    }

    /// The limit shown large.
    public var hero: Entry
    /// The limit closest to full; `hero` unless the user clicked another one.
    public var closest: Entry
    /// The small ones, in the providers' order.
    public var cards: [Entry]
    /// Limits from 75% that have no place above.
    public var unseen: [Entry]

    public var isPinned: Bool { hero.id != closest.id }

    /// Nil without any limit. `chosen` holds the ids of the limits to show small, nil for
    /// the automatic choice. `picked` is ignored when that limit has no reading now.
    public init?(_ usages: [ProviderUsage], chosen: Set<String>? = nil, picked: String? = nil) {
        let all = usages.flatMap { usage in usage.metrics.map { Entry(usage: usage, metric: $0) } }
        guard let closest = Self.fullest(all) else { return nil }
        let hero = all.first { $0.id == picked } ?? closest
        let small = (chosen ?? Self.automaticChoice(usages)).union([closest.id])
        self.hero = hero
        self.closest = closest
        cards = all.filter { $0.id != hero.id && small.contains($0.id) }
        unseen = all.filter {
            LimitLevel(percent: $0.metric.metric.percent) > .normal && $0.id != hero.id && !small.contains($0.id)
        }
    }

    /// Both kinds of window of the provider closest to a limit, and the fullest limit of the others.
    public static func automaticChoice(_ usages: [ProviderUsage]) -> Set<String> {
        let closest = fullest(usages.flatMap { usage in usage.metrics.map { Entry(usage: usage, metric: $0) } })
        return Set(usages.flatMap { usage in
            [usage.bindingMetric?.id, usage.provider == closest?.provider ? usage.companionMetric?.id : nil].compactMap { $0 }
        })
    }

    /// The first of equals, so that a tie follows the providers' fixed order.
    private static func fullest(_ entries: [Entry]) -> Entry? {
        entries.max { $0.metric.metric.percent < $1.metric.metric.percent }
    }
}
