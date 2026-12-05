import AppKit

/// Pastille prise pour ranger son bureau (⌘, ou sélectionnée) : elle suit la souris, avec les autres pastilles
/// sélectionnées de
/// l'écran si elle en fait partie (le bloc), et les autres pastilles de l'écran s'écartent ; relâché, le bloc va là
/// où il est (`GestionBureaux.ranger`, un bureau après l'autre), puis les numéros suivent le nouvel ordre.
struct RangementBureauGeste: Equatable {
    let ecran: String
    /// Pastille prise : elle reste sous la souris.
    let bureau: UInt64
    /// Bureaux emmenés, dans leur ordre : la pastille prise seule, ou les pastilles sélectionnées de l'écran.
    let bloc: [UInt64]
    /// Pastilles de l'écran au repos, de gauche à droite (abscisses de la rangée).
    let repos: [RangementPastilles.Place]
    /// Rang du bloc parmi les autres pastilles où rien ne change ; `nil` : ses pastilles ne se suivent pas, et tout
    /// rang les réunit.
    let depart: Int?
    /// Rang visé par le bloc parmi les autres pastilles ; `nil` : hors de la zone, elles restent à leur place.
    var rang: Int?
    /// Abscisse de l'appui (coordonnées du haut) : la pastille se décale d'autant que la souris depuis lui.
    let appui: CGFloat
    /// Relâchée à une nouvelle place : les pastilles y restent jusqu'à la fin du rangement.
    var pose = false
}

/// Côté où « Déplacer le bureau à gauche » et « … à droite » rangent un bureau.
enum CoteRangement {
    case gauche, droite
}

/// « Déplacer le bureau à gauche » et « … à droite » possibles pour une pastille (grisés au bout de la rangée).
struct CotesRangement: Equatable {
    var gauche: Bool
    var droite: Bool
    /// Nombre de pastilles du bloc sélectionné que « Déplacer N bureaux à gauche » et « … à droite » rangent tout
    /// entier ; 0 : la pastille seule.
    var bloc = 0
}

/// Ranger un bureau : ⌘ + glisser sa pastille, par son fond ou par un de ses logos hors de la sélection (comme les
/// icônes de la barre des menus de macOS), « Déplacer le bureau à gauche » et « … à droite » du menu de la pastille
/// et de VoiceOver. Une pastille sélectionnée emmène les autres pastilles sélectionnées de son écran, serrées dans
/// leur ordre, et la sélection reste ; « Déplacer les bureaux à gauche » et « … à droite » rangent ensemble des
/// pastilles sélectionnées qui se suivent. Seulement parmi les bureaux du même écran, et par le pont de SkyLight
/// seulement (`OperationsBureaux.rangementPossible`) : sans lui, ni menu, et le geste est refusé (son d'alerte et
/// bulle). Le bureau affiché reste affiché. Sans touche, le fond d'une pastille sélectionnée se range aussi ; ⌘ +
/// clic sans glisser reste la sélection, glisser sans touche une pastille non sélectionnée déplace la barre.
extension BarresController {
    /// Durée du glissement des pastilles qui s'écartent ou reviennent.
    static let dureeRangement: TimeInterval = 0.12
    /// Plan de la pastille emmenée : au-dessus des autres, et de celle que la loupe met devant.
    static let planRangement = BarreVue.planRangement

    /// Titres des entrées du menu de la pastille et des actions VoiceOver.
    static let texteDeplacerAGauche = String(
        localized: "Déplacer le bureau à gauche",
        comment: "Desktop pill menu and VoiceOver action: move this desktop (Space) one place to the left"
    )
    static let texteDeplacerADroite = String(
        localized: "Déplacer le bureau à droite",
        comment: "Desktop pill menu and VoiceOver action: move this desktop (Space) one place to the right"
    )
    /// « Déplacer N bureaux à gauche » ou « … à droite » : les pastilles sélectionnées de l'écran (au moins deux).
    static func texteDeplacerBureaux(_ nombre: Int, vers cote: CoteRangement) -> String {
        switch cote {
        case .gauche:
            String(
                localized: "Déplacer \(nombre) bureaux à gauche",
                comment: "Selection menu and VoiceOver action: move the N selected desktops (Spaces) one place left"
            )
        case .droite:
            String(
                localized: "Déplacer \(nombre) bureaux à droite",
                comment: "Selection menu and VoiceOver action: move the N selected desktops (Spaces) one place right"
            )
        }
    }

