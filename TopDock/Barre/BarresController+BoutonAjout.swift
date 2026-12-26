import AppKit

// MARK: - Bouton « + »

/// Le « + » apparaît pendant un survol, juste à droite des pastilles des bureaux de l'écran survolé : ceux de
/// l'écran de la barre quand la souris est sur l'un d'eux ou sur l'étagère, ceux d'un autre écran quand elle est
/// sur l'un des siens (bureaux unifiés). Il crée un bureau sur cet écran-là. La souris passe d'un écran à
/// l'autre : il quitte l'un pour l'autre, la pastille sous elle ne bougeant pas.
extension BarresController {
    /// Le bouton « + » est proposé pendant un survol (réglage, adaptateur, Accessibilité, et voie pas
    /// constatée indisponible sur cette version de macOS).
    func boutonAjoutPropose(_ identifiant: String) -> Bool {
        reglages(de: identifiant).boutonAjout && operationsBureaux.disponible
    }

    /// Pastille que le « + » de la barre `identifiant` suit dans `contenus` : la dernière des bureaux de l'écran
    /// survolé (`OutilsBureaux.ecranAjout`). `nil` si cet écran ou celui de la barre ne propose pas de « + »
    /// (réglage par écran), si cet écran n'a pas de barre (masqué dans les Préférences, débranché : rien n'y serait
    /// créé), ou s'il n'a aucune pastille ici.
    func rangAjout(_ contenus: [ContenuPastille], barre identifiant: String) -> Int? {
        let ecran = outilsBureaux.ecranAjout
        guard boutonAjoutPropose(identifiant), boutonAjoutPropose(ecran ?? identifiant),
              ecran.map({ barres[$0] != nil }) ?? true
        else {
            return nil
        }
        return contenus.lastIndex { !$0.etagere && $0.ecranAutre == ecran }
    }

    /// Écran où le « + » de la barre `identifiant` crée un bureau, d'après la pastille qu'il suit.
    func ecranDuBouton(_ identifiant: String) -> String {
        guard let barre = barres[identifiant] else { return identifiant }
        return Self.ecranDuBouton(barre.contenus, disposition: barre.disposition, barre: identifiant)
    }

    /// Écran où crée le « + » de `disposition`, aux pastilles `contenus`. Pur.
    static func ecranDuBouton(
        _ contenus: [ContenuPastille],
        disposition: DispositionBarre?,
        barre identifiant: String
    ) -> String {
        disposition?.boutonAjout.flatMap { contenus[safe: $0.apres]?.ecranAutre } ?? identifiant
    }

    /// Branche le bouton « + » d'une barre (à la création de sa fenêtre, après les autres branchements).
    func brancherBoutonAjout(_ vue: BarreVue, identifiant: String) {
        vue.boutonAjout.vue = vue
        vue.boutonAjout.clic = { [weak self] in self?.cliquerAjout(identifiant: identifiant) }
        vue.boutonAjout.gardeeChangee = { [weak self] index in
            self?.garderSurLePlus(identifiant: identifiant, index: index)
        }
        vue.boutonAjout.mouvementSurPastille = { [weak self] index in
            self?.reprendreAjoutDiffere(identifiant: identifiant, index: index)
        }
        vue.plusGardes.vue = vue
        vue.plusGardes.clic = { [weak self] bureau in self?.cliquerPlusGarde(identifiant: identifiant, bureau: bureau) }
        vue.plusGardes.vise = { [weak self] bureau in self?.viserPlusGarde(identifiant: identifiant, bureau: bureau) }
        vue.plusGardes.griser = { [weak self] contenu in
            guard let self else { return false }
            return operationsBureaux.limiteAtteinte(ecran: contenu.ecranAutre ?? identifiant) || operationExclusive
        }
        let zonesChangees = vue.zonesChangees
        vue.zonesChangees = { [weak vue] in
            zonesChangees?()
            vue.map { $0.boutonAjout.placerInfobulle(hauteur: $0.hauteurBarre) }
            vue.map { $0.plusGardes.placerInfobulles(hauteur: $0.hauteurBarre) }
        }
    }

    /// Survol sans rien à étendre : le « + » apparaît après une courte pause, si le survol de cet
    /// écran dure.
    func differerBoutonAjout(identifiant: String) {
        let outils = outilsBureaux
        outils.apparitionAjout?.cancel()
        outils.apparitionAjout = Task { [weak self, delai = outils.delaiAjout, attendre = outils.attendre] in
            do {
                try await attendre(delai)
            } catch {
                return
            }
            self?.montrerBoutonAjout(identifiant: identifiant)
        }
    }

