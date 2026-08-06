import SwiftUI
import Charts
import UsageMeterKit

/// Stacked horizontal bars: one row per project, segments sized by each
/// model family's share of that project's tokens — "which model, in which
/// project" at a glance. All-time (no per-day×project×model bucket is kept;
/// see docs/superpowers/specs/2026-07-10-project-model-analytics-design.md).
struct ProjectModelMixCard: View {
    let breakdown: [ProjectBreakdown]
    @State private var hovered: (project: ProjectBreakdown, segment: ProjectBreakdown.Segment)?

    /// Legend order: fixed declared `ModelFamily` order, only families
    /// actually present in this data.
    private var presentFamilies: [ModelFamily] {
        let present = Set(breakdown.flatMap { $0.segments.map(\.family) })
        return ModelFamily.allCases.filter { present.contains($0) }
    }

    /// The chart's Y-axis / hover row key, per project. Swift Charts groups
    /// and positions `BarMark`s by this value (and the hover code resolves it
    /// back to a project), so it must be unique — but `displayName` is a
    /// lossy, trailing-path-derived label (`ProjectName.display(forSlug:)`)
    /// and two distinct projects (different `projectID`) can legitimately
    /// share one. Disambiguate ONLY the colliding entries — projects with a
    /// unique `displayName` (the common case) render exactly as before.
    private var rowLabels: [String: String] {
        var counts: [String: Int] = [:]
        for project in breakdown { counts[project.displayName, default: 0] += 1 }
        var labels: [String: String] = [:]
        for project in breakdown {
            if (counts[project.displayName] ?? 0) > 1 {
                labels[project.projectID] = "\(project.displayName) (\(project.projectID.suffix(6)))"
            } else {
                labels[project.projectID] = project.displayName
            }
        }
        return labels
    }

    private func rowLabel(for project: ProjectBreakdown) -> String {
        rowLabels[project.projectID] ?? project.displayName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Model mix by project").font(.title3.bold())
                Text("Which model you're using in each project · all time")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // Each row is normalized to 100% — the card's message is the MIX,
            // not the magnitude (that's the By-project table). On an absolute
            // shared axis one dominant project crushes every other row's
            // segments into unreadable slivers.
            Chart(breakdown) { project in
                ForEach(project.segments) { segment in
                    BarMark(
                        x: .value("Share", segment.percent),
                        y: .value("Project", rowLabel(for: project))
                    )
                    .foregroundStyle(Theme.modelColor(segment.family))
                    .cornerRadius(3)
                }
            }
            .chartXScale(domain: 0...100)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                hovered = nearestSegment(at: location, proxy: proxy, geo: geo)
                            case .ended:
                                hovered = nil
                            }
                        }
                }
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let share = value.as(Double.self) {
                            Text(Formatting.percent(share)).font(.caption2)
                        }
                    }
                }
            }
            .frame(height: CGFloat(breakdown.count) * 28 + 20)
            if let hovered {
                hoverCaption(hovered.project, hovered.segment)
            } else {
                Color.clear.frame(height: 14)
            }
            legend
        }
        .card()
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach(presentFamilies, id: \.self) { family in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.modelColor(family)).frame(width: 10, height: 10)
                    Text(family.displayName).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func hoverCaption(_ project: ProjectBreakdown, _ segment: ProjectBreakdown.Segment) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.modelColor(segment.family)).frame(width: 10, height: 10)
            Text("\(rowLabel(for: project)) · \(segment.family.displayName): "
                 + "\(Formatting.tokens(segment.tokens)) (\(Formatting.percent(segment.percent)))")
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    /// Map a hover location to the project row (categorical y) and the
    /// stacked segment under the pointer (cumulative share within that row —
    /// every row spans the full 0–100% axis, so there is no gutter case).
    private func nearestSegment(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy)
        -> (project: ProjectBreakdown, segment: ProjectBreakdown.Segment)? {
        let plotFrame = geo[proxy.plotFrame!]
        guard plotFrame.contains(location) else { return nil }
        let x = location.x - plotFrame.minX
        let y = location.y - plotFrame.minY
        guard let projectName: String = proxy.value(atY: y),
              let project = breakdown.first(where: { rowLabel(for: $0) == projectName }),
              let shareX: Double = proxy.value(atX: x)
        else { return nil }
        var cumulative = 0.0
        for segment in project.segments {
            cumulative += segment.percent
            if shareX <= cumulative { return (project, segment) }
        }
        // Rounded percents can sum to fractionally under 100 — the remainder
        // still belongs to the last segment.
        return project.segments.last.map { (project, $0) }
    }
}
