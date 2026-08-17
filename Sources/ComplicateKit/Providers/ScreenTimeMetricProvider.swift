import Foundation

#if canImport(FamilyControls)
import FamilyControls
#endif

/// Serves Screen Time metrics from the last report the extension produced.
/// The report payload itself lives in `ScreenTimeReport.swift`.
///
/// iPhone-only by construction: `FamilyControls` does not exist on watchOS, so
/// these three metrics travel to the watch as pushed snapshot values.
public final class ScreenTimeMetricProvider: MetricProviding, @unchecked Sendable {

    public static let shared = ScreenTimeMetricProvider()

    private let store: SharedStore

    public init(store: SharedStore = .shared) {
        self.store = store
    }

    public var provided: Set<MetricKind> { [.screenTime, .notificationCount, .topApplication] }

    public func authorizationState() async -> ProviderAuthorization {
        #if os(iOS) && canImport(FamilyControls)
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved:       return .granted
        case .denied:         return .denied
        case .notDetermined:  return .notDetermined
        @unknown default:     return .notDetermined
        }
        #else
        return .unavailable
        #endif
    }

    /// Prompts for Screen Time access. `.individual` — Complicate reports on the
    /// wearer's own device, never on a child's, so it never asks for the
    /// parental-controls role.
    public func requestAuthorization() async throws {
        #if os(iOS) && canImport(FamilyControls)
        try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        #else
        throw ScreenTimeError.unavailableOnPlatform
        #endif
    }

    public func read(_ kinds: Set<MetricKind>) async -> [MetricKind: MetricValue] {
        let wanted = kinds.intersection(provided)
        guard !wanted.isEmpty else { return [:] }

        #if !os(iOS)
        // On the watch these values only ever arrive over WatchConnectivity;
        // reporting `.unsupported` here would overwrite a perfectly good pushed
        // value with a dash, so the provider simply declines to answer.
        return [:]
        #else
        let authorization = await authorizationState()
        guard authorization == .granted else {
            return allMarked(wanted, as: authorization.metricState)
        }

        guard let report = store.codable(ScreenTimeReport.self, forKey: .screenTimeReport) else {
            // The report extension has not run yet. It renders inside a
            // `DeviceActivityReport` view, so the iPhone app has to have shown
            // that view at least once today.
            return allMarked(wanted, as: .noData)
        }

        // A report from yesterday must never be presented as today's total.
        let today = Calendar.current.startOfDay(for: .now)
        guard Calendar.current.isDate(report.day, inSameDayAs: today) else {
            return allMarked(wanted, as: .noData)
        }

        let expiry = Calendar.current.date(byAdding: .day, value: 1, to: today)
        var results: [MetricKind: MetricValue] = [:]

        if wanted.contains(.screenTime) {
            results[.screenTime] = MetricValue(kind: .screenTime,
                                               number: report.totalDuration,
                                               secondary: Double(report.pickupCount),
                                               date: report.generated,
                                               expiry: expiry)
        }
        if wanted.contains(.notificationCount) {
            results[.notificationCount] = MetricValue(kind: .notificationCount,
                                                      number: Double(report.notificationCount),
                                                      date: report.generated,
                                                      expiry: expiry)
        }
        if wanted.contains(.topApplication) {
            if let name = report.topApplicationName {
                results[.topApplication] = MetricValue(kind: .topApplication,
                                                       number: report.topApplicationDuration,
                                                       text: name,
                                                       date: report.generated,
                                                       expiry: expiry)
            } else {
                results[.topApplication] = .unavailable(.topApplication, .noData)
            }
        }
        return results
        #endif
    }
}

public enum ScreenTimeError: Error, Sendable {
    case unavailableOnPlatform
}
