import SwiftUI
import WidgetKit

/// The watch app itself is intentionally thin.
///
/// Its job is to hold the background refresh machinery and to answer the one
/// question a user has when they tap a complication: *what is this number, and
/// when was it read?* Configuration lives on the iPhone, where there is room for it.
struct WatchRootView: View {

    @State private var snapshot = SharedStore.shared.loadSnapshot()
    @State private var isRefreshing = false

    private var installed: [MetricKind] {
        let metrics = InstalledMetricsRegistry.shared.metrics
        guard !metrics.isEmpty else { return [] }
        return MetricCategory.allCases
            .flatMap { MetricCatalog.kinds(in: $0) }
            .filter { metrics.contains($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                if installed.isEmpty {
                    emptyState
                } else {
                    Section {
                        ForEach(installed) { kind in
                            MetricRow(value: snapshot.value(for: kind))
                        }
                    } footer: {
                        Text(footerText)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Complicate")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isRefreshing)
                }
            }
        }
        .task { await refresh() }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.on.circle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Aucune complication installée")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("Maintenez votre cadran appuyé, touchez Modifier, puis choisissez Complicate dans un emplacement.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowBackground(Color.clear)
    }

    private var footerText: String {
        guard snapshot.updated > .distantPast else { return "Aucune donnée pour l'instant." }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "Mis à jour \(formatter.localizedString(for: snapshot.updated, relativeTo: .now))"
    }

    private func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }

        let metrics = InstalledMetricsRegistry.shared.metrics
        if !metrics.isEmpty {
            await MetricRegistry.shared.refresh(metrics)
            WidgetCenter.shared.reloadAllTimelines()
        }
        snapshot = SharedStore.shared.loadSnapshot()
    }
}

private struct MetricRow: View {
    let value: MetricValue

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: value.kind.descriptor.symbolName)
                .foregroundStyle(ComplicationPalette.color(for: value.kind))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(value.kind.descriptor.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(MetricFormatter.value(value, width: .standard))
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MetricFormatter.accessibility(value))
    }
}
