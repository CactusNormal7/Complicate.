import DeviceActivity
import SwiftUI

/// The DeviceActivityReport extension.
///
/// Screen Time data is only ever legible inside a report extension, and the
/// sandbox around it is strict by design: no network, and the SwiftUI view it
/// renders cannot hand anything back to the host app through normal channels.
/// The supported way out is the shared App Group container, which is what
/// `makeConfiguration(representing:)` writes to below.
///
/// The consequence, which the rest of the app is built around: these figures
/// only refresh while the iPhone app has a `DeviceActivityReport` view on
/// screen. That is why `ScreenTimeMetricProvider` reports `.noData` rather than
/// a stale total when the stored report is not from today.
@main
struct ScreenTimeReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        DailyTotalsScene { _ in
            // The visible part is deliberately minimal: the host app shows it in
            // a small frame purely to trigger this extension.
            ScreenTimeSummaryView()
        }
    }
}

/// The scene that aggregates a day of activity.
struct DailyTotalsScene: DeviceActivityReportScene {

    /// Must match the context the host app requests.
    let context: DeviceActivityReport.Context = .dailyTotals
    let content: (ScreenTimeReport) -> ScreenTimeSummaryView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> ScreenTimeReport {
        var totalDuration: TimeInterval = 0
        var notificationCount = 0
        var pickupCount = 0
        var durationByApp: [String: TimeInterval] = [:]

        // `DeviceActivityResults` is an async sequence of segments; iterating it
        // fully is the only way to get whole-day totals.
        for await activityData in data {
            for await segment in activityData.activitySegments {
                totalDuration += segment.totalActivityDuration

                for await category in segment.categories {
                    for await application in category.applications {
                        notificationCount += application.numberOfNotifications
                        pickupCount += application.numberOfPickups

                        // Some apps report no display name (system or hidden
                        // apps); attributing their time to "Autre" is more honest
                        // than crediting it to whichever app happens to be next.
                        let name = application.application.localizedDisplayName ?? "Autre"
                        durationByApp[name, default: 0] += application.totalActivityDuration
                    }
                }
            }
        }

        let top = durationByApp.max { $0.value < $1.value }

        let report = ScreenTimeReport(totalDuration: totalDuration,
                                      notificationCount: notificationCount,
                                      pickupCount: pickupCount,
                                      topApplicationName: top?.key,
                                      topApplicationDuration: top?.value ?? 0,
                                      day: Calendar.current.startOfDay(for: .now),
                                      generated: .now)

        SharedStore.shared.setCodable(report, forKey: .screenTimeReport)

        return report
    }
}

/// Paired with the identical declaration in the host app. The system matches a
/// `DeviceActivityReport` view to its scene by this string, and a mismatch fails
/// silently as a permanently blank report — so the two must be kept in step.
extension DeviceActivityReport.Context {
    static let dailyTotals = Self("Daily Totals")
}

/// Rendered inside the host app's `DeviceActivityReport` frame.
struct ScreenTimeSummaryView: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text("Temps d'écran synchronisé")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
