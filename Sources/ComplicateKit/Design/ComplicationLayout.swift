import SwiftUI
import WidgetKit

/// Type and spacing constants for complications.
///
/// These are not invented numbers. They are the values that make our content sit
/// on the same optical grid as Météo / Activité / Calendrier:
///
/// - Circular content lives inside a ~0.72 factor of the slot diameter, which is
///   what keeps a value clear of the gauge ring and of the face's own bezel.
/// - Rectangular complications use a three-line grid: header (caption, accent),
///   value (title2/title3), detail (caption2, dimmed) — with 1pt of vertical
///   spacing, not the SwiftUI default 8.
/// - Corner complications place the curved label *outside* the content, so the
///   content must not add padding of its own or it drifts toward the centre.
public enum ComplicationLayout {

    // MARK: - Circular

    public enum Circular {
        /// Fraction of the slot's diameter that content may occupy inside a gauge.
        public static let contentInsetFactor: CGFloat = 0.72
        /// Fraction available when no gauge ring is drawn.
        public static let bareContentInsetFactor: CGFloat = 0.86
        /// Below this width we are on a small watch (41 mm) and must drop a line.
        public static let compactWidthThreshold: CGFloat = 52
        /// Above this width WidgetKit is rendering us in the X-Large face slot.
        public static let extraLargeWidthThreshold: CGFloat = 120
    }

    // MARK: - Rectangular

    public enum Rectangular {
        public static let lineSpacing: CGFloat = 1
        public static let horizontalPadding: CGFloat = 2
        /// Height reserved for the inline gauge under the value line.
        public static let gaugeHeight: CGFloat = 6
    }

    // MARK: - Corner

    public enum Corner {
        /// Corner content is already inset by the system; adding more pushes the
        /// glyph off the optical arc.
        public static let contentPadding: CGFloat = 0
        public static let symbolScaleFactor: CGFloat = 0.55
    }

    // MARK: - Type ramp
    //
    // Complications ignore Dynamic Type (watchOS renders them at a fixed size),
    // so these are explicit sizes rather than text styles — but they mirror the
    // metrics of the watchOS text styles they are named after.

    public enum Typography {
        /// Big numeric readouts. Rounded design, matching the Activity rings and
        /// the Weather temperature.
        public static func value(for size: ValueSize) -> Font {
            switch size {
            case .extraLarge: return .system(size: 48, weight: .semibold, design: .rounded)
            case .large:      return .system(size: 24, weight: .semibold, design: .rounded)
            case .medium:     return .system(size: 19, weight: .semibold, design: .rounded)
            case .small:      return .system(size: 15, weight: .semibold, design: .rounded)
            }
        }

        /// Short uppercase labels ("PAS", "VFC"). Native complications set these
        /// in the compact caption weight, never bold.
        public static let label = Font.system(size: 11, weight: .medium, design: .rounded)
        public static let compactLabel = Font.system(size: 9, weight: .medium, design: .rounded)

        /// Rectangular header line — the coloured/accented row at the top.
        public static let header = Font.system(size: 13, weight: .semibold)
        /// Rectangular detail line.
        public static let detail = Font.system(size: 12, weight: .regular)
        /// Inline family: the system supplies the font, we only supply the string.
        public static let corner = Font.system(size: 15, weight: .semibold, design: .rounded)
    }

    public enum ValueSize: Sendable { case small, medium, large, extraLarge }

    /// Picks a value size from the geometry WidgetKit actually handed us, rather
    /// than from the family alone — a `.accessoryCircular` slot is a very
    /// different size on a 41 mm face, a 49 mm face and the X-Large face.
    public static func valueSize(forCircularWidth width: CGFloat, hasGauge: Bool) -> ValueSize {
        if width >= Circular.extraLargeWidthThreshold { return .extraLarge }
        if width < Circular.compactWidthThreshold { return hasGauge ? .small : .medium }
        return hasGauge ? .medium : .large
    }
}

// MARK: - Shared view helpers

extension View {
    /// Applies the standard complication content treatment: the value never
    /// wraps, never truncates mid-glyph, and shrinks by at most 25 % before we
    /// consider the string too long for the slot.
    public func complicationValueText() -> some View {
        self.lineLimit(1)
            .minimumScaleFactor(0.75)
            .allowsTightening(true)
    }

}
