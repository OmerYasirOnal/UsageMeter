import SwiftUI
import UsageMeterKit

/// Every provider's limits, resets and burn projection.
struct LimitsSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ProviderNoticeView()
        if model.limitProviders.contains(where: { model.snapshot.limits(for: $0)?.bindingMetric != nil }) {
            multiProviderHeroCard
        }
        ForEach(model.visibleProviders) { providerSection($0) }
    }

    private var multiProviderHeroCard: some View {
        HStack(spacing: 22) {
            MultiProviderRingView(
                entries: model.limitProviders.map { .init(provider: $0, percent: model.snapshot.limits(for: $0)?.bindingMetric?.metric.percent) },
                size: 112
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Limits at a glance").font(.title3.bold())
                    if let best = model.mostHeadroom {
                        Text("Most headroom: \(best.provider.displayName), \(max(0, 100 - Int(best.percent.rounded())))% left")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.providerColor(best.provider).opacity(0.14), in: Capsule())
                    }
                    Spacer()
                }
                HStack(alignment: .top, spacing: 16) {
                    ForEach(model.limitProviders) { heroProviderStat($0, model.snapshot.limits(for: $0)?.bindingMetric) }
                }
            }
        }
        .card()
    }

    private func heroProviderStat(_ provider: AIProvider, _ item: ProviderLimitMetric?) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Circle().fill(Theme.providerColor(provider)).frame(width: 6, height: 6)
                    Text(provider.displayName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                if let item {
                    Text("\(item.metric.displayPercent)%")
                        .font(.title3.weight(.bold)).monospacedDigit()
                        .foregroundStyle(Theme.numeralColor(item.metric.percent))
                    Text(item.label).font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("No data").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    // MARK: - Provider limit cards

    private func providerSection(_ provider: AIProvider) -> some View {
        let state = model.state(of: provider)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Theme.providerColor(provider)).frame(width: 8, height: 8)
                SectionLabel(text: provider.displayName)
                if case .live(let usage) = state {
                    if let plan = usage.planLabel {
                        Text(plan).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ReadingAge(date: usage.fetchedAt)
                }
            }
            if case .live(let usage) = state {
                spendLine(provider)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(usage.metrics) { item in
                        accountCard(item.label, key: item.id, provider: provider, item.metric)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if state == .noLimitsInThisVersion, let block = model.snapshot.claudeCode.activeBlock { blockRow(block) }
                    ProviderSetupView(provider: provider)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }

    @ViewBuilder
    private func spendLine(_ provider: AIProvider) -> some View {
        if let spent = model.snapshot.windowSpend(for: provider) {
            let parts = [spent.fiveHours.map { "\(Formatting.tokens($0)) in this 5-hour window" },
                         spent.week.map { "\(Formatting.tokens($0)) in this week's window" }].compactMap { $0 }
            Text("Tokens on this Mac: \(parts.joined(separator: ", ")).")
                .font(.callout).monospacedDigit()
                .help("Counted from this Mac's logs since each limit window began. Use on the web or another device is not counted.")
        }
    }

    private func blockRow(_ block: UsageBlock) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Current 5-hour window").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Formatting.tokens(block.totalTokens)) tokens").font(.callout.weight(.semibold)).monospacedDigit()
                }
                UsageBar(percent: GaugeGeometry.blockFraction(start: block.start, end: block.end, now: context.date) * 100,
                         color: Theme.data, height: 6, showsThresholdTicks: false)
                Text("Resets in \(Formatting.countdown(to: block.end, now: context.date) ?? "0m"), at \(Formatting.clockTime(block.end))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func accountCard(_ title: String, key: String, provider: AIProvider, _ metric: UsageMetric) -> some View {
        let color = Theme.limitColor(provider, metric.percent)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: 4) {
                        if let reset = Formatting.resetDescription(to: metric.resetsAt, now: context.date) {
                            Text("Resets \(reset)").font(.caption).foregroundStyle(.secondary)
                        }
                        dashProjection(model.projection(for: key, metric, now: context.date))
                    }
                }
            }
            Spacer(minLength: 4)
            AnimatedArcGauge(percent: metric.percent, color: color, size: 60, lineWidth: 6.5)
        }
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func dashProjection(_ proj: UsageProjection) -> some View {
        let rate = proj.ratePerHour.map { $0 < 1 ? "under 1%/hr" : "≈ \(String(format: "%.0f", $0))%/hr" }
        switch proj.status {
        case .exhausts(let ttl, _):
            projStack("exclamationmark.triangle.fill", Theme.warning,
                      "Reaches it in ~\(Formatting.duration(ttl))", rate)
        case .resetsFirst:
            projStack("checkmark.circle", Theme.ok,
                      "Resets before you reach it", rate)
        case .gathering:
            Text("Gathering pace…").font(.caption2).foregroundStyle(.secondary)
        case .notRising:
            Text("Steady right now").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func projStack(_ icon: String, _ tint: Color, _ text: String, _ rate: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(text, systemImage: icon).foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            if let rate { Text(rate).foregroundStyle(.secondary) }
        }
        .font(.caption2)
    }
}
