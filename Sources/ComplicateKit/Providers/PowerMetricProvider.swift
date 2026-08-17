import Foundation

#if os(iOS)
import UIKit
#elseif os(watchOS)
import WatchKit
#endif

/// Battery for both devices in one complication, plus an autonomy estimate.
///
/// Neither iOS nor watchOS exposes a time-to-empty figure, so the estimate is
/// computed here from observed discharge: each reading is appended to a short
/// ring buffer in the App Group, and the slope of the recent samples projects
/// forward. That is honest — it degrades to "—" until there is enough history —
/// and it is the only way to answer the question at all without private API.
public final class PowerMetricProvider: MetricProviding, @unchecked Sendable {

    public static let shared = PowerMetricProvider()

    private let store: SharedStore
    private let historyKey = "com.complicate.batteryHistory"
    private let historyLimit = 24

    public init(store: SharedStore = .shared) {
        self.store = store
        enableMonitoring()
    }

    public var provided: Set<MetricKind> { [.combinedBattery, .batteryTimeRemaining] }

    public func authorizationState() async -> ProviderAuthorization { .granted }

    private func enableMonitoring() {
        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled = true
        #elseif os(watchOS)
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        #endif
    }

    // MARK: - Local reading

    /// This device's battery, 0…100, and whether it is on power.
    public func localBattery() -> (level: Double, isCharging: Bool, isFull: Bool)? {
        #if os(iOS)
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        guard device.batteryState != .unknown, device.batteryLevel >= 0 else { return nil }
        return (Double(device.batteryLevel) * 100,
                device.batteryState == .charging,
                device.batteryState == .full)
        #elseif os(watchOS)
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        guard device.batteryState != .unknown, device.batteryLevel >= 0 else { return nil }
        return (Double(device.batteryLevel) * 100,
                device.batteryState == .charging,
                device.batteryState == .full)
        #else
        return nil
        #endif
    }

    // MARK: - MetricProviding

    public func read(_ kinds: Set<MetricKind>) async -> [MetricKind: MetricValue] {
        let wanted = kinds.intersection(provided)
        guard !wanted.isEmpty else { return [:] }

        guard let local = localBattery() else {
            return allMarked(wanted, as: .unsupported)
        }

        record(level: local.level, isCharging: local.isCharging)

        var results: [MetricKind: MetricValue] = [:]
        let peer = store.codable(PairedBatteryState.self, forKey: .pairedDeviceBattery)

        if wanted.contains(.combinedBattery) {
            results[.combinedBattery] = combined(local: local, peer: peer)
        }
        if wanted.contains(.batteryTimeRemaining) {
            results[.batteryTimeRemaining] = autonomy(local: local)
        }
        return results
    }

    private func combined(local: (level: Double, isCharging: Bool, isFull: Bool),
                          peer: PairedBatteryState?) -> MetricValue {
        // Convention held across both platforms so the complication never swaps
        // its two numbers depending on which device rendered it: `number` is
        // always the iPhone, `secondary` is always the Watch. Both stay optional
        // because either side can be missing — an unpaired watch, or a phone
        // that has not reported since the app was last opened.
        let phone: Double?
        let watch: Double?
        let charging: Bool

        #if os(iOS)
        phone = local.level
        watch = peer?.level
        charging = local.isCharging
        #else
        phone = peer?.level
        watch = local.level
        charging = local.isCharging || (peer?.isCharging ?? false)
        #endif

        var flags: MetricValue.Flags = []
        if charging { flags.insert(.charging) }
        let lowest = [phone, watch].compactMap { $0 }.min() ?? 100
        if lowest <= 20 { flags.insert(.lowPower) }

        var components: [MetricValue.Component] = []
        if let phone { components.append(.init(label: "iPhone", value: phone, shade: 1.0)) }
        if let watch { components.append(.init(label: "Watch", value: watch, shade: 0.6)) }

        // With no peer reading at all the complication would be a plain battery
        // gauge and the user would be better served by the native one — say so.
        guard phone != nil || watch != nil else {
            return .unavailable(.combinedBattery, .noData)
        }

        return MetricValue(kind: .combinedBattery,
                           state: .ok,
                           number: phone ?? watch,
                           secondary: phone == nil ? nil : watch,
                           components: components,
                           date: .now,
                           expiry: .now.addingTimeInterval(2 * 3600),
                           flags: flags)
    }

