import Foundation
import Testing
@testable import UsageMeterKit

@Suite struct GaugeGeometryTests {
    @Test func zeroPercentHasNoFill() {
        #expect(GaugeGeometry.fillFraction(percent: 0) == 0)
    }

    @Test func fiftyPercentIsHalfFilled() {
        #expect(GaugeGeometry.fillFraction(percent: 50) == 0.5)
    }

    @Test func hundredPercentIsFullyFilled() {
        #expect(GaugeGeometry.fillFraction(percent: 100) == 1.0)
    }

    @Test func clampsBelowZero() {
        #expect(GaugeGeometry.fillFraction(percent: -20) == 0)
    }

    @Test func clampsAboveHundred() {
        #expect(GaugeGeometry.fillFraction(percent: 150) == 1.0)
    }

    // MARK: - blockFraction (elapsed-time ring fill)

    private let start = Date(timeIntervalSince1970: 0)
    private let end = Date(timeIntervalSince1970: 18_000)   // a 5-hour block

    @Test func blockMidpointIsHalfElapsed() {
        #expect(GaugeGeometry.blockFraction(start: start, end: end, now: Date(timeIntervalSince1970: 9_000)) == 0.5)
    }

    @Test func blockClampsBeforeStart() {
        #expect(GaugeGeometry.blockFraction(start: start, end: end, now: Date(timeIntervalSince1970: -600)) == 0)
    }

    @Test func blockClampsAfterEnd() {
        #expect(GaugeGeometry.blockFraction(start: start, end: end, now: Date(timeIntervalSince1970: 20_000)) == 1.0)
    }

    @Test func zeroLengthBlockHasNoFill() {
        #expect(GaugeGeometry.blockFraction(start: start, end: start, now: start) == 0)
    }

    @Test func negativeLengthBlockHasNoFill() {
        #expect(GaugeGeometry.blockFraction(start: end, end: start, now: start) == 0)
    }
}