    /// Infobulle de « Déplacer N bureaux … » grisés parce que les pastilles sélectionnées ne se suivent pas ; le
    /// geste qui les réunit seulement s'il est possible (glisser-déposer allumé).
    static func aideBureauxDisperses(geste: Bool) -> String {
        geste
            ? String(
                localized: """
                Les bureaux sélectionnés ne se suivent pas : glissez l'une de leurs pastilles par son numéro pour \
                les réunir.
                """,
                comment: "Tooltip of the grayed « Move N desktops » menu items: the selected desktops are not adjacent"
            )
            : String(
                localized: "Les bureaux sélectionnés ne se suivent pas.",
                comment: "Tooltip of the grayed « Move N desktops » menu items, when drag and drop is turned off"
            )
    }

    /// Bureaux de l'écran dont la barre montre la pastille, dans l'ordre (ni ceux d'un autre écran, ni
    /// l'étagère).
    func pastillesRangeables(_ identifiant: String) -> [UInt64] {
        barres[identifiant]?.contenus.filter { !$0.horsRangee }.map(\.bureau) ?? []
    }

    // MARK: - Geste

    /// La pastille prise pour se ranger est partie de côté : elle suit la souris, au-dessus des autres, avec les autres
    /// pastilles sélectionnées de l'écran si elle en est (elles se serrent contre elle). Ni loupe, ni aperçus, ni
    /// « + » pendant ce temps.
    func commencerRangement(_ prise: PriseGeste, depart: CGPoint, point: CGPoint) {
        guard case let .pastille(identifiant, _, bureau) = prise, let barre = barres[identifiant] else { return }
        let vue = barre.panel.vue
        let repos = pastillesRangeables(identifiant).compactMap { id in
            vue.calques(du: id).map { RangementPastilles.Place(
                bureau: id,
                x: $0.fond.frame.minX,
                largeur: $0.fond.frame.width
            ) }
        }
        // Avant de rien fermer : sans sa pastille, le geste ne fait rien jusqu'au relâchement.
        guard repos.contains(where: { $0.bureau == bureau }), repos.count > 1 else {
            geste.journal.noter("pastille à ranger introuvable : rien ne bouge")
            return
        }
        let bloc = blocSelectionne(bureau, repos: repos.map(\.bureau)) ?? [bureau]
        if selection.contenu.contient(bureau: bureau) {
            // Un seul cadre pour le bloc, posé sur les formes que la loupe montre : il revient avec elles.
            vue.blocRange = bloc
            marquerSelection(identifiant)
        }
        fermerApercus()
        outilsBureaux.apparitionAjout?.cancel()
        outilsBureaux.apparitionAjout = nil
        entreeDifferee?.cancel()
        entreeDifferee = nil
        if barre.loupeOuverte || vue.loupeActive {
            vue.fermerLoupe()
            agrandir(identifiant: identifiant, false)
        }
        vue.pastilleLoupe = nil
        vue.loupe.surToutes = false
        vue.oublierSurvol()
        let rang = RangementPastilles.depart(repos: repos.map(\.bureau), bloc: bloc)
        geste.rangement = RangementBureauGeste(
            ecran: identifiant,
            bureau: bureau,
            bloc: bloc,
            repos: repos,
            depart: rang,
            rang: rang,
            appui: depart.x
        )
        preparerRangement(vue, identifiant: identifiant, bloc: bloc, repos: repos, pris: bureau)
        let texte = bloc.count > 1 ? "bureaux \(bloc.map(String.init).joined(separator: ", "))" : "bureau \(bureau)"
        geste.journal.noter("pastille emmenée pour ranger le \(texte) (rang \(rang.map(String.init) ?? "dispersés"))")
        noter(.geste, "pastille du bureau \(bureau) de \(identifiant) prise pour ranger le \(texte)")
        suivreRangement(point, rassembler: true)
    }

