import SwiftUI
import UsageMeterKit

struct InsightsSection: View {
    let insights: [OptimizationInsight]
    let state: DashboardState

    var body: some View {
        if insights.isEmpty {
            EmptyCard(icon: "lightbulb", title: "Nothing to suggest yet",
                      text: "Suggestions appear once there is enough usage to say something useful.")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "What stands out", subtitle: "From the last 30 days on this Mac and your current limits.")
                ForEach(insights) { insight in
                    Divider()
                    InsightRow(insight: insight, state: state)
                }
            }
            .card()
        }
    }
}

struct InsightRow: View {
    let insight: OptimizationInsight
    let state: DashboardState

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 18).padding(.top, 2)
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
        case .action: return "bolt.circle.fill"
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
