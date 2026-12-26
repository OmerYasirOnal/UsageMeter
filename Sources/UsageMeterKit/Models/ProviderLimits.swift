import Foundation

/// One shape for every provider's limits, so the popover, dashboard, menu-bar
/// ring, projections and notifications treat Claude, ChatGPT and AGY alike.
extension EngineSnapshot {
    public func limits(for provider: AIProvider) -> ProviderUsage? {
        switch provider {
        case .claude: return account?.providerUsage
        case .chatgpt: return chatGPT
        case .antigravity: return antigravity
        }
    }

    /// Highest utilization across all providers, nil without any limits.
    public var peakLimitPercent: Double? {
        AIProvider.allCases.compactMap { limits(for: $0)?.bindingMetric?.metric.percent }.max()
    }
}

extension AccountUsage {
    public var providerUsage: ProviderUsage? {
        guard hasAnyMetric else { return nil }
        return ProviderUsage(
            provider: .claude,
            metrics: namedMetrics.map {
                // "Session" is Claude's own word for it; the others say what it is.
                ProviderLimitMetric(id: "claude-\($0.name)", label: $0.name == "Session" ? "5-Hour Limit" : $0.name, metric: $0.metric)
            },
            fetchedAt: fetchedAt
        )
    }
}
