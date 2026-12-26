import AppKit

// MARK: - Défilement sur la barre

/// La barre étendue n'a pas la place de tout montrer : défiler dessus déploie un côté du curseur et comprime
/// l'autre (`OndeBarre`). Les changements suivent le défilement sans animation, et la barre revient au repos
/// à la sortie du survol, comme après toute extension.
extension BarresController {
    /// Le défilement n'agit pas pendant le survol d'une autre barre, un geste, un menu ou une sélection. Sans survol,
    /// il agit aussi : la souris peut être sur l'étagère ou une pastille d'un autre écran, qui n'en lancent pas.
    func defilementPermis(_ identifiant: String) -> Bool {
        (survol == nil || survol?.ecran == identifiant) && reglages.extensionAuSurvol && !gesteEnCours
            && !tirageEnCours && !menuOuvert && selection.contenu.fenetres.isEmpty
            && !glissementFenetreEnCours() && !operationExclusive && !survolSousMissionControl
            // Bouton enfoncé sur une pastille ou un logo : ce qu'il a saisi ne bouge pas sous la souris.
            && !geste.decideur.attendRelachement
    }

    /// La souris a quitté une barre défilée sans survol en cours : personne d'autre ne la ramène au repos.
    func ramenerBarreDefilee() {
        guard survol == nil, barreDefilee != nil, !sourisSurBarreOuApercus(), !menuOuvert, !gesteEnCours else {
            return
        }
        barreDefilee = nil
        rafraichir()
    }

    func defiler(identifiant: String, delta: CGFloat) {
        guard defilementPermis(identifiant), var barre = barres[identifiant], barre.visible else { return }
        // L'inertie d'un trackpad continue d'arriver à la vue une fois la souris partie : la barre défilée
        // resterait de travers, en partie hors de sa place, jusqu'au prochain survol.
        guard Self.contient(barre.panel.frame, dependances.ecrans.souris), !molette.ignore(a: horloge()) else { return }
        let devoiles = devoilerElementsCaches(&barre)
        guard let disposition = barre.disposition else { return }
        let parametres = parametresMiseEnPage(de: identifiant)
        let defilee = parametres.defiler(
            disposition,
            logos: barre.contenus.map(\.fenetres.count),
            pivot: dependances.ecrans.souris.x - barre.ecran.cadre.minX,
            delta: delta,
            zone: barre.ecran.zoneBarre(a: disposition.x)
        )
        // Ce qui est entré doit s'afficher, même si rien d'autre ne change : la vue suit `contenus`.
        guard devoiles || defilee != nil else { return }
        let nouvelle = defilee ?? disposition
        // Une molette tenue à la main bouge la souris, qui peut les rouvrir : ils ne restent pas sur une barre qui
        // glisse.
        fermerApercus(sur: identifiant)
        if Date().timeIntervalSince(dernierDefilement) > 0.5 {
            noter(.survol, "défilement sur \(identifiant) : \(delta > 0 ? "gauche" : "droite") déployée")
        }
        dernierDefilement = Date()
        barre.finAnimation?.cancel()
        barre.finAnimation = nil
        barre.glissement = nil
        barre.disposition = nouvelle
        barre.cadre = Self.cadre(nouvelle, ecran: barre.ecran)
        // Sous une souris qui bouge à peine, ce qui vient de glisser ne change pas de bureau.
        barre.ignorerJusqua = Date().addingTimeInterval(0.3)
        barres[identifiant] = barre
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placerFenetre(barre)
        barre.panel.vue.appliquer(
            nouvelle,
            contenus: barre.contenus,
            parametres: parametres,
            decalage: decalageRangee(barre),
            anime: false
        )
        // Loupe ouverte : la place à prévoir de chaque côté de la fenêtre se lit sur les pastilles posées, donc
        // après elles (sinon elle suivait la rangée d'avant, une étape en retard).
        if barre.panel.vue.loupeActive {
            placerFenetre(barre)
        }
        CATransaction.commit()
        if devoiles {
            apresDevoilement(barre)
        }
    }

    /// La barre vient de glisser sous la souris : survol et loupe repartent du mouvement suivant, et les pastilles
    /// qui entrent n'ont pas de teinte.
    func apresDevoilement(_ barre: Barre) {
        barre.panel.vue.oublierSurvol()
        barre.panel.vue.arreterHorlogeMouvements()
        barre.panel.suiviLogos.signaler(nil, pastille: nil)
        barre.panel.vue.arreterLoupe()
        barre.panel.vue.pastilleLoupe = nil
        colorer()
    }

    /// Ce que le survol seul n'a pas pu montrer entre, une fois par survol (`elementsDevoiles`). Rend vrai si quelque
    /// chose est entré.
    func devoilerElementsCaches(_ barre: inout Barre) -> Bool {
        let identifiant = barre.ecran.identifiant
        guard barreDevoilee != identifiant else { return false }
        barreDefilee = identifiant
        actualiserFondus()
        barreDevoilee = identifiant
        // Une fois par survol : des bureaux lus à l'instant, pas ceux gardés depuis son début.
        let espaces = dependances.espaces.lire()
        guard let devoiles = elementsDevoiles(barre, espaces: espaces) else { return false }
        // La place des pastilles des autres écrans ne se retient que si elles y sont toutes.
        let ailleurs = contenusAutresEcrans(ecran: identifiant, survol: true, espaces: espaces)
        barre.panel.vue.resize.regles.nombreEcrans = ailleurs.count
        barre.contenus = devoiles.contenus
        barre.disposition = devoiles.disposition
        if devoiles.disposition.boutonAjout != nil {
            let ecran = Self.ecranDuBouton(devoiles.contenus, disposition: devoiles.disposition, barre: identifiant)
            griserBoutonAjout(barre, ecran: ecran)
        }
        return true
    }

