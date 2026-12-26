import SwiftUI
import UsageMeterKit

/// The popover's limits: the one closest to full as a large gauge, the other
/// providers as cards that take its place when clicked.
///
/// Only the dial moves, once, on opening or on a click (see `FocusDial`). Everything
/// else is drawn in place, so opening the popover costs next to nothing.
struct LimitFocusView: View {
    let usages: [ProviderUsage]
    /// "Weekly: at this pace full in about 2h" for each limit that is on course to run out.
    let paceWarnings: (ProviderUsage, Date) -> [String]
    /// Tokens this Mac's logs show since the provider's windows began.
    let spend: (AIProvider, Date) -> WindowSpend?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: AIProvider?

    var body: some View {
        // Once a minute, for the reset times and the age of old readings.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let focus = LimitFocus(usages, picked: picked) {
                VStack(spacing: 10) {
                    badge(focus)
                    hero(focus, now: context.date)
                    companionRow(focus.hero, now: context.date)
                    if let spent = spend(focus.hero.provider, context.date) { spendRow(spent) }
                    warnings(focus, now: context.date)
                    if !focus.others.isEmpty { cards(focus, now: context.date) }
                }
            }
        }
        // The next opening starts again from the closest limit.
        .onWindowVisibility { visible in
            if !visible { picked = nil }
        }
    }

    // MARK: - Large view

    @ViewBuilder
    private func badge(_ focus: LimitFocus) -> some View {
        if focus.isPinned {
            Button { picked = nil } label: {
                pill(icon: "chevron.left", text: "Back to closest limit", color: Theme.accent)
            }
            .buttonStyle(.plain)
        } else {
            switch LimitLevel(percent: focus.hero.metric.metric.percent) {
            case .normal: pill(icon: "scope", text: "Closest limit", color: Theme.accent)
            case .warning: pill(icon: "exclamationmark.triangle.fill", text: "Warning: over 75%", color: Theme.warning)
            case .critical: pill(icon: "exclamationmark.octagon.fill", text: "Critical: over 90%", color: Theme.danger)
            }
        }
    }

    private func pill(icon: String, text: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(nsColor: .quaternarySystemFill), in: Capsule())
    }

    private func hero(_ focus: LimitFocus, now: Date) -> some View {
        let entry = focus.hero
        let metric = entry.metric.metric
        let color = Theme.limitColor(entry.provider, metric.percent)
        return VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle().fill(Theme.providerColor(entry.provider)).frame(width: 8, height: 8)
                Text(entry.provider.displayName).font(.headline)
                Text(entry.metric.label).font(.callout).foregroundStyle(.secondary)
                ReadingAge(date: entry.usage.fetchedAt)
            }
            .lineLimit(1)
            ZStack(alignment: .bottom) {
                ZStack {
                    FocusDial(fraction: GaugeGeometry.fillFraction(percent: metric.percent),
                              color: color, animated: !reduceMotion)
                        .accessibilityHidden(true)
                    VStack(spacing: -4) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(metric.displayPercent)")
                                .font(.system(size: 54, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text("%").font(.system(size: 22, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                        }
                        Text("used").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 176, height: 176)
                if let reset = Formatting.resetDescription(to: metric.resetsAt, now: now) {
                    Label("Resets \(reset)", systemImage: "clock")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(nsColor: .quaternarySystemFill), in: Capsule())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.provider.displayName) \(entry.metric.label)")
        .accessibilityValue(spokenValue(entry, now: now))
    }

    /// The other kind of window of the same account: weekly under 5-hour, and back.
    @ViewBuilder
    private func companionRow(_ entry: LimitFocus.Entry, now: Date) -> some View {
        if let other = entry.usage.companionMetric {
            let percent = other.metric.percent
            VStack(spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(other.label) ").foregroundStyle(.secondary)
                        + Text("\(other.metric.displayPercent)%").fontWeight(.semibold)
                        .foregroundStyle(Theme.numeralColor(percent))
                    Spacer(minLength: 0)
                    if let reset = Formatting.resetDescription(to: other.metric.resetsAt, now: now) {
                        Text("Resets \(reset)").foregroundStyle(.secondary)
                    }
                }
                .font(.caption).monospacedDigit().lineLimit(1)
                UsageBar(percent: percent,
                         color: Theme.limitColor(entry.provider, percent), height: 4, showsThresholdTicks: false)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func spendRow(_ spent: WindowSpend) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if let tokens = spent.fiveHours { spendColumn("In this 5-hour window", tokens) }
            if let tokens = spent.week { spendColumn("In this week's window", tokens) }
        }
        .help("Tokens in this Mac's logs since each limit window began. Use on the web or another device is not counted.")
    }

    private func spendColumn(_ title: String, _ tokens: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text("\(Formatting.tokens(tokens)) tokens").font(.callout.weight(.semibold)).monospacedDigit()
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Limits close to full that have no place above, and limits on course to run out.
    @ViewBuilder
    private func warnings(_ focus: LimitFocus, now: Date) -> some View {
        let close = focus.unseen.map { item in
            let metric = item.metric.metric
            let reset = Formatting.resetDescription(to: metric.resetsAt, now: now).map { ", resets \($0)" } ?? ""
            return (text: "\(item.provider.displayName) \(item.metric.label) \(metric.displayPercent)%\(reset)",
                    level: LimitLevel(percent: metric.percent))
        }
        let pace = ([focus.hero] + focus.others).flatMap { entry in
            paceWarnings(entry.usage, now).map { (text: "\(entry.provider.displayName) \($0)", level: LimitLevel.warning) }
        }
        if !close.isEmpty || !pace.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(close + pace, id: \.text) { line in
                    Label(line.text, systemImage: symbol(for: line.level))
                        .font(.caption)
                        .foregroundStyle(line.level == .critical ? Theme.danger : Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func symbol(for level: LimitLevel) -> String {
        level == .critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill"
    }

    // MARK: - Cards

    private func cards(_ focus: LimitFocus, now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(focus.others) { entry in
                card(entry, now: now) { picked = entry.provider == focus.closest ? nil : entry.provider }
            }
        }
    }

    private func card(_ entry: LimitFocus.Entry, now: Date, action: @escaping () -> Void) -> some View {
        let percent = entry.metric.metric.percent
        let level = LimitLevel(percent: percent)
        let age = ReadingAge.text(entry.usage.fetchedAt, now: now)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle().fill(Theme.providerColor(entry.provider)).frame(width: 7, height: 7)
                    Text(entry.provider.displayName).font(.caption.weight(.semibold))
                    Spacer(minLength: 2)
                    if level > .normal {
                        Image(systemName: symbol(for: level))
                            .font(.caption2)
                    }
                    Text("\(entry.metric.metric.displayPercent)%").font(.callout.weight(.bold)).monospacedDigit()
                }
                .foregroundStyle(Theme.numeralColor(percent))
                UsageBar(percent: percent,
                         color: Theme.limitColor(entry.provider, percent), height: 4, showsThresholdTicks: false)
                // Which window the number is for, and when it frees up.
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.metric.label)
                    if let reset = shortReset(entry.metric.metric.resetsAt, now: now) { Text("resets \(reset)") }
                    if let age { Text(age) }
                }
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .quaternarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                if level > .normal {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Theme.numeralColor(percent).opacity(0.7), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(entry.provider.displayName) large")
        .accessibilityLabel("Show \(entry.provider.displayName)")
        .accessibilityValue("\(entry.metric.label), \(spokenValue(entry, now: now))")
    }

    /// A card is narrow: the countdown within a day, else the weekday and time.
    private func shortReset(_ date: Date?, now: Date) -> String? {
        guard let date else { return nil }
        guard date.timeIntervalSince(now) < 86_400 else { return Formatting.weekdayTime(date) }
        return Formatting.countdown(to: date, now: now).map { "in \($0)" }
    }

    private func spokenValue(_ entry: LimitFocus.Entry, now: Date) -> String {
        let metric = entry.metric.metric
        var parts = ["\(metric.displayPercent) percent used"]
        if let reset = Formatting.resetDescription(to: metric.resetsAt, now: now) { parts.append("resets \(reset)") }
        if let age = ReadingAge.text(entry.usage.fetchedAt, now: now) { parts.append(age) }
        return parts.joined(separator: ", ")
    }
}
