import Foundation

/// How a metric is laid out inside its slot.
///
/// The list is deliberately closed. Complicate offers combinable presets rather
/// than a free-form canvas: every combination below has been sized against the
/// same margins Apple's own complications use, which is what keeps a custom
/// complication from looking bolted on next to Météo or Activité.
public enum DisplayStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Chiffre seul, poussé aussi grand que la famille l'autorise.
    case value
    /// Chiffre + label court sous la valeur.
    case valueWithLabel
    /// Jauge (circulaire ou linéaire selon la famille), sans chiffre au centre.
    case gauge
    /// Jauge + chiffre au centre — le style « anneau » d'Activité.
    case gaugeWithValue
    /// Symbole SF + chiffre, dans l'esprit de la complication Météo.
    case symbolWithValue
    /// Symbole seul, pour les coins et les cadrans denses.
    case symbol

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .value:          return "Chiffre seul"
        case .valueWithLabel: return "Chiffre + label"
        case .gauge:          return "Jauge"
        case .gaugeWithValue: return "Jauge + chiffre"
        case .symbolWithValue:return "Icône + chiffre"
        case .symbol:         return "Icône seule"
        }
    }

    public var requiresGauge: Bool {
        self == .gauge || self == .gaugeWithValue
    }

    /// Falls back to the nearest style a metric can honestly render.
    /// A gauge over an unbounded metric would invent a range, so it degrades.
    public func resolved(for kind: MetricKind) -> DisplayStyle {
        guard requiresGauge, !kind.descriptor.supportsGauge else { return self }
        return self == .gauge ? .symbolWithValue : .valueWithLabel
    }
}

/// How the complication picks up colour.
public enum TintStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Follows the watch face's accent colour — the system tints the accented
    /// group for us. This is the default because it is what native complications do.
    case faceAccent
    /// Uses the metric's own semantic colour (heart red, sleep indigo…). Only
    /// takes effect on faces that render complications in full colour.
    case metricColor
    /// Everything in the neutral group: pure white/label colour, no accent.
    case monochrome

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .faceAccent:   return "Couleur du cadran"
        case .metricColor:  return "Couleur de la métrique"
        case .monochrome:   return "Monochrome"
        }
    }
}

/// Extra chrome that can be toggled independently of the style.
public struct ComplicationOptions: Codable, Hashable, Sendable {
    /// Draw the dimmed circular/rectangular plate behind the content.
    public var showsBackground: Bool
    /// Show the metric's short title next to or under the value.
    public var showsLabel: Bool
    /// Show the unit suffix ("pas", "min", "%").
    public var showsUnit: Bool

    public init(showsBackground: Bool = true, showsLabel: Bool = true, showsUnit: Bool = false) {
        self.showsBackground = showsBackground
        self.showsLabel = showsLabel
        self.showsUnit = showsUnit
    }

    public static let `default` = ComplicationOptions()
}

/// A fully-specified complication: what to show, how to draw it, how to tint it.
public struct ComplicationConfiguration: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var metric: MetricKind
    /// Optional companion metric, only rendered by families with room for it
    /// (`.accessoryRectangular`, and the corner's curved text).
    public var secondaryMetric: MetricKind?
    public var style: DisplayStyle
    public var tint: TintStyle
    public var options: ComplicationOptions
    /// Overrides `MetricDescriptor.defaultGoal` when the metric is goal-scaled.
    public var goalOverride: Double?

    public init(id: UUID = UUID(),
                metric: MetricKind = .steps,
                secondaryMetric: MetricKind? = nil,
                style: DisplayStyle = .gaugeWithValue,
                tint: TintStyle = .faceAccent,
                options: ComplicationOptions = .default,
                goalOverride: Double? = nil) {
        self.id = id
        self.metric = metric
        self.secondaryMetric = secondaryMetric
        self.style = style
        self.tint = tint
        self.options = options
        self.goalOverride = goalOverride
    }

    /// The style actually used at render time, after degrading impossible combinations.
    public var effectiveStyle: DisplayStyle { style.resolved(for: metric) }

    public var goal: Double? { goalOverride ?? metric.descriptor.defaultGoal }

    public static let `default` = ComplicationConfiguration()
}
