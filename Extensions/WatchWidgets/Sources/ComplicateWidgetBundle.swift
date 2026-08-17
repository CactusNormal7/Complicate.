import SwiftUI
import WidgetKit

@main
struct ComplicateWidgetBundle: WidgetBundle {
    var body: some Widget {
        ComplicateComplication()
    }
}

/// One configurable widget covering every accessory family.
///
/// A single widget rather than one per metric, on purpose: watchOS lists each
/// `Widget` separately in the face editor, so shipping 25 of them would bury the
/// user in a wall of near-identical rows. One entry plus an intent-driven picker
/// is how Apple's own Weather and Activity complications behave.
struct ComplicateComplication: Widget {

    static let kind = "ComplicateComplication"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind,
                               intent: ComplicationConfigurationIntent.self,
                               provider: ComplicationTimelineProvider()) { entry in
            ComplicationView(entry: entry)
        }
        .configurationDisplayName("Complicate")
        .description("Choisissez une donnée de santé, d'usage ou de système à afficher sur votre cadran.")
        .supportedFamilies(Self.supportedFamilies)
        // The face editor shows a live preview; without this the placeholder is
        // rendered with redacted content and reads as an empty complication.
        .contentMarginsDisabled()
    }

    /// Every accessory family watchOS offers.
    ///
    /// There is no `.accessoryExtraLarge`: the X-Large face renders the
    /// *circular* widget into a larger slot, which `CircularComplicationView`
    /// detects from its own geometry and re-lays-out for.
    static var supportedFamilies: [WidgetFamily] {
        [
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ]
    }
}
