import SwiftUI
import WidgetKit

struct RootView: View {

    @State private var snapshot = SharedStore.shared.loadSnapshot()
    @State private var showsOnboarding = !SharedStore.shared.value(forKey: .didCompleteOnboarding,
                                                                   default: false)

    var body: some View {
        TabView {
            DesignerView()
                .tabItem { Label("Complication", systemImage: "square.on.circle") }

            MetricBrowserView(snapshot: $snapshot)
                .tabItem { Label("Données", systemImage: "list.bullet") }

            PermissionsView()
                .tabItem { Label("Accès", systemImage: "lock.shield") }
        }
        .sheet(isPresented: $showsOnboarding) {
            OnboardingView {
                SharedStore.shared.set(true, forKey: .didCompleteOnboarding)
                showsOnboarding = false
            }
            .interactiveDismissDisabled()
        }
        .task { await refresh() }
    }

    private func refresh() async {
        await MetricRegistry.shared.refresh(Set(MetricKind.allCases))
        snapshot = SharedStore.shared.loadSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Every metric with its current value, grouped exactly the way the face-editor
/// picker groups them — so what the user learns here transfers straight to the watch.
struct MetricBrowserView: View {

    @Binding var snapshot: MetricSnapshot
    @State private var isRefreshing = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(MetricCategory.allCases) { category in
                    Section {
                        ForEach(MetricCatalog.kinds(in: category)) { kind in
                            NavigationLink {
                                MetricDetailView(kind: kind, value: snapshot.value(for: kind))
                            } label: {
                                MetricSummaryRow(value: snapshot.value(for: kind))
                            }
                        }
                    } header: {
                        Label(category.title, systemImage: category.symbolName)
                    }
                }
            }
            .navigationTitle("Données")
            .refreshable { await refresh() }
        }
    }

    private func refresh() async {
        await MetricRegistry.shared.refresh(Set(MetricKind.allCases))
        snapshot = SharedStore.shared.loadSnapshot()
    }
}

struct MetricSummaryRow: View {
    let value: MetricValue

    var body: some View {
        HStack {
            Image(systemName: value.kind.descriptor.symbolName)
                .foregroundStyle(ComplicationPalette.color(for: value.kind))
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(value.kind.descriptor.title)
                if value.state != .ok, let reason = MetricFormatter.stateExplanation(value.state) {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text(MetricFormatter.value(value, width: .expanded))
                .font(.system(.body, design: .rounded).weight(.medium))
                .foregroundStyle(value.state == .ok ? .primary : .secondary)
                .monospacedDigit()
        }
    }
}

/// A single metric's detail: the value, its provenance, and its goal if it has one.
struct MetricDetailView: View {

    let kind: MetricKind
    let value: MetricValue

    @State private var goal: Double

    init(kind: MetricKind, value: MetricValue) {
        self.kind = kind
        self.value = value
        _goal = State(initialValue: SharedStore.shared.goalOverride(for: kind)
                      ?? kind.descriptor.defaultGoal
                      ?? 0)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Valeur", value: MetricFormatter.value(value, width: .expanded))
                if let unit = MetricFormatter.unit(value) {
                    LabeledContent("Unité", value: unit)
                }
                if value.state == .ok {
                    LabeledContent("Mesuré", value: value.date.formatted(date: .omitted, time: .shortened))
                } else if let reason = MetricFormatter.stateExplanation(value.state) {
                    LabeledContent("État", value: reason)
                }
            }

            if kind.descriptor.defaultGoal != nil {
                Section {
                    Stepper(value: $goal, in: goalRange, step: goalStep) {
                        LabeledContent("Objectif",
                                       value: MetricFormatter.value(MetricValue(kind: kind, number: goal),
                                                                    width: .expanded))
                    }
                    .onChange(of: goal) { _, newValue in
                        SharedStore.shared.setGoalOverride(newValue, for: kind)
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                } header: {
                    Text("Objectif")
                } footer: {
                    Text("L'objectif détermine le remplissage de la jauge. Il n'affecte pas les anneaux d'Activité.")
                }
            }

            Section {
                LabeledContent("Source", value: sourceDescription)
                LabeledContent("Rafraîchissement", value: refreshDescription)
            } footer: {
                if kind.descriptor.isHardwareDependent {
                    Text("Cette donnée n'existe que sur certains modèles d'Apple Watch.")
                }
            }
        }
        .navigationTitle(kind.descriptor.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var goalRange: ClosedRange<Double> {
        guard let base = kind.descriptor.defaultGoal else { return 0...1 }
        return (base * 0.2)...(base * 3)
    }

    private var goalStep: Double {
        guard let base = kind.descriptor.defaultGoal else { return 1 }
        return max(1, (base * 0.05).rounded())
    }

    private var sourceDescription: String {
        switch kind.descriptor.authorization {
        case .health:     return "HealthKit"
        case .screenTime: return "Temps d'écran (DeviceActivity)"
        case .calendar:   return "Calendrier"
        case .reminders:  return "Rappels"
        case .location:   return kind == .airQuality ? "Open-Meteo" : "WeatherKit"
        case .none:       return "Système"
        }
    }

    private var refreshDescription: String {
        let minutes = Int(kind.descriptor.minimumRefreshInterval / 60)
        return minutes >= 60 ? "toutes les \(minutes / 60) h" : "toutes les \(minutes) min"
    }
}
