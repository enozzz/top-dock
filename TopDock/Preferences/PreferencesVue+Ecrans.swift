import SwiftUI

// MARK: - Écrans, focus entre écrans, Mission Control et visibilité des apps gardées

extension PreferencesVue {
    var sectionMasquage: some View {
        Section {
            Toggle("Masquer automatiquement Top Dock", isOn: $modele.reglages.masquageAutomatique)
        } footer: {
            aide("""
            Top Dock reste caché et apparaît quand la souris s'arrête en haut de l'écran, à sa place, ou quand on \
            y glisse une fenêtre, comme le Dock. Le clic droit sur la barre propose aussi « Activer le masquage ». \
            Avec VoiceOver, Top Dock reste affiché.
            """)
        }
    }

    var sectionBarreMenus: some View {
        Section {
            Toggle("Se cacher avec la barre de menus", isOn: $modele.reglages.suivreBarreMenus)
        } footer: {
            aide("Quand macOS masque la barre de menus, Top Dock se cache avec elle et revient avec elle.")
        }
    }

    var sectionPorteeEcrans: some View {
        Section {
            porteeEcrans("Pastilles des bureaux", \.porteeBureaux)
            if modele.reglages.porteeBureaux == .unifie, modele.reglages.bureauxMontres == .tous {
                Toggle("Seulement au survol de la barre", isOn: $modele.reglages.autresEcransAuSurvol)
                    .padding(.leading, 16)
            }
            porteeEcrans("Icônes seules", \.porteeIconesSeules)
            porteeEcrans("Étagère", \.porteeEtagere)
            if modele.reglages.porteeBureaux == .unifie, modele.reglages.bureauxMontres == .courant {
                Text("Sans effet tant que la barre ne montre que le bureau courant.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            curseur(
                "Opacité des bureaux des autres écrans",
                \.opaciteAutresEcrans,
                Reglages.bornesOpacite,
                pas: 0.05,
                format: .pourcentage
            )
            .disabled(modele.reglages.porteeBureaux != .unifie)
        } header: {
            Text("Ce que montre chaque barre")
        } footer: {
            aide("""
            « De tous les écrans » : chaque barre montre aussi les bureaux des autres écrans (« 2·1 » : écran 2, \
            bureau 1), après un séparateur, tout le temps ou au survol de la barre ; en icônes seules, les \
            fenêtres de tous les écrans ; l'étagère, sur l'écran principal seul. Sans effet quand les écrans \
            partagent leurs bureaux.
            """)
        }
    }

    var sectionFocusEcrans: some View {
        Section {
            curseur(
                "Délai avant le focus",
                \.delaiFocusEcrans,
                Reglages.bornesDelaiFocusEcrans,
                pas: 0.05,
                format: .secondes
            )
            .disabled(!modele.reglages.focusEntreEcrans)
        } footer: {
            aide("""
            Rien ne change tant que la souris reste sur le même écran, ni pendant qu'un bouton est \
            enfoncé ; une fenêtre réduite n'est jamais rouverte. Demande l'Accessibilité.
            """)
        }
    }

    var sectionIconesMissionControl: some View {
        Section {
            curseur(
                "Taille des icônes",
                \.tailleIconesMissionControl,
                Reglages.bornesTailleIconesMissionControl,
                pas: 8,
                format: .points
            )
            .disabled(!modele.reglages.iconesMissionControl || Module.missionControl.indisponible)
        } footer: {
            aide("""
            Sur une petite fenêtre, l'icône est réduite pour ne pas la cacher. Demande l'Accessibilité.
            """)
        }
    }

    /// « Toujours », « Au survol de la barre » ou (sur un bureau) « Au survol de leur pastille ».
    func visibiliteGardees(
        _ titre: LocalizedStringKey,
        _ chemin: WritableKeyPath<Reglages, Reglages.VisibiliteGardees>,
        pastille: Bool
    ) -> some View {
        Picker(titre, selection: Binding(
            get: { modele.reglages[keyPath: chemin] },
            set: { modele.reglages[keyPath: chemin] = $0 }
        )) {
            Text("Toujours").tag(Reglages.VisibiliteGardees.toujours)
            Text("Au survol de la barre").tag(Reglages.VisibiliteGardees.auSurvol)
            if pastille {
                Text("Au survol de leur pastille").tag(Reglages.VisibiliteGardees.auSurvolPastille)
            }
        }
    }

    /// « De son écran » ou « De tous les écrans », pour une fonction.
    func porteeEcrans(
        _ titre: LocalizedStringKey,
        _ chemin: WritableKeyPath<Reglages, Reglages.PorteeEcrans>
    ) -> some View {
        Picker(titre, selection: Binding(
            get: { modele.reglages[keyPath: chemin] },
            set: { modele.reglages[keyPath: chemin] = $0 }
        )) {
            Text("De son écran").tag(Reglages.PorteeEcrans.parEcran)
            Text("De tous les écrans").tag(Reglages.PorteeEcrans.unifie)
        }
    }
}
