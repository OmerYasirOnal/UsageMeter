import Testing
import Foundation
@testable import UsageMeterKit

private let fixedNow = TestTime.date("2026-06-30T12:00:00Z")

// MARK: - Adaptive refresh policy

@Suite struct AccountRefreshPolicyTests {

    @Test func loggedOutUsesBase() {
        #expect(AccountRefreshPolicy.interval(peakPercent: nil, base: 180) == 180)
    }

    @Test func tightensNearLimitAndClampsToMinimum() {
        #expect(AccountRefreshPolicy.interval(peakPercent: 95, base: 180) == 60)
    }

    @Test func scalesByUtilizationBand() {
        #expect(AccountRefreshPolicy.interval(peakPercent: 80, base: 180) == 90)
        #expect(AccountRefreshPolicy.interval(peakPercent: 60, base: 180) == 180)
        #expect(AccountRefreshPolicy.interval(peakPercent: 10, base: 180) == 270) // low usage → base × 1.5
    }

    @Test func clampsToMaximum() {
        #expect(AccountRefreshPolicy.interval(peakPercent: 10, base: 2000) == 1800)
    }
}

// MARK: - Models, hosts, endpoint store

@Suite struct AccountModelTests {
    @Test func peakAndHasAnyMetric() {
        #expect(AccountUsage().hasAnyMetric == false)
        let u = AccountUsage(session: UsageMetric(percent: 12),
                             weekly: UsageMetric(percent: 80),
                             weeklyOpus: UsageMetric(percent: 55),
                             weeklyFable: UsageMetric(percent: 95))
        #expect(u.hasAnyMetric)
        #expect(u.peakPercent == 95)
    }

    @Test func displayPercentClampsAndRounds() {
        #expect(UsageMetric(percent: 42.6).displayPercent == 43)
        #expect(UsageMetric(percent: 42.5).displayPercent + UsageMetric(percent: 42.5).displayPercentLeft == 100)
        #expect(UsageMetric(percent: 130).displayPercentLeft == 0)
        #expect(UsageMetric(percent: -5).displayPercent == 0)
    }
}
