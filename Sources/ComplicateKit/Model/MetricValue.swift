import Foundation

/// One measured metric, ready to be rendered.
///
/// Providers produce these; the snapshot store persists them; complication views
/// consume them. Deliberately free of any formatting so the same value can be
/// rendered short on `.accessoryCircular` and long on `.accessoryRectangular`.
public struct MetricValue: Codable, Hashable, Sendable {

    public enum State: String, Codable, Sendable {
        /// A real measurement.
        case ok
        /// The user has not granted the permission the metric sits behind.
        case needsPermission
        /// This hardware cannot produce the metric (no SpO₂ sensor, no phone paired…).
        case unsupported
        /// Permission granted, but there is genuinely nothing recorded yet today.
        case noData
        /// The provider failed. Renders as a dash rather than as a stale number.
        case failed
    }

    /// Extra facts that change the glyph or the wording without changing the number.
    public struct Flags: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        // Encoded as a bare integer rather than the synthesised `{"rawValue": n}`.
        // The payload crosses WatchConnectivity on every push, so the wrapper is
        // pure overhead — and a flat integer is what a future decoder will expect.
        public init(from decoder: Decoder) throws {
            rawValue = try decoder.singleValueContainer().decode(Int.self)
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        public static let charging        = Flags(rawValue: 1 << 0)
        public static let updateAvailable = Flags(rawValue: 1 << 1)
        public static let goalReached     = Flags(rawValue: 1 << 2)
        public static let lowPower        = Flags(rawValue: 1 << 3)
        public static let inWorkout       = Flags(rawValue: 1 << 4)
    }

    public var kind: MetricKind
    public var state: State

    /// Primary number in the metric's canonical unit (metres, seconds, bpm, %…).
    /// Conversion to the user's locale happens at format time, never at read time.
    public var number: Double?

    /// Companion number whose meaning depends on the metric: the paired device's
    /// battery level, the goal in force, the total the parts add up to.
    public var secondary: Double?

    /// Pre-resolved text for metrics that are not numeric (top app, OS version).
    public var text: String?

    /// A breakdown to draw as segments — sleep stages, battery split.
    public var components: [Component]

    /// The instant the underlying sample was taken.
    public var date: Date

    /// After this instant the value is meaningless and should render as stale.
    public var expiry: Date?

    public var flags: Flags

    public struct Component: Codable, Hashable, Sendable, Identifiable {
        public var id: String { label }
        public var label: String
        public var value: Double
        /// 0…1 within the metric's own palette ramp, used to shade the segment.
        public var shade: Double

        public init(label: String, value: Double, shade: Double) {
            self.label = label
            self.value = value
            self.shade = shade
        }
    }

    public init(kind: MetricKind,
                state: State = .ok,
                number: Double? = nil,
                secondary: Double? = nil,
                text: String? = nil,
                components: [Component] = [],
                date: Date = .now,
                expiry: Date? = nil,
                flags: Flags = []) {
        self.kind = kind
        self.state = state
        self.number = number
        self.secondary = secondary
        self.text = text
        self.components = components
        self.date = date
        self.expiry = expiry
        self.flags = flags
    }

    // MARK: - Convenience constructors

    public static func unavailable(_ kind: MetricKind, _ state: State, at date: Date = .now) -> MetricValue {
        MetricValue(kind: kind, state: state, date: date)
    }

    public static func placeholder(_ kind: MetricKind) -> MetricValue {
        MetricValue(kind: kind,
                    state: .ok,
                    number: PlaceholderValues.number(for: kind),
                    secondary: PlaceholderValues.secondary(for: kind),
                    text: PlaceholderValues.text(for: kind),
                    components: PlaceholderValues.components(for: kind))
    }

    // MARK: - Derived

    public var isRenderable: Bool {
        state == .ok && (number != nil || text != nil)
    }

    public func isStale(at reference: Date = .now) -> Bool {
        guard let expiry else { return false }
        return reference > expiry
    }

    /// Fraction of the goal/range covered, clamped to 0…1, or `nil` when the
    /// metric has no honest range to draw a gauge against.
    public func progress(goal: Double? = nil) -> Double? {
        guard state == .ok, let number else { return nil }

        switch kind.descriptor.scale {
        case let .goal(defaultGoal, _):
            let target = goal ?? defaultGoal
            guard target > 0 else { return nil }
            return min(max(number / target, 0), 1)

        case let .bounded(lower, upper):
            guard upper > lower else { return nil }
            return min(max((number - lower) / (upper - lower), 0), 1)

        case let .countdown(horizon):
            guard horizon > 0 else { return nil }
            // Full gauge when the event is imminent, empty when it is far away.
            return min(max(1 - (number / horizon), 0), 1)

        case .unbounded:
            return nil
        }
    }
}

/// Sample data used for widget galleries, Xcode previews and the iPhone designer.
/// Values are plausible rather than round so layouts get stress-tested honestly.
private enum PlaceholderValues {

    static func number(for kind: MetricKind) -> Double? {
        switch kind {
        case .steps:                  return 8_432
        case .walkingRunningDistance: return 6_180
        case .flightsClimbed:         return 12
        case .standMinutes:           return 9 * 60
        case .exerciseMinutes:        return 42
        case .restingHeartRate:       return 54
        case .heartRateVariability:   return 68
        case .heartRateZone:          return 3
        case .sleepDuration:          return 7 * 3600 + 22 * 60
        case .sleepStages:            return 7 * 3600 + 22 * 60
        case .respiratoryRate:        return 14.5
        case .bloodOxygen:            return 98
        case .wristTemperature:       return -0.2
        case .screenTime:             return 2 * 3600 + 47 * 60
        case .notificationCount:      return 63
        case .topApplication:         return 41 * 60
        case .combinedBattery:        return 78
        case .batteryTimeRemaining:   return 9 * 3600 + 20 * 60
        case .deviceStorage:          return 42.7
        case .systemVersion:          return nil
        case .remindersRemaining:     return 4
        case .nextEvent:              return 23 * 60
        case .airQuality:             return 46
        case .ultravioletIndex:       return 5
        }
    }

    static func secondary(for kind: MetricKind) -> Double? {
        switch kind {
        case .combinedBattery:      return 64          // watch side
        case .deviceStorage:        return 128         // GB total
        case .topApplication:       return nil
        default:                    return nil
        }
    }

    static func text(for kind: MetricKind) -> String? {
        switch kind {
        case .systemVersion:    return "18.2"
        case .topApplication:   return "Safari"
        case .nextEvent:        return "Revue de sprint"
        case .heartRateZone:    return "Zone 3"
        default:                return nil
        }
    }

    static func components(for kind: MetricKind) -> [MetricValue.Component] {
        switch kind {
        case .sleepStages:
            return [
                .init(label: "Profond",   value: 68 * 60,  shade: 1.0),
                .init(label: "Paradoxal", value: 96 * 60,  shade: 0.7),
                .init(label: "Léger",     value: 278 * 60, shade: 0.4)
            ]
        case .combinedBattery:
            return [
                .init(label: "iPhone", value: 78, shade: 1.0),
                .init(label: "Watch",  value: 64, shade: 0.6)
            ]
        default:
            return []
        }
    }
}
