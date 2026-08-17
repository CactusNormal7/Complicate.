import SwiftUI
import WidgetKit

/// The number itself.
public struct MetricValueText: View {

    @Environment(\.widgetRenderingMode) private var renderingMode

    let value: MetricValue
    let tint: TintStyle
    let width: MetricFormatter.Width
    let size: ComplicationLayout.ValueSize

    public init(value: MetricValue,
                tint: TintStyle,
                width: MetricFormatter.Width,
                size: ComplicationLayout.ValueSize) {
        self.value = value
        self.tint = tint
        self.width = width
        self.size = size
    }

    public var body: some View {
        Text(MetricFormatter.value(value, width: width))
            .font(ComplicationLayout.Typography.value(for: size))
            .foregroundStyle(foreground)
            .complicationValueText()
    }

    private var foreground: Color {
        // A severity colour (red AQI, red battery) outranks the user's tint
        // choice, but only where colour survives — elsewhere it would silently
        // become the same grey as everything else and lose the warning.
        if renderingMode == .fullColor, tint != .monochrome,
           let number = value.number,
           let severity = ComplicationPalette.severityColor(for: value.kind, value: number) {
            return severity
        }
        return ComplicationPalette.foreground(tint: tint, kind: value.kind, renderingMode: renderingMode)
    }
}

/// The short uppercase caption. Native complications set these in a compact,
/// medium-weight face and never in bold — bold labels are the fastest way to
/// make a complication look louder than the ones Apple ships.
public struct MetricLabelText: View {

    let value: MetricValue
    let compact: Bool

    public init(value: MetricValue, compact: Bool) {
        self.value = value
        self.compact = compact
    }

    public var body: some View {
        Text(MetricFormatter.label(value, width: .compact))
            .font(compact ? ComplicationLayout.Typography.compactLabel
                          : ComplicationLayout.Typography.label)
            .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
            .textCase(.uppercase)
            .complicationValueText()
    }
}

/// The metric's SF Symbol, sized to the slot and using the hierarchical
/// rendering that keeps multi-layer symbols legible after the face recolours them.
public struct MetricSymbol: View {

    @Environment(\.widgetRenderingMode) private var renderingMode

    let kind: MetricKind
    let value: MetricValue?
    let tint: TintStyle
    let size: CGFloat

    public init(kind: MetricKind, value: MetricValue? = nil, tint: TintStyle, size: CGFloat) {
        self.kind = kind
        self.value = value
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: size, weight: .medium))
            .symbolRenderingMode(renderingMode == .fullColor ? .hierarchical : .monochrome)
            .foregroundStyle(ComplicationPalette.foreground(tint: tint,
                                                            kind: kind,
                                                            renderingMode: renderingMode))
            .widgetAccentable(tint == .faceAccent)
    }

    /// Some metrics carry state in the glyph itself, exactly as Apple's own
    /// battery and update badges do.
    private var symbolName: String {
        guard let value else { return kind.descriptor.symbolName }

        switch kind {
        case .combinedBattery:
            if value.flags.contains(.charging) { return "battery.100percent.bolt" }
            switch value.number ?? 100 {
            case ..<15:  return "battery.0percent"
            case ..<40:  return "battery.25percent"
            case ..<70:  return "battery.50percent"
            case ..<90:  return "battery.75percent"
            default:     return "battery.100percent"
            }
        case .systemVersion:
            return value.flags.contains(.updateAvailable) ? "gear.badge" : "gear"
        case .heartRateZone:
            return value.flags.contains(.inWorkout) ? "heart.circle.fill" : "heart.circle"
        default:
            return kind.descriptor.symbolName
        }
    }
}

/// What a complication shows when there is no value: a dash and, where there is
/// room, a one-word reason. Never a zero — a fabricated zero is worse than a gap,
/// because the user cannot tell it from a real one.
public struct MetricUnavailableView: View {

    let value: MetricValue
    let showsReason: Bool

    public init(value: MetricValue, showsReason: Bool) {
        self.value = value
        self.showsReason = showsReason
    }

    public var body: some View {
        VStack(spacing: 1) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary.opacity(ComplicationPalette.secondaryOpacity))
            if showsReason, let reason = MetricFormatter.stateExplanation(value.state) {
                Text(reason)
                    .font(ComplicationLayout.Typography.compactLabel)
                    .foregroundStyle(.primary.opacity(ComplicationPalette.tertiaryOpacity))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricFormatter.accessibility(value))
    }

    private var symbol: String {
        switch value.state {
        case .needsPermission: return "lock"
        case .unsupported:     return "minus.circle"
        case .noData, .failed: return "minus"
        case .ok:              return value.kind.descriptor.symbolName
        }
    }
}
