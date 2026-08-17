import Foundation

/// Every indicator Complicate can surface on a watch face.
///
/// The raw values are persisted (App Group defaults, `AppIntent` configurations,
/// WatchConnectivity payloads) so they must never change once shipped.
public enum MetricKind: String, Codable, CaseIterable, Identifiable, Sendable {

    // MARK: Activité physique — HealthKit

    case steps                      = "steps"
    case walkingRunningDistance     = "walkingRunningDistance"
    case flightsClimbed             = "flightsClimbed"
    case standMinutes               = "standMinutes"
    case exerciseMinutes            = "exerciseMinutes"
    case restingHeartRate           = "restingHeartRate"
    case heartRateVariability       = "heartRateVariability"
    case heartRateZone              = "heartRateZone"
    case sleepDuration              = "sleepDuration"
    case sleepStages                = "sleepStages"
    case respiratoryRate            = "respiratoryRate"
    case bloodOxygen                = "bloodOxygen"
    case wristTemperature           = "wristTemperature"

    // MARK: Usage iPhone

    case screenTime                 = "screenTime"
    case notificationCount          = "notificationCount"
    case topApplication             = "topApplication"

    // MARK: Batterie

    case combinedBattery            = "combinedBattery"
    case batteryTimeRemaining       = "batteryTimeRemaining"

    // MARK: Stockage & système

    case deviceStorage              = "deviceStorage"
    case systemVersion              = "systemVersion"

    // MARK: Calendrier & productivité

    case remindersRemaining         = "remindersRemaining"
    case nextEvent                  = "nextEvent"

    // MARK: Environnement

    case airQuality                 = "airQuality"
    case ultravioletIndex           = "ultravioletIndex"

    public var id: String { rawValue }

    public var descriptor: MetricDescriptor { MetricCatalog.descriptor(for: self) }
}

/// Where a metric's raw data physically lives. Determines which device has to
/// produce the sample and whether it needs to travel over WatchConnectivity.
public enum MetricOrigin: String, Codable, Sendable {
    /// Readable on whichever device asks (HealthKit mirrors to both).
    case shared
    /// Only the paired iPhone can read it; the watch receives a pushed snapshot.
    case phoneOnly
    /// Only the watch can read it (its own battery, its own OS version).
    case watchOnly
}

/// The permission gate a metric sits behind.
public enum MetricAuthorization: String, Codable, Sendable {
    case none
    case health
    case screenTime
    case calendar
    case reminders
    case location
}

/// How a value relates to a target, which decides whether a gauge is meaningful.
public enum MetricScale: Sendable, Hashable {
    /// Value climbs toward a user-editable goal (steps, exercise minutes…).
    case goal(default: Double, unit: String)
    /// Value lives inside fixed bounds (SpO₂ 70–100 %, battery 0–100 %…).
    case bounded(lower: Double, upper: Double)
    /// Value that only ever counts down toward zero (minutes until next event).
    case countdown(horizon: TimeInterval)
    /// No natural range — a gauge would be dishonest, so the UI hides it.
    case unbounded
}

/// Semantic grouping used by the iPhone picker and by the default tint palette.
public enum MetricCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case activity
    case heart
    case sleep
    case respiratory
    case usage
    case power
    case system
    case productivity
    case environment

    public var id: String { rawValue }
}

/// Static metadata describing one metric: labels, symbol, range, provenance.
public struct MetricDescriptor: Sendable, Hashable {
    public let kind: MetricKind
    /// Full name, used in the iPhone designer and the `.accessoryRectangular` header.
    public let title: String
    /// Two-to-ten character label that survives `.accessoryCircular`.
    public let shortTitle: String
    /// SF Symbol, chosen to match the one Apple uses for the same data in Health/Settings.
    public let symbolName: String
    public let category: MetricCategory
    public let origin: MetricOrigin
    public let authorization: MetricAuthorization
    public let scale: MetricScale
    /// Shortest sensible refresh cadence. The scheduler never asks faster than this.
    public let minimumRefreshInterval: TimeInterval
    /// `true` when the metric only exists on some hardware (SpO₂, wrist temperature).
    public let isHardwareDependent: Bool

    public var supportsGauge: Bool {
        switch scale {
        case .goal, .bounded, .countdown: return true
        case .unbounded: return false
        }
    }

    public var defaultGoal: Double? {
        if case let .goal(value, _) = scale { return value }
        return nil
    }
}