    /// Ce que le survol seul n'a pas pu montrer (bureaux, pastilles des autres écrans, étagère, « + ») : le défilement
    /// peut tout déplacer, ils entrent donc à leur largeur minimale. Si la zone ne les tient pas tous, les derniers
    /// restent dehors. `nil` si rien n'entrerait.
    func elementsDevoiles(
        _ barre: Barre,
        espaces: [BureauxEcran]
    ) -> (contenus: [ContenuPastille], disposition: DispositionBarre)? {
        let identifiant = barre.ecran.identifiant
        let bureauCourant = bureauCourant(identifiant, espaces: espaces)
        guard let disposition = barre.disposition, let origine = survol?.origine ?? bureauCourant
        else {
            return nil
        }
        let anciens = barre.contenus
        var tous = elementsAttendus(barre, origine: origine, espaces: espaces)
        let meme = Self.memePastille
        let parametres = parametresMiseEnPage(de: identifiant)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        let ordre = reglages(de: identifiant).importance
        while tous.count >= anciens.count {
            let rangs = tous.map { neuf in anciens.firstIndex { meme($0, neuf) } }
            let entrees = PastillesEntrantes(
                presentes: rangs,
                logos: tous.map(\.fenetres.count),
                sansNumero: tous.map(\.etagere)
            )
            let avec = rangAjout(tous, barre: identifiant).flatMap { rang in
                parametres.avecPastilles(disposition, entrees, boutonAjout: rang, zone: zone)
            }
            if let nouvelle = avec ?? parametres.avecPastilles(disposition, entrees, boutonAjout: nil, zone: zone) {
                return nouvelle != disposition || tous != anciens ? (tous, nouvelle) : nil
            }
            // Le moins important reste dehors, à égalité le plus loin du bureau courant.
            let priorites = Self.priorites(tous, courant: bureauCourant, ordre: ordre)
            let courant = tous.firstIndex { !$0.horsRangee && $0.bureau == origine } ?? 0
            let distance: (Int) -> Int = { abs($0 - courant) }
            guard let dernier = rangs.indices.filter({ rangs[$0] == nil }).max(by: {
                (priorites[$0], distance($0)) < (priorites[$1], distance($1))
            }) else {
                return nil
            }
            tous.remove(at: dernier)
        }
        return nil
    }

    static func memePastille(_ une: ContenuPastille, _ autre: ContenuPastille) -> Bool {
        une.bureau == autre.bureau && une.ecranAutre == autre.ecranAutre && une.etagere == autre.etagere
    }

    /// Tout ce que la barre peut montrer, dans l'ordre de ses pastilles ; ce qui est déjà là ne change pas.
    private func elementsAttendus(
        _ barre: Barre,
        origine: UInt64,
        espaces: [BureauxEcran]
    ) -> [ContenuPastille] {
        let identifiant = barre.ecran.identifiant
        let anciens = barre.contenus
        var rangee = anciens.filter { !$0.horsRangee }
        if reglages(de: identifiant).bureauxMontres == .courantPuisTousAuSurvol || barre.repliee,
           let bureaux = espaces.pour(identifiant)
        {
            rangee = contenus(bureaux, affiche: origine, tousLesBureaux: true, ecran: identifiant).map { neuf in
                anciens.first { !$0.horsRangee && $0.bureau == neuf.bureau } ?? neuf
            }
        }
        let montres = anciens.filter { $0.ecranAutre != nil }
        let ailleurs = contenusAutresEcrans(ecran: identifiant, survol: true, espaces: espaces)
        let autres = avecBadges(ailleurs, affiche: origine).map { neuf in
            montres.first { $0.ecranAutre == neuf.ecranAutre && $0.bureau == neuf.bureau } ?? neuf
        }
        let reunis = autres + montres.filter { ancien in
            !autres.contains { $0.ecranAutre == ancien.ecranAutre && $0.bureau == ancien.bureau }
        }
        let aGauche = Set(cotesEcrans(identifiant).gauche)
        // Permanentes, elles restent toutes après celles de l'écran (`completer`).
        let toujours = reglages(de: identifiant).autresEcransToujours
        let gauche = toujours ? [] : reunis.filter { $0.ecranAutre.map(aGauche.contains) == true }
        let droite = toujours ? reunis : reunis.filter { $0.ecranAutre.map(aGauche.contains) != true }
        let etagereIci = reglages.porteeEtagere == .parEcran || ecranPrincipal == nil || ecranPrincipal == identifiant
        let etagere = anciens.first(where: \.etagere) ?? (etagereIci ? contenuEtagere(ecran: identifiant) : nil)
        return gauche + rangee + droite + (etagere.map { [$0] } ?? [])
    }

    /// Rang de chaque pastille dans l'ordre d'importance de cet écran, pour se partager la place d'une extension.
    func prioritesExtension(_ contenus: [ContenuPastille], ecran identifiant: String) -> [Int] {
        let courant = bureauCourant(identifiant)
        return Self.priorites(contenus, courant: courant, ordre: reglages(de: identifiant).importance)
    }

    nonisolated static func priorites(
        _ contenus: [ContenuPastille],
        courant: UInt64?,
        ordre: [ElementImportance]
    ) -> [Int] {
        contenus.map { contenu in
            let element: ElementImportance = if contenu.etagere {
                .appsSansFenetre
            } else if contenu.ecranAutre != nil {
                .ecransAutres
            } else if contenu.bureau == courant {
                .iconesBureauCourant
            } else {
                .autresBureaux
            }
            return ordre.firstIndex(of: element) ?? ordre.count
        }
    }
}
