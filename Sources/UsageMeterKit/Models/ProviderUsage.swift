import Foundation

/// Supported AI providers whose account usage limits UsageMeter can track.
public enum AIProvider: String, Codable, Sendable, CaseIterable, Identifiable {
    case claude
    case chatgpt
    case antigravity

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .chatgpt: return "ChatGPT"
        case .antigravity: return "AGY"
        }
    }
}

/// One labeled usage limit bucket for a provider (e.g. "5-Hour Limit", "Weekly Limit",
/// "Gemini 5h"). `metric.percent` is always normalized to 0...100 *used*.
public struct ProviderLimitMetric: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String
    public var metric: UsageMetric

    public init(id: String, label: String, metric: UsageMetric) {
        self.id = id
        self.label = label
        self.metric = metric
    }

    /// A weekly window, as opposed to the short one of about five hours.
    public var isWeekly: Bool { label.localizedCaseInsensitiveContains("week") }
}

/// Normalized account usage snapshot for an external AI provider (ChatGPT, AGY).
public struct ProviderUsage: Codable, Sendable, Equatable {
    public var provider: AIProvider
    /// Optional subscription/tier label (e.g. "Plus", "Pro").
    public var planLabel: String?
    /// Ordered list of usage limit metrics (e.g. 5h first, then weekly).
    public var metrics: [ProviderLimitMetric]
    /// When these numbers were fetched.
    public var fetchedAt: Date?

    public init(
        provider: AIProvider,
        planLabel: String? = nil,
        metrics: [ProviderLimitMetric] = [],
        fetchedAt: Date? = nil
    ) {
        self.provider = provider
        self.planLabel = planLabel
        self.metrics = metrics
        self.fetchedAt = fetchedAt
    }

    public var hasAnyMetric: Bool { !metrics.isEmpty }

    /// Without windows that have already reset: their percentage describes a
    /// period that is over. Nil when nothing current is left.
    public func droppingExpiredWindows(now: Date) -> ProviderUsage? {
        var live = self
        live.metrics = metrics.filter { !$0.metric.isExpired(now: now) }
        return live.hasAnyMetric ? live : nil
    }

    /// The limit that will stop the user first.
    public var bindingMetric: ProviderLimitMetric? {
        metrics.max { $0.metric.percent < $1.metric.percent }
    }

    /// The fullest limit of the other kind: weekly next to a 5-hour one, and the
    /// other way round. Nil when the provider reports only one kind.
    public var companionMetric: ProviderLimitMetric? {
        guard let binding = bindingMetric else { return nil }
        return metrics.filter { $0.isWeekly != binding.isWeekly }.max { $0.metric.percent < $1.metric.percent }
    }

    /// Limits close to full that a view showing only the binding one and its companion leaves out.
    public func furtherMetrics(from percent: Double) -> [ProviderLimitMetric] {
        let shown = [bindingMetric?.id, companionMetric?.id]
        return metrics.filter { $0.metric.percent >= percent && !shown.contains($0.id) }
    }

    /// Highest utilization across this provider's buckets.
    public var peakPercent: Double {
        metrics.map(\.metric.percent).max() ?? 0
    }
}
