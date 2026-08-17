import SwiftUI
import WidgetKit

/// The circular gauge used by `.accessoryCircular` and the X-Large slot.
///
/// Built on SwiftUI's `Gauge` with `.accessoryCircularCapacity`, not on a
/// hand-drawn `Circle().trim(...)`. That matters: the system style already has
/// the correct ring thickness, the correct
/// cap geometry, and the correct behaviour under
/// `.accented` and `.vibrant` rendering — three things that are almost
/// impossible to match by hand and immediately read as "third-party" when wrong.
public struct MetricCircularGauge<Label: View>: View {

    @Environment(\.widgetRenderingMode) private var renderingMode

    let progress: Double
    let kind: MetricKind
    let tint: TintStyle
    let label: () -> Label

    public init(progress: Double,
                kind: MetricKind,
                tint: TintStyle,
                @ViewBuilder label: @escaping () -> Label) {
        self.progress = progress
        self.kind = kind
        self.tint = tint
        self.label = label
    }

    public var body: some View {
        Gauge(value: progress.clampedToUnit) {
            EmptyView()
        } currentValueLabel: {
            label()
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(gradient)
        // Only the ring takes the face accent. Keeping the centre label out of
        // the accented group is what gives the complication the same two-tone
        // hierarchy as the native Activity and Noise complications.
        .widgetAccentable(tint == .faceAccent)
    }

    private var gradient: Gradient {
        ComplicationPalette.gaugeGradient(tint: tint,
                                          kind: kind,
                                          progress: progress,
                                          renderingMode: renderingMode)
    }
}

/// The thin bar used under a value in `.accessoryRectangular`.
public struct MetricLinearGauge: View {

    @Environment(\.widgetRenderingMode) private var renderingMode

    let progress: Double
    let kind: MetricKind
    let tint: TintStyle

    public init(progress: Double, kind: MetricKind, tint: TintStyle) {
        self.progress = progress
        self.kind = kind
        self.tint = tint
    }

    public var body: some View {
        Gauge(value: progress.clampedToUnit) { EmptyView() }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(ComplicationPalette.gaugeGradient(tint: tint,
                                                    kind: kind,
                                                    progress: progress,
                                                    renderingMode: renderingMode))
            .frame(height: ComplicationLayout.Rectangular.gaugeHeight)
            .widgetAccentable(tint == .faceAccent)
    }
}

/// A proportional bar split into labelled segments — sleep stages, or the two
/// battery levels side by side.
///
/// Under `.accented` rendering the system collapses colours, so the segments are
/// separated by real gaps rather than by hue alone. That is the difference
/// between a readable sleep breakdown and a grey smear on most watch faces.
public struct MetricSegmentedBar: View {

    @Environment(\.widgetRenderingMode) private var renderingMode

    let components: [MetricValue.Component]
    let kind: MetricKind
    let tint: TintStyle
    var height: CGFloat = 6

    public init(components: [MetricValue.Component],
                kind: MetricKind,
                tint: TintStyle,
                height: CGFloat = 6) {
        self.components = components
        self.kind = kind
        self.tint = tint
        self.height = height
    }

    private var total: Double {
        max(components.reduce(0) { $0 + $1.value }, .leastNonzeroMagnitude)
    }

    public var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 1.5) {
                ForEach(components) { component in
                    Capsule(style: .continuous)
                        .fill(fill(for: component))
                        .frame(width: max(2, proxy.size.width * (component.value / total) - 1.5))
                }
            }
        }
        .frame(height: height)
        .widgetAccentable(tint == .faceAccent)
        .accessibilityHidden(true)
    }

    private func fill(for component: MetricValue.Component) -> Color {
        switch renderingMode {
        case .fullColor where tint == .metricColor:
            return ComplicationPalette.color(for: kind).opacity(0.35 + 0.65 * component.shade)
        default:
            // Luminance is the only channel that survives; spread the segments
            // across it so they stay distinguishable.
            return Color.primary.opacity(0.3 + 0.7 * component.shade)
        }
    }
}

extension Double {
    var clampedToUnit: Double { Swift.min(Swift.max(self, 0), 1) }
}
