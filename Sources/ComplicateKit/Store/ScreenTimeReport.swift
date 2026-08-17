import Foundation

/// The aggregates the DeviceActivityReport extension writes into the App Group.
///
/// The report extension is the only process allowed to see Screen Time numbers,
/// and it is deliberately sandboxed: it cannot make network calls and the
/// SwiftUI view it renders cannot hand anything back to the host app through
/// normal channels. Writing a small summary to the shared container is the
/// supported way to get the totals into the rest of the app.
///
/// Kept in its own file with no dependencies beyond Foundation, so the report
/// extension can compile against a minimal slice of the shared layer instead of
/// dragging WidgetKit, HealthKit and WatchConnectivity into a sandbox that
/// cannot use any of them.
public struct ScreenTimeReport: Codable, Hashable, Sendable {
    /// Total foreground time today, in seconds.
    public var totalDuration: TimeInterval
    /// Notifications received today across all apps.
    public var notificationCount: Int
    /// Device pickups today.
    public var pickupCount: Int
    /// Display name of the most-used app, and its duration.
    public var topApplicationName: String?
    public var topApplicationDuration: TimeInterval
    /// The day the figures describe, so a stale report is never shown as today's.
    public var day: Date
    public var generated: Date

    public init(totalDuration: TimeInterval = 0,
                notificationCount: Int = 0,
                pickupCount: Int = 0,
                topApplicationName: String? = nil,
                topApplicationDuration: TimeInterval = 0,
                day: Date = Calendar.current.startOfDay(for: .now),
                generated: Date = .now) {
        self.totalDuration = totalDuration
        self.notificationCount = notificationCount
        self.pickupCount = pickupCount
        self.topApplicationName = topApplicationName
        self.topApplicationDuration = topApplicationDuration
        self.day = day
        self.generated = generated
    }
}
