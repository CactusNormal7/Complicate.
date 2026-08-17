import SwiftUI
import WidgetKit

/// `.accessoryCorner` — the four corners of the Infograph-style faces.
///
/// This family has rules that catch everyone out the first time:
///
/// - The curved text is not drawn by us. It is attached with
///   `.widgetLabel(_:)`, and watchOS decides whether it renders as a curved
///   string along the bezel or as a curved *gauge*, depending on which overload
///   we use. Anything we try to draw in the corner ourselves stays square.
/// - The content view is already inset by the system. Adding padding pushes the
///   glyph inward off the optical arc, which is the single most common way a
///   corner complication ends up looking misaligned next to a native one.
/// - There is room for exactly one idea. A symbol *or* a short number — never both.
public struct CornerComplicationView: View {

    let value: MetricValue
    let configuration: ComplicationConfiguration

    public init(value: MetricValue, configuration: ComplicationConfiguration) {
        self.value = value
        self.configuration = configuration
    }

    public var body: some View {
        content
            .padding(ComplicationLayout.Corner.contentPadding)
            .widgetLabel { label }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(MetricFormatter.accessibility(value))
    }

    @ViewBuilder
    private var content: some View {
        switch value.state {
        case .ok:
            switch configuration.effectiveStyle {
            case .symbol, .gauge:
                MetricSymbol(kind: value.kind,
                             value: value,
                             tint: configuration.tint,
                             size: 20)
            default:
                Text(MetricFormatter.value(value, width: .compact))
                    .font(ComplicationLayout.Typography.corner)
                    .complicationValueText()
                    .widgetAccentable(configuration.tint == .faceAccent)
            }
        default:
            Image(systemName: "minus")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
        }
    }

    /// The curved bezel element.
    ///
    /// A gauge label is strictly more informative than a text label when the
    /// metric has an honest range — it shows position *and* value in the same
    /// arc — so gauge-capable metrics get the gauge overload and everything else
    /// falls back to curved text.
    @ViewBuilder
    private var label: some View {
        if configuration.effectiveStyle.requiresGauge,
           value.state == .ok,
           let progress = value.progress(goal: configuration.goal) {
            Gauge(value: progress.clampedToUnit) {
                Text(value.kind.descriptor.shortTitle)
            } currentValueLabel: {
                Text(MetricFormatter.value(value, width: .compact))
            }
            .tint(ComplicationPalette.color(for: value.kind))
        } else if value.state == .ok, configuration.options.showsLabel {
            Text(cornerLabelText)
        } else {
            Text(value.kind.descriptor.shortTitle)
        }
    }

    /// The corner's curved text has room for roughly 12–14 glyphs before watchOS
    /// truncates it against the bezel.
    private var cornerLabelText: String {
        switch configuration.effectiveStyle {
        case .symbol, .gauge:
            return MetricFormatter.value(value, width: .compact)
        default:
            return value.kind.descriptor.shortTitle
        }
    }
}
