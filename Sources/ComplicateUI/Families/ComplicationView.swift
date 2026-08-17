import SwiftUI
import WidgetKit

/// Routes an entry to the right family view.
///
/// One entry point for every family means a configuration can be moved from one
/// complication slot to another and keep its identity — the same metric, the
/// same tint, the same goal — which is the behaviour users expect from the
/// native complications they are sitting next to.
public struct ComplicationView: View {

    @Environment(\.widgetFamily) private var family

    let entry: ComplicationEntry

    public init(entry: ComplicationEntry) {
        self.entry = entry
    }

    public var body: some View {
        content
            // `containerBackground` is required from watchOS 10 onward. Without
            // it the complication is letterboxed inside its slot with a visible
            // margin the native ones do not have.
            .containerBackground(for: .widget) { Color.clear }
            // Complications sit on a face that can be shown to anyone glancing
            // at a wrist. Health data is redacted when the wrist is down, exactly
            // as the native Heart Rate complication behaves.
            .privacySensitive(entry.configuration.metric.descriptor.authorization == .health)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            CircularComplicationView(value: entry.value, configuration: entry.configuration)

        case .accessoryRectangular:
            RectangularComplicationView(value: entry.value,
                                        secondaryValue: entry.secondaryValue,
                                        configuration: entry.configuration)

        case .accessoryInline:
            InlineComplicationView(value: entry.value, configuration: entry.configuration)

        #if os(watchOS)
        case .accessoryCorner:
            CornerComplicationView(value: entry.value, configuration: entry.configuration)
        #endif

        default:
            // A family we did not opt into. Rendering the circular layout is a
            // better failure than an empty slot.
            CircularComplicationView(value: entry.value, configuration: entry.configuration)
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Circulaire — jauge + chiffre", as: .accessoryCircular) {
    ComplicatePreviewWidget()
} timeline: {
    ComplicationEntry(date: .now,
                      value: .placeholder(.steps),
                      configuration: ComplicationConfiguration(metric: .steps, style: .gaugeWithValue))
    ComplicationEntry(date: .now,
                      value: .placeholder(.bloodOxygen),
                      configuration: ComplicationConfiguration(metric: .bloodOxygen, style: .gaugeWithValue))
    ComplicationEntry(date: .now,
                      value: .unavailable(.screenTime, .needsPermission),
                      configuration: ComplicationConfiguration(metric: .screenTime))
}

#Preview("Rectangulaire — sommeil", as: .accessoryRectangular) {
    ComplicatePreviewWidget()
} timeline: {
    ComplicationEntry(date: .now,
                      value: .placeholder(.sleepStages),
                      configuration: ComplicationConfiguration(metric: .sleepStages, style: .valueWithLabel))
    ComplicationEntry(date: .now,
                      value: .placeholder(.combinedBattery),
                      configuration: ComplicationConfiguration(metric: .combinedBattery, style: .gaugeWithValue))
}

#Preview("Inline — prochain événement", as: .accessoryInline) {
    ComplicatePreviewWidget()
} timeline: {
    ComplicationEntry(date: .now,
                      value: .placeholder(.nextEvent),
                      configuration: ComplicationConfiguration(metric: .nextEvent))
}

/// Minimal widget shell so `#Preview(as:)` has something to render. Never shipped.
struct ComplicatePreviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "preview", provider: PreviewProvider()) { entry in
            ComplicationView(entry: entry)
        }
    }

    struct PreviewProvider: TimelineProvider {
        func placeholder(in context: Context) -> ComplicationEntry {
            ComplicationEntry(date: .now, value: .placeholder(.steps), configuration: .default)
        }
        func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
            completion(placeholder(in: context))
        }
        func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
            completion(Timeline(entries: [placeholder(in: context)], policy: .never))
        }
    }
}
#endif
