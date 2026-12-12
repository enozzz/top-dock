import SwiftUI

// MARK: - Position dans la barre

extension PreferencesVue {
    /// Les réglages de la place de la barre, pour tous les écrans ou pour un seul : la même page, sans ce qui ne
    /// concerne que le choix de l'écran.
    var sectionsPosition: some View {
        Group {
            if modele.choixEcranPosition {
                sectionPortee
            }
            sectionPosition
            sectionRecouvrement
            sectionParties
            sectionMarges
        }
    }

    /// Tous les écrans, ou un seul : le même choix sur les pages « Position dans la barre » et « Ordre d'importance ».
    var choixPortee: some View {
        Picker("S'applique à", selection: Binding(
            get: { modele.ecranDePosition?.id },
            set: { modele.ecranPosition = $0 }
        )) {
            Text("Tous les écrans").tag(String?.none)
            Divider()
            ForEach(modele.ecransPersonnalisables) { ecran in
                Text(ecran.branche ? ecran.nom : String(localized: "\(ecran.nom) (débranché)"))
                    .tag(String?.some(ecran.id))
            }
        }
    }

    private var sectionPortee: some View {
        Section {
            choixPortee
            if modele.ecranDePosition != nil {
                Button("Remettre cette page comme les autres écrans") { modele.oublierPosition() }
                    .disabled(!modele.positionPropre)
            }
        } footer: {
            if modele.ecranDePosition != nil {
                aide("""
                Allumez « Propre à cet écran » dans une section pour la choisir ici. Sans cet interrupteur, la \
                section suit ce qui vaut pour tous les écrans.
                """)
            }
        }
    }

    /// Interrupteur d'un bloc quand la page règle un écran, et le contenu, grisé tant que le bloc suit le général.
    @ViewBuilder
    func blocEcran<Valeur>(
        _ nom: LocalizedStringKey,
        _ general: WritableKeyPath<Reglages, Valeur>,
        _ propre: WritableKeyPath<SurchargesEcran, Valeur?>,
        @ViewBuilder contenu: () -> some View
    ) -> some View {
        if modele.ecranDePosition == nil {
            contenu()
        } else {
            let interrupteur = modele.blocPropre(general, propre)
            Toggle("Propre à cet écran", isOn: interrupteur)
                .accessibilityLabel(Text(nom))
            contenu().disabled(!interrupteur.wrappedValue)
        }
    }

    // MARK: Position

    private var sectionPosition: some View {
        let position = modele.bloc(\.zones.position, \.position)
        return Section {
            blocEcran("Position propre à cet écran", \.zones.position, \.position) {
                SchemaPosition(position: position.wrappedValue, largeurEcran: modele.largeurPosition)
                if position.wrappedValue.cible != .automatique {
                    aide("Le trait orange marque le point de l'écran choisi.")
                }
                Picker("Se placer sur", selection: Binding(
                    get: { position.wrappedValue.cible },
                    set: { position.wrappedValue = position.wrappedValue.dirigee(vers: $0) }
                )) {
                    Text("Automatique").tag(PositionBarre.Cible.automatique)
                    Divider()
                    Text("Bord gauche de la place").tag(PositionBarre.Cible.placeGauche)
                    Text("Centre de la place").tag(PositionBarre.Cible.placeCentre)
                    Text("Bord droit de la place").tag(PositionBarre.Cible.placeDroite)
                    Divider()
                    Text("Centre de l'écran").tag(PositionBarre.Cible.centreEcran)
                    Text("Position choisie").tag(PositionBarre.Cible.manuelle)
                }
                if position.wrappedValue.cible == .manuelle {
                    positionChoisie(position)
                }
                if position.wrappedValue.cible != .automatique {
                    pointTopDock(position)
                }
            }
        } header: {
            Text("Position de Top Dock")
        } footer: {
            aide(texteAidePosition(position.wrappedValue.cible))
        }
    }