    /// Au départ du geste : aucun trait entre les bureaux de l'écran et ceux d'un autre écran (rendu à la
    /// redisposition), le bloc au-dessus des autres pastilles, et la sélection vidée si la pastille prise n'en fait
    /// pas partie (sinon un seul cadre entoure déjà le bloc, qui se serre, et le suit).
    private func preparerRangement(
        _ vue: BarreVue,
        identifiant: String,
        bloc: [UInt64],
        repos: [RangementPastilles.Place],
        pris: UInt64
    ) {
        vue.rangementEnCours = true
        for place in repos {
            vue.calques(du: place.bureau)?.fond.sublayers?
                .first { $0.name == BarreVue.nomSeparateurEtagere }?.removeFromSuperlayer()
        }
        for membre in bloc {
            vue.calques(du: membre)?.fond.zPosition = Self.planRangement
        }
        if !selection.contenu.contient(bureau: pris) {
            // Un ⌘ + clic précédent a pu choisir des pastilles ou des logos : la pastille emmenée l'emporte.
            vue.blocRange = []
            viderSelection(redisposer: false)
        }
        actualiserFondus()
    }

    /// Les pastilles sélectionnées de l'écran (`repos`, dans leur ordre) quand la pastille du bureau en fait
    /// partie et qu'elles sont au moins deux ; sinon `nil`.
    private func blocSelectionne(_ bureau: UInt64, repos: [UInt64]) -> [UInt64]? {
        guard selection.contenu.contient(bureau: bureau) else { return nil }
        let bloc = repos.filter { selection.contenu.contient(bureau: $0) }
        return bloc.count > 1 && bloc.contains(bureau) ? bloc : nil
    }

    /// La pastille suit la souris de côté, avec son bloc, sans sortir des pastilles de l'écran ; les autres
    /// s'écartent pour lui faire place là où il serait posé, ou reviennent à leur place s'il serait lâché hors de la
    /// zone (sous la barre, sur un autre écran). `rassembler` : au départ, les pastilles du bloc glissent contre la
    /// pastille prise.
    func suivreRangement(_ point: CGPoint, rassembler: Bool = false) {
        guard var etat = geste.rangement, !etat.pose, let barre = barres[etat.ecran], barre.visible,
              let bloc = RangementPastilles.bloc(
                  repos: etat.repos,
                  bloc: etat.bloc,
                  pris: etat.bureau,
                  decalage: point.x - etat.appui
              )
        else {
            return
        }
        let vue = barre.panel.vue
        NSCursor.closedHand.set()
        let rang = dansLaZone(point, barre: barre)
            ? RangementPastilles.rangVise(x: bloc.bord, repos: etat.repos, bloc: etat.bloc, actuel: etat.rang)
            : nil
        // Un bloc se serre en glissant, la pastille prise comprise, avec son cadre de sélection.
        let anime = rassembler && etat.bloc.count > 1 && !animationsReduites
        // Un seul envoi au serveur de rendu pour toutes les pastilles et le cadre de sélection.
        CATransaction.begin()
        defer { CATransaction.commit() }
        for (membre, x) in bloc.places {
            if let fond = vue.calques(du: membre)?.fond {
                Self.glisser(fond, x: x, anime: anime)
            }
        }
        suivreCadres(vue, anime: anime)
        guard rassembler || rang != etat.rang else { return }
        etat.rang = rang
        geste.rangement = etat
        let places = rang.map { RangementPastilles.places(repos: etat.repos, bloc: etat.bloc, rang: $0) }
        for place in etat.repos where !etat.bloc.contains(place.bureau) {
            if let fond = vue.calques(du: place.bureau)?.fond {
                Self.glisser(fond, x: places?[place.bureau] ?? place.x, anime: !animationsReduites)
            }
        }
    }

