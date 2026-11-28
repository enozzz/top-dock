import SwiftUI

// MARK: - Mode performance

extension PreferencesVue {
    @ViewBuilder
    var sectionPerformance: some View {
        Section {
            Text("Changer de bureau au survol : seul le clic y va")
            Text("Loupe, titres et ombres des icônes")
            Text("Aperçus et mode sans clic")
            Text("Animations (restent de brefs fondus)")
            Text("Fond flou permanent (il reste si la barre passe devant les menus ou les icônes)")
            Text("Badges, repère de la fenêtre qui a le focus, focus entre écrans")
        } header: {
            Text("Ce qu'il coupe")
        }
        Section {
            Text("Fenêtres de tous les bureaux : lues toutes les 9 s au lieu de 3 s")
            Text("Bureaux, place dans la barre et barre de menus masquée : vérifiés trois fois moins souvent")
        } header: {
            Text("Ce qu'il ralentit")
        } footer: {
            aide("""
            Sans changement d'app, une fenêtre ouverte ou fermée peut mettre jusqu'à 9 s à s'afficher dans la \
            barre, et un nouveau bureau jusqu'à 6 s.
            """)
        }
        Section {
            Text("Pastilles, icônes, clics, menus")
            Text("Élargissement de la barre au survol")
            Text("Groupes, étagère, glisser-déposer des icônes et des fenêtres")
        } header: {
            Text("Ce qu'il garde")
        }
    }
}

extension View {
    /// Option coupée par le mode performance : inactive et estompée comme un module coupé dans la barre
    /// latérale (un interrupteur ou un curseur inactif de `Form` se distingue à peine sinon).
    func coupeParLeMode(_ coupe: Bool) -> some View {
        disabled(coupe).opacity(coupe ? 0.5 : 1)
    }
}
