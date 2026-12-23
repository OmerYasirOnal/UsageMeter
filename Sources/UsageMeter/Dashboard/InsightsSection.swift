import SwiftUI
import UsageMeterKit

extension AppModel {
    /// Computed on this Mac from the numbers alone.
    func insights(for providers: [AIProvider]) -> [OptimizationInsight] {
        OptimizationAdvisor.analyze(snapshot: snapshot, entries: snapshot.ledger.filter { providers.contains($0.provider) },
                                    live: live, configAudit: configAudit)
    }
}

struct InsightsSection: View {
    @EnvironmentObject private var model: AppModel
    let state: DashboardState
    let visible: [AIProvider]

    var body: some View {
        let insights = model.insights(for: visible)
        if insights.isEmpty {
            EmptyCard(icon: "lightbulb", title: "Nothing to suggest yet",
                      text: "Suggestions appear once there is enough usage to say something useful.")
        } else {
            group("Worth acting on", "These affect your limits now.", insights.filter { $0.severity == .action })
            group("Good to know", "From the last 30 days on this Mac.", insights.filter { $0.severity == .tip })
            group("Going well", nil, insights.filter { $0.severity == .good })
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ subtitle: String?, _ insights: [OptimizationInsight]) -> some View {
        if !insights.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: title, subtitle: subtitle)
                ForEach(insights) { insight in
                    Divider()
                    InsightRow(insight: insight, state: state)
                }
            }
            .card()
        }
    }
}

/// The two most pressing suggestions, for the main screen.
struct InsightPreview: View {
    @EnvironmentObject private var model: AppModel
    let state: DashboardState
    let visible: [AIProvider]

    var body: some View {
        let insights = model.insights(for: visible)
        ForEach(insights.prefix(2)) { InsightRow(insight: $0, state: state).card() }
        if insights.count > 2 {
            Button("All \(insights.count) insights") { state.section = .insights }.buttonStyle(.link)
        }
    }
}

struct InsightRow: View {
    let insight: OptimizationInsight
    let state: DashboardState

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.callout).foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(insight.title).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Text(insight.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let subject = insight.subject {
                Button("Look closer") { state.compare(subject, with: insight.counterpart, in: insight.counterpart == nil ? .project : .model) }
                    .controlSize(.small)
            }
        }
    }

    private var icon: String {
        switch insight.severity {
        case .action: return "exclamationmark.circle.fill"
        case .tip: return "lightbulb.fill"
        case .good: return "checkmark.seal.fill"
        }
    }

    private var tint: Color {
        switch insight.severity {
        case .action: return Theme.warning
        case .tip: return Theme.accent
        case .good: return Theme.ok
        }
    }
}
