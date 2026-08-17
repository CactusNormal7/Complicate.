import SwiftUI
import UIKit
import WidgetKit
import BackgroundTasks
import os

@main
struct ComplicateApp: App {

    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            // Leaving the app is the natural moment to hand the watch whatever
            // the phone has learned while it was open.
            Task { await delegate.pushPhoneMetrics(urgent: false) }
        }
    }
}

/// The phone's half of the pipeline: it owns the metrics the watch cannot read
/// and is responsible for getting them across.
final class PhoneAppDelegate: NSObject, UIApplicationDelegate {

    static let refreshTaskIdentifier = "com.complicate.app.refresh"

    private let logger = Logger(subsystem: "com.complicate.app", category: "PhoneApp")

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        ConnectivityBridge.shared.activate()
        registerBackgroundTask()
        scheduleBackgroundRefresh()
        return true
    }

    // MARK: - Background refresh

    private func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskIdentifier,
                                        using: nil) { [weak self] task in
            guard let task = task as? BGAppRefreshTask else { return }
            self?.handle(task)
        }
    }

    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        // iOS treats this as a hint, not a promise. Asking for less than half an
        // hour reliably gets the request coalesced away.
        request.earliestBeginDate = Date.now.addingTimeInterval(30 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.error("BGTask submit failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func handle(_ task: BGAppRefreshTask) {
        // Always queue the next one first: if the work below is killed, we still
        // get another chance later.
        scheduleBackgroundRefresh()

        let work = Task {
            let owned = MetricCatalog.phoneOwned.union([.combinedBattery, .batteryTimeRemaining, .systemVersion])
            await MetricRegistry.shared.refresh(owned)
            await pushPhoneMetrics(urgent: true)
            WidgetCenter.shared.reloadAllTimelines()
            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }

    /// Sends the metrics only the phone can produce.
    @MainActor
    func pushPhoneMetrics(urgent: Bool) async {
        let owned = MetricCatalog.phoneOwned.union([.deviceStorage])
        await MetricRegistry.shared.refresh(owned)
        let snapshot = SharedStore.shared.loadSnapshot()
        ConnectivityBridge.shared.pushOwnedMetrics(from: snapshot, urgent: urgent)
    }
}