    /// Le cadre de sélection du bloc suit ses pastilles : même glissement (0,12 s) ou sans animation.
    private func suivreCadres(_ vue: BarreVue, anime: Bool) {
        guard !vue.blocRange.isEmpty else { return }
        glisserCalques(duree: anime ? Self.dureeRangement : nil) { vue.ajusterCadresBureaux() }
    }

    /// Relâchée en `point` : dans la zone de sa barre et à une nouvelle place, son bloc y est rangé ; ailleurs
    /// (sous la barre, sur un autre écran) ou à sa place, rien, et relâchée tout près de l'appui (`depart`), c'est
    /// le ⌘ + clic d'un geste tremblé.
    func poserRangement(en point: CGPoint, depart appui: CGPoint) {
        guard geste.rangement != nil else { return }
        suivreRangement(point)
        guard var etat = geste.rangement else { return }
        NSCursor.arrow.set()
        guard let barre = barres[etat.ecran], barre.visible, dansLaZone(point, barre: barre) else {
            abandonnerRangement("pastille lâchée hors de sa barre")
            return
        }
        defer { suivrePoignee(en: point, ecran: etat.ecran) }
        guard !operationExclusive else {
            abandonnerRangement("pastille lâchée pendant une autre opération")
            return
        }
        guard !relacheePresDeLAppui(etat, en: point, appui: appui) else { return }
        guard let rang = etat.rang, rang != etat.depart else {
            abandonnerRangement("pastille lâchée à sa place")
            return
        }
        guard let tous = dependances.espaces.lire().strictementPour(etat.ecran)?.tous.map(\.id) else {
            abandonnerRangement("bureaux de l'écran illisibles")
            return
        }
        guard let final = RangementPastilles.ordreFinal(
            bloc: etat.bloc,
            visibles: etat.repos.map(\.bureau),
            rangVisible: rang,
            tous: tous
        ) else {
            abandonnerRangement("bureaux ou voisines absents des bureaux lus")
            return
        }
        // Le bloc rejoint sa nouvelle place ; toutes y restent jusqu'à la fin du rangement.
        let places = RangementPastilles.places(repos: etat.repos, bloc: etat.bloc, rang: rang)
        let vue = barre.panel.vue
        CATransaction.begin()
        for membre in etat.bloc {
            if let fond = vue.calques(du: membre)?.fond, let x = places[membre] {
                Self.glisser(fond, x: x, anime: !animationsReduites)
            }
        }
        suivreCadres(vue, anime: !animationsReduites)
        CATransaction.commit()
        etat.pose = true
        geste.rangement = etat
        geste.journal.noter("pastilles posées au rang \(rang) : ordre de l'écran \(final)")
        let arrivee = quitterSurvolPourBureaux(etat.ecran)
        lancerRangement(etat.ecran, bloc: etat.bloc, vers: final, apres: arrivee)
    }

    /// Relâchée tout près de l'appui : c'est le ⌘ + clic d'un geste tremblé, sauf pour une pastille sélectionnée,
    /// emmenée puis ramenée, qui ne change rien (comme un glisser ramené dans le Finder). Vrai si c'est le cas.
    private func relacheePresDeLAppui(_ etat: RangementBureauGeste, en point: CGPoint, appui: CGPoint) -> Bool {
        guard hypot(point.x - appui.x, point.y - appui.y) < DeplacementBarre.aimant else { return false }
        if selection.contenu.contient(bureau: etat.bureau) {
            abandonnerRangement("bloc ramené près de son appui")
        } else {
            abandonnerRangement("pastille relâchée près de son appui : ⌘ + clic")
            cliquerBarre(clicRetenu(appui))
        }
        return true
    }

