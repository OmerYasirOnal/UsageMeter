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

/// What the popover puts in front: one provider's fullest limit large, the other
/// providers small, and nothing at or near a limit left out.
public struct LimitFocus: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public var usage: ProviderUsage
        /// The provider's fullest limit.
        public var metric: ProviderLimitMetric
        public var id: AIProvider { usage.provider }
        public var provider: AIProvider { usage.provider }
    }

    /// The provider shown large.
    public var hero: Entry
    /// The provider closest to a limit; `hero` unless the user picked another one.
    public var closest: AIProvider
    /// The other providers, in the order given.
    public var others: [Entry]
    /// Limits from 75% that neither the large view nor a small card shows.
    public var unseen: [(provider: AIProvider, metric: ProviderLimitMetric)]

    public var isPinned: Bool { hero.provider != closest }

    /// Nil without any limit. `picked` is ignored when that provider has no limits now.
    public init?(_ usages: [ProviderUsage], picked: AIProvider? = nil) {
        let entries = usages.compactMap { usage in
            usage.bindingMetric.map { Entry(usage: usage, metric: $0) }
        }
        // `max` keeps the first of equals, so a tie follows the providers' fixed order.
        guard let fullest = entries.max(by: { $0.metric.metric.percent < $1.metric.metric.percent }) else { return nil }
        let hero = entries.first { $0.provider == picked } ?? fullest
        self.hero = hero
        closest = fullest.provider
        others = entries.filter { $0.provider != hero.provider }
        unseen = entries.flatMap { entry -> [(AIProvider, ProviderLimitMetric)] in
            var shown: Set<String> = [entry.metric.id]
            if entry.provider == hero.provider, let companion = entry.usage.companionMetric { shown.insert(companion.id) }
            return entry.usage.metrics
                .filter { LimitLevel(percent: $0.metric.percent) > .normal && !shown.contains($0.id) }
                .map { (entry.provider, $0) }
        }
    }

    public static func == (lhs: LimitFocus, rhs: LimitFocus) -> Bool {
        lhs.hero == rhs.hero && lhs.closest == rhs.closest && lhs.others == rhs.others
            && lhs.unseen.map(\.metric) == rhs.unseen.map(\.metric)
    }
}
