import SwiftUI

// MARK: - Général, bureaux, apparence et place dans la barre

extension PreferencesVue {
    var sectionContenu: some View {
        Section {
            Picker("La barre montre", selection: $modele.reglages.contenu) {
                Text("Les bureaux et leurs icônes").tag(Reglages.Contenu.bureauxEtIcones)
                Text("Les bureaux seuls").tag(Reglages.Contenu.bureauxSeuls)
                Text("Les icônes seules").tag(Reglages.Contenu.iconesSeules)
            }
            .pickerStyle(.radioGroup)
        } header: {
            Text("Contenu de la barre")
        } footer: {
            aide("""
            « Les icônes seules » : une seule rangée, sans pastilles, avec les fenêtres de tous les bureaux \
            de l'écran comme si elles étaient sur un même bureau. Un clic sur une fenêtre d'un autre bureau \
            y va. Ce choix allume ou coupe les pages Bureaux et Icônes.
            """)
        }
    }

    var sectionPastilles: some View {
        Section {
            Picker("Pastilles montrées", selection: $modele.reglages.bureauxMontres) {
                Text("Tous les bureaux").tag(Reglages.BureauxMontres.tous)
                Text("Le bureau courant seul").tag(Reglages.BureauxMontres.courant)
                Text("Le bureau courant, les autres au survol").tag(Reglages.BureauxMontres.courantPuisTousAuSurvol)
            }
            if !modele.reglages.bureauCourantPartout {
                Toggle(isOn: $modele.reglages.cacherBureauxVides) {
                    Text("Cacher les bureaux vides")
                    Text("""
                    Ni pastille ni aperçu pour un bureau sans fenêtre, sauf le bureau affiché. Ils reviennent quand \
                    une fenêtre est glissée sur la barre. Le « + » emmène sur le bureau créé.
                    """)
                }
            }
            curseurLargeurMin
            curseur(
                "Largeur maximale d'une pastille",
                \.largeurMaxPastille,
                Reglages.bornesLargeurMax,
                pas: 10,
                format: .points
            )
            Toggle(isOn: $modele.reglages.boutonAjout) {
                Text("Bouton « + » pour créer un bureau")
                Text("Au survol, juste après les bureaux de l'écran survolé. Sans lui : clic droit sur une pastille.")
            }
        } header: {
            Text("Pastilles")
        } footer: {
            aide("""
            « Les autres au survol » : quand la souris arrive sur la barre, les pastilles des autres bureaux \
            apparaissent de part et d'autre, sans déplacer celle du bureau courant ni ses icônes. « Largeur \
            minimale », tout à gauche : la place du numéro et d'une icône. Quand la place manque, les pastilles se \
            serrent quand même. La place que l'étagère laisse peut les élargir au-delà de leur largeur maximale.
            """)
        }
    }

    /// Largeur minimale d'une pastille : tout à gauche, l'automatique (numéro et une icône), enregistré à 0 pour
    /// suivre la taille des icônes.
    private var curseurLargeurMin: some View {
        var sansMinimum = modele.reglages
        sansMinimum.largeurMinPastille = 0
        let auto = sansMinimum.parametres.largeurBase
        let plafond = max(auto + 1, modele.reglages.largeurMaxPastille)
        return curseur(
            "Largeur minimale d'une pastille",
            Binding(
                get: { min(max(modele.reglages.largeurMinPastille, auto), plafond) },
                set: { modele.reglages.largeurMinPastille = $0 <= auto ? 0 : $0.rounded() }
            ),
            defaut: auto,
            (auto ... plafond, 2),
            format: .points
        )
    }

