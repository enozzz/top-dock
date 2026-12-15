import SwiftUI

// MARK: - Mode sans clic

extension PreferencesVue {
    var sectionSansClic: some View {
        Section {
            Group {
                curseur(
                    "Délai avant de retenir une fenêtre",
                    \.dureeSansClic,
                    Reglages.bornesDureeSansClic,
                    pas: 0.05,
                    format: .secondes
                )
                Toggle("Confirmer en allant vers la fenêtre", isOn: $modele.reglages.sansClicMouvement)
                if modele.reglages.bureauxEnApercus {
                    Toggle(isOn: $modele.reglages.sansClicBureau) {
                        Text("Retenir aussi un bureau")
                        Text(
                            """
                            Une pause sur le fond de son aperçu le retient ; quitter les aperçus y emmène. La \
                            confirmation va vers son écran.
                            """
                        )
                    }
                    if modele.reglages.sansClicBureau {
                        Toggle(isOn: $modele.reglages.sansClicBureauSeul) {
                            Text("Viser seulement les bureaux")
                            Text(
                                """
                                Dans un aperçu de bureau, une pause le retient où qu'elle soit, même sur une \
                                fenêtre ; aucune fenêtre n'y est retenue.
                                """
                            )
                        }
                    }
                }
            }
            .disabled(!modele.reglages.modeSansClic)
        } footer: {
            aide("""
            Une pause sur une miniature retient sa fenêtre (anneau de couleur) ; quitter ensuite les aperçus \
            la met au premier plan, sans clic. Revenir vers la barre n'en fait rien. « Confirmer en allant \
            vers la fenêtre » : seule une sortie en direction de la fenêtre en taille réelle compte.
            """)
        }
        .disabled(!modele.apercusQuelquePart)
    }
}
