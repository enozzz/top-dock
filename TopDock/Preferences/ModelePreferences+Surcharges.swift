import Foundation

/// Un écran qu'on peut personnaliser : branché, ou débranché avec des réglages gardés.
struct EcranPersonnalisable: Equatable, Identifiable, Sendable {
    let id: String
    let nom: String
    let branche: Bool
}

// MARK: - Réglages propres à un écran

extension ModelePreferences {
    /// Écrans branchés, puis ceux débranchés qui gardent des réglages (triés, pour un ordre stable).
    var ecransPersonnalisables: [EcranPersonnalisable] {
        let branches = ecrans.map { EcranPersonnalisable(id: $0.id, nom: $0.nom, branche: true) }
        let debranches = reglages.surchargesEcrans
            .filter { id, _ in !ecrans.contains { $0.id == id } }
            .map { id, surcharges in
                EcranPersonnalisable(
                    id: id,
                    nom: surcharges.nom ?? String(localized: "Écran débranché"),
                    branche: false
                )
            }
            .sorted { ($0.nom, $0.id) < ($1.nom, $1.id) }
        return branches + debranches
    }

    /// Écran montré : celui choisi s'il est toujours là, sinon le premier.
    var ecranChoisi: EcranPersonnalisable? {
        let ecrans = ecransPersonnalisables
        return ecrans.first { $0.id == ecranPersonnalise } ?? ecrans.first
    }

    /// Change une surcharge d'un écran. Un écran qui ne change plus rien redevient sans surcharges.
    func modifierSurcharges(de ecran: EcranPersonnalisable, _ changement: (inout SurchargesEcran) -> Void) {
        var surcharges = reglages.surchargesEcrans[ecran.id] ?? SurchargesEcran()
        changement(&surcharges)
        surcharges.nom = ecran.nom
        reglages.surchargesEcrans[ecran.id] = surcharges.vide ? nil : surcharges
    }

    /// « Tout remettre comme les autres écrans ».
    func oublierSurcharges(de ecran: EcranPersonnalisable) {
        reglages.surchargesEcrans[ecran.id] = nil
    }
}
