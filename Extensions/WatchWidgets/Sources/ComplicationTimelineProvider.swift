import AppIntents
import WidgetKit
import SwiftUI
import os

/// Builds complication timelines from the shared snapshot.
///
/// The provider does **no** data acquisition. It cannot: a timeline callback runs
/// in a short-lived extension process with no HealthKit background permission,
/// no location, and a hard deadline. Every value it renders was written earlier
/// by the watch app's background refresh or pushed from the iPhone.
///
/// What it *does* do is spend the timeline wisely — projecting countdowns
/// forward so one snapshot can feed several minutes of correct-looking entries,
/// and picking a reload date that respects the system's refresh budget instead
/// of asking for `.atEnd` and hoping.
@available(watchOS 10.0, *)
struct ComplicationTimelineProvider: AppIntentTimelineProvider {

    private let store = SharedStore.shared
    private let logger = Logger(subsystem: "com.complicate.app", category: "Timeline")

    // MARK: - Placeholder

    func placeholder(in context: Context) -> ComplicationEntry {
        ComplicationEntry(date: .now,
                          value: .placeholder(.steps),
                          secondaryValue: nil,
                          configuration: .default)
    }

    // MARK: - Gallery snapshot

    func snapshot(for configuration: ComplicationConfigurationIntent,
                  in context: Context) async -> ComplicationEntry {
        let resolved = configuration.configuration

        // In the gallery the user is choosing, not reading. Showing "Autorisation
        // requise" there makes every complication look broken before it is even
        // placed, so the preview always uses plausible sample data.
        if context.isPreview {
            return ComplicationEntry(date: .now,
                                     value: .placeholder(resolved.metric),
                                     secondaryValue: resolved.secondaryMetric.map { .placeholder($0) },
                                     configuration: resolved)
        }

        let snapshot = store.loadSnapshot()
        return entry(at: .now, from: snapshot, configuration: resolved)
    }

    // MARK: - Timeline

    func timeline(for configuration: ComplicationConfigurationIntent,
                  in context: Context) async -> Timeline<ComplicationEntry> {
        let resolved = configuration.configuration
        let snapshot = store.loadSnapshot()
        let now = Date.now

        // Remember what is actually on a face. The background refresh reads this
        // so it never spends budget on a metric nobody placed.
        InstalledMetricsRegistry.shared.record(resolved.metric)
        if let secondary = resolved.secondaryMetric {
            InstalledMetricsRegistry.shared.record(secondary)
        }

        let base = entry(at: now, from: snapshot, configuration: resolved)

        // Countdown metrics tick down predictably; everything else is a single
        // entry until new data arrives. Emitting a fixed 60-entry timeline for a
        // step count would just be 59 identical renders.
        let dates = RefreshScheduler.projectionDates(for: resolved.metric,
                                                     value: base.value,
                                                     from: now)
        let entries = dates.map { base.projected(to: $0) }

        let scheduler = RefreshScheduler(installedMetrics: InstalledMetricsRegistry.shared.metrics)
        let reload = scheduler.nextTimelineReload(snapshot: snapshot, at: now)

        logger.debug("Timeline: \(entries.count) entries, reload at \(reload.description, privacy: .public)")

        return Timeline(entries: entries, policy: .after(reload))
    }

    /// Widget-gallery entries: one per metric category so the user browsing the
    /// face editor sees what the complication can be, not one generic example.
    func recommendations() -> [AppIntentRecommendation<ComplicationConfigurationIntent>] {
        let featured: [(MetricKind, DisplayStyle)] = [
            (.steps,            .gaugeWithValue),
            (.sleepDuration,    .valueWithLabel),
            (.combinedBattery,  .gaugeWithValue),
            (.screenTime,       .symbolWithValue),
            (.restingHeartRate, .symbolWithValue),
            (.nextEvent,        .valueWithLabel),
            (.ultravioletIndex, .gaugeWithValue),
            (.deviceStorage,    .gaugeWithValue)
        ]

        return featured.map { kind, style in
            var intent = ComplicationConfigurationIntent()
            intent.metric = MetricEntity(kind)
            intent.style = DisplayStyleEntity(rawValue: style.rawValue) ?? .gaugeWithValue
            intent.tint = .faceAccent
            intent.showsLabel = true
            intent.showsBackground = true
            return AppIntentRecommendation(intent: intent,
                                           description: Text(kind.descriptor.title))
        }
    }

    // MARK: -

    private func entry(at date: Date,
                       from snapshot: MetricSnapshot,
                       configuration: ComplicationConfiguration) -> ComplicationEntry {
        let value = snapshot.value(for: configuration.metric, now: date)
        let secondary = configuration.secondaryMetric.map { snapshot.value(for: $0, now: date) }

        let age = snapshot.age(of: configuration.metric, now: date)
        let isStale = age > configuration.metric.descriptor.minimumRefreshInterval * 2

        return ComplicationEntry(date: date,
                                 value: value,
                                 secondaryValue: secondary,
                                 configuration: configuration,
                                 isStale: isStale)
    }
}
