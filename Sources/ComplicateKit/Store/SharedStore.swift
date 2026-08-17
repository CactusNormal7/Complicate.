import Foundation
import os

/// The App Group container shared by the iPhone app, the watch app, the widget
/// extension and the Screen Time report extension.
///
/// Two storage shapes, chosen per payload:
///
/// - **Snapshot** → a JSON file, written atomically. It is read on every timeline
///   render, so it must never be observed half-written, and it is large enough
///   that `UserDefaults` would be the wrong tool.
/// - **Configuration & counters** → `UserDefaults(suiteName:)`, which is cheap
///   and already coordinated across processes.
public final class SharedStore: @unchecked Sendable {

    public static let appGroupIdentifier = "group.com.complicate.shared"
    public static let shared = SharedStore()

    private let logger = Logger(subsystem: "com.complicate.app", category: "SharedStore")
    private let queue = DispatchQueue(label: "com.complicate.sharedstore", attributes: .concurrent)
    private let defaults: UserDefaults
    private let containerURL: URL?

    /// In-process cache so repeated reads inside one timeline build don't hit disk.
    private var cachedSnapshot: MetricSnapshot?
    private var cachedSnapshotStamp: Date?

    public init(appGroupIdentifier: String = SharedStore.appGroupIdentifier) {
        self.defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        self.containerURL = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)

        if containerURL == nil {
            // Almost always a missing App Group entitlement on one of the targets.
            logger.error("App Group container unavailable — check the \(appGroupIdentifier, privacy: .public) entitlement on every target.")
        }
    }

    private var snapshotURL: URL? {
        containerURL?.appendingPathComponent("metric-snapshot.json", isDirectory: false)
    }

    // MARK: - Snapshot

    public func loadSnapshot() -> MetricSnapshot {
        queue.sync {
            if let cachedSnapshot, let stamp = cachedSnapshotStamp,
               Date.now.timeIntervalSince(stamp) < 1 {
                return cachedSnapshot
            }
            guard let url = snapshotURL,
                  let data = try? Data(contentsOf: url),
                  let snapshot = try? Self.decoder.decode(MetricSnapshot.self, from: data) else {
                return MetricSnapshot()
            }
            return snapshot
        }
    }

    public func saveSnapshot(_ snapshot: MetricSnapshot) {
        queue.sync(flags: .barrier) {
            cachedSnapshot = snapshot
            cachedSnapshotStamp = .now
            guard let url = snapshotURL else { return }
            do {
                let data = try Self.encoder.encode(snapshot)
                // `.atomic` matters: the widget process may read at any instant.
                try data.write(to: url, options: [.atomic])
            } catch {
                logger.error("Snapshot write failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Read-modify-write under a barrier, so two producers (a background refresh
    /// and an incoming WatchConnectivity payload) cannot clobber each other.
    @discardableResult
    public func mutateSnapshot(_ body: (inout MetricSnapshot) -> Void) -> MetricSnapshot {
        queue.sync(flags: .barrier) {
            var snapshot: MetricSnapshot
            if let url = snapshotURL,
               let data = try? Data(contentsOf: url),
               let decoded = try? Self.decoder.decode(MetricSnapshot.self, from: data) {
                snapshot = decoded
            } else {
                snapshot = cachedSnapshot ?? MetricSnapshot()
            }

            body(&snapshot)

            cachedSnapshot = snapshot
            cachedSnapshotStamp = .now
            if let url = snapshotURL, let data = try? Self.encoder.encode(snapshot) {
                try? data.write(to: url, options: [.atomic])
            }
            return snapshot
        }
    }

    // MARK: - Small values

    public func value<T>(forKey key: Key, default defaultValue: T) -> T {
        (defaults.object(forKey: key.rawValue) as? T) ?? defaultValue
    }

    public func set<T>(_ value: T?, forKey key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    public func string(forKey key: Key) -> String? {
        defaults.string(forKey: key.rawValue)
    }

    public func codable<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        guard let data = defaults.data(forKey: key.rawValue) else { return nil }
        return try? Self.decoder.decode(type, from: data)
    }

    public func setCodable<T: Encodable>(_ value: T, forKey key: Key) {
        guard let data = try? Self.encoder.encode(value) else { return }
        defaults.set(data, forKey: key.rawValue)
    }

    public enum Key: String {
        /// Screen Time aggregates written by the DeviceActivityReport extension.
        case screenTimeReport
        /// Last known battery state of the *other* device, pushed over WatchConnectivity.
        case pairedDeviceBattery
        /// Rolling record of timeline reloads, for the refresh budget guard.
        case reloadLedger
        /// User goals keyed by metric raw value.
        case goalOverrides
        /// Latest resolved location, so environment metrics can refresh without
        /// waking Core Location on every background tick.
        case lastKnownLocation
        /// The latest OS version seen on the App Store / software-update check.
        case latestAvailableOSVersion
        /// Set once the user has completed the permission walkthrough.
        case didCompleteOnboarding
    }

    // MARK: - Coders

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}
