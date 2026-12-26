import Foundation
import Testing
@testable import UsageMeterKit

@Suite struct LimitFocusTests {
    private func usage(_ provider: AIProvider, _ metrics: [(String, Double)]) -> ProviderUsage {
        ProviderUsage(provider: provider, metrics: metrics.map {
            ProviderLimitMetric(id: "\(provider.rawValue)-\($0.0)", label: $0.0, metric: UsageMetric(percent: $0.1))
        })
    }

    @Test func theFullestLimitLeads() throws {
        let focus = try #require(LimitFocus([
            usage(.claude, [("Session", 42), ("Weekly", 61)]),
            usage(.chatgpt, [("5-Hour Limit", 58)]),
        ]))
        #expect(focus.hero.provider == .claude)
        #expect(focus.hero.metric.label == "Weekly")
        #expect(focus.others.map(\.provider) == [.chatgpt])
        #expect(focus.isPinned == false)
        #expect(focus.unseen.isEmpty)
    }

    @Test func aTieFollowsTheProviderOrder() throws {
        let focus = try #require(LimitFocus([usage(.claude, [("Session", 50)]), usage(.chatgpt, [("Weekly", 50)])]))
        #expect(focus.hero.provider == .claude)
    }

    @Test func aPickedProviderLeadsAndTheClosestBecomesACard() throws {
        let usages = [usage(.claude, [("Session", 80)]), usage(.chatgpt, [("Weekly", 10)])]
        let focus = try #require(LimitFocus(usages, picked: .chatgpt))
        #expect(focus.hero.provider == .chatgpt)
        #expect(focus.closest == .claude)
        #expect(focus.isPinned)
        #expect(focus.others.map(\.provider) == [.claude])
    }

    @Test func aPickWithoutLimitsFallsBackToTheClosest() throws {
        let focus = try #require(LimitFocus([usage(.claude, [("Session", 30)])], picked: .antigravity))
        #expect(focus.hero.provider == .claude)
        #expect(focus.isPinned == false)
        #expect(focus.others.isEmpty)
    }

    @Test func nothingNearALimitIsLeftOut() throws {
        let focus = try #require(LimitFocus([
            usage(.claude, [("Session", 95), ("Weekly", 80), ("Weekly Opus", 78)]),
            usage(.chatgpt, [("5-Hour Limit", 91), ("Weekly Limit", 76), ("Extra", 12)]),
        ]))
        // Claude: Session is large, Weekly is the line under it, Weekly Opus has no place.
        // ChatGPT: the card shows the 5-hour one only.
        #expect(focus.unseen.map(\.metric.label) == ["Weekly Opus", "Weekly Limit"])
        #expect(focus.unseen.map(\.provider) == [.claude, .chatgpt])
    }

    @Test func noLimitsNoFocus() {
        #expect(LimitFocus([]) == nil)
        #expect(LimitFocus([usage(.claude, [])]) == nil)
    }

    @Test func levelsStepAtSeventyFiveAndNinety() {
        #expect(LimitLevel(percent: 74.9) == .normal)
        #expect(LimitLevel(percent: 75) == .warning)
        #expect(LimitLevel(percent: 89.9) == .warning)
        #expect(LimitLevel(percent: 90) == .critical)
        #expect(LimitLevel(percent: 140) == .critical)
    }
}
