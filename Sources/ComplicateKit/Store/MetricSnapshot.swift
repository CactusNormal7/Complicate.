import Foundation

/// The full set of metric values known at one instant.
///
/// This is the only thing the widget extension ever reads. A timeline provider
/// gets a handful of milliseconds and no HealthKit background access worth
/// relying on, so rendering must be a pure function of an already-computed
/// snapshot — never a live query.
public struct MetricSnapshot: Codable, Hashable, Sendable {

    public private(set) var values: [MetricKind: MetricValue]
    /// When the snapshot was last written by *any* producer.
    public private(set) var updated: Date
    /// Per-metric last-successful-read times, used by the refresh scheduler to
    /// decide what is worth spending the next background budget on.
    public private(set) var lastRefresh: [MetricKind: Date]

    public init(values: [MetricKind: MetricValue] = [:],
                updated: Date = .distantPast,
                lastRefresh: [MetricKind: Date] = [:]) {
        self.values = values
        self.updated = updated
        self.lastRefresh = lastRefresh
    }

    public subscript(kind: MetricKind) -> MetricValue? { values[kind] }

    /// Returns the stored value, or an honest placeholder describing why there
    /// isn't one. Views never have to deal with `nil`.
    public func value(for kind: MetricKind, now: Date = .now) -> MetricValue {
        guard let value = values[kind] else {
            return .unavailable(kind, .noData, at: now)
        }
        guard !value.isStale(at: now) else {
            return MetricValue(kind: kind, state: .noData, date: value.date)
        }
        return value
    }

    public mutating func merge(_ incoming: [MetricKind: MetricValue], at date: Date = .now) {
        for (kind, value) in incoming {
            // Never let an older sample overwrite a newer one: WatchConnectivity
            // delivery is not ordered, and a queued transfer can land late.
            if let existing = values[kind], existing.date > value.date { continue }
            values[kind] = value
            if value.state == .ok { lastRefresh[kind] = date }
        }
        updated = max(updated, date)
    }

    public func age(of kind: MetricKind, now: Date = .now) -> TimeInterval {
        guard let last = lastRefresh[kind] else { return .greatestFiniteMagnitude }
        return now.timeIntervalSince(last)
    }

    /// A snapshot filled with plausible values, for the widget gallery and previews.
    public static var placeholder: MetricSnapshot {
        var values: [MetricKind: MetricValue] = [:]
        for kind in MetricKind.allCases { values[kind] = .placeholder(kind) }
        return MetricSnapshot(values: values, updated: .now)
    }
}

// MARK: - Codable with a non-String-keyed dictionary
//
// `[MetricKind: MetricValue]` encodes as an array under JSONEncoder's default
// behaviour for non-String keys. Making the raw values explicit keeps the
// on-disk payload readable and, more importantly, forward-compatible: an
// unknown metric written by a newer build is skipped rather than failing the
// whole decode and blanking every complication on the face.

extension MetricSnapshot {
    private enum CodingKeys: String, CodingKey {
        case values, updated, lastRefresh
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.updated = try container.decode(Date.self, forKey: .updated)

        let rawValues = try container.decode([String: MetricValue].self, forKey: .values)
        self.values = rawValues.reduce(into: [:]) { result, entry in
            guard let kind = MetricKind(rawValue: entry.key) else { return }
            result[kind] = entry.value
        }

        let rawRefresh = try container.decodeIfPresent([String: Date].self, forKey: .lastRefresh) ?? [:]
        self.lastRefresh = rawRefresh.reduce(into: [:]) { result, entry in
            guard let kind = MetricKind(rawValue: entry.key) else { return }
            result[kind] = entry.value
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(updated, forKey: .updated)
        try container.encode(
            values.reduce(into: [String: MetricValue]()) { $0[$1.key.rawValue] = $1.value },
            forKey: .values
        )
        try container.encode(
            lastRefresh.reduce(into: [String: Date]()) { $0[$1.key.rawValue] = $1.value },
            forKey: .lastRefresh
        )
    }
}
