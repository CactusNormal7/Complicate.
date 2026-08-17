import SwiftUI
import DeviceActivity
import FamilyControls
import WidgetKit

/// Permission status per gate, with the metrics each one unlocks.
///
/// Every request is explained in terms of what it turns on, and each gate is
/// independent: a user who wants a step complication but not a Screen Time one
/// should never be asked for Screen Time.
struct PermissionsView: View {

    @State private var states: [MetricAuthorization: ProviderAuthorization] = [:]
    @State private var errorMessage: String?

    private let gates: [MetricAuthorization] = [.health, .screenTime, .calendar, .reminders, .location]

    var body: some View {
        NavigationStack {
            List {
                ForEach(gates, id: \.self) { gate in
                    Section {
                        PermissionRow(gate: gate,
                                      state: states[gate] ?? .notDetermined) {
                            await request(gate)
                        }
                        // Hosting the report view here is what actually refreshes
                        // the Screen Time totals — see `ScreenTimeSyncView`.
                        if gate == .screenTime, states[gate] == .granted {
                            ScreenTimeSyncView()
                        }
                    } header: {
                        Text(gate.title)
                    } footer: {
                        Text(gate.explanation)
                    }
                }

                Section {
                    ForEach(RefreshBudget.Channel.allCases, id: \.self) { channel in
                        LabeledContent(channel.title,
                                       value: "\(RefreshBudget.shared.remaining(channel)) restants aujourd'hui")
                    }
                } header: {
                    Text("Budget de mise à jour")
                } footer: {
                    Text("watchOS limite le nombre de réveils accordés à une app de complication. Complicate regroupe ses lectures pour rester dans ce budget ; ces compteurs montrent ce qu'il en reste.")
                }
            }
            .navigationTitle("Accès")
            .task { await reload() }
            .alert("Autorisation refusée",
                   isPresented: .constant(errorMessage != nil),
                   presenting: errorMessage) { _ in
                Button("OK") { errorMessage = nil }
            } message: { message in
                Text(message)
            }
        }
    }

    private func reload() async {
        states = await MetricRegistry.shared.authorizationSummary()
    }

    private func request(_ gate: MetricAuthorization) async {
        do {
            switch gate {
            case .health:
                try await HealthMetricProvider.shared.requestAuthorization()
            case .screenTime:
                try await ScreenTimeMetricProvider.shared.requestAuthorization()
            case .calendar:
                _ = try await ProductivityMetricProvider.shared.requestCalendarAccess()
            case .reminders:
                _ = try await ProductivityMetricProvider.shared.requestRemindersAccess()
            case .location:
                EnvironmentMetricProvider.shared.requestAuthorization()
            case .none:
                break
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        await reload()
        await MetricRegistry.shared.refresh(Set(MetricCatalog.kinds(requiring: gate)))
        WidgetCenter.shared.reloadAllTimelines()
    }
}

private struct PermissionRow: View {

    let gate: MetricAuthorization
    let state: ProviderAuthorization
    let request: () async -> Void

    @State private var isRequesting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: gate.symbolName)
                    .foregroundStyle(state == .granted ? Color.green : Color.secondary)
                    .frame(width: 26)
                Text(statusText)
                    .foregroundStyle(state == .granted ? .primary : .secondary)
                Spacer()
                if state != .granted && state != .unavailable {
                    Button {
                        Task {
                            isRequesting = true
                            await request()
                            isRequesting = false
                        }
                    } label: {
                        if isRequesting { ProgressView() } else { Text("Autoriser") }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isRequesting)
                }
            }

            // Naming the metrics each gate unlocks is what turns an abstract
            // permission prompt into an informed decision.
            Text(MetricCatalog.kinds(requiring: gate)
                    .map(\.descriptor.title)
                    .joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var statusText: String {
        switch state {
        case .granted:       return "Autorisé"
        case .denied:        return "Refusé — modifiable dans Réglages"
        case .notDetermined: return "Non demandé"
        case .unavailable:   return "Indisponible sur cet appareil"
        }
    }
}

extension MetricAuthorization {
    var title: String {
        switch self {
        case .health:     return "Santé"
        case .screenTime: return "Temps d'écran"
        case .calendar:   return "Calendrier"
        case .reminders:  return "Rappels"
        case .location:   return "Localisation"
        case .none:       return "Système"
        }
    }

    var symbolName: String {
        switch self {
        case .health:     return "heart.text.square"
        case .screenTime: return "hourglass"
        case .calendar:   return "calendar"
        case .reminders:  return "checklist"
        case .location:   return "location"
        case .none:       return "gear"
        }
    }

    var explanation: String {
        switch self {
        case .health:
            return "Lecture seule. Complicate n'écrit jamais dans Santé et n'envoie aucune donnée hors de vos appareils."
        case .screenTime:
            return "Le temps d'écran n'est lisible que par une extension DeviceActivity, qui ne peut pas accéder au réseau. Seuls les totaux du jour sont partagés avec la complication."
        case .calendar:
            return "L'accès complet est nécessaire : l'accès en écriture seule ne permet pas de lire le prochain événement."
        case .reminders:
            return "Compte les rappels non terminés dont l'échéance est aujourd'hui, ainsi que ceux en retard."
        case .location:
            return "Localisation approximative uniquement, utilisée pour la qualité de l'air et l'indice UV de votre secteur."
        case .none:
            return "Aucune autorisation requise."
        }
    }
}

extension RefreshBudget.Channel {
    var title: String {
        switch self {
        case .watchBackgroundRefresh: return "Réveils de la Watch"
        case .complicationTransfer:   return "Transferts iPhone → Watch"
        }
    }
}
