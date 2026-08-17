import SwiftUI
import DeviceActivity
import FamilyControls
import WidgetKit

/// Must match the context declared by the report extension exactly — the string
/// is how the system pairs a `DeviceActivityReport` view with the scene that
/// renders it, and a mismatch fails silently as a permanently blank report.
extension DeviceActivityReport.Context {
    static let dailyTotals = Self("Daily Totals")
}

/// Hosts the `DeviceActivityReport` view that drives the report extension.
///
/// This is not decoration — it is the mechanism. The extension only runs while
/// one of these views is on screen, so the Screen Time totals in the App Group
/// are refreshed by the act of displaying it. Everything else in the app reads
/// what this view caused to be written.
struct ScreenTimeSyncView: View {

    @State private var filter = DeviceActivityFilter(
        segment: .daily(during: Calendar.current.dateInterval(of: .day, for: .now)
                        ?? DateInterval(start: .now, duration: 86_400)),
        users: .all,
        devices: .init([.iPhone])
    )

    @State private var isAuthorized = false
    @State private var lastReport: ScreenTimeReport?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isAuthorized {
                DeviceActivityReport(.dailyTotals, filter: filter)
                    .frame(height: 24)

                if let lastReport {
                    Text("Aujourd'hui : \(MetricFormatter.value(MetricValue(kind: .screenTime, number: lastReport.totalDuration), width: .expanded)) · \(lastReport.notificationCount) notifications")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Autorisez le Temps d'écran pour synchroniser ces indicateurs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task { await refresh() }
        .onDisappear {
            // The extension has had its chance to write; publish the result.
            Task {
                await MetricRegistry.shared.refresh([.screenTime, .notificationCount, .topApplication])
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    private func refresh() async {
        isAuthorized = await ScreenTimeMetricProvider.shared.authorizationState() == .granted
        // Re-anchor the filter on today in case the app was left open past midnight.
        if let today = Calendar.current.dateInterval(of: .day, for: .now) {
            filter = DeviceActivityFilter(segment: .daily(during: today),
                                          users: .all,
                                          devices: .init([.iPhone]))
        }
        lastReport = SharedStore.shared.codable(ScreenTimeReport.self, forKey: .screenTimeReport)
    }
}
