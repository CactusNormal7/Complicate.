import SwiftUI
import WidgetKit

/// `.accessoryInline` — the single line above or below the time.
///
/// The most constrained family, and the one most often abused. watchOS owns the
/// font, the colour and the truncation here; it accepts one `Text`, optionally
/// preceded by one `Image`, and silently discards any other view. Stacks,
/// gauges and custom fonts do not survive.
///
/// So the entire design decision in this family is *what to put in the string* —
/// which is why the work happens in `MetricFormatter.inline(_:options:)` rather
/// than in the view.
public struct InlineComplicationView: View {

    let value: MetricValue
    let configuration: ComplicationConfiguration

    public init(value: MetricValue, configuration: ComplicationConfiguration) {
        self.value = value
        self.configuration = configuration
    }

    public var body: some View {
        // ViewThatFits lets the long form win when the face has room (a short
        // clock face string, a 49 mm Ultra) and degrades gracefully otherwise,
        // instead of always truncating at the same place.
        ViewThatFits(in: .horizontal) {
            labelled(text: MetricFormatter.inline(value, options: configuration.options))
            labelled(text: MetricFormatter.value(value, width: .standard))
            labelled(text: MetricFormatter.value(value, width: .compact))
        }
        .accessibilityLabel(MetricFormatter.accessibility(value))
    }

    private func labelled(text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: value.kind.descriptor.symbolName)
        }
    }
}
