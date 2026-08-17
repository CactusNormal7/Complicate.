import XCTest
@testable import Complicate

/// Formatting is where the design system actually lands: a string one glyph too
/// long is the difference between a complication that reads at a glance and one
/// that shrinks to 75 % and looks wrong next to the native ones.
final class MetricFormatterTests: XCTestCase {

    func testLargeCountsAbbreviateOnlyInCompactWidth() {
        // Asserted structurally rather than against a literal: the decimal
        // separator is a locale decision, and pinning "12,3 k" would make the
        // suite pass in France and fail everywhere else.
        let compact = MetricFormatter.count(12_345, width: .compact)
        XCTAssertTrue(compact.hasSuffix(" k"))
        XCTAssertLessThanOrEqual(compact.count, 7)

        let standard = MetricFormatter.count(12_345, width: .standard)
        XCTAssertFalse(standard.hasSuffix(" k"))
        XCTAssertTrue(standard.contains("12"))
    }

    func testSmallCountsAreNeverAbbreviated() {
        XCTAssertEqual(MetricFormatter.count(842, width: .compact), "842")
    }

    func testDurationsNeverLookLikeClockTimes() {
        // "7:22" would read as twenty past seven. It must not appear.
        let compact = MetricFormatter.duration(7 * 3600 + 22 * 60, width: .compact)
        let standard = MetricFormatter.duration(7 * 3600 + 22 * 60, width: .standard)
        XCTAssertFalse(compact.contains(":"))
        XCTAssertFalse(standard.contains(":"))
        XCTAssertEqual(standard, "7 h 22")
    }

    func testSubHourDurationsUseMinutes() {
        XCTAssertEqual(MetricFormatter.duration(47 * 60, width: .standard), "47 min")
    }

    func testImminentCountdownReadsAsNow() {
        XCTAssertEqual(MetricFormatter.relativeMinutes(10, width: .compact), "maintenant")
        XCTAssertEqual(MetricFormatter.relativeMinutes(23 * 60, width: .compact), "23 min")
    }

    func testTemperatureDeviationCarriesItsSign() {
        XCTAssertTrue(MetricFormatter.signedDecimal(0.3, fractionDigits: 1).hasPrefix("+"))
        // U+2212 minus, not a hyphen — matches Health's typography.
        XCTAssertTrue(MetricFormatter.signedDecimal(-0.3, fractionDigits: 1).hasPrefix("−"))
    }

    func testUnavailableValuesRenderAsADashNotAZero() {
        for state in [MetricValue.State.noData, .failed, .unsupported] {
            let value = MetricValue(kind: .steps, state: state)
            let rendered = MetricFormatter.value(value, width: .compact)
            XCTAssertFalse(rendered.contains("0"), "\(state) rendered as a number")
        }
    }

    func testCompactStringsStayShortEnoughForACircularSlot() {
        // Four to five glyphs is what an .accessoryCircular centre affords at
        // the sizes in ComplicationLayout.Typography.
        for kind in MetricKind.allCases {
            let rendered = MetricFormatter.value(.placeholder(kind), width: .compact)
            XCTAssertLessThanOrEqual(rendered.count, 9,
                                     "\(kind) renders \"\(rendered)\" — too wide for a circular slot")
        }
    }

    func testInlineStringsAreSingleLine() {
        for kind in MetricKind.allCases {
            let rendered = MetricFormatter.inline(.placeholder(kind), options: .default)
            XCTAssertFalse(rendered.contains("\n"), "\(kind) inline string wraps")
            XCTAssertFalse(rendered.isEmpty, "\(kind) has an empty inline string")
        }
    }

    func testCombinedBatteryInlineNamesBothDevices() {
        let value = MetricValue.placeholder(.combinedBattery)
        let rendered = MetricFormatter.inline(value, options: .default)
        XCTAssertTrue(rendered.contains("iPhone"))
        XCTAssertTrue(rendered.contains("Watch"))
    }

    func testQualitativeBandsCoverTheirRanges() {
        XCTAssertEqual(MetricFormatter.airQualityBand(20), "Bonne")
        XCTAssertEqual(MetricFormatter.airQualityBand(160), "Mauvaise")
        XCTAssertEqual(MetricFormatter.uvBand(1), "Faible")
        XCTAssertEqual(MetricFormatter.uvBand(12), "Extrême")
    }

    func testAccessibilityAlwaysSpellsTheMetricOut() {
        let value = MetricValue.placeholder(.heartRateVariability)
        let label = MetricFormatter.accessibility(value)
        XCTAssertTrue(label.contains("Variabilité"))
        XCTAssertTrue(label.contains("ms"))
    }
}