    /// Seconds until empty, or until full when charging.
    private func autonomy(local: (level: Double, isCharging: Bool, isFull: Bool)) -> MetricValue {
        let history = loadHistory()
        guard history.count >= 3 else {
            // Not enough observations yet; better an honest dash than a made-up hour.
            return .unavailable(.batteryTimeRemaining, .noData)
        }

        if local.isFull {
            return MetricValue(kind: .batteryTimeRemaining, number: 0, date: .now, flags: [.charging])
        }

        // Least-squares slope over the recent window, in percent per second.
        let relevant = history.suffix(historyLimit).filter { $0.isCharging == local.isCharging }
        guard relevant.count >= 3, let first = relevant.first, let last = relevant.last else {
            return .unavailable(.batteryTimeRemaining, .noData)
        }

        let elapsed = last.date.timeIntervalSince(first.date)
        guard elapsed > 600 else { return .unavailable(.batteryTimeRemaining, .noData) }

        let delta = last.level - first.level
        let ratePerSecond = delta / elapsed

        let remainingPercent = local.isCharging ? (100 - local.level) : local.level
        guard abs(ratePerSecond) > 1e-6 else {
            return .unavailable(.batteryTimeRemaining, .noData)
        }
        // Discharging gives a negative rate; charging a positive one.
        guard (local.isCharging && ratePerSecond > 0) || (!local.isCharging && ratePerSecond < 0) else {
            return .unavailable(.batteryTimeRemaining, .noData)
        }

        let seconds = remainingPercent / abs(ratePerSecond)
        // Anything past two days is extrapolation noise, not a forecast.
        guard seconds.isFinite, seconds < 48 * 3600 else {
            return .unavailable(.batteryTimeRemaining, .noData)
        }

        return MetricValue(kind: .batteryTimeRemaining,
                           number: seconds,
                           secondary: local.level,
                           date: .now,
                           expiry: .now.addingTimeInterval(3600),
                           flags: local.isCharging ? [.charging] : [])
    }

    // MARK: - History

    struct Reading: Codable, Sendable {
        var date: Date
        var level: Double
        var isCharging: Bool
    }

    private func loadHistory() -> [Reading] {
        guard let data = UserDefaults(suiteName: SharedStore.appGroupIdentifier)?.data(forKey: historyKey),
              let readings = try? SharedStore.decoder.decode([Reading].self, from: data) else { return [] }
        return readings
    }

    private func record(level: Double, isCharging: Bool) {
        var history = loadHistory()
        // Skip near-duplicate samples so the window always spans real time.
        if let last = history.last, Date.now.timeIntervalSince(last.date) < 5 * 60 { return }
        history.append(Reading(date: .now, level: level, isCharging: isCharging))
        // Drop anything older than 12 h: a rate measured yesterday says nothing
        // about today's usage pattern.
        history = history.filter { Date.now.timeIntervalSince($0.date) < 12 * 3600 }
        history = Array(history.suffix(historyLimit * 2))
        if let data = try? SharedStore.encoder.encode(history) {
            UserDefaults(suiteName: SharedStore.appGroupIdentifier)?.set(data, forKey: historyKey)
        }
    }
}

/// The other device's battery, pushed over WatchConnectivity.
public struct PairedBatteryState: Codable, Hashable, Sendable {
    public var level: Double
    public var isCharging: Bool
    public var date: Date

    public init(level: Double, isCharging: Bool, date: Date = .now) {
        self.level = level
        self.isCharging = isCharging
        self.date = date
    }
}
