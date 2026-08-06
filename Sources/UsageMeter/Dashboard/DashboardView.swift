import SwiftUI
import AppKit
import Charts
import UniformTypeIdentifiers
import UsageMeterKit

/// The full dashboard: free, private, and visually consistent with the popover.
struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @State private var range: DashboardRange = .days30
    // Skip the fade-in for demo/screenshot rendering (ImageRenderer doesn't run .task).
    @State private var appeared = DemoData.isEnabled
    @State private var hovered: DailyPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var allPoints: [DailyPoint] {
        DashboardMetrics.dailyPoints(from: model.snapshot.claudeCode)
    }

    /// "On pace for ~X today" — nil until the profile has enough history.
    private var forecast: DayEndForecast? {
        let stats = model.snapshot.claudeCode
        return DayEndForecast.compute(
            tokensToday: stats.today.totalTokens,
            costToday: stats.todayEstimatedCost,
            now: Date(),
            calendar: .current,
            profile: stats.intradayProfile)
    }

    var body: some View {
        // Computed once per render and threaded into the subviews.
        let all = allPoints
        let points = DashboardMetrics.filtered(all, range: range)
        let insights = DashboardMetrics.insights(points)

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                title
                if DemoData.isEnabled { SampleDataBanner() }
                if let account = model.snapshot.account, account.hasAnyMetric {
                    accountCards(account)
                }
                if model.snapshot.claudeCode.recordCount == 0 {
                    // Zero data: one clear card with the path forward instead of
                    // a wall of hollow charts (worst pre-grant in the store build).
                    emptyStateCard
                } else {
                    historyCard(points)
                    // An empty range renders the chart's own empty message; a row
                    // of zero-cards under it would just restate "nothing here".
                    if insights.totalTokens > 0 { insightsRow(insights) }
                    weekdayCard(all)
                    activityCard(all)
                    claudeCodeSummary
                    if !model.snapshot.claudeCode.byModel.isEmpty { byModelCard }
                    if !model.snapshot.claudeCode.byProject.isEmpty { byProjectCard }
                    if !model.snapshot.claudeCode.byProjectModel.isEmpty {
                        ProjectModelMixCard(breakdown: DashboardMetrics.projectModelBreakdown(
                            model.snapshot.claudeCode.byProjectModel))
                    }
                    TeamCard()
                }
                footer
            }
            .padding(24)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 8)
        }
        .frame(minWidth: 900, minHeight: 640)
        .tint(Theme.accent)
        .managesActivationPolicy()
        .task {
            // Reveal immediately with cached data — don't stay blank while a slow
            // refresh (log scan / network) runs.
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.45)) { appeared = true }
            }
            await model.refresh()
        }
    }

    // MARK: - Title + export

    private var title: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Dashboard").font(.largeTitle.bold())
                Text("Your Claude usage at a glance. Only token counts, models, and timestamps are read — everything stays on this Mac.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button { exportCSV() } label: { Label("Export CSV (Current Range)", systemImage: "tablecells") }
                Button { exportImage() } label: { Label("Export Image (PNG)", systemImage: "photo") }
                Divider()
                Button { exportTeamSummary() } label: { Label("Export Team Summary (.umteam)", systemImage: "person.2") }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    // MARK: - Account cards

    private func accountCards(_ account: AccountUsage) -> some View {
        HStack(spacing: 14) {
            if let s = account.session { accountCard("Current Session", key: "Session", s) }
            if let w = account.weekly { accountCard("Weekly Limit", key: "Weekly", w) }
            if let o = account.weeklyOpus { accountCard("Weekly Opus", key: "Weekly Opus", o) }
            // Real claude.ai spend only when there is any — a subscription user
            // with $0 pay-as-you-go shouldn't see a big zero-dollar hero card.
            if let spend = account.spend, spend.usedAmount > 0 { spendCard(spend) }
        }
    }

    private func accountCard(_ title: String, key: String, _ metric: UsageMetric) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text("\(metric.displayPercent)%")
                .font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Theme.numeralColor(metric.percent))
            UsageBar(percent: metric.percent, color: Theme.usageColor(metric.percent))
            TimelineView(.periodic(from: .now, by: 60)) { context in
                VStack(alignment: .leading, spacing: 5) {
                    if let reset = Formatting.resetDescription(to: metric.resetsAt, now: context.date) {
                        Text("Resets \(reset)").font(.caption).foregroundStyle(.secondary)
                    }
                    dashProjection(model.projection(for: key, metric, now: context.date))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// "When will you run out" — the burn projection on a dashboard account card.
    @ViewBuilder
    private func dashProjection(_ proj: UsageProjection) -> some View {
        let rate = proj.ratePerHour.map { "≈ \(String(format: "%.0f", $0))%/hr" }
        switch proj.status {
        case .exhausts(let ttl, _):
            projStack("exclamationmark.triangle.fill", Theme.warning,
                      "Hits the limit in ~\(Formatting.duration(ttl)) — before it resets", rate)
        case .resetsFirst(let ttl):
            projStack("checkmark.circle", Theme.ok,
                      "Resets before the limit (~\(Formatting.duration(ttl)) to limit)", rate)
        case .gathering:
            Text("Gathering your pace…").font(.caption2).foregroundStyle(.tertiary)
        case .notRising:
            Text("Not rising right now").font(.caption2).foregroundStyle(.tertiary)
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

    private func spendCard(_ spend: SpendInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pay-as-you-go").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(Formatting.money(spend.usedAmount, currency: spend.currency))
                .font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.primary)
            Text("real spend (this period)").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: - Zero-data empty state

    /// One centered card for the no-data dashboard: the scanning state, the
    /// store build's grant CTA, or "appears automatically".
    private var emptyStateCard: some View {
        VStack(spacing: 12) {
            if !model.hasCompletedFirstRefresh {
                ProgressView()
                Text("Scanning session logs…")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 34)).foregroundStyle(.tertiary)
                Text("No Claude Code usage yet").font(.title3.weight(.semibold))
                #if APPSTORE
                if !ClaudeFolderAccess.isGranted {
                    Text("UsageMeter reads Claude Code's local session logs — token counts only, never your messages.")
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Task { await model.grantClaudeFolderAccess() }
                    } label: {
                        Label("Grant access to ~/.claude…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Claude Code keeps its session logs in the hidden ~/.claude folder in your home folder.")
                } else {
                    usageAppearsAutomatically
                }
                #else
                usageAppearsAutomatically
                #endif
            }
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .card()
    }

    private var usageAppearsAutomatically: some View {
        VStack(spacing: 6) {
            Text("Use Claude Code and your usage appears here automatically — everything stays on this Mac.")
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Link("New to Claude Code?", destination: URL(string: "https://claude.com/claude-code")!)
                .font(.callout)
        }
    }

    // MARK: - Usage history chart

    private func historyCard(_ points: [DailyPoint]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Usage history").font(.title3.bold())
                    Text("Claude Code tokens per day").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $range) {
                    ForEach(DashboardRange.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if points.allSatisfy({ $0.tokens == 0 }) {
                Text("No Claude Code usage in this range yet.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                let trend = (range == .days7) ? [] : DashboardMetrics.movingAverage(points)
                let today = Calendar.current.startOfDay(for: Date())
                let projection = (range == .days7 || range == .days30)
                    ? forecast.flatMap { f -> (date: Date, from: Int, to: Int)? in
                        guard let todayPoint = points.last, todayPoint.date == today,
                              f.projectedTokens > todayPoint.tokens else { return nil }
                        return (today, todayPoint.tokens, f.projectedTokens)
                    }
                    : nil
                Chart {
                    ForEach(points) { point in
                        BarMark(
                            x: .value("Day", point.date, unit: .day),
                            y: .value("Tokens", point.tokens)
                        )
                        .foregroundStyle(Theme.chartGradient)
                        .cornerRadius(3)
                    }
                    // Today's likely remainder — same hue, translucent, capped by a
                    // dashed rule so it can't be mistaken for real usage.
                    if let projection {
                        BarMark(
                            x: .value("Day", projection.date, unit: .day),
                            yStart: .value("Tokens", projection.from),
                            yEnd: .value("Projected", projection.to)
                        )
                        .foregroundStyle(Theme.data.opacity(0.16))
                        .cornerRadius(3)
                        RuleMark(y: .value("Projected", projection.to))
                            .foregroundStyle(Theme.dataMuted)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .annotation(position: .top, alignment: .trailing) {
                                Text("on pace · \(Formatting.tokens(projection.to))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    ForEach(trend) { p in
                        LineMark(
                            x: .value("Day", p.date, unit: .day),
                            y: .value("7-day avg", p.value)
                        )
                        .foregroundStyle(Theme.dataMuted)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                        .interpolationMethod(.monotone)
                    }
                    if let hovered {
                        RuleMark(x: .value("Day", hovered.date, unit: .day))
                            .foregroundStyle(.secondary.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(
                                position: .top, spacing: 6,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                            ) {
                                hoverTooltip(hovered)
                            }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    hovered = nearestPoint(points, at: location, proxy: proxy, geo: geo)
                                case .ended:
                                    hovered = nil
                                }
                            }
                    }
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let i = value.as(Int.self) { Text(Formatting.axisTokens(i)).font(.caption2) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xStrideCount(points))) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 220)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: range)
                if range != .days7 {
                    HStack(spacing: 5) {
                        Rectangle().fill(Theme.dataMuted).frame(width: 14, height: 1.5)
                        Text("7-day average").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .card()
    }

    /// Map a hover location to the day column under the pointer.
    private func nearestPoint(_ points: [DailyPoint], at location: CGPoint,
                              proxy: ChartProxy, geo: GeometryProxy) -> DailyPoint? {
        let plotFrame = geo[proxy.plotFrame!]
        guard plotFrame.contains(location),
              let date: Date = proxy.value(atX: location.x - plotFrame.minX) else { return nil }
        let day = Calendar.current.startOfDay(for: date)
        return points.first { $0.date == day }
    }

    private func hoverTooltip(_ point: DailyPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(point.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.caption2).foregroundStyle(.secondary)
            Text(Formatting.tokens(point.tokens)).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator, lineWidth: 0.5))
    }

    private func xStrideCount(_ points: [DailyPoint]) -> Int {
        switch range {
        case .days7: return 1
        case .days30: return 5
        case .days90: return 14
        case .all:
            guard let first = points.first?.date, let last = points.last?.date else { return 7 }
            let span = Calendar.current.dateComponents([.day], from: first, to: last).day ?? points.count
            return max(1, span / 8)
        }
    }

    // MARK: - Insights

    private func insightsRow(_ insights: UsageInsights) -> some View {
        // Icons stay neutral: the semantic color ramp is reserved for limit
        // proximity — a red flame on a neutral fact reads as a false alarm.
        // Adaptive grid: with the forecast card present this row holds 5 cards
        // and must wrap rather than squeeze.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
            if let forecast {
                insightCard("gauge.with.needle", "~" + Formatting.tokens(forecast.projectedTokens),
                            forecastLabel(forecast), .secondary)
            }
            if let wow = DashboardMetrics.weekOverWeekChange(allPoints) {
                insightCard(wow >= 0 ? "arrow.up.right" : "arrow.down.right",
                            String(format: "%+.0f%%", wow * 100),
                            "vs previous 7 days", .secondary)
            }
            insightCard("chart.bar.fill", Formatting.tokens(insights.averageDailyTokens), "Avg / active day", .secondary)
            insightCard("flame.fill", insights.peak.map { Formatting.tokens($0.tokens) } ?? "—", peakLabel(insights), .secondary)
            insightCard("calendar", "\(insights.activeDays)", "Active days", .secondary)
            insightCard("number", Formatting.tokens(insights.totalTokens), "Total tokens (range)", .secondary)
        }
    }

    private func peakLabel(_ insights: UsageInsights) -> String {
        guard let peak = insights.peak else { return "Peak day" }
        return "Peak · \(peak.date.formatted(.dateTime.month(.abbreviated).day()))"
    }

    /// Caption for the day-end forecast card ("On pace today · 1.2M–1.8M").
    private func forecastLabel(_ forecast: DayEndForecast) -> String {
        "On pace today · \(Formatting.tokens(forecast.lowTokens))–\(Formatting.tokens(forecast.highTokens))"
    }

    private func insightCard(_ icon: String, _ value: String, _ label: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: - Weekday profile

    /// Average tokens per weekday (up to the last 12 weeks) — "which days do I
    /// actually work". Today's weekday carries the full data ink; the rest stay muted.
    @ViewBuilder
    private func weekdayCard(_ allPoints: [DailyPoint]) -> some View {
        let averages = DashboardMetrics.weekdayAverages(allPoints)
        if averages.contains(where: { $0.averageTokens > 0 }) {
            let todayWeekday = Calendar.current.component(.weekday, from: Date())
            let symbols = Calendar.current.shortWeekdaySymbols // index 0 = Sunday
            // Present in the user's week order (firstWeekday-based).
            let ordered = orderedByFirstWeekday(averages)
            let observedWeeks = DashboardMetrics.weekdayObservedWeeks(allPoints)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Weekly rhythm").font(.title3.bold())
                    Text("Average tokens by weekday · last \(observedWeeks == 1 ? "week" : "\(observedWeeks) weeks")")
                        .font(.caption).foregroundStyle(.secondary)
                    if let caption = weekdayComparisonCaption(averages, todayWeekday: todayWeekday) {
                        Text(caption).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Chart(ordered) { item in
                    BarMark(
                        x: .value("Weekday", symbols[item.weekday - 1]),
                        y: .value("Tokens", item.averageTokens)
                    )
                    .foregroundStyle(item.weekday == todayWeekday
                                     ? AnyShapeStyle(Theme.data)
                                     : AnyShapeStyle(Theme.dataMuted.opacity(0.55)))
                    .cornerRadius(3)
                }
                .chartXScale(domain: ordered.map { symbols[$0.weekday - 1] })
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let i = value.as(Int.self) { Text(Formatting.axisTokens(i)).font(.caption2) }
                        }
                    }
                }
                .frame(height: 130)
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.data).frame(width: 10, height: 10)
                    Text("Today").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .card()
        }
    }

    private func orderedByFirstWeekday(_ averages: [WeekdayAverage]) -> [WeekdayAverage] {
        let first = Calendar.current.firstWeekday
        return averages.sorted {
            ((($0.weekday - first) + 7) % 7) < ((($1.weekday - first) + 7) % 7)
        }
    }

    /// "Today runs 18% above your usual" / "12% below your usual" — plain
    /// comparison of today's weekday average against the overall average
    /// across the ACTIVE weekdays only (averageTokens > 0), so inactive days
    /// (e.g. weekends for a developer tool) don't drag the baseline down and
    /// make every active day look artificially "above usual". Nil when
    /// there's no usable baseline.
    private func weekdayComparisonCaption(_ averages: [WeekdayAverage], todayWeekday: Int) -> String? {
        guard let todayAverage = averages.first(where: { $0.weekday == todayWeekday })?.averageTokens else {
            return nil
        }
        let activeAverages = averages.filter { $0.averageTokens > 0 }
        guard !activeAverages.isEmpty else { return nil }
        let overall = Double(activeAverages.reduce(0) { $0 + $1.averageTokens }) / Double(activeAverages.count)
        guard overall > 0 else { return nil }
        let diff = (Double(todayAverage) - overall) / overall * 100
        if abs(diff) < 5 { return "About your usual day" }
        let direction = diff >= 0 ? "above" : "below"
        return "Today runs \(Formatting.percent(abs(diff))) \(direction) your usual"
    }

    // MARK: - Activity grid

    private func activityCard(_ allPoints: [DailyPoint]) -> some View {
        let spikes = DashboardMetrics.anomalousDays(allPoints)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Activity").font(.title3.bold())
                Text("Daily usage over the last 12 months").font(.caption).foregroundStyle(.secondary)
            }
            ActivityGrid(points: allPoints)
            if let top = spikes.first {
                Label {
                    Text("\(spikes.count) unusually heavy \(spikes.count == 1 ? "day" : "days") — peak "
                         + "\(Formatting.tokens(top.tokens)) on "
                         + top.date.formatted(.dateTime.month(.abbreviated).day()))
                } icon: {
                    Image(systemName: "sparkle.magnifyingglass").foregroundStyle(Theme.data)
                }
                .font(.caption).foregroundStyle(.secondary)
                .help("Days noticeably busier than usual for you.")
            }
        }
        .card()
    }

    // MARK: - Claude Code summary

    private var claudeCodeSummary: some View {
        let cc = model.snapshot.claudeCode
        return VStack(alignment: .leading, spacing: 12) {
            Text("Claude Code").font(.title3.bold())
            HStack(spacing: 28) {
                stat("Responses", "\(cc.recordCount)")
                stat("Sessions", "\(cc.sessionCount)")
                stat("All-time tokens", Formatting.tokens(cc.total.totalTokens))
                stat("Tokens / session", Formatting.tokens(cc.total.totalTokens / max(1, cc.sessionCount)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - By model

    private var byModelCard: some View {
        // Range-coherent: follows the Usage History range picker (all-time list
        // was silently shown for every range before).
        let models = range == .all
            ? model.snapshot.claudeCode.byModel
            : DashboardMetrics.modelUsage(model.snapshot.claudeCode.dailyByModel, range: range)
        let maxTokens = max(1, models.map { $0.usage.totalTokens }.max() ?? 1)
        let totalTokens = models.reduce(0) { $0 + $1.usage.totalTokens }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("By model").font(.title3.bold())
                Text("· \(range.proseLabel)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(models) { m in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(m.family.displayName).font(.callout.weight(.medium))
                        Spacer()
                        Text(Formatting.percent(totalTokens > 0
                                                 ? Double(m.usage.totalTokens) / Double(totalTokens) * 100 : 0))
                            .foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing).monospacedDigit()
                        Text(Formatting.tokens(m.usage.totalTokens)).monospacedDigit()
                            .frame(width: 80, alignment: .trailing)
                    }
                    .font(.callout)
                    UsageBar(percent: Double(m.usage.totalTokens) / Double(maxTokens) * 100,
                             color: Theme.data, height: 6)
                }
            }
        }
        .card()
    }

    // MARK: - By project

    private var byProjectCard: some View {
        let allProjects = model.snapshot.claudeCode.byProject
        let projects = Array(allProjects.prefix(8))
        let totalTokens = allProjects.reduce(0) { $0 + $1.usage.totalTokens }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("By project").font(.title3.bold())
                // Honest label: this table is NOT range-scoped (per-project
                // per-day buckets aren't kept).
                Text("· all time").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("Project").frame(maxWidth: .infinity, alignment: .leading)
                Text("Sessions").frame(width: 70, alignment: .trailing)
                Text("%").frame(width: 46, alignment: .trailing)
                Text("Tokens").frame(width: 80, alignment: .trailing)
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(projects) { p in
                HStack {
                    Text(p.displayName).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(p.sessionCount)").frame(width: 70, alignment: .trailing)
                    Text(Formatting.percent(totalTokens > 0
                                             ? Double(p.usage.totalTokens) / Double(totalTokens) * 100 : 0))
                        .foregroundStyle(.secondary)
                        .frame(width: 46, alignment: .trailing)
                    Text(Formatting.tokens(p.usage.totalTokens)).frame(width: 80, alignment: .trailing)
                }
                .font(.callout).monospacedDigit()
            }
        }
        .card()
    }

    // MARK: - Footer

    private var footer: some View {
        Text("Privacy: UsageMeter reads only token counts, model names, and timestamps — never your messages. Everything stays on this Mac.")
            .font(.caption2).foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Export

    /// A compact, brandable card rendered to PNG for sharing.
    private var shareableCard: some View {
        let cc = model.snapshot.claudeCode
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.50percent").foregroundStyle(Theme.data)
                Text("UsageMeter").font(.title2.bold())
            }
            if let a = model.snapshot.account, a.hasAnyMetric {
                HStack(spacing: 28) {
                    if let s = a.session { shareStat("Session", "\(s.displayPercent)%") }
                    if let w = a.weekly { shareStat("Weekly", "\(w.displayPercent)%") }
                    if let o = a.weeklyOpus { shareStat("Weekly Opus", "\(o.displayPercent)%") }
                }
            }
            HStack(spacing: 28) {
                shareStat("All-time tokens", Formatting.tokens(cc.total.totalTokens))
                shareStat("Active days", "\(cc.byDay.filter { $0.usage.totalTokens > 0 }.count)")
                shareStat("Sessions", "\(cc.sessionCount)")
            }
            Text("Tracked locally & privately with UsageMeter")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(width: 460, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func shareStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(Theme.data)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Stage-0 team exchange: write a stats-only `.umteam` summary the user can
    /// send to their team admin (no projects, no content — see TeamSummary).
    private func exportTeamSummary() {
        let summary = TeamSummary.make(
            from: model.snapshot.claudeCode,
            member: NSFullUserName(),
            now: Date())
        let name = NSFullUserName().split(separator: " ").first.map(String.init) ?? "member"
        let day = Date().formatted(.iso8601.year().month().day())
        save(data: summary.encode(),
             suggestedName: "\(name)-\(day).\(TeamSummary.fileExtension)",
             type: UTType(filenameExtension: TeamSummary.fileExtension) ?? .json)
    }

    private func exportCSV() {
        let daysInRange = Set(DashboardMetrics.filtered(allPoints, range: range).map { $0.day })
        var csv = "date,tokens,input,cache_creation,cache_read,output,api_value_usd\n"
        for d in model.snapshot.claudeCode.byDay where daysInRange.contains(d.day) {
            let u = d.usage
            let cost = d.estimatedCost.map { String(format: "%.4f", $0) } ?? ""
            csv += "\(d.day),\(u.totalTokens),\(u.inputTokens),\(u.cacheCreationTokens),\(u.cacheReadTokens),\(u.outputTokens),\(cost)\n"
        }
        save(data: Data(csv.utf8), suggestedName: "usagemeter-\(range.label).csv", type: .commaSeparatedText)
    }

    private func exportImage() {
        let renderer = ImageRenderer(content: shareableCard)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            present(error: "Couldn't render the image.")
            return
        }
        save(data: png, suggestedName: "usagemeter-summary.png", type: .png)
    }

    private func save(data: Data, suggestedName: String, type: UTType) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url)
        } catch {
            present(error: error.localizedDescription)
        }
    }

    private func present(error message: String) {
        let alert = NSAlert()
        alert.messageText = "Export failed"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
