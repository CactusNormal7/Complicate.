import Foundation

/// Tracks which metrics are actually placed on a watch face.
///
/// WidgetKit gives no API for "what did the user install", but it does call the
/// timeline provider for every placed complication. Recording the configuration
/// each time that happens is enough, and it is self-cleaning: a complication the
/// user removes simply stops being asked for, ages out of the set within a day
/// and a half, and stops costing refresh budget.
///
/// Shared between the widget extension (which writes) and the watch app (which
/// reads, to decide what to refresh), so it lives in the App Group.
public final class InstalledMetricsRegistry: @unchecked Sendable {

    public static let shared = InstalledMetricsRegistry()

    private let key = "com.complicate.installedMetrics"
    /// Long enough to survive a day where the user does not raise their wrist
    /// much, short enough that a removed complication stops costing us budget.
    private let lifetime: TimeInterval = 36 * 3600
    private let lock = NSLock()
    private let defaults: UserDefaults

    public init(appGroupIdentifier: String = SharedStore.appGroupIdentifier) {
        self.defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    public func record(_ kind: MetricKind) {
        lock.lock(); defer { lock.unlock() }
        var seen = storedSeen()
        seen[kind.rawValue] = Date.now.timeIntervalSince1970
        defaults.set(seen, forKey: key)
    }

    public var metrics: Set<MetricKind> {
        lock.lock(); defer { lock.unlock() }
        let cutoff = Date.now.timeIntervalSince1970 - lifetime
        return Set(storedSeen()
            .filter { $0.value >= cutoff }
            .compactMap { MetricKind(rawValue: $0.key) })
    }

    private func storedSeen() -> [String: TimeInterval] {
        defaults.dictionary(forKey: key) as? [String: TimeInterval] ?? [:]
    }
}
