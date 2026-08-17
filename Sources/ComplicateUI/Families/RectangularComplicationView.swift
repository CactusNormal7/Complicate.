import SwiftUI
import WidgetKit

/// `.accessoryRectangular` — the only family with room for context.
///
/// The layout is the three-line grid Apple uses in Weather, Calendar and Now
/// Playing, and the discipline that keeps it looking native is the *hierarchy*,
/// not the content:
///
/// ```
/// ┌──────────────────────────────┐
/// │ ⌚ PAS                        │  header  — caption, accented, symbol-led
/// │ 8 432                        │  value   — title, semibold, rounded
/// │ Objectif 10 000              │  detail  — caption2, dimmed
/// └──────────────────────────────┘
/// ```
///
/// Line spacing is 1pt, not SwiftUI's default 8. At complication sizes the
/// default reads as three unrelated rows rather than one block.
public struct RectangularComplicationView: View {

    @Environment(\.widgetRenderingMode) private var renderingMode

    let value: MetricValue
    let secondaryValue: MetricValue?
    let configuration: ComplicationConfiguration

    public init(value: MetricValue,
                secondaryValue: MetricValue? = nil,
                configuration: ComplicationConfiguration) {
        self.value = value
        self.secondaryValue = secondaryValue
        self.configuration = configuration
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: ComplicationLayout.Rectangular.lineSpacing) {
            header
            valueLine
            detailLine
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, ComplicationLayout.Rectangular.horizontalPadding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    // MARK: - Lines

    private var header: some View {
        HStack(spacing: 3) {
            Image(systemName: value.kind.descriptor.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .imageScale(.small)
            Text(value.kind.descriptor.title)
                .font(ComplicationLayout.Typography.header)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        // The header is the accented group here — same as the coloured location
        // line in the Weather rectangular complication.
        .widgetAccentable(configuration.tint == .faceAccent)
        .foregroundStyle(headerColor)
    }

    @ViewBuilder
    private var valueLine: some View {
        switch value.state {
        case .ok:
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                MetricValueText(value: value,
                                tint: configuration.tint,
                                width: .standard,
                                size: .large)

                if configuration.options.showsUnit, let unit = MetricFormatter.unit(value) {
                    Text(unit)
                        .font(ComplicationLayout.Typography.detail)
                        .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
                }

                Spacer(minLength: 0)

                if let secondaryValue, secondaryValue.state == .ok {
                    MetricValueText(value: secondaryValue,
                                    tint: configuration.tint,
                                    width: .compact,
                                    size: .small)
                        .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
                }
            }
        default:
            Text(MetricFormatter.stateExplanation(value.state) ?? "—")
                .font(ComplicationLayout.Typography.detail)
                .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var detailLine: some View {
        // A rectangular complication has exactly one line left. Spend it on the
        // most informative thing available, in this order: a real breakdown, a
        // gauge, then text.
        if !value.components.isEmpty, value.state == .ok {
            VStack(alignment: .leading, spacing: 2) {
                MetricSegmentedBar(components: value.components,
                                   kind: value.kind,
                                   tint: configuration.tint,
                                   height: 5)
                if let detail = MetricFormatter.detail(value, configuration: configuration) {
                    detailText(detail)
                }
            }
        } else if configuration.effectiveStyle.requiresGauge,
                  let progress = value.progress(goal: configuration.goal),
                  value.state == .ok {
            VStack(alignment: .leading, spacing: 2) {
                MetricLinearGauge(progress: progress, kind: value.kind, tint: configuration.tint)
                if let detail = MetricFormatter.detail(value, configuration: configuration) {
                    detailText(detail)
                }
            }
        } else if let detail = MetricFormatter.detail(value, configuration: configuration) {
            detailText(detail)
        }
    }

    private func detailText(_ text: String) -> some View {
        Text(text)
            .font(ComplicationLayout.Typography.detail)
            .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    // MARK: -

    private var headerColor: Color {
        switch renderingMode {
        case .fullColor where configuration.tint == .metricColor:
            return ComplicationPalette.color(for: value.kind)
        default:
            return .primary
        }
    }

    private var accessibilityDescription: String {
        var parts = [MetricFormatter.accessibility(value)]
        if let detail = MetricFormatter.detail(value, configuration: configuration) {
            parts.append(detail)
        }
        if let secondaryValue {
            parts.append(MetricFormatter.accessibility(secondaryValue))
        }
        return parts.joined(separator: ", ")
    }
}
