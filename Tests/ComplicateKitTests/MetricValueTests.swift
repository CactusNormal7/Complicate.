import XCTest
@testable import Complicate

/// The value → gauge and value → string paths are where a complication silently
/// lies to the user, so they are the parts worth pinning down.
final class MetricValueTests: XCTestCase {

    // MARK: - Progress

    func testGoalScaledProgressUsesOverride() {
        let value = MetricValue(kind: .steps, number: 5_000)
        XCTAssertEqual(value.progress(), 0.5, accuracy: 0.001)          // default 10 000
        XCTAssertEqual(value.progress(goal: 20_000), 0.25, accuracy: 0.001)
    }

    func testProgressClampsRatherThanOverflowing() {
        let value = MetricValue(kind: .steps, number: 42_000)
        XCTAssertEqual(value.progress(), 1.0)
    }

    func testBoundedProgressMapsOntoItsRange() {
        // SpO2 is bounded 70…100, so 85 % sits exactly halfway — not at 0.85.
        let value = MetricValue(kind: .bloodOxygen, number: 85)
        XCTAssertEqual(value.progress(), 0.5, accuracy: 0.001)
    }

    func testCountdownProgressFillsAsTheEventApproaches() {
        // nextEvent has a 4 h horizon; one hour out should read three-quarters full.
        let value = MetricValue(kind: .nextEvent, number: 3600)
        XCTAssertEqual(value.progress(), 0.75, accuracy: 0.001)
    }

    func testUnboundedMetricsHaveNoProgress() {
        XCTAssertNil(MetricValue(kind: .remindersRemaining, number: 4).progress())
        XCTAssertNil(MetricValue(kind: .systemVersion, text: "18.2").progress())
    }

    func testNonOkStateNeverProducesProgress() {
        let value = MetricValue(kind: .steps, state: .needsPermission, number: 9_000)
        XCTAssertNil(value.progress())
    }

    // MARK: - Staleness

    func testExpiredValueIsStale() {
        let value = MetricValue(kind: .steps, number: 100, expiry: .now.addingTimeInterval(-1))
        XCTAssertTrue(value.isStale())
    }

    func testValueWithoutExpiryIsNeverStale() {
        XCTAssertFalse(MetricValue(kind: .steps, number: 100).isStale())
    }

    // MARK: - Style degradation

    func testGaugeStyleDegradesForUnboundedMetrics() {
        XCTAssertEqual(DisplayStyle.gauge.resolved(for: .remindersRemaining), .symbolWithValue)
        XCTAssertEqual(DisplayStyle.gaugeWithValue.resolved(for: .systemVersion), .valueWithLabel)
    }

    func testGaugeStyleSurvivesForScaledMetrics() {
        XCTAssertEqual(DisplayStyle.gauge.resolved(for: .steps), .gauge)
        XCTAssertEqual(DisplayStyle.gaugeWithValue.resolved(for: .bloodOxygen), .gaugeWithValue)
    }

    // MARK: - Catalogue integrity

    func testEveryMetricHasADescriptorAndASymbol() {
        for kind in MetricKind.allCases {
            let descriptor = kind.descriptor
            XCTAssertFalse(descriptor.title.isEmpty, "\(kind) has no title")
            XCTAssertFalse(descriptor.shortTitle.isEmpty, "\(kind) has no short title")
            XCTAssertFalse(descriptor.symbolName.isEmpty, "\(kind) has no symbol")
            XCTAssertGreaterThan(descriptor.minimumRefreshInterval, 0, "\(kind) refreshes infinitely fast")
        }
    }

    func testShortTitlesFitACircularSlot() {
        // Anything past ~8 glyphs is truncated in .accessoryCircular at caption size.
        for kind in MetricKind.allCases {
            XCTAssertLessThanOrEqual(kind.descriptor.shortTitle.count, 8,
                                     "\(kind) short title is too long for a circular slot")
        }
    }

    func testPlaceholderIsRenderableForEveryMetric() {
        // The widget gallery must never show a dash.
        for kind in MetricKind.allCases {
            XCTAssertTrue(MetricValue.placeholder(kind).isRenderable,
                          "\(kind) has no usable placeholder")
        }
    }
}