    private func texteAidePosition(_ cible: PositionBarre.Cible) -> LocalizedStringKey {
        cible == .automatique
            ? """
            Quand Top Dock est plus étroit que sa place : centré sur l'écran. Tirer l'un de ses bords, ou emmener \
            l'une de ses pastilles de côté, le laisse là où vous l'avez lâché, en passant à « Position choisie » \
            s'il le faut ; revenez à « Automatique » pour le recentrer.
            """
            : """
            Le point choisi ne bouge pas : Top Dock grandit autour de lui, sans jamais sortir de sa place, entre \
            les menus et les icônes. Si le point est trop loin, il s'arrête à l'« Espace minimal » des menus et des \
            icônes (section Marges). \
            Avec le bureau courant, Top Dock glisse à chaque changement de bureau, mais pas pendant un survol. \
            Revenez à « Automatique » pour le recentrer.
            """
    }

    @ViewBuilder
    private func pointTopDock(_ position: Binding<PositionBarre>) -> some View {
        Picker("Partie de Top Dock", selection: position.reference) {
            Text("Tout Top Dock").tag(PositionBarre.Reference.tout)
            Text("Les bureaux, sans l'étagère").tag(PositionBarre.Reference.bureaux)
            Text("Le bureau courant seul").tag(PositionBarre.Reference.bureauCourant)
            Text("Les icônes du bureau courant").tag(PositionBarre.Reference.iconesCourantes)
            Text("L'étagère").tag(PositionBarre.Reference.etagere)
        }
        // Cachée au repos, l'étagère ne peut pas servir de repère : tout Top Dock est aligné à sa place.
        if position.wrappedValue.reference == .etagere, modele.reglages.etagereAuSurvol {
            aide("L'étagère n'apparaissant qu'au survol (page Étagère), c'est tout Top Dock qui est aligné.")
        }
        Picker("Point aligné", selection: position.alignement) {
            Text("Gauche").tag(PositionBarre.Alignement.gauche)
            Text("Centre").tag(PositionBarre.Alignement.centre)
            Text("Droite").tag(PositionBarre.Alignement.droite)
        }
        .pickerStyle(.segmented)
        // Toute la barre contre un bord de sa place : les trois points donnent le même résultat.
        .disabled(position.wrappedValue.reference == .tout && position.wrappedValue.cible.bordDeLaPlace)
    }

    @ViewBuilder
    private func positionChoisie(_ position: Binding<PositionBarre>) -> some View {
        let largeur = modele.largeurPosition
        Picker("Compter depuis", selection: Binding(
            get: { position.wrappedValue.depuis },
            set: { position.wrappedValue = position.wrappedValue.recomptee(depuis: $0, largeur: largeur) }
        )) {
            Text("Le bord gauche").tag(PositionBarre.Origine.gauche)
            Text("Le centre").tag(PositionBarre.Origine.centre)
            Text("Le bord droit").tag(PositionBarre.Origine.droite)
        }
        .pickerStyle(.segmented)
        Picker("Mesure", selection: Binding(
            get: { position.wrappedValue.unite },
            set: { position.wrappedValue = position.wrappedValue.recomptee(unite: $0, largeur: largeur) }
        )) {
            Text("Absolue, en points").tag(PositionBarre.Unite.points)
            Text("Relative à la largeur de l'écran").tag(PositionBarre.Unite.pourcentage)
        }
        .pickerStyle(.segmented)
        let points = position.wrappedValue.unite == .points
        // Le curseur s'arrête à cet écran, sans aimant : aucune distance n'est plus naturelle qu'une autre, et un
        // aimant
        // retiendrait le clavier et VoiceOver.
        let plafond = points ? largeur : 1
        let depuisCentre = position.wrappedValue.depuis == .centre
        curseur(
            "Distance",
            position.valeur,
            defaut: nil,
            (depuisCentre ? -plafond / 2 ... plafond / 2 : 0 ... plafond, points ? 10 : 0.01),
            format: points ? .points : .pourcentage
        )
        if depuisCentre {
            aide("Une distance négative place le point à gauche du centre.")
        }
    }

    // MARK: Recouvrement

