import XCTest
@testable import Complicate

/// The refresh budget is the constraint most likely to be violated silently:
/// watchOS does not error, it just stops waking the app. These tests are the
/// only place that failure becomes visible before shipping.
final class RefreshSchedulerTests: XCTestCase {

    private var store: SharedStore!
    private var budget: RefreshBudget!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "com.complicate.tests.\(UUID().uuidString)"
        store = SharedStore(appGroupIdentifier: suiteName)
        budget = RefreshBudget(store: store)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    // MARK: - Budget

    func testBudgetAllowsUpToTheHourlyAllowance() {
        let allowance = RefreshBudget.Allowance.watchBackgroundRefresh.perHour
        for _ in 0..<allowance {
            XCTAssertTrue(budget.canSpend(.watchBackgroundRefresh))
            budget.spend(.watchBackgroundRefresh)
        }
        XCTAssertFalse(budget.canSpend(.watchBackgroundRefresh),
                       "Spent past the hourly allowance without noticing")
    }

    func testBudgetRecoversOnceTheHourWindowPasses() {
        let now = Date.now
        for _ in 0..<RefreshBudget.Allowance.watchBackgroundRefresh.perHour {
            budget.spend(.watchBackgroundRefresh, at: now.addingTimeInterval(-3700))
        }
        XCTAssertTrue(budget.canSpend(.watchBackgroundRefresh, at: now))
    }

    func testChannelsHaveIndependentBudgets() {
        for _ in 0..<RefreshBudget.Allowance.watchBackgroundRefresh.perHour {
            budget.spend(.watchBackgroundRefresh)
        }
        XCTAssertFalse(budget.canSpend(.watchBackgroundRefresh))
        XCTAssertTrue(budget.canSpend(.complicationTransfer),
                      "Spending watch wake-ups must not consume iPhone transfers")
    }

    func testNextAvailableDateIsAnHourAfterTheOldestSpend() {
        let now = Date.now
        let oldest = now.addingTimeInterval(-600)
        budget.spend(.watchBackgroundRefresh, at: oldest)
        for _ in 1..<RefreshBudget.Allowance.watchBackgroundRefresh.perHour {
            budget.spend(.watchBackgroundRefresh, at: now)
        }
        let next = budget.nextAvailableDate(.watchBackgroundRefresh, at: now)
        XCTAssertEqual(next.timeIntervalSince(oldest), 3600, accuracy: 1)
    }

    // MARK: - Scheduling

    func testNothingIsDueWhenEverythingWasJustRead() {
        var snapshot = MetricSnapshot()
        snapshot.merge([.steps: MetricValue(kind: .steps, number: 1_000)], at: .now)

        let scheduler = RefreshScheduler(installedMetrics: [.steps], budget: budget)
        XCTAssertTrue(scheduler.plan(snapshot: snapshot).isIdle)
    }

    func testStaleMetricsBecomeDue() {
        var snapshot = MetricSnapshot()
        let old = Date.now.addingTimeInterval(-2 * 3600)
        snapshot.merge([.steps: MetricValue(kind: .steps, number: 1_000, date: old)], at: old)

        let scheduler = RefreshScheduler(installedMetrics: [.steps], budget: budget)
        XCTAssertTrue(scheduler.plan(snapshot: snapshot).metricsToRefresh.contains(.steps))
    }

    func testUninstalledMetricsAreNeverRefreshed() {
        let snapshot = MetricSnapshot()
        let scheduler = RefreshScheduler(installedMetrics: [.steps], budget: budget)
        let plan = scheduler.plan(snapshot: snapshot)
        XCTAssertFalse(plan.metricsToRefresh.contains(.bloodOxygen),
                       "Spent budget on a metric that is not on any face")
    }

    func testWakeUpIsNeverScheduledTighterThanFifteenMinutes() {
        let snapshot = MetricSnapshot()
        let scheduler = RefreshScheduler(installedMetrics: Set(MetricKind.allCases), budget: budget)
        let now = Date.now
        let wake = scheduler.nextWakeDate(snapshot: snapshot, at: now)
        XCTAssertGreaterThanOrEqual(wake.timeIntervalSince(now), 15 * 60 - 1)
    }

    func testOvernightIntervalsAreStretched() {
        let calendar = Calendar.current
        let night = calendar.date(bySettingHour: 3, minute: 0, second: 0, of: .now)!
        let day = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: .now)!

