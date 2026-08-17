import SwiftUI
import WidgetKit

/// `.accessoryCircular` — and, on the X-Large face, the same view at a much
/// larger size.
///
/// WidgetKit does not expose an "extra large" family on watchOS: the X-Large
/// face renders the *circular* widget into a far bigger slot. So the layout is
/// driven by the geometry we are actually handed rather than by the family name,
/// which is also what makes it correct on a 41 mm face versus a 49 mm Ultra.
public struct CircularComplicationView: View {

    let value: MetricValue
    let configuration: ComplicationConfiguration

    public init(value: MetricValue, configuration: ComplicationConfiguration) {
        self.value = value
        self.configuration = configuration
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            content(side: side)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricFormatter.accessibility(value))
    }

    @ViewBuilder
    private func content(side: CGFloat) -> some View {
        if side >= ComplicationLayout.Circular.extraLargeWidthThreshold {
            // The X-Large face hands the circular widget a slot several times
            // bigger; that is a different layout, not a bigger one.
            ExtraLargeComplicationView(value: value, configuration: configuration, side: side)
        } else {
            standardContent(side: side)
        }
    }

    @ViewBuilder
    private func standardContent(side: CGFloat) -> some View {
        let style = configuration.effectiveStyle

        ZStack {
            if configuration.options.showsBackground, !style.requiresGauge {
                AccessoryWidgetBackground()
            }

            switch value.state {
            case .ok:
                switch style {
                case .gauge:           gaugeOnly(side: side)
                case .gaugeWithValue:  gaugeWithValue(side: side)
                case .value:           valueOnly(side: side)
                case .valueWithLabel:  valueWithLabel(side: side)
                case .symbolWithValue: symbolWithValue(side: side)
                case .symbol:
                    MetricSymbol(kind: value.kind,
                                 value: value,
                                 tint: configuration.tint,
                                 size: side * 0.42)
                }
            default:
                // Below the 41 mm threshold there is no room for a word, only a glyph.
                MetricUnavailableView(value: value,
                                      showsReason: side >= ComplicationLayout.Circular.compactWidthThreshold)
            }
        }
    }

    // MARK: - Styles

    private func gaugeOnly(side: CGFloat) -> some View {
        MetricCircularGauge(progress: progress,
                            kind: value.kind,
                            tint: configuration.tint) {
            MetricSymbol(kind: value.kind,
                         value: value,
                         tint: configuration.tint,
                         size: side * 0.24)
        }
    }

    private func gaugeWithValue(side: CGFloat) -> some View {
        MetricCircularGauge(progress: progress,
                            kind: value.kind,
                            tint: configuration.tint) {
            VStack(spacing: -1) {
                MetricValueText(value: value,
                                tint: configuration.tint,
                                width: .compact,
                                size: ComplicationLayout.valueSize(forCircularWidth: side, hasGauge: true))
                // The label only earns its place once the slot is big enough that
                // it does not steal height from the number.
                if configuration.options.showsLabel, side >= 60 {
                    MetricLabelText(value: value, compact: true)
                }
            }
            // The centre of an accessoryCircularCapacity gauge is smaller than
            // the slot; this keeps the number clear of the ring at every size.
            .padding(.horizontal, side * (1 - ComplicationLayout.Circular.contentInsetFactor) / 2)
        }
    }

    private func valueOnly(side: CGFloat) -> some View {
        MetricValueText(value: value,
                        tint: configuration.tint,
                        width: .compact,
                        size: ComplicationLayout.valueSize(forCircularWidth: side, hasGauge: false))
            .padding(bareInset(side))
    }

    private func valueWithLabel(side: CGFloat) -> some View {
        VStack(spacing: 0) {
            MetricValueText(value: value,
                            tint: configuration.tint,
                            width: .compact,
                            size: ComplicationLayout.valueSize(forCircularWidth: side, hasGauge: true))
            MetricLabelText(value: value, compact: true)
        }
        .padding(bareInset(side))
    }

    private func symbolWithValue(side: CGFloat) -> some View {
        VStack(spacing: 1) {
            MetricSymbol(kind: value.kind,
                         value: value,
                         tint: configuration.tint,
                         size: side * 0.24)
            MetricValueText(value: value,
                            tint: configuration.tint,
                            width: .compact,
                            size: ComplicationLayout.valueSize(forCircularWidth: side, hasGauge: true))
        }
        .padding(bareInset(side))
    }

    private func bareInset(_ side: CGFloat) -> CGFloat {
        side * (1 - ComplicationLayout.Circular.bareContentInsetFactor) / 2
    }

    private var progress: Double {
        value.progress(goal: configuration.goal) ?? 0
    }
}