    /// Ce que la barre peut recouvrir dans la barre de menus ; quand, c'est l'ordre d'importance qui le dit.
    private var sectionRecouvrement: some View {
        let recouvrement = modele.bloc(\.zones.recouvrement, \.recouvrement)
        let defaut = RecouvrementZones()
        return Section {
            blocEcran("Recouvrement propre à cet écran", \.zones.recouvrement, \.recouvrement) {
                Picker("Quand Top Dock croise les menus ou les icônes", selection: recouvrement.chevauchement) {
                    Text("Se décaler pour leur laisser la place").tag(ChevauchementZones.decaler)
                    Text("Rester en place et s'estomper").tag(ChevauchementZones.fondu)
                }
                optionsRecouvrement(recouvrement, defaut: defaut)
            }
        } header: {
            Text("Barre de menus")
        } footer: {
            if recouvrement.wrappedValue.chevauchement == .fondu {
                aide("""
                Top Dock ne bouge plus quand les menus changent. Sans recouvrement, il s'estompe sur eux et sur les \
                icônes, qui restent cliquables ; avec, il passe devant jusqu'à la limite, et les survoler fait \
                apparaître le fondu. Passer la souris sur Top Dock le montre en entier. Demande l'autorisation \
                Accessibilité.
                """)
            } else if recouvrement.wrappedValue.recouvrirMenus || recouvrement.wrappedValue.recouvrirIcones {
                aide("""
                Comptés depuis le bord de l'écran : 160 pt gardent à peu près le logo Apple et le nom de l'app. \
                Top Dock ne recouvre que ce qu'il lui faut, quand la place manque, pour ce qui passe avant dans \
                l'ordre d'importance (page « Ordre d'importance »). Demande l'autorisation Accessibilité.
                """)
            }
        }
    }

    @ViewBuilder
    private func optionsRecouvrement(
        _ recouvrement: Binding<RecouvrementZones>,
        defaut: RecouvrementZones
    ) -> some View {
        Toggle(isOn: recouvrement.recouvrirMenus) {
            Text("Top Dock peut recouvrir les menus (à gauche)")
            Text("Passer la souris sur ce qui reste visible les fait réapparaître en entier.")
        }
        if recouvrement.wrappedValue.recouvrirMenus {
            curseur(
                "Garder visibles depuis le bord gauche",
                recouvrement.limiteMenus,
                defaut: defaut.limiteMenus,
                (ReglagesZones.bornesLimite, 10),
                format: .points
            )
        }
        Toggle(isOn: recouvrement.recouvrirIcones) {
            Text("Top Dock peut recouvrir les icônes de la barre de menus (à droite)")
            Text("Wi-Fi, horloge… Passer la souris sur ce qui reste visible les fait réapparaître en entier.")
        }
        if recouvrement.wrappedValue.recouvrirIcones {
            curseur(
                "Garder visibles depuis le bord droit",
                recouvrement.limiteIcones,
                defaut: defaut.limiteIcones,
                (ReglagesZones.bornesLimite, 10),
                format: .points
            )
        }
    }

    // MARK: Marges

    private var sectionMarges: some View {
        let marges = modele.bloc(\.marges, \.marges)
        return Section {
            blocEcran("Marges propres à cet écran", \.marges, \.marges) {
                curseur(
                    "Espace avec les menus",
                    marges.normale,
                    defaut: Reglages.standard.margeNormale,
                    (Reglages.bornesMargeNormale, 5),
                    format: .points
                )
                curseur(
                    "Espace minimal",
                    marges.reduite,
                    defaut: Reglages.standard.margeReduite,
                    (Reglages.bornesMargeReduite, 5),
                    format: .points
                )
            }
        } header: {
            Text("Marges")
        } footer: {
            aide("""
            « Espace avec les menus » : laissé entre la barre et les menus de l'app ou les icônes de droite. \
            « Espace minimal » : plus petit, utilisé quand la place manque, ou quand une position choisie ou un bord \
            tiré amène Top Dock plus près.
            """)
        }
    }
}