    /// Fin du survol (sortie, clic, barres masquées) : le « + » attendu n'apparaîtra pas.
    func arreterApparitionAjout() {
        guard survol == nil else { return }
        outilsBureaux.ecranAjout = nil
        outilsBureaux.ajoutDiffere = nil
        guard let apparition = outilsBureaux.apparitionAjout else { return }
        apparition.cancel()
        outilsBureaux.apparitionAjout = nil
    }

    /// Ajoute le « + » à la barre survolée, après les bureaux de l'écran survolé (ce qui les suit glisse de sa
    /// place ; la pastille sous la souris ne bouge pas).
    func montrerBoutonAjout(identifiant: String) {
        guard let barre = barres[identifiant], let disposition = barre.disposition,
              plusAvecLeSurvol(identifiant: identifiant, disposition: disposition),
              let rang = rangAjout(barre.contenus, barre: identifiant),
              let etendue = parametresMiseEnPage(de: identifiant).etendre(
                  disposition,
                  logos: barre.contenus.map(\.fenetres.count),
                  // Pastille sous la souris : la place du « + » est prise du côté où `Ancrage` fera glisser la barre.
                  ancre: rangSurvole(barre) ?? 0,
                  largeurEcran: barre.ecran.zoneBarre(a: disposition.x).upperBound,
                  debut: barre.ecran.zoneBarre(a: disposition.x).lowerBound,
                  boutonAjout: rang,
                  logosEntiers: false
              )
        else {
            return
        }
        appliquerExtension(etendue, identifiant: identifiant)
        recollerApercus(identifiant: identifiant)
    }

    /// Le survol révèle des pastilles (bureaux, autres écrans, étagère) sans logos à étendre : elles glissent à leur
    /// place et le « + », s'il est proposé, vient avec, dans le même glissement. Arrivé après la pause, il relançait la
    /// barre qui ralentissait déjà, un à-coup. Sans place pour lui, il attend la pause, comme sans révélation.
    func appliquerRevelation(_ disposition: DispositionBarre, identifiant: String, ancre: Int, bouton: Int?) {
        guard let barre = barres[identifiant] else { return }
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        let avecBouton = bouton.flatMap { rang in
            plusAvecLeSurvol(identifiant: identifiant, disposition: disposition)
                ? parametresMiseEnPage(de: identifiant).etendre(
                    disposition,
                    logos: barre.contenus.map(\.fenetres.count),
                    ancre: ancre,
                    largeurEcran: zone.upperBound,
                    debut: zone.lowerBound,
                    boutonAjout: rang,
                    logosEntiers: false,
                    priorites: prioritesExtension(barre.contenus, ecran: identifiant)
                ) : nil
        }
        appliquerExtension(avecBouton ?? disposition, identifiant: identifiant)
        if avecBouton == nil, bouton != nil {
            differerBoutonAjout(identifiant: identifiant)
        }
    }

    /// Le « + » peut s'ajouter à `disposition`, celle de la barre `identifiant` : survol de cet écran, barre visible,
    /// pas encore de « + ». Pendant un geste, un tirage ou une pastille tenue, la disposition et les cibles restent
    /// figées.
    func plusAvecLeSurvol(identifiant: String, disposition: DispositionBarre) -> Bool {
        survol?.ecran == identifiant && !gesteEnCours && !tirageEnCours && geste.demandeCibles == nil
            && barres[identifiant]?.visible == true && disposition.boutonAjout == nil
    }

    /// Grisé quand l'écran de ses bureaux en a 16 (macOS n'en crée pas davantage) ou pendant une opération.
    func griserBoutonAjout(_ barre: Barre, ecran: String) {
        barre.panel.vue.boutonAjout.grise = operationsBureaux.limiteAtteinte(ecran: ecran) || operationExclusive
    }

