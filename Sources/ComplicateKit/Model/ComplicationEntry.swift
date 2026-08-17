import Foundation
import WidgetKit

/// One rendered moment of a complication.
public struct ComplicationEntry: TimelineEntry, Sendable {
    public let date: Date
    public let value: MetricValue
    /// Only populated for families with room for a companion metric.
    public let secondaryValue: MetricValue?
    public let configuration: ComplicationConfiguration
    /// `true` when the snapshot behind this entry is older than the metric's own
    /// refresh interval — the view can dim itself rather than assert a stale number.
    public let isStale: Bool

    public init(date: Date,
                value: MetricValue,
                secondaryValue: MetricValue? = nil,
                configuration: ComplicationConfiguration,
                isStale: Bool = false) {
        self.date = date
        self.value = value
        self.secondaryValue = secondaryValue
        self.configuration = configuration
        self.isStale = isStale
    }

    /// Re-dates an entry and re-projects any value that evolves on its own
    /// between refreshes, so one read can fill several minutes of timeline.
    public func projected(to futureDate: Date) -> ComplicationEntry {
        var projectedValue = value

        if case .countdown = value.kind.descriptor.scale, let seconds = value.number {
            let elapsed = futureDate.timeIntervalSince(date)
            let remaining = seconds - elapsed
            projectedValue.number = max(0, remaining)
            if remaining <= 0 { projectedValue.state = .noData }
        }

        return ComplicationEntry(date: futureDate,
                                 value: projectedValue,
                                 secondaryValue: secondaryValue,
                                 configuration: configuration,
                                 isStale: isStale)
    }
}
