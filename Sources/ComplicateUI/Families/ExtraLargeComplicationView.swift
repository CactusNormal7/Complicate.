import SwiftUI
import WidgetKit

/// The X-Large face presentation.
///
/// There is no `WidgetFamily.accessoryExtraLarge`. The X-Large watch face takes
/// the `.accessoryCircular` widget and renders it into a slot several times
/// larger — so "supporting extra large" means detecting the geometry and
/// re-laying-out for it, not declaring another family.
///
/// Simply scaling the circular layout up is the wrong answer: at ~180pt the
/// number stops being the whole complication and there is suddenly room for the
/// label, the unit and the goal. That is exactly what Apple's own X-Large
/// Activity and Battery complications do.
public struct ExtraLargeComplicationView: View {

    let value: MetricValue
    let configuration: ComplicationConfiguration
    let side: CGFloat

    public init(value: MetricValue, configuration: ComplicationConfiguration, side: CGFloat) {
        self.value = value
        self.configuration = configuration
        self.side = side
    }

    public var body: some View {
        ZStack {
            if configuration.options.showsBackground, !configuration.effectiveStyle.requiresGauge {
                AccessoryWidgetBackground()
            }

            switch value.state {
            case .ok:
                if configuration.effectiveStyle.requiresGauge,
                   let progress = value.progress(goal: configuration.goal) {
                    MetricCircularGauge(progress: progress,
                                        kind: value.kind,
                                        tint: configuration.tint) {
                        stack
                            .padding(.horizontal, side * 0.12)
                    }
                } else {
                    stack
                        .padding(side * 0.08)
                }
            default:
                MetricUnavailableView(value: value, showsReason: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricFormatter.accessibility(value))
    }

    private var stack: some View {
        VStack(spacing: 0) {
            if configuration.effectiveStyle == .symbolWithValue {
                MetricSymbol(kind: value.kind,
                             value: value,
                             tint: configuration.tint,
                             size: side * 0.15)
                    .padding(.bottom, side * 0.02)
            }

            MetricValueText(value: value,
                            tint: configuration.tint,
                            width: .standard,
                            size: .extraLarge)

            if configuration.options.showsLabel {
                Text(MetricFormatter.label(value, width: .compact))
                    .font(.system(size: max(11, side * 0.09), weight: .medium, design: .rounded))
                    .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
                    .textCase(.uppercase)
                    .complicationValueText()
            }
        }
    }
}