    /// La souris arrive sur la pastille `index` de la barre survolée : le « + » suit les bureaux de son écran
    /// (ceux de la barre pour l'étagère). Déjà là, il quitte les autres pour eux ; pas encore là, il vient après
    /// une pause qui repart à chaque pastille : une souris qui longe le haut de l'écran traverse la barre sans le
    /// faire clignoter.
    func suivreAjout(identifiant: String, index: Int) {
        guard survol?.ecran == identifiant, !survolSousMissionControl, let barre = barres[identifiant],
              let contenu = barre.contenus[safe: index]
        else {
            return
        }
        let ecran = contenu.ecranAutre
        outilsBureaux.ajoutDiffere = nil
        if barre.disposition?.boutonAjout == nil {
            outilsBureaux.ecranAjout = ecran
            if rangAjout(barre.contenus, barre: identifiant) != nil {
                differerBoutonAjout(identifiant: identifiant)
            }
            return
        }
        // Pendant un geste ou un tirage, la disposition reste figée : l'écran du « + » aussi, pour rester celui qu'il
        // suit.
        guard outilsBureaux.ecranAjout != ecran, !gesteEnCours, !tirageEnCours, geste.demandeCibles == nil,
              let disposition = barre.disposition
        else {
            return
        }
        guard sourisAuRepos(sur: index, barre: barre) else {
            outilsBureaux.ajoutDiffere = (identifiant, contenu.bureau)
            return
        }
        outilsBureaux.ecranAjout = ecran
        let parametres = parametresMiseEnPage(de: identifiant)
        let rang = rangAjout(barre.contenus, barre: identifiant)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        let nouvelle = rang.map { parametres.deplacerBouton(disposition, apres: $0, ancre: index, zone: zone) }
            ?? parametres.sansBouton(disposition, ancre: index)
        guard let nouvelle, nouvelle != disposition else { return }
        let gardees = nouvelle.placesAjoutGardees.sorted().map(String.init).joined(separator: ", ")
        let suite = gardees.isEmpty ? "" : ", places gardées aux rangs \(gardees)"
        noter(.survol, "« + » de \(identifiant) après les bureaux de \(ecran ?? identifiant)\(suite)")
        appliquerExtension(nouvelle, identifiant: identifiant)
        recollerApercus(identifiant: identifiant)
    }

    /// La souris arrive sur le « + » des bureaux de `bureau`, que celui de la barre a quittés (`PlusGardes`) : il vient
    /// à sa place, qui est déjà la sienne, et rien ne bouge (le « + » qu'il quitte garde la sienne). Rend vrai s'il y
    /// est. Comme pour `rangAjout`, il faut que l'écran de ces bureaux propose encore un « + » et ait une barre.
    @discardableResult
    func viserPlusGarde(identifiant: String, bureau: UInt64) -> Bool {
        // Pendant un geste ou un tirage, la disposition reste figée.
        guard survol?.ecran == identifiant, !gesteEnCours, !tirageEnCours, geste.demandeCibles == nil,
              var barre = barres[identifiant], let disposition = barre.disposition,
              let rang = barre.contenus.firstIndex(where: { $0.bureau == bureau }),
              disposition.placesAjoutGardees.contains(rang)
        else {
            return false
        }
        let ecran = barre.contenus[rang].ecranAutre
        guard boutonAjoutPropose(identifiant), boutonAjoutPropose(ecran ?? identifiant),
              ecran.map({ barres[$0] != nil }) ?? true,
              let nouvelle = parametresMiseEnPage(de: identifiant).deplacerBouton(
                  disposition,
                  apres: rang,
                  ancre: rangSurvole(barre) ?? rang,
                  zone: barre.ecran.zoneBarre(a: disposition.x)
              )
        else {
            return false
        }
        outilsBureaux.ecranAjout = ecran
        outilsBureaux.ajoutDiffere = nil
        noter(.survol, "« + » de \(identifiant) repris après les bureaux de \(ecran ?? identifiant)")
        // Rien ne glisse : posé sans animation, pour qu'aucun glissement ne commence (endroits de resize coupés, bande
        // entière en zone de clic, glissement en cours annulé). Un glissement déjà en cours, lui, continue.
        guard barre.glissement == nil else {
            appliquerExtension(nouvelle, identifiant: identifiant)
            return true
        }
        griserBoutonAjout(barre, ecran: ecran ?? identifiant)
        barre.disposition = nouvelle
        barres[identifiant] = barre
        barre.panel.vue.appliquer(
            nouvelle,
            contenus: barre.contenus,
            parametres: parametresMiseEnPage(de: identifiant),
            decalage: decalageRangee(barre),
            anime: false
        )
        return true
    }

    /// Clic sur le « + » des bureaux de `bureau` (`PlusGardes`) : celui de la barre vient à sa place, puis crée le
    /// bureau sur leur écran.
    func cliquerPlusGarde(identifiant: String, bureau: UInt64) {
        guard viserPlusGarde(identifiant: identifiant, bureau: bureau) else {
            geste.bip()
            return
        }
        cliquerAjout(identifiant: identifiant)
    }

