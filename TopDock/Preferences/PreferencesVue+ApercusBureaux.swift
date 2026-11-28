import SwiftUI

// MARK: - Bureaux montrés en miniature

extension PreferencesVue {
    /// Quels bureaux entrent dans les aperçus quand ils sont montrés en miniature.
    @ViewBuilder var lignesBureauxMontres: some View {
        if modele.autresBureauxPossibles, reglagesMontres.bureauxCoteACote {
            Toggle(isOn: profil(\.bureauxMemeApp)) {
                Text("Seulement les bureaux de l'app de l'icône")
                Text("Au survol d'une icône, seuls les bureaux où son app a une fenêtre sont montrés.")
            }
        }
        if modele.autresBureauxPossibles, reglagesMontres.bureauxEnMiniature {
            Toggle(isOn: profil(\.bureauxVides)) {
                Text("Montrer aussi les bureaux vides")
                Text(legendeBureauxVides)
            }
        }
    }

    private var legendeBureauxVides: LocalizedStringKey {
        if modele.reglages.cacherBureauxVides, !modele.reglages.bureauCourantPartout {
            return "Leur fond seul. Ils sont cachés de la barre : seul le bureau affiché est concerné."
        }
        return reglagesMontres.ou == .bureau
            ? "Leur fond seul." : "Leur fond seul, à leur place parmi les autres bureaux."
    }
}
