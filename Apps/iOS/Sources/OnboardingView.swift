import SwiftUI

/// A short walkthrough shown once.
///
/// It asks for nothing up front. Every gate is optional and is requested from
/// the Accès tab when the user actually wants the metric behind it — a
/// permission wall on first launch is the fastest way to get Santé denied for
/// the whole app.
struct OnboardingView: View {

    let onFinish: () -> Void

    private let highlights: [(symbol: String, title: String, detail: String)] = [
        ("figure.walk",
         "Ce que watchOS n'affiche pas",
         "Pas, distance, étages, VFC, phases de sommeil, temps d'écran, stockage : des données que vos appareils mesurent déjà mais qu'aucune complication native n'isole."),
        ("paintpalette",
         "À sa place sur votre cadran",
         "Mêmes proportions, même typographie et même hiérarchie que Météo ou Activité. La teinte suit la couleur d'accent de votre cadran."),
        ("bolt.badge.clock",
         "Économe par construction",
         "Une seule lecture met à jour toutes vos complications, et Complicate reste dans le budget de réveils accordé par watchOS.")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Complicate")
                            .font(.largeTitle.bold())
                        Text("Vos données, sur votre cadran.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 24)

                    ForEach(highlights, id: \.title) { item in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: item.symbol)
                                .font(.title2)
                                .foregroundStyle(.tint)
                                .frame(width: 32)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline)
                                Text(item.detail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Text("Aucune donnée ne quitte vos appareils. Les seules requêtes réseau concernent la qualité de l'air et l'indice UV, et uniquement si vous activez ces indicateurs.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: onFinish) {
                    Text("Commencer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(24)
                .background(.bar)
            }
        }
    }
}
