import SwiftUI
import WidgetKit

/// Colour rules for complications.
///
/// watchOS renders a complication in one of three modes and each one takes a
/// different amount of control away from us:
///
/// - `.fullColor`  — round faces and the widget gallery. Our colours survive.
/// - `.accented`   — most faces. The system flattens the view into two groups
///                   (accented / default) and recolours each one with the face's
///                   accent. Only *grouping* matters here, not our hues.
/// - `.vibrant`    — StandBy-style desaturated rendering. Luminance is preserved,
///                   hue is discarded, so contrast between elements is all we have.
///
/// The rule Complicate follows, and the reason it sits next to Météo without
/// looking foreign: never fight the mode. Express hierarchy through
/// `.widgetAccentable(_:)` and opacity, and let colour be an enhancement that
/// only lands where the face allows it.
public enum ComplicationPalette {

    /// The semantic colour of a metric, matching the hue Apple already trained
    /// users on for the same data in Health, Fitness and Settings.
    public static func color(for kind: MetricKind) -> Color {
        switch kind.descriptor.category {
        case .activity:     return Color(red: 0.60, green: 0.94, blue: 0.15)  // Move/Exercise green
        case .heart:        return Color(red: 0.98, green: 0.16, blue: 0.31)  // Health red
        case .sleep:        return Color(red: 0.42, green: 0.44, blue: 0.90)  // Sleep indigo
        case .respiratory:  return Color(red: 0.35, green: 0.78, blue: 0.98)  // Respiratory cyan
        case .usage:        return Color(red: 0.58, green: 0.55, blue: 0.98)  // Screen Time violet
        case .power:        return Color(red: 0.30, green: 0.85, blue: 0.39)  // Battery green
        case .system:       return Color(red: 0.56, green: 0.56, blue: 0.58)  // System gray
        case .productivity: return Color(red: 1.00, green: 0.58, blue: 0.00)  // Reminders orange
        case .environment:  return Color(red: 0.20, green: 0.78, blue: 0.72)  // Air/UV teal
        }
    }

    /// The colour a value should be drawn in for a given tint style.
    ///
    /// In `.accented` and `.vibrant` modes this always resolves to a system
    /// colour, because anything else is silently recoloured anyway and would
    /// only cost us the correct contrast.
    public static func foreground(tint: TintStyle,
                                  kind: MetricKind,
                                  renderingMode: WidgetRenderingMode) -> Color {
        switch renderingMode {
        case .fullColor:
            switch tint {
            case .faceAccent:  return .primary
            case .metricColor: return color(for: kind)
            case .monochrome:  return .primary
            }
        default:
            return .primary
        }
    }

    /// Gauge tint. Bounded metrics with a "bad" end (AQI, UV, SpO₂) shade along
    /// a ramp so a glance at the colour is already an answer.
    public static func gaugeGradient(tint: TintStyle,
                                     kind: MetricKind,
                                     progress: Double,
                                     renderingMode: WidgetRenderingMode) -> Gradient {
        guard renderingMode == .fullColor, tint != .monochrome else {
            // Accented/vibrant: a single tint keeps the ring readable after the
            // system recolours it. A multi-stop gradient turns to mud.
            return Gradient(colors: [.primary.opacity(0.55), .primary])
        }

        if tint == .metricColor, let ramp = severityRamp(for: kind) {
            return Gradient(colors: ramp)
        }

        let base = tint == .metricColor ? color(for: kind) : Color.accentColor
        return Gradient(colors: [base.opacity(0.45), base])
    }

    /// Colour for a single-value readout that carries a severity judgement.
    public static func severityColor(for kind: MetricKind, value: Double) -> Color? {
        switch kind {
        case .airQuality:
            switch value {
            case ..<51:  return Color(red: 0.30, green: 0.85, blue: 0.39)
            case ..<101: return Color(red: 1.00, green: 0.84, blue: 0.04)
            case ..<151: return Color(red: 1.00, green: 0.58, blue: 0.00)
            case ..<201: return Color(red: 0.98, green: 0.16, blue: 0.31)
            default:     return Color(red: 0.69, green: 0.32, blue: 0.87)
            }
        case .ultravioletIndex:
            switch value {
            case ..<3:  return Color(red: 0.30, green: 0.85, blue: 0.39)
            case ..<6:  return Color(red: 1.00, green: 0.84, blue: 0.04)
            case ..<8:  return Color(red: 1.00, green: 0.58, blue: 0.00)
            case ..<11: return Color(red: 0.98, green: 0.16, blue: 0.31)
            default:    return Color(red: 0.69, green: 0.32, blue: 0.87)
            }
        case .combinedBattery, .deviceStorage:
            switch value {
            case ..<10:  return Color(red: 0.98, green: 0.16, blue: 0.31)
            case ..<25:  return Color(red: 1.00, green: 0.84, blue: 0.04)
            default:     return Color(red: 0.30, green: 0.85, blue: 0.39)
            }
        default:
            return nil
        }
    }

    private static func severityRamp(for kind: MetricKind) -> [Color]? {
        switch kind {
        case .airQuality, .ultravioletIndex:
            return [Color(red: 0.30, green: 0.85, blue: 0.39),
                    Color(red: 1.00, green: 0.84, blue: 0.04),
                    Color(red: 1.00, green: 0.58, blue: 0.00),
                    Color(red: 0.98, green: 0.16, blue: 0.31)]
        case .combinedBattery:
            return [Color(red: 0.98, green: 0.16, blue: 0.31),
                    Color(red: 1.00, green: 0.84, blue: 0.04),
                    Color(red: 0.30, green: 0.85, blue: 0.39)]
        default:
            return nil
        }
    }

    /// Opacity for supporting text. Matched to the label hierarchy Apple uses in
    /// the Weather rectangular complication (primary 1.0, secondary ~0.6).
    public static let secondaryOpacity: Double = 0.6
    public static let tertiaryOpacity: Double = 0.4
}