    /// Échap, relâchement hors de la barre ou à sa place, geste oublié : les pastilles reviennent à leur place.
    func abandonnerRangement(_ raison: String) {
        guard let etat = geste.rangement else { return }
        geste.rangement = nil
        NSCursor.arrow.set()
        revenir(etat)
        geste.journal.noter("\(raison) : rien n'est rangé")
        noter(.geste, "rangement du bureau \(etat.bureau) de \(etat.ecran) abandonné : \(raison)")
        // Peut-être en pleine publication des zones : à la fin de ce tour.
        Task { [weak self] in
            self?.rafraichir()
            self?.retablirLoupe(etat.ecran)
        }
    }

    /// Les pastilles reprennent leur place au repos ; celles du bloc reprennent leur plan une fois revenues.
    private func revenir(_ etat: RangementBureauGeste) {
        guard let vue = barres[etat.ecran]?.panel.vue else { return }
        vue.rangementEnCours = false
        CATransaction.begin()
        for place in etat.repos {
            if let fond = vue.calques(du: place.bureau)?.fond {
                Self.glisser(fond, x: place.x, anime: !animationsReduites)
            }
        }
        suivreCadres(vue, anime: !animationsReduites)
        CATransaction.commit()
        remettrePlan(etat)
    }

    /// Le plan des pastilles du bloc revient à zéro, et leur cadre de sélection se partage de nouveau en séries
    /// d'après l'ordre de la barre, quand leurs glissements sont finis : avant, elles passeraient sous les voisines
    /// qu'elles croisent encore.
    private func remettrePlan(_ etat: RangementBureauGeste) {
        let delai = animationsReduites ? 0 : Self.dureeRangement
        Task { @MainActor [weak self] in
            if delai > 0 {
                try? await Task.sleep(for: .seconds(delai))
            }
            guard let self, let vue = barres[etat.ecran]?.panel.vue else { return }
            // Un nouveau geste sur cet écran garde ses pastilles au-dessus, et son cadre.
            let enCours = geste.rangement.flatMap { $0.ecran == etat.ecran ? Set($0.bloc) : nil } ?? []
            for membre in etat.bloc where !enCours.contains(membre) {
                if let fond = vue.calques(du: membre)?.fond, fond.zPosition == Self.planRangement {
                    fond.zPosition = 0
                }
            }
            if !vue.blocRange.isEmpty, !Set(vue.blocRange).isSubset(of: enCours) {
                vue.blocRange = []
                marquerSelection(etat.ecran)
            }
        }
    }

    /// `point` (coordonnées du haut) est dans la zone où la pastille se pose : sur l'écran de la barre, pas plus
    /// bas que ses pastilles et une petite tolérance (`ChoixCible.toleranceSousBureau`, comme l'envoi d'une
    /// fenêtre).
    private func dansLaZone(_ point: CGPoint, barre: Barre) -> Bool {
        let bas = origineHaut(barre).y + barre.panel.vue.hauteurBarre + ChoixCible.toleranceSousBureau
        return RangementPastilles.dansLaZone(point, ecran: barre.ecran.cadreHaut, bas: bas)
    }

    /// Le fond d'une pastille posé à l'abscisse `x` de la rangée ; `anime` : il y glisse (additif, 0,12 s), en
    /// partant de là où on le voit. Place et glissement partent dans la même transaction : jamais une image à
    /// l'arrivée avant le départ.
    static func glisser(_ fond: CALayer, x: CGFloat, anime: Bool) {
        let avant = fond.frame.minX
        guard avant != x else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fond.frame.origin.x = x
        if anime {
            let glissement = CABasicAnimation(keyPath: "position.x")
            glissement.isAdditive = true
            glissement.fromValue = avant - x
            glissement.toValue = 0
            glissement.duration = dureeRangement
            glissement.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fond.add(glissement, forKey: "rangement.\(UUID().uuidString)")
        }
        CATransaction.commit()
    }

