import SwiftUI

// MARK: - Personnaliser un écran

extension PreferencesVue {
    /// Tailles proposées pour un écran : assez peu pour se distinguer d'un coup d'œil.
    private static let taillesIcones: [CGFloat] = [20, 26, 32]

    var sectionPersonnaliserEcran: some View {
        Section {
            Picker("Écran", selection: Binding(
                get: { modele.ecranChoisi?.id ?? "" },
                set: { modele.ecranPersonnalise = $0 }
            )) {
                ForEach(modele.ecransPersonnalisables) { ecran in
                    Text(ecran.branche ? ecran.nom : String(localized: "\(ecran.nom) (débranché)")).tag(ecran.id)
                }
            }
            if let ecran = modele.ecranChoisi {
                reglagesPropres(ecran)
            }
        } header: {
            Text("Personnaliser un écran")
        } footer: {
            aide("""
            Chaque choix laissé sur « Comme les autres écrans » suit la préférence générale. Ces préférences restent \
            gardées quand l'écran est débranché et reviennent à son retour. « Tout remettre » efface aussi ce \
            qui est propre à cet écran dans « Position dans la barre » et « Ordre d'importance ».
            """)
        }
    }

    @ViewBuilder
    private func reglagesPropres(_ ecran: EcranPersonnalisable) -> some View {
        if !modele.barreAffichee(sur: ecran.id) {
            aide("La barre est coupée sur cet écran : ces préférences servent quand elle est rallumée.")
        }
        choixEcran("La barre montre", \.contenu, ecran) {
            Text("Les bureaux et leurs icônes").tag(Reglages.Contenu?.some(.bureauxEtIcones))
            Text("Les bureaux seuls").tag(Reglages.Contenu?.some(.bureauxSeuls))
            Text("Les icônes seules").tag(Reglages.Contenu?.some(.iconesSeules))
        }
        choixEcran("Pastilles montrées", \.bureauxMontres, ecran) {
            Text("Tous les bureaux").tag(Reglages.BureauxMontres?.some(.tous))
            Text("Le bureau courant seul").tag(Reglages.BureauxMontres?.some(.courant))
            Text("Le bureau courant, les autres au survol").tag(Reglages.BureauxMontres?.some(.courantPuisTousAuSurvol))
        }
        choixEcran("Icônes montrées sur", \.iconesDe, ecran) {
            Text("Tous les bureaux").tag(Reglages.IconesDe?.some(.tousLesBureaux))
            Text("Le bureau courant seul").tag(Reglages.IconesDe?.some(.bureauCourant))
        }
        choixEcran("Taille des icônes", \.tailleLogo, ecran) {
            Text("Petites").tag(CGFloat?.some(Self.taillesIcones[0]))
            Text("Moyennes").tag(CGFloat?.some(Self.taillesIcones[1]))
            Text("Grandes").tag(CGFloat?.some(Self.taillesIcones[2]))
        }
        choixEcran("Au survol d'une pastille", \.survol, ecran) {
            Text("Afficher son bureau").tag(Reglages.Survol?.some(.basculeInstantanee))
            Text("Rien (clic seulement)").tag(Reglages.Survol?.some(.clicSeulement))
        }
        .coupeParLeMode(modele.reglages.modePerformance)
        ouiNonEcran("Loupe au survol", \.loupe, ecran)
            .coupeParLeMode(modele.reglages.modePerformance)
        ouiNonEcran("Aperçus", \.apercus, ecran)
            .coupeParLeMode(modele.reglages.modePerformance)
        ouiNonEcran("Une icône par app", \.regrouperParApp, ecran)
        ouiNonEcran("Bouton « + » pour créer un bureau", \.boutonAjout, ecran)
        ouiNonEcran("Se cacher avec la barre de menus", \.suivreBarreMenus, ecran)
        choixEcran("Apps montrées dans l'étagère", \.appsSansFenetre, ecran) {
            Text("Aucune").tag(Reglages.AppsSansFenetre?.some(.non))
            Text("Les apps ouvertes").tag(Reglages.AppsSansFenetre?.some(.ouvertes))
            Text("Les apps ouvertes et les apps gardées").tag(Reglages.AppsSansFenetre?.some(.ouvertesEtGardees))
        }
        if modele.reglages.porteeEtagere == .unifie {
            aide("L'étagère unifiée reste sur l'écran principal : seule la préférence de cet écran compte.")
        }
        choixEcran("Fond flou sous la barre", \.fondFlou, ecran) {
            Text("Toujours").tag(Reglages.FondFlou?.some(.toujours))
            Text("En cas de chevauchement").tag(Reglages.FondFlou?.some(.chevauchement))
            Text("Jamais").tag(Reglages.FondFlou?.some(.jamais))
        }
        boutonsEcran(ecran)
    }

    @ViewBuilder
    private func boutonsEcran(_ ecran: EcranPersonnalisable) -> some View {
        Button("Position, recouvrement, place des parties et marges de cet écran…") {
            modele.ecranPosition = ecran.id
            modele.moduleChoisi = .position
        }
        Button("Ordre d'importance de cet écran…") {
            modele.ecranPosition = ecran.id
            modele.moduleChoisi = .place
        }
        Button("Tout remettre comme les autres écrans") {
            modele.oublierSurcharges(de: ecran)
        }
        .disabled(modele.reglages.surchargesEcrans[ecran.id] == nil)
    }

    /// Choix d'un réglage pour un écran, « Comme les autres écrans » (`nil`) en tête.
    private func choixEcran<Valeur: Hashable>(
        _ titre: LocalizedStringKey,
        _ chemin: WritableKeyPath<SurchargesEcran, Valeur?>,
        _ ecran: EcranPersonnalisable,
        @ViewBuilder options: () -> some View
    ) -> some View {
        Picker(titre, selection: Binding(
            get: { modele.reglages.surchargesEcrans[ecran.id]?[keyPath: chemin] },
            set: { valeur in modele.modifierSurcharges(de: ecran) { $0[keyPath: chemin] = valeur } }
        )) {
            Text("Comme les autres écrans").tag(Valeur?.none)
            Divider()
            options()
        }
    }

    private func ouiNonEcran(
        _ titre: LocalizedStringKey,
        _ chemin: WritableKeyPath<SurchargesEcran, Bool?>,
        _ ecran: EcranPersonnalisable
    ) -> some View {
        choixEcran(titre, chemin, ecran) {
            Text("Activé").tag(Bool?.some(true))
            Text("Coupé").tag(Bool?.some(false))
        }
    }
}
