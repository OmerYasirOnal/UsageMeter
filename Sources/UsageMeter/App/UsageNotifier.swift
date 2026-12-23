import Foundation
import UserNotifications
import UsageMeterKit

/// Raises local notifications at 75/90% and when burn-rate projects hitting a
/// limit before reset. Decision logic lives in `NotificationPolicy` (Kit); this is
/// the plumbing + per-metric state persistence.
@MainActor
final class UsageNotifier {
    private let defaultsKey = "notifier.metricStates.v1"
    private var states: [String: MetricAlertState] = [:]
    /// Last-known delivery permission — refreshed from the system on every
    /// `evaluate()`, never trusted across passes.
    private(set) var authorized = false

    init() { load() }

    /// Needs a real app bundle (not an unbundled `swift run`).
    private var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    func requestAuthorizationIfNeeded() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in self.authorized = granted }
        }
    }

    /// Evaluate the latest snapshot data and fire any due notifications.
    /// Account metrics need Source A; the daily-budget alert works from local
    /// Source-B data alone (incl. the local-only App Store build).
    /// Only advances de-dup state when delivery is actually possible (bundled +
    /// authorized), so thresholds aren't silently "used up" before we can notify.
    /// Permission is requested just-in-time — the first moment an alert is
    /// actually due, never at launch — so the system dialog appears in context.
    func evaluate(_ account: AccountUsage?,
                  chatGPT: ProviderUsage? = nil,
                  antigravity: ProviderUsage? = nil,
                  todayTokens: Int,
                  dailyBudgetTokens: Int,
                  enabled: Bool,
                  now: Date = Date()) async {
        guard enabled, isAvailable else { return }
        // Re-read the REAL status every pass (never a cached one-shot bool): a
        // grant or revoke made in System Settings takes effect without relaunch.
        let status = await currentAuthorizationStatus()
        authorized = (status == .authorized || status == .provisional)
        var nextStates = states
        var toFire: [UsageAlert] = []
        if let account {
            let metrics: [(String, UsageMetric?)] = [
                ("Session", account.session),
                ("Weekly", account.weekly),
                ("Weekly Opus", account.weeklyOpus),
                ("Weekly Fable", account.weeklyFable)
            ]
            for (name, metric) in metrics {
                guard let metric else { continue }
                let result = NotificationPolicy.evaluate(
                    metricName: name, percent: metric.percent, resetsAt: metric.resetsAt,
                    now: now, prior: states[name])
                nextStates[name] = result.state
                toFire.append(contentsOf: result.alerts)
            }
        }
        for provider in [chatGPT, antigravity].compactMap({ $0 }) {
            for item in provider.metrics {
                let name = "\(provider.provider.displayName) \(item.label)"
                let result = NotificationPolicy.evaluate(
                    metricName: name, percent: item.metric.percent, resetsAt: item.metric.resetsAt,
                    now: now, prior: states[name])
                nextStates[name] = result.state
                toFire.append(contentsOf: result.alerts)
            }
        }
        let budgetResult = DailyBudgetPolicy.evaluate(
            todayTokens: todayTokens, budgetTokens: dailyBudgetTokens,
            dayKey: Self.dayKey(for: now), prior: states[DailyBudgetPolicy.metricName])
        nextStates[DailyBudgetPolicy.metricName] = budgetResult.state
        toFire.append(contentsOf: budgetResult.alerts)
        guard authorized else {
            // Not (yet) authorized. If an alert is actually due and the user was
            // never asked, ask now — the one moment a permission request has
            // genuine context (denied stays silent; never re-nag). State stays
            // untouched either way, so the due alert fires on the next evaluate
            // once authorized.
            if !toFire.isEmpty, status == .notDetermined { requestAuthorizationIfNeeded() }
            return
        }
        states = nextStates
        save()
        toFire.forEach(post)
    }

    /// The system's actual authorization status (only the Sendable enum crosses
    /// back onto the main actor).
    private func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    /// Local-calendar day key (what a user means by "today").
    private static func dayKey(for date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// Clear remembered state (e.g. on logout) so a fresh login re-alerts cleanly.
    func reset() {
        states = [:]
        save()
    }

    // MARK: - Private

    private func post(_ alert: UsageAlert) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "\(alert.id)-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([String: MetricAlertState].self, from: data) else { return }
        states = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(states) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}