    /// Le « + » a poussé des pastilles : les aperçus ouverts sur cette barre (bureaux côte à côte) suivent la barre
    /// telle qu'elle est maintenant. Sinon leur suivi gardait les anciennes places, et les cases ne revenaient plus
    /// sous leurs pastilles.
    ///
    /// La rangée ne vise ici la souris que dans la bande de la barre, où est le « + » : plus bas, seul un geste de côté
    /// sur la pastille tenue la mène (`SuiviLogos.abscisseSuivie`).
    func recollerApercus(identifiant: String) {
        guard let apercus, let barre = barres[identifiant], apercus.ouverts?.ecran.identifiant == identifiant,
              apercus.rangee != nil
        else {
            return
        }
        noter(.survol, "aperçus de \(identifiant) recalés sur la barre")
        apercus.recoller()
        let souris = dependances.ecrans.souris
        if barre.cadre.contains(souris) {
            apercus.suivreCurseur(souris.x)
        }
    }

    /// La souris bouge sur la pastille `index` de la barre survolée : le « + » qui attendait qu'elle y soit au repos
    /// la suit si c'est fait.
    func reprendreAjoutDiffere(identifiant: String, index: Int) {
        guard let differe = outilsBureaux.ajoutDiffere, differe.identifiant == identifiant,
              barres[identifiant]?.contenus[safe: index]?.bureau == differe.bureau
        else {
            return
        }
        suivreAjout(identifiant: identifiant, index: index)
    }

    /// La souris est-elle, au repos (sans la loupe), sur la pastille `index`, jusqu'au milieu des écarts qui la
    /// bordent ? La loupe étire la rangée autour d'elle : venue du « + » qui la précède, elle survole déjà la
    /// pastille alors qu'au repos elle est encore sur lui. Le « + » parti à ce moment, la pastille d'avant viendrait
    /// fermer sa place jusque sous la souris (et le « + » y reviendrait, la barre avançant d'autant à chaque fois) ;
    /// la pastille ne bouge pas, et une fois la souris sur elle au repos, rien de ce qui ferme la place ne l'atteint.
    func sourisAuRepos(sur index: Int, barre: Barre) -> Bool {
        guard let disposition = barre.disposition, let pastille = disposition.pastilles[safe: index] else {
            return true
        }
        let demiEcart = parametresMiseEnPage(de: barre.ecran.identifiant).ecartPastilles / 2
        let x = dependances.ecrans.souris.x
        let debut = barre.cadre.minX + pastille.x
        return x >= debut - demiEcart && x < debut + pastille.largeur + demiEcart
    }

    /// Clic sur le « + » : un bureau à la fin, sur l'écran des bureaux qu'il suit ; à 16 bureaux, la limite est
    /// expliquée.
    func cliquerAjout(identifiant: String) {
        guard !operationExclusive else {
            geste.bip()
            return
        }
        let ecran = ecranDuBouton(identifiant)
        guard !operationsBureaux.limiteAtteinte(ecran: ecran) else {
            montrerBulle(Signalement(ecran: identifiant, texte: ErreurBureaux.limiteAtteinte.message, reglages: false))
            return
        }
        noter(.clic, "« + » de \(identifiant) : bureau demandé sur \(ecran)")
        // Avant la fin de la visite et du survol ci-dessous : le focus n'est gardé que si rien n'était visité.
        let depart = departOperation(ecran)
        var source: SourceCreation?
        if ecran != identifiant, let barre = barres[identifiant], let bouton = barre.disposition?.boutonAjout {
            // Les messages restent sous cette barre, et l'annonce nomme l'écran du bureau créé.
            source = SourceCreation(
                ecran: identifiant,
                numeroEcran: barre.contenus[safe: bouton.apres]?.numeroEcran ?? 0
            )
            // Le survol de cette barre s'arrête, et l'autre écran revient au bureau d'où la visite était partie.
            finirVisiteAutreEcran()
            quitterSurvolPourBureaux(identifiant)
        }
        creerBureau(identifiant: ecran, depuis: source, depuisLePlus: true, depart: source == nil ? nil : depart)
    }

    /// Rang de la pastille sous la souris dans la barre : celle que suit la vue (l'étagère comprise), sinon celle
    /// que le survol teinte, retrouvée par son bureau.
    func rangSurvole(_ barre: Barre) -> Int? {
        if let survolee = barre.panel.vue.survolee, barre.contenus.indices.contains(survolee) {
            return survolee
        }
        guard let survolee = pastilleSurvolee, survolee.ecran == barre.ecran.identifiant else { return nil }
        return barre.contenus.firstIndex { $0.bureau == survolee.bureau }
    }
}
