import Foundation
import os

/// Fans a refresh request out to whichever providers can answer it, then folds
/// the results back into the shared snapshot.
///
/// This is the one place that knows about all providers, so the rest of the app
/// — the widget, the watch refresh task, the iPhone designer — only ever talks
/// to `MetricRegistry`.
public actor MetricRegistry {

    public static let shared = MetricRegistry()

    private let providers: [MetricProviding]
    private let store: SharedStore
    private let logger = Logger(subsystem: "com.complicate.app", category: "MetricRegistry")

    public init(store: SharedStore = .shared, providers: [MetricProviding]? = nil) {
        self.store = store
        self.providers = providers ?? Self.defaultProviders
    }

    private static var defaultProviders: [MetricProviding] {
        var providers: [MetricProviding] = [
            HealthMetricProvider.shared,
            PowerMetricProvider.shared,
            SystemMetricProvider.shared,
            ProductivityMetricProvider.shared,
            EnvironmentMetricProvider.shared
        ]
        #if os(iOS)
        providers.append(ScreenTimeMetricProvider.shared)
        #endif
        return providers
    }

    /// Reads `kinds` and writes the results into the shared snapshot.
    /// Returns the snapshot as it stands afterwards.
    @discardableResult
    public func refresh(_ kinds: Set<MetricKind>) async -> MetricSnapshot {
        guard !kinds.isEmpty else { return store.loadSnapshot() }

        let start = Date.now
        var merged: [MetricKind: MetricValue] = [:]

        await withTaskGroup(of: [MetricKind: MetricValue].self) { group in
            for provider in providers {
                let slice = kinds.intersection(provider.provided)
                guard !slice.isEmpty else { continue }
                group.addTask { await provider.read(slice) }
            }
            for await partial in group {
                merged.merge(partial) { _, new in new }
            }
        }

        logger.debug("Refreshed \(merged.count) metric(s) in \(Date.now.timeIntervalSince(start), format: .fixed(precision: 2)) s")

        return store.mutateSnapshot { snapshot in
            snapshot.merge(merged, at: .now)
        }
    }

    /// Refreshes only what a plan says is due.
    @discardableResult
    public func apply(_ plan: RefreshScheduler.Plan) async -> MetricSnapshot {
        await refresh(plan.metricsToRefresh)
    }

    /// Authorization state per permission gate, for the Accès screen.
    ///
    /// Driven from the gates rather than from the providers: EventKit covers two
    /// gates that iOS grants separately, so asking each provider once and keying
    /// the answer by its first metric would report one of them wrongly.
    public func authorizationSummary() async -> [MetricAuthorization: ProviderAuthorization] {
        var summary: [MetricAuthorization: ProviderAuthorization] = [.none: .granted]

        for provider in providers {
            for gate in provider.gates {
                let state = await provider.authorizationState(for: gate)
                // Two providers covering one gate: the most permissive wins,
                // since either can then produce a value.
                if summary[gate] == .granted { continue }
                summary[gate] = state
            }
        }
        return summary
    }

    /// Metrics that cannot currently produce a value, with the reason.
    public func unavailableMetrics() async -> [MetricKind: MetricValue.State] {
        let summary = await authorizationSummary()
        var result: [MetricKind: MetricValue.State] = [:]
        for kind in MetricKind.allCases {
            let gate = kind.descriptor.authorization
            guard let state = summary[gate], state != .granted else { continue }
            result[kind] = state.metricState
        }
        return result
    }
}