        let scheduler = RefreshScheduler(installedMetrics: [.steps], budget: budget)
        XCTAssertGreaterThan(scheduler.effectiveInterval(for: .steps, at: night),
                             scheduler.effectiveInterval(for: .steps, at: day))
    }

    func testTimelineReloadIsNeverTighterThanFiveMinutes() {
        let snapshot = MetricSnapshot()
        let scheduler = RefreshScheduler(installedMetrics: [.nextEvent], budget: budget)
        let now = Date.now
        let reload = scheduler.nextTimelineReload(snapshot: snapshot, at: now)
        XCTAssertGreaterThanOrEqual(reload.timeIntervalSince(now), 5 * 60 - 1)
    }

    // MARK: - Projection

    func testCountdownsProjectForwardWithoutARefresh() {
        let value = MetricValue(kind: .nextEvent, number: 1_800)
        let dates = RefreshScheduler.projectionDates(for: .nextEvent, value: value, from: .now)
        XCTAssertGreaterThan(dates.count, 1, "A countdown should fill several timeline entries")

        let entry = ComplicationEntry(date: dates[0], value: value, configuration: .default)
        let later = entry.projected(to: dates[0].addingTimeInterval(600))
        XCTAssertEqual(later.value.number ?? 0, 1_200, accuracy: 1)
    }

    func testNonCountdownMetricsProduceASingleEntry() {
        let value = MetricValue(kind: .steps, number: 5_000)
        XCTAssertEqual(RefreshScheduler.projectionDates(for: .steps, value: value, from: .now).count, 1)
    }

    func testProjectionPastTheEventStopsAsserting() {
        let value = MetricValue(kind: .nextEvent, number: 60)
        let entry = ComplicationEntry(date: .now, value: value, configuration: .default)
        let after = entry.projected(to: Date.now.addingTimeInterval(300))
        XCTAssertEqual(after.value.state, .noData)
    }
}

/// Snapshot merge is the join point between three producers (background refresh,
/// HealthKit observers, WatchConnectivity) that have no ordering guarantees.
final class MetricSnapshotTests: XCTestCase {

    func testNewerValuesWin() {
        var snapshot = MetricSnapshot()
        let now = Date.now
        snapshot.merge([.steps: MetricValue(kind: .steps, number: 100, date: now)], at: now)
        snapshot.merge([.steps: MetricValue(kind: .steps, number: 200, date: now.addingTimeInterval(60))],
                       at: now.addingTimeInterval(60))
        XCTAssertEqual(snapshot[.steps]?.number, 200)
    }

    func testLateArrivingOlderValuesAreRejected() {
        var snapshot = MetricSnapshot()
        let now = Date.now
        snapshot.merge([.steps: MetricValue(kind: .steps, number: 200, date: now)], at: now)
        // A WatchConnectivity transfer queued earlier but delivered later.
        snapshot.merge([.steps: MetricValue(kind: .steps, number: 100, date: now.addingTimeInterval(-300))],
                       at: now.addingTimeInterval(1))
        XCTAssertEqual(snapshot[.steps]?.number, 200, "An out-of-order payload overwrote fresher data")
    }

    func testExpiredValuesReadAsNoDataRatherThanAsStaleNumbers() {
        var snapshot = MetricSnapshot()
        let value = MetricValue(kind: .steps, number: 500, expiry: Date.now.addingTimeInterval(-10))
        snapshot.merge([.steps: value], at: .now)
        XCTAssertEqual(snapshot.value(for: .steps).state, .noData)
    }

    func testRoundTripsThroughJSON() throws {
        var snapshot = MetricSnapshot.placeholder
        snapshot.merge([.steps: MetricValue(kind: .steps, number: 1_234)], at: .now)

        let data = try SharedStore.encoder.encode(snapshot)
        let decoded = try SharedStore.decoder.decode(MetricSnapshot.self, from: data)

        XCTAssertEqual(decoded[.steps]?.number, 1_234)
        XCTAssertEqual(decoded.values.count, snapshot.values.count)
    }

    func testUnknownMetricsFromANewerBuildAreSkippedNotFatal() throws {
        // Forward compatibility: a newer watch app writing a metric this build
        // does not know must not blank every complication on the face.
        let json = """
        {"updated":0,"values":{"steps":{"kind":"steps","state":"ok","number":42,\
        "components":[],"date":0,"flags":0},"aMetricFromTheFuture":{"kind":"steps",\
        "state":"ok","components":[],"date":0,"flags":0}},"lastRefresh":{}}
        """
        let snapshot = try SharedStore.decoder.decode(MetricSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot[.steps]?.number, 42)
        XCTAssertEqual(snapshot.values.count, 1)
    }
}

final class SystemVersionComparisonTests: XCTestCase {

    func testVersionComparisonIsNumericNotLexicographic() {
        XCTAssertTrue(SystemMetricProvider.isVersion("18.10", newerThan: "18.9"))
        XCTAssertFalse(SystemMetricProvider.isVersion("18.9", newerThan: "18.10"))
    }

    func testEqualVersionsAreNotNewer() {
        XCTAssertFalse(SystemMetricProvider.isVersion("18.2", newerThan: "18.2"))
        XCTAssertFalse(SystemMetricProvider.isVersion("18.2", newerThan: "18.2.0"))
    }

    func testMajorVersionsWin() {
        XCTAssertTrue(SystemMetricProvider.isVersion("19.0", newerThan: "18.9.3"))
    }
}
