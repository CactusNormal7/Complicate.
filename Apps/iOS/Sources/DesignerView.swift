import SwiftUI
import WidgetKit

/// The complication designer.
///
/// Its real job is not configuration — the watch-face editor already does that
/// via the AppIntent. It is *preview*: showing the user what every family will
/// look like before they go hunting through the face editor on a 41 mm screen,
/// including the two things they cannot see there, namely how the layout
/// degrades on a small watch and how it survives an accented face.
struct DesignerView: View {

    @State private var configuration = ComplicationConfiguration.default
    @State private var snapshot = SharedStore.shared.loadSnapshot()

    private var value: MetricValue {
        // Real data if we have it, a plausible sample if we do not — a designer
        // full of dashes teaches nothing about the layout.
        let live = snapshot.value(for: configuration.metric)
        return live.state == .ok ? live : .placeholder(configuration.metric)
    }

    private var secondaryValue: MetricValue? {
        configuration.secondaryMetric.map { kind in
            let live = snapshot.value(for: kind)
            return live.state == .ok ? live : .placeholder(kind)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ComplicationPreviewStrip(value: value,
                                             secondaryValue: secondaryValue,
                                             configuration: configuration)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section("Donnée") {
                    Picker("Métrique", selection: $configuration.metric) {
                        ForEach(MetricCategory.allCases) { category in
                            Section(category.title) {
                                ForEach(MetricCatalog.kinds(in: category)) { kind in
                                    Label(kind.descriptor.title, systemImage: kind.descriptor.symbolName)
                                        .tag(kind)
                                }
                            }
                        }
                    }

                    Picker("Donnée secondaire", selection: $configuration.secondaryMetric) {
                        Text("Aucune").tag(MetricKind?.none)
                        ForEach(MetricKind.allCases) { kind in
                            Text(kind.descriptor.title).tag(MetricKind?.some(kind))
                        }
                    }
                }

                Section {
                    Picker("Style", selection: $configuration.style) {
                        ForEach(DisplayStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.menu)

                    Picker("Couleur", selection: $configuration.tint) {
                        ForEach(TintStyle.allCases) { tint in
                            Text(tint.title).tag(tint)
                        }
                    }
                } header: {
                    Text("Style")
                } footer: {
                    styleFooter
                }

                Section("Options") {
                    Toggle("Libellé", isOn: $configuration.options.showsLabel)
                    Toggle("Unité", isOn: $configuration.options.showsUnit)
                    Toggle("Fond", isOn: $configuration.options.showsBackground)
                }

                Section {
                    Text("Sur votre Apple Watch : maintenez le cadran appuyé → Modifier → touchez un emplacement → choisissez Complicate, puis réglez la donnée et le style.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Complication")
            .task { snapshot = SharedStore.shared.loadSnapshot() }
        }
    }

    @ViewBuilder
    private var styleFooter: some View {
        if configuration.style.requiresGauge && !configuration.metric.descriptor.supportsGauge {
            Label("Cette donnée n'a pas de plage définie : la jauge est remplacée par un affichage chiffré.",
                  systemImage: "info.circle")
                .font(.footnote)
        } else if configuration.tint == .metricColor {
            Text("La couleur de la donnée n'apparaît que sur les cadrans affichant les complications en couleur. Ailleurs, watchOS applique la teinte du cadran.")
                .font(.footnote)
        }
    }
}

/// Every family, side by side, on a face-like background.
///
/// Rendered at the real point sizes watchOS uses — 58pt circular on a 45 mm
/// face, 72×160 rectangular — because a preview at the wrong scale is exactly
/// how a complication ends up shipping with an unreadable label.
struct ComplicationPreviewStrip: View {

    let value: MetricValue
    let secondaryValue: MetricValue?
    let configuration: ComplicationConfiguration

    @State private var simulatesAccentedFace = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                preview("Circulaire", width: 58, height: 58) {
                    CircularComplicationView(value: value, configuration: configuration)
                }
                preview("Coin", width: 58, height: 58) {
                    CornerComplicationView(value: value, configuration: configuration)
                }
                preview("X-Large", width: 130, height: 130) {
                    CircularComplicationView(value: value, configuration: configuration)
                }
            }

            preview("Rectangulaire", width: 160, height: 72) {
                RectangularComplicationView(value: value,
                                            secondaryValue: secondaryValue,
                                            configuration: configuration)
            }

            preview("En ligne", width: 180, height: 26) {
                InlineComplicationView(value: value, configuration: configuration)
            }

            Toggle("Simuler un cadran teinté", isOn: $simulatesAccentedFace)
                .font(.footnote)
                .padding(.horizontal)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        // The face's accent colour arrives as the tint of the accented group.
        // Toggling it here is the closest an iPhone preview can get to the
        // `.accented` rendering mode, which only exists on-device.
        .tint(simulatesAccentedFace ? .green : .white)
    }

    private func preview<Content: View>(_ title: String,
                                        width: CGFloat,
                                        height: CGFloat,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 6) {
            content()
                .frame(width: width, height: height)
                .foregroundStyle(.white)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}
