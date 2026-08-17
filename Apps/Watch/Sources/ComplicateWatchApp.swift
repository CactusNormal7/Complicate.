import SwiftUI
import WidgetKit
import WatchKit
import HealthKit
import os

@main
struct ComplicateWatchApp: App {

    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            WatchRootView()
        }
    }
}

/// Owns the watch side of the refresh loop.
///
/// Three sources of freshness, in descending order of how much budget they cost:
///
/// 1. **HealthKit observer queries** — free. HealthKit wakes us when a sample
///    lands rather than us polling for one, which is why the step count on the
///    face is usually already current before any scheduled refresh runs.
/// 2. **Scheduled background refresh** — metered. One slot updates every metric
///    that is due, never one metric per slot.
/// 3. **WatchConnectivity pushes** from the iPhone — for data the watch cannot
///    read at all (Screen Time, iPhone storage, iPhone battery).
final class WatchAppDelegate: NSObject, WKApplicationDelegate {

    private let logger = Logger(subsystem: "com.complicate.app", category: "WatchApp")
    private let healthStore = HKHealthStore()
    private var observerQueries: [HKObserverQuery] = []

    func applicationDidFinishLaunching() {
        ConnectivityBridge.shared.activate()
        startHealthObservers()
        scheduleNextRefresh(after: 15 * 60)
    }

    func applicationDidBecomeActive() {
        // The user opened the app, so they are looking at the wrist right now.
        // A foreground refresh is not metered — take it.
        Task {
            let installed = InstalledMetricsRegistry.shared.metrics
            let kinds = installed.isEmpty ? Set(MetricKind.allCases.prefix(6)) : installed
            await MetricRegistry.shared.refresh(kinds)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: - Background tasks

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            switch task {
            case let refreshTask as WKApplicationRefreshBackgroundTask:
                handleRefresh(refreshTask)

            case let connectivityTask as WKWatchConnectivityRefreshBackgroundTask:
                // The bridge's delegate callbacks have already run by the time we
                // get here; the task only exists to keep us alive while they do.
                WidgetCenter.shared.reloadAllTimelines()
                connectivityTask.setTaskCompletedWithSnapshot(false)

            case let snapshotTask as WKSnapshotRefreshBackgroundTask:
                snapshotTask.setTaskCompleted(restoredDefaultState: true,
                                              estimatedSnapshotExpiration: .distantFuture,
                                              userInfo: nil)

            default:
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    private func handleRefresh(_ task: WKApplicationRefreshBackgroundTask) {
        let installed = InstalledMetricsRegistry.shared.metrics

        guard !installed.isEmpty else {
            // Nothing of ours is on a face. Stop asking to be woken; the next
            // timeline build will re-register whatever the user places.
            logger.info("No installed complications — skipping refresh.")
            task.setTaskCompletedWithSnapshot(false)
            scheduleNextRefresh(after: 4 * 3600)
            return
        }

        let scheduler = RefreshScheduler(installedMetrics: installed)
        let snapshot = SharedStore.shared.loadSnapshot()
        let plan = scheduler.plan(snapshot: snapshot, at: .now)

        guard !plan.isIdle else {
            logger.debug("Nothing due — handing the slot back.")
            task.setTaskCompletedWithSnapshot(false)
            schedule(at: plan.nextWakeDate)
            return
        }

        RefreshBudget.shared.spend(.watchBackgroundRefresh)

        Task {
            await MetricRegistry.shared.apply(plan)
            WidgetCenter.shared.reloadAllTimelines()

            // Re-plan from the snapshot we just wrote, so the next wake-up is
            // spaced from the data we actually have rather than from the old one.
            let updated = SharedStore.shared.loadSnapshot()
            self.schedule(at: scheduler.nextWakeDate(snapshot: updated, at: .now))

            task.setTaskCompletedWithSnapshot(false)
        }
    }

    private func scheduleNextRefresh(after interval: TimeInterval) {
        schedule(at: Date.now.addingTimeInterval(interval))
    }

    private func schedule(at date: Date) {
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: date,
                                                         userInfo: nil) { [weak self] error in
            if let error {
                self?.logger.error("Scheduling failed: \(error.localizedDescription, privacy: .public)")
            } else {
                self?.logger.debug("Next refresh requested for \(date.description, privacy: .public)")
            }
        }
    }

    // MARK: - HealthKit observers

    /// Observer queries plus background delivery: HealthKit wakes the app when a
    /// relevant sample is written, which costs none of our refresh budget.
    ///
    /// Only registered for the metrics actually on a face, and only for the
    /// high-signal ones — registering for every type would have HealthKit waking
    /// us constantly during a workout for data no complication is showing.
    private func startHealthObservers() {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        let observable: [MetricKind] = [.steps, .exerciseMinutes, .standMinutes,
                                        .walkingRunningDistance, .flightsClimbed]
        let installed = InstalledMetricsRegistry.shared.metrics

        for kind in observable where installed.contains(kind) {
            guard let identifier = HealthMetricProvider.quantityType(for: kind),
                  let type = HKQuantityType.quantityType(forIdentifier: identifier) else { continue }

            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                defer { completion() }
                guard error == nil else { return }

                Task {
                    await MetricRegistry.shared.refresh([kind])
                    WidgetCenter.shared.reloadAllTimelines()
                }
                self?.logger.debug("HealthKit observer fired for \(kind.rawValue, privacy: .public)")
            }

            healthStore.execute(query)
            observerQueries.append(query)

            // `.hourly` is the finest frequency HealthKit grants for most types,
            // and asking for more does not get it.
            healthStore.enableBackgroundDelivery(for: type, frequency: .hourly) { [weak self] _, error in
                if let error {
                    self?.logger.error("Background delivery refused for \(kind.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }
}