    var sectionSurvol: some View {
        Section {
            Picker("Au survol d'une pastille", selection: $modele.reglages.survol) {
                Text("Afficher son bureau").tag(Reglages.Survol.basculeInstantanee)
                Text("Rien (clic seulement)").tag(Reglages.Survol.clicSeulement)
            }
            .coupeParLeMode(modele.reglages.modePerformance)
            curseur(
                "Délai avant d'afficher le bureau",
                \.delaiSurvolPastille,
                Reglages.bornesDelaiSurvolPastille,
                pas: 0.05,
                format: .secondes
            )
            .disabled(modele.reglages.survol != .basculeInstantanee)
            .coupeParLeMode(modele.reglages.modePerformance)
            Toggle(isOn: $modele.reglages.extensionAuSurvol) {
                Text("Élargir la barre pour tout montrer")
                Text("""
                Les icônes qui ne tiennent pas apparaissent quand la souris arrive sur la barre. S'il manque encore \
                de la place, faites défiler : un côté du curseur se déploie, l'autre se resserre.
                """)
            }
        } header: {
            Text("Survol")
        } footer: {
            aide("""
            « Afficher son bureau » : survoler une pastille montre son bureau, quitter la barre ramène au \
            bureau de départ, un clic y reste. Le délai ne compte qu'au début d'un survol ; d'une pastille à \
            l'autre, le bureau change aussitôt.
            """)
        }
    }

    var sectionGlisserFenetres: some View {
        Section {
            Toggle(isOn: $modele.reglages.glisserFenetres) {
                Text("Glisser une fenêtre sur une pastille")
                Text("Emporte la fenêtre sur ce bureau ; macOS passe par les bureaux intermédiaires.")
            }
            if let raison = modele.raisonGlissementInactif {
                HStack {
                    Text(raison).font(.footnote).foregroundStyle(.orange)
                    Spacer()
                    Button("Clavier…", action: modele.ouvrirReglagesClavier)
                }
            }
            if modele.bureauxIndisponibles {
                HStack {
                    aide("""
                    Créer ou fermer un bureau depuis la barre est indisponible sur cette version de macOS ; \
                    utilisez Mission Control.
                    """)
                    Spacer()
                    Button("Réessayer") { modele.reessayerBureaux() }
                }
            }
        } header: {
            Text("Ranger")
        }
    }

    var sectionFond: some View {
        Section {
            Picker("Fond flou sous la barre", selection: $modele.reglages.fondFlou) {
                Text("Toujours").tag(Reglages.FondFlou.toujours)
                Text("En cas de chevauchement").tag(Reglages.FondFlou.chevauchement)
                Text("Jamais").tag(Reglages.FondFlou.jamais)
            }
        } header: {
            Text("Fond")
        } footer: {
            aide("""
            Flou de ce qu'il y a sous la barre, sans teinte ajoutée. « En cas de chevauchement » : \
            seulement quand les pastilles passent devant les menus ou les icônes de droite.
            """)
        }
    }

    /// L'opacité de l'étagère a un effet : une étagère montrée sur un écran au moins, ou des icônes placées.
    private var opaciteEtagereUtile: Bool {
        etagereQuelquePart || !(modele.apps?.placees.isEmpty ?? true)
    }

    var sectionTransparence: some View {
        Section {
            curseur(
                "Opacité des icônes du bureau affiché",
                \.opaciteLogoActif,
                Reglages.bornesOpacite,
                pas: 0.05,
                format: .pourcentage
            )
            curseur(
                "Opacité des icônes des autres bureaux",
                \.opaciteLogoAutre,
                Reglages.bornesOpacite,
                pas: 0.05,
                format: .pourcentage
            )
            curseur(
                "Opacité des icônes de l'étagère",
                \.opaciteEtagere,
                Reglages.bornesOpacite,
                pas: 0.05,
                format: .pourcentage
            )
            .disabled(!opaciteEtagereUtile)
        } header: {
            Text("Transparence")
        } footer: {
            if !modele.reglages.contenuElargi.logosAffiches {
                aide("Sans effet : les icônes sont coupées (page Icônes).")
            } else if opaciteEtagereUtile {
                aide("""
                Étagère : aussi les icônes placées sans fenêtre ; une app éteinte un peu plus estompée.
                """)
            } else {
                aide("Étagère : sans effet, ni étagère ni icône placée (page Étagère).")
            }
        }
        .disabled(!modele.reglages.contenuElargi.logosAffiches)
    }

    var sectionEcrans: some View {
        Section("Écrans où afficher la barre") {
            if modele.ecrans.isEmpty {
                Text("Aucun écran branché.").foregroundStyle(.secondary)
            }
            ForEach(modele.ecrans) { ecran in
                Toggle(ecran.nom, isOn: Binding(
                    get: { modele.barreAffichee(sur: ecran.id) },
                    set: { modele.afficherBarre($0, sur: ecran.id) }
                ))
            }
        }
    }
}