    // MARK: - Opération

    /// Le rangement, gardé jusqu'à sa fin (une opération sur les bureaux à la fois), après l'arrivée sur `arrivee`
    /// (retour au bureau de départ d'un survol). Les pastilles posées restent en place jusque-là ; ensuite, avant
    /// toute bulle, la barre est redisposée d'après l'ordre lu : réussite, les numéros suivent ; échec, elles
    /// reviennent à leur place, ou vont à celle de l'ordre lu si une partie du bloc a été rangée.
    func lancerRangement(_ identifiant: String, bloc: [UInt64], vers final: [UInt64], apres arrivee: UInt64?) {
        let operations = operationsBureaux
        operations.reserver()
        outilsBureaux.afficherSignalement = { [weak self] in self?.montrerBulle($0) }
        let cle = UUID()
        taches[cle] = Task { [weak self] in
            let range = await operations.ranger(bloc: bloc, vers: final, ecran: identifiant, apres: arrivee) { range in
                self?.finirRangement(identifiant, range: range)
            }
            operations.liberer()
            guard let self else { return }
            taches[cle] = nil
            noter(.operation, "bureaux \(bloc) de \(identifiant) \(range ? "rangés : \(final)" : "pas rangés")")
            // Pas lancé (une autre opération l'a devancé) : la pastille posée revient quand même.
            if geste.rangement?.pose == true {
                finirRangement(identifiant, range: false)
            }
        }
    }

    /// Fin du rangement : les pastilles posées reprennent leur plan ; en échec, elles reviennent à leur place si
    /// l'ordre lu est celui d'avant (sinon la redisposition les mène à celle de l'ordre lu, sans retour en arrière
    /// forcé). La barre est redisposée, même pendant une sélection (aussi pour un rangement par le menu, ou arrivé
    /// en retard).
    private func finirRangement(_ identifiant: String, range: Bool) {
        outilsBureaux.bulle.retirer(ecran: identifiant)
        dependances.index.rafraichir()
        if let etat = geste.rangement, etat.pose, etat.ecran == identifiant {
            geste.rangement = nil
            let lus = dependances.espaces.lire().strictementPour(identifiant)?.tous.map(\.id)
            if range || lus.map({ !OrdreBureaux.meme($0, etat.repos.map(\.bureau)) }) == true {
                barres[etat.ecran]?.panel.vue.rangementEnCours = false
                remettrePlan(etat)
            } else {
                revenir(etat)
            }
        }
        rafraichir(force: true, malgreSelection: true)
    }

    /// Ligne de `--diagnostic` pendant le geste : `Rangement (barre) <écran> : bureau <id> du rang <a> vers le rang
    /// <b>[, posé]`, ou pour un bloc `bureaux <id>, <id> du rang <a | dispersés> vers le rang <b>[, posé]` (rang
    /// parmi les autres pastilles ; hors de la zone, celui de départ, ou `aucun`).
    func ligneRangement() -> String? {
        guard let etat = geste.rangement else { return nil }
        let pose = etat.pose ? ", posé" : ""
        let vers = (etat.rang ?? etat.depart).map(String.init) ?? "aucun"
        guard etat.bloc.count > 1 else {
            return "Rangement (barre) \(etat.ecran) : bureau \(etat.bureau) du rang \(etat.depart ?? 0) "
                + "vers le rang \(vers)\(pose)"
        }
        let bureaux = etat.bloc.map(String.init).joined(separator: ", ")
        let depart = etat.depart.map(String.init) ?? "dispersés"
        return "Rangement (barre) \(etat.ecran) : bureaux \(bureaux) du rang \(depart) vers le rang \(vers)\(pose)"
    }
}
