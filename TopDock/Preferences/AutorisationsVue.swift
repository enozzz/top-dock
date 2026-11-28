import SwiftUI

/// Explique chaque autorisation avant de la demander, et montre son état.
///
/// L'état est relu chaque seconde tant que la vue est affichée : la boucle vit dans `.task`, annulée
/// quand la fenêtre se ferme (le coordinateur retire alors la vue de la fenêtre).
struct AutorisationsVue: View {
    let accordee: (Autorisation) -> Bool
    let demander: (Autorisation) -> Void
    let fermer: () -> Void
    /// Vrai si l'Enregistrement de l'écran était déjà accordé au lancement de Top Dock : sinon,
    /// macOS ne l'applique qu'après une relance.
    let ecranAccordeAuLancement: Bool
    let relancer: () -> Void
    @State var afficherAuDemarrage: Bool
    let changerAffichageAuDemarrage: (Bool) -> Void
    /// Les API privées de SkyLight manquent sur ce macOS : dit en tête de la fenêtre.
    var bureauxIllisibles = false
    /// Réglage « Afficher au démarrage » actuel, relu chaque seconde (il a pu changer dans les
    /// Préférences pendant que cette fenêtre était ouverte).
    var lireAffichageAuDemarrage: (() -> Bool)?
    @State private var etat: [Autorisation: Bool] = [:]

    static let messageBureauxIllisibles = String(localized: """
    Cette version de macOS empêche Top Dock de lire les bureaux : les pastilles ne s'affichent pas. \
    Une mise à jour de Top Dock devrait corriger cela.
    """)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Top Dock a besoin de deux autorisations")
                .font(.title2.bold())
            Text("Elles restent sur ce Mac. Top Dock fonctionne aussi sans elles, en mode réduit.")
                .foregroundStyle(.secondary)
            if bureauxIllisibles {
                Text(Self.messageBureauxIllisibles).foregroundStyle(.orange).fixedSize(
                    horizontal: false,
                    vertical: true
                )
            }
            ForEach(Autorisation.allCases, id: \.self) { autorisation in
                ligne(autorisation)
            }
            if etat[.enregistrementEcran] == true, !ecranAccordeAuLancement {
                HStack {
                    Text("Relancez Top Dock pour que l'Enregistrement de l'écran prenne effet.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Relancer Top Dock", action: relancer)
                }
            }
            HStack {
                Toggle("Afficher au démarrage s'il en manque une", isOn: $afficherAuDemarrage)
                    .onChange(of: afficherAuDemarrage) { _, nouveau in changerAffichageAuDemarrage(nouveau) }
                Spacer()
                Button("Terminé", action: fermer).keyboardShortcut(.defaultAction)
            }
        }
        // Échap ferme la fenêtre, comme « Terminé ».
        .onExitCommand(perform: fermer)
        .padding(24)
        .frame(width: 520)
        .task {
            while !Task.isCancelled {
                actualiser()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func ligne(_ autorisation: Autorisation) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Lus d'un bloc par VoiceOver (état, titre, raison) ; le bouton reste à part.
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: etat[autorisation] == true ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(etat[autorisation] == true ? .green : .secondary)
                    .font(.title3)
                    .accessibilityLabel(
                        etat[autorisation] == true
                            ? String(localized: "Accordée", comment: "Permission state: granted")
                            : String(localized: "Non accordée", comment: "Permission state: not granted")
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text(autorisation.titre).font(.headline)
                    Text(autorisation.raison).foregroundStyle(.secondary).fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                }
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if etat[autorisation] != true {
                Button("Autoriser…") { demander(autorisation) }
            }
        }
    }

    private func actualiser() {
        for autorisation in Autorisation.allCases {
            let accordee = accordee(autorisation)
            if etat[autorisation] != accordee {
                etat[autorisation] = accordee
            }
        }
        if let relu = Self.affichageRelu(afficherAuDemarrage, lire: lireAffichageAuDemarrage) {
            afficherAuDemarrage = relu
        }
    }

    /// La nouvelle valeur de l'interrupteur si le réglage a changé ailleurs, sinon `nil`. Pur.
    static func affichageRelu(_ actuel: Bool, lire: (() -> Bool)?) -> Bool? {
        guard let lu = lire?(), lu != actuel else { return nil }
        return lu
    }
}
