import Foundation

/// A source of metric values.
///
/// Providers are asked for a *set* of metrics rather than one at a time: most of
/// them can answer several questions from one round-trip (one HealthKit
/// authorization check, one EventKit fetch, one network call), and a background
/// wake-up is far too short to pay that cost repeatedly.
public protocol MetricProviding: Sendable {
    /// Everything this provider knows how to answer.
    var provided: Set<MetricKind> { get }

    /// Whether the permission behind this provider has been granted. Providers
    /// must not prompt from here — that only ever happens from the foreground app.
    func authorizationState() async -> ProviderAuthorization

    /// State for one specific gate. A provider spanning several gates — EventKit
    /// covers Calendrier *and* Rappels, which iOS 17 grants independently — must
    /// override this, or a user who allowed one and refused the other sees a
    /// single arbitrary answer for both.
    func authorizationState(for gate: MetricAuthorization) async -> ProviderAuthorization

    /// Reads the requested metrics. Never throws: a failed read is a `MetricValue`
    /// with a non-`ok` state, because one dead provider must not blank the face.
    func read(_ kinds: Set<MetricKind>) async -> [MetricKind: MetricValue]
}

public enum ProviderAuthorization: Sendable, Equatable {
    case granted
    case denied
    case notDetermined
    /// The framework is not available on this OS/hardware at all.
    case unavailable

    public var metricState: MetricValue.State {
        switch self {
        case .granted:        return .ok
        case .denied,
             .notDetermined:  return .needsPermission
        case .unavailable:    return .unsupported
        }
    }
}

extension MetricProviding {
    /// Convenience: mark every requested metric with one non-ok state.
    func allMarked(_ kinds: Set<MetricKind>, as state: MetricValue.State) -> [MetricKind: MetricValue] {
        kinds.reduce(into: [:]) { $0[$1] = .unavailable($1, state) }
    }

    /// Gates this provider is responsible for.
    var gates: Set<MetricAuthorization> {
        Set(provided.map(\.descriptor.authorization)).subtracting([.none])
    }

    /// Single-gate providers answer the same way for every gate they cover.
    func authorizationState(for gate: MetricAuthorization) async -> ProviderAuthorization {
        await authorizationState()
    }
}
