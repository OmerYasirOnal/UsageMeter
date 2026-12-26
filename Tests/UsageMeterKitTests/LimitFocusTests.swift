import Foundation
import Testing
@testable import UsageMeterKit

@Suite struct LimitFocusTests {
    private func usage(_ provider: AIProvider, _ metrics: [(String, Double)]) -> ProviderUsage {
        ProviderUsage(provider: provider, metrics: metrics.map {
            ProviderLimitMetric(id: "\(provider.rawValue)-\($0.0)", label: $0.0, metric: UsageMetric(percent: $0.1))
        })
    }

    @Test func theFullestLimitLeadsWhicheverKindItIs() throws {
        let usages = [usage(.claude, [("5-Hour Limit", 25), ("Weekly", 88), ("Weekly Opus", 10)]),
                      usage(.chatgpt, [("5-Hour Limit", 3), ("Weekly Limit", 18)])]
        let focus = try #require(LimitFocus(usages))
        #expect(focus.hero.id == "claude-Weekly")
        // Unasked: the other window of the same account, and the fullest one of the others.
        #expect(focus.cards.map(\.id) == ["claude-5-Hour Limit", "chatgpt-Weekly Limit"])
        #expect(focus.isPinned == false)
        #expect(focus.unseen.isEmpty)

        let short = try #require(LimitFocus([usage(.claude, [("5-Hour Limit", 92), ("Weekly", 88)])]))
        #expect(short.hero.id == "claude-5-Hour Limit")
    }

    @Test func onlyTheChosenLimitsBecomeCards() throws {
        let usages = [usage(.claude, [("5-Hour Limit", 25), ("Weekly", 60)]),
                      usage(.chatgpt, [("5-Hour Limit", 3), ("Weekly Limit", 18)])]
        let focus = try #require(LimitFocus(usages, chosen: ["chatgpt-5-Hour Limit", "gone"]))
        #expect(focus.hero.id == "claude-Weekly")
        #expect(focus.cards.map(\.id) == ["chatgpt-5-Hour Limit"])
        #expect(try #require(LimitFocus(usages, chosen: [])).cards.isEmpty)
    }

    @Test func aTieFollowsTheProviderOrder() throws {
        let focus = try #require(LimitFocus([usage(.claude, [("Session", 50)]), usage(.chatgpt, [("Weekly", 50)])]))
        #expect(focus.hero.provider == .claude)
    }

    @Test func aPickedLimitLeadsAndTheClosestBecomesACard() throws {
        let usages = [usage(.claude, [("Session", 80)]), usage(.chatgpt, [("Weekly", 10)])]
        let focus = try #require(LimitFocus(usages, chosen: ["chatgpt-Weekly"], picked: "chatgpt-Weekly"))
        #expect(focus.hero.provider == .chatgpt)
        #expect(focus.closest.provider == .claude)
        #expect(focus.isPinned)
        #expect(focus.cards.map(\.provider) == [.claude])
        // Gone now: back to the closest.
        #expect(try #require(LimitFocus(usages, picked: "gone")).isPinned == false)
    }

    @Test func nothingNearALimitIsLeftOut() throws {
        let usages = [usage(.claude, [("Session", 95), ("Weekly", 80), ("Weekly Opus", 78)]),
                      usage(.chatgpt, [("5-Hour Limit", 91), ("Weekly Limit", 76), ("Extra", 12)])]
        #expect(try #require(LimitFocus(usages)).unseen.map(\.metric.label) == ["Weekly Opus", "Weekly Limit"])
        #expect(try #require(LimitFocus(usages, chosen: [])).unseen.count == 4)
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
