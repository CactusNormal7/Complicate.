import Foundation
import WatchConnectivity
import WidgetKit
import os

/// Moves iPhone-only metrics to the watch and battery state in both directions.
///
/// Transport choice is the whole game here:
///
/// - `transferCurrentComplicationUserInfo(_:)` is the *only* channel that wakes
///   the watch app specifically to update a complication — and it is capped at
///   roughly 50 transfers per day. So it is reserved for payloads that actually
///   change what is on the face, and gated behind `RefreshBudget`.
/// - `updateApplicationContext(_:)` is unlimited but coalescing: only the latest
///   payload survives, and it is delivered whenever the watch next runs. Perfect
///   for the fallback path once the complication budget is spent.
///
/// Both sides use the same payload type, so a single `merge` on receipt handles
/// phone→watch and watch→phone alike.
public final class ConnectivityBridge: NSObject, @unchecked Sendable {

    public static let shared = ConnectivityBridge()

    private let store: SharedStore
    private let budget: RefreshBudget
    private let logger = Logger(subsystem: "com.complicate.app", category: "Connectivity")

    /// Last payload actually sent, so identical state is never transmitted twice.
    private var lastSentFingerprint: Int?

    public init(store: SharedStore = .shared, budget: RefreshBudget = .shared) {
        self.store = store
        self.budget = budget
        super.init()
    }

    public func activate() {
        guard WCSession.isSupported() else {
            logger.info("WatchConnectivity unsupported on this device.")
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    // MARK: - Sending

    /// Pushes the metrics this device owns to its counterpart.
    ///
    /// - Parameter urgent: `true` when the change is worth a complication-priority
    ///   transfer (a battery crossing a threshold, a new top app). Anything else
    ///   rides the coalescing context channel and costs nothing.
    public func push(_ values: [MetricKind: MetricValue], urgent: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return }
        #endif

        let payload = SyncPayload(values: values,
                                  battery: localBatteryState(),
                                  sent: .now)
        guard let dictionary = payload.dictionaryRepresentation() else { return }

        // Identical payload → identical face. Don't spend a transfer on it.
        let fingerprint = payload.fingerprint
        if fingerprint == lastSentFingerprint && !urgent { return }
        lastSentFingerprint = fingerprint

        if urgent, budget.canSpend(.complicationTransfer) {
            session.transferCurrentComplicationUserInfo(dictionary)
            budget.spend(.complicationTransfer)
            logger.debug("Sent complication transfer (\(self.budget.remaining(.complicationTransfer)) left today)")
        } else {
            do {
                try session.updateApplicationContext(dictionary)
            } catch {
                logger.error("Application context update failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Convenience for the common case: send everything this device owns.
    public func pushOwnedMetrics(from snapshot: MetricSnapshot, urgent: Bool = false) {
        #if os(iOS)
        let owned = MetricCatalog.phoneOwned
        #else
        // The watch owns nothing the phone needs except its own battery, which
        // travels in the payload header rather than as a metric.
        let owned: Set<MetricKind> = []
        #endif

        var values: [MetricKind: MetricValue] = [:]
        for kind in owned {
            if let value = snapshot[kind] { values[kind] = value }
        }
        push(values, urgent: urgent)
    }

    private func localBatteryState() -> PairedBatteryState? {
        guard let local = PowerMetricProvider.shared.localBattery() else { return nil }
        return PairedBatteryState(level: local.level, isCharging: local.isCharging)
    }

    // MARK: - Receiving

    private func ingest(_ dictionary: [String: Any]) {
        guard let payload = SyncPayload(dictionary: dictionary) else {
            logger.error("Dropped an undecodable sync payload.")
            return
        }

        store.mutateSnapshot { snapshot in
            snapshot.merge(payload.values, at: payload.sent)
        }

        if let battery = payload.battery {
            store.setCodable(battery, forKey: .pairedDeviceBattery)
        }

        // The peer's battery is one half of the combined complication, so a new
        // reading changes what is drawn even though no metric key moved.
        Task { await MetricRegistry.shared.refresh([.combinedBattery, .batteryTimeRemaining]) }

        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - WCSessionDelegate

extension ConnectivityBridge: WCSessionDelegate {

    public func session(_ session: WCSession,
                        activationDidCompleteWith activationState: WCSessionActivationState,
                        error: Error?) {
        if let error {
            logger.error("Activation failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        logger.info("WCSession activated (state \(activationState.rawValue)).")
    }

    public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        ingest(applicationContext)
    }

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        ingest(userInfo)
    }

    public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        ingest(message)
    }

    #if os(iOS)
    public func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Required on iOS so a user switching watches re-activates the session;
    /// without it the new watch silently never receives anything.
    public func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }
    #endif
}

// MARK: - Payload

/// The wire format. Deliberately a plain property-list dictionary carrying one
/// JSON blob: WatchConnectivity only accepts property-list types, and hand-rolling
/// a dictionary per metric would break the moment a new metric shipped on one
/// device before the other.
struct SyncPayload: Sendable {
    var values: [MetricKind: MetricValue]
    var battery: PairedBatteryState?
    var sent: Date

    private struct Wire: Codable {
        var values: [String: MetricValue]
        var battery: PairedBatteryState?
        var sent: Date
    }

    private static let payloadKey = "payload"

    var fingerprint: Int {
        var hasher = Hasher()
        for key in values.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            hasher.combine(key)
            hasher.combine(values[key])
        }
        if let battery {
            // Round to whole percent: a 0.4 % drift is not worth a transfer.
            hasher.combine(Int(battery.level.rounded()))
            hasher.combine(battery.isCharging)
        }
        return hasher.finalize()
    }

    func dictionaryRepresentation() -> [String: Any]? {
        let wire = Wire(values: values.reduce(into: [:]) { $0[$1.key.rawValue] = $1.value },
                        battery: battery,
                        sent: sent)
        guard let data = try? SharedStore.encoder.encode(wire) else { return nil }
        return [Self.payloadKey: data]
    }

    init(values: [MetricKind: MetricValue], battery: PairedBatteryState?, sent: Date) {
        self.values = values
        self.battery = battery
        self.sent = sent
    }

    init?(dictionary: [String: Any]) {
        guard let data = dictionary[Self.payloadKey] as? Data,
              let wire = try? SharedStore.decoder.decode(Wire.self, from: data) else { return nil }
        self.values = wire.values.reduce(into: [:]) { result, entry in
            guard let kind = MetricKind(rawValue: entry.key) else { return }
            result[kind] = entry.value
        }
        self.battery = wire.battery
        self.sent = wire.sent
    }
}
