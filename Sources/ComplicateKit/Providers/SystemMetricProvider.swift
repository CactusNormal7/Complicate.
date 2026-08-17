import Foundation

#if os(iOS)
import UIKit
#elseif os(watchOS)
import WatchKit
#endif

/// Free storage and OS version, with an "update available" flag.
public final class SystemMetricProvider: MetricProviding, @unchecked Sendable {

    public static let shared = SystemMetricProvider()

    private let store: SharedStore

    public init(store: SharedStore = .shared) {
        self.store = store
    }

    public var provided: Set<MetricKind> { [.deviceStorage, .systemVersion] }

    public func authorizationState() async -> ProviderAuthorization { .granted }

    public func read(_ kinds: Set<MetricKind>) async -> [MetricKind: MetricValue] {
        var results: [MetricKind: MetricValue] = [:]

        if kinds.contains(.deviceStorage) {
            results[.deviceStorage] = storage()
        }
        if kinds.contains(.systemVersion) {
            results[.systemVersion] = systemVersion()
        }
        return results
    }

    // MARK: - Storage

    /// Percentage *used*, with total capacity in GB as the secondary value.
    ///
    /// `volumeAvailableCapacityForImportantUsageKey` is the number that matches
    /// what Settings shows: it counts space iOS would reclaim by evicting
    /// purgeable caches, which is why it is often several GB higher than the
    /// raw free-blocks figure users are surprised by.
    private func storage() -> MetricValue {
        #if os(iOS)
        let url = URL(fileURLWithPath: NSHomeDirectory())
        do {
            let values = try url.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey
            ])
            guard let total = values.volumeTotalCapacity,
                  let availableImportant = values.volumeAvailableCapacityForImportantUsage else {
                return .unavailable(.deviceStorage, .failed)
            }

            let totalBytes = Double(total)
            let freeBytes = Double(availableImportant)
            guard totalBytes > 0 else { return .unavailable(.deviceStorage, .failed) }

            let usedPercent = max(0, min(100, (1 - freeBytes / totalBytes) * 100))
            // Marketing gigabytes (10⁹), the unit Settings and the storage bar use.
            let totalGB = totalBytes / 1_000_000_000

            return MetricValue(kind: .deviceStorage,
                               number: usedPercent,
                               secondary: totalGB,
                               date: .now,
                               expiry: .now.addingTimeInterval(12 * 3600),
                               flags: usedPercent >= 90 ? [.lowPower] : [])
        } catch {
            return .unavailable(.deviceStorage, .failed)
        }
        #else
        // Watch-side storage is not what the user asked to see, and the watch
        // cannot read the phone's volume. The value arrives over WatchConnectivity.
        return .unavailable(.deviceStorage, .unsupported)
        #endif
    }

    // MARK: - OS version

    private func systemVersion() -> MetricValue {
        #if os(iOS)
        let current = UIDevice.current.systemVersion
        #elseif os(watchOS)
        let current = WKInterfaceDevice.current().systemVersion
        #else
        let current = ProcessInfo.processInfo.operatingSystemVersionString
        #endif

        // There is no public API that reports a pending software update, so we
        // compare against the latest version the iPhone app last learned about
        // (see `SoftwareUpdateService`) rather than inventing a check here.
        let latest = store.string(forKey: .latestAvailableOSVersion)
        var flags: MetricValue.Flags = []
        if let latest, Self.isVersion(latest, newerThan: current) {
            flags.insert(.updateAvailable)
        }

        return MetricValue(kind: .systemVersion,
                           text: current,
                           date: .now,
                           expiry: .now.addingTimeInterval(24 * 3600),
                           flags: flags)
    }

    /// Numeric component-wise comparison; "18.10" must sort after "18.9".
    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let rhs = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }
}
