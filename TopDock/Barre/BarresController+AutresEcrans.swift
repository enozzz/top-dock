import AppKit

// MARK: - Multi-écran par fonction

/// Réglages de portée du module Écrans, chacun « par écran » (défaut) ou « unifié » :
/// - bureaux : chaque barre montre aussi les pastilles des bureaux des autres écrans, après un séparateur,
///   numérotées « écran·bureau » (« 2·1 »), dans l'ordre réel des écrans, tout le temps ou seulement au
///   survol de la barre (`autresEcransAuSurvol`, ou « les autres au survol ») ; elles cèdent avant celles des autres
/// bureaux de l'écran
///   (ordre d'importance). Leur survol montre ce bureau sur son écran (`entrerAutreEcran`) ; un clic y met cet écran
/// sur ce bureau, un clic sur
///   un de leurs logos va sur son bureau puis met la fenêtre devant. Sans objet quand les écrans partagent
///   leurs bureaux ;
/// - icônes seules : la rangée de chaque écran contient les fenêtres de tous les écrans ;
/// - étagère : seulement sur l'écran principal.
extension BarresController {
    /// La rangée avec tout ce qui s'y ajoute, à sa position.
    func rangeeComplete(
        _ rangee: RangeeEcran,
        affiche: UInt64,
        place: PlaceBarre,
        ecran: Ecran
    ) -> ([ContenuPastille], DispositionBarre) {
        let identifiant = ecran.identifiant
        let parametres = parametresMiseEnPage(de: identifiant)
        let lus = rangee.contenus
        // « Pastilles vides » coupé : les pastilles s'en tiennent à leur contenu (sauf à une place posée).
        let base = reglages.pastillesConfort || parametres.placesParties.bureaux != nil ? rangee.disposition
            : parametres.sansConfort(rangee.disposition, logos: lus.map(\.fenetres.count), place: place)
        let cedes = reglages(de: identifiant).placeesCedent ? Self.cederPlacees(lus, disposition: base) : lus
        let gardes = reglages(de: identifiant).focusProtege ? Self.garderFocus(
            cedes,
            disposition: base,
            focus: fenetreFocus
        ) : cedes
        let (contenus, complete) = completer(gardes, disposition: base, place: place, actif: rangee.actif, ecran: ecran)
        return (contenus, positionnee(complete, contenus: contenus, affiche: affiche, place: place, ecran: identifiant))
    }

    /// Pastilles des bureaux des autres écrans, de gauche à droite comme les écrans sont disposés, puis
    /// dans l'ordre des bureaux, avec les mêmes icônes que sur leur écran (fenêtres réduites, icônes placées et
    /// bureau affiché compris). `survol` : aussi celles qui n'apparaissent qu'au survol de la barre, et les icônes
    /// placées qu'il révèle (dans la barre survolée, pas dans celle de leur écran). `espaces` : les bureaux déjà lus,
    /// sinon lus ici.
    func contenusAutresEcrans(
        ecran identifiant: String,
        survol: Bool = false,
        espaces: [BureauxEcran]? = nil
    ) -> [ContenuPastille] {
        let propres = reglages(de: identifiant)
        guard reglages.porteeBureaux == .unifie, propres.contenu != .iconesSeules,
              propres.autresEcransToujours || survol && propres.bureauxMontres != .courant
        else {
            return []
        }
        let espaces = espaces ?? dependances.espaces.lire()
        guard espaces.count > 1 else { return [] }
        let groupeDe = dependances.groupes?.etat.groupeDe ?? [:]
        let ecrans = dependances.ecrans.ecrans
        let cotes = cotesEcrans(identifiant)
        return (cotes.gauche + cotes.droite).flatMap { ecran -> [ContenuPastille] in
            guard let rangEcran = ecrans.firstIndex(where: { $0.identifiant == ecran }),
                  let bureaux = espaces.first(where: { $0.identifiant == ecran })
            else {
                return []
            }
            let autre = ecrans[rangEcran]
            let affiche = bureauCourant(ecran, espaces: espaces) ?? bureaux.actif
            let caches = bureauxCaches(bureaux, affiche: affiche, propres: propres)
            return bureaux.numerotes.enumerated().compactMap { rang, bureau -> ContenuPastille? in
                guard !caches.contains(bureau.id) else { return nil }
                let courant = bureau.id == affiche
                let logos = propres.logosAffiches && (propres.iconesDe == .tousLesBureaux || courant)
                let placees = logos && (gardeesVisibles(courant: courant, ecran: identifiant, bureau: bureau.id)
                    || survol && gardeesAuSurvol(courant: courant))
                var pastille = marquerReduites(contenu(
                    bureau: bureau.id,
                    numero: rang + 1,
                    fenetres: logos ? fenetresAvecReduites(bureau.id) : [],
                    groupeDe: groupeDe,
                    placees: placees ? iconesPlacees(ecran: ecran) { $0 == rang + 1 } : [],
                    propres: propres
                ))
                pastille.ecranAutre = autre.identifiant
                pastille.numeroEcran = rangEcran + 1
                return pastille
            }
        }
    }

    /// Les pastilles de l'écran, puis celles des autres écrans et l'étagère, si elles tiennent ; l'étagère ajustée à
    /// ses apps sous sa place posée.
    func completer(
        _ contenus: [ContenuPastille],
        disposition: DispositionBarre,
        place: PlaceBarre,
        actif: Int?,
        ecran: Ecran
    ) -> ([ContenuPastille], DispositionBarre) {
        let identifiant = ecran.identifiant
        let (avecEcrans, sansEtagere) = avecAutresEcrans(
            contenus,
            disposition: disposition,
            place: place,
            ecran: identifiant
        )
        let (complets, completee) = avecEtagere(
            avecEcrans,
            disposition: sansEtagere,
            place: place,
            ecran: identifiant
        )
        let disposition = ajusterEtagere(completee, contenus: complets, place: place, ecran: identifiant)
        return (avecBadges(complets, affiche: actif.flatMap { complets[safe: $0]?.bureau }), disposition)
    }

    /// Les pastilles de l'écran, puis celles des autres écrans qui tiennent (`ajouterPastilles`). Placées
    /// avant les autres bureaux dans l'ordre d'importance, leur place minimale est réservée d'abord.
    func avecAutresEcrans(
        _ contenus: [ContenuPastille],
        disposition: DispositionBarre,
        place: PlaceBarre,
        ecran identifiant: String
    ) -> ([ContenuPastille], DispositionBarre) {
        let autres = contenusAutresEcrans(ecran: identifiant)
        etatZones.nombreEcrans[identifiant] = autres.count
        guard !autres.isEmpty else { return (contenus, disposition) }
        let parametres = parametresMiseEnPage(de: identifiant)
        let logos = autres.map(\.fenetres.count)
        var base = disposition
        if reglages(de: identifiant).ecransAutresPrioritaires {
            // Leur place posée (trait tiré), sinon leur largeur minimale.
            let posee = parametres.placesParties.ecrans.map { posee in
                let bornes = parametres.bornesPartie(.ecrans, logos: logos)
                return min(max(posee, bornes.lowerBound), bornes.upperBound) + parametres.ecartPastilles
            }
            let reduite = place.reservant(
                posee ?? CGFloat(autres.count) * (parametres.largeurMinPastille + parametres.ecartPastilles)
            )
            if let reservee = parametres.disposer(logos: contenus.map(\.fenetres.count), place: reduite) {
                base = reservee
            }
        }
        let (avec, ajoutees) = parametres.ajouterPastilles(base, logos: logos, place: place)
        guard ajoutees > 0 else { return (contenus, disposition) }
        return (contenus + autres.prefix(ajoutees), avec)
    }

    /// Début d'un survol : les pastilles des autres écrans qui n'apparaissent qu'à ce moment viennent du
    /// côté où ces écrans sont posés, sans déplacer celles de l'écran. Rend combien sont passées devant
    /// elles, `nil` si rien n'est ajouté (la disposition n'est pas encore appliquée).
    func revelerAutresEcrans(identifiant: String) -> Int? {
        guard var barre = barres[identifiant], barre.visible, var disposition = barre.disposition,
              !barre.contenus.contains(where: { $0.ecranAutre != nil })
        else {
            return nil
        }
        let autres = avecBadges(
            contenusAutresEcrans(ecran: identifiant, survol: true),
            affiche: bureauCourant(identifiant)
        )
        let aGauche = Set(cotesEcrans(identifiant).gauche)
        let gauche = autres.filter { $0.ecranAutre.map(aGauche.contains) == true }
        let droite = autres.filter { $0.ecranAutre.map(aGauche.contains) != true }
        let parametres = parametresMiseEnPage(de: identifiant)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        let rang = barre.contenus.firstIndex(where: \.etagere) ?? barre.contenus.count
        // Leur place posée ne vaut que d'un seul côté : des deux côtés, elles forment deux parties.
        let posee = gauche.isEmpty || droite.isEmpty ? parametres.placesParties.ecrans : nil
        let (avecDroite, aDroite) = parametres.insererPastilles(
            disposition,
            logos: droite.map(\.fenetres.count),
            rang: rang,
            limite: zone.upperBound,
            posee: posee
        )
        let (avec, devant) = parametres.insererAGauche(
            avecDroite,
            logos: gauche.map(\.fenetres.count),
            debut: zone.lowerBound,
            posee: posee
        )
        guard aDroite + devant > 0 else { return nil }
        barre.panel.vue.resize.regles.nombreEcrans = autres.count
        disposition = avec
        barre.contenus.insert(contentsOf: droite.prefix(aDroite), at: rang)
        barre.contenus.insert(contentsOf: gauche.suffix(devant), at: 0)
        barre.disposition = disposition
        barre.panel.suiviLogos.decaler(devant)
        barres[identifiant] = barre
        return devant
    }

    /// Fenêtre d'un autre écran (icônes seules unifiées) : cet écran passe sur son bureau. Rend vrai si la
    /// fenêtre y est trouvée.
    func rejoindreAutreEcran(_ fenetre: Fenetre) -> Bool {
        let index = dependances.index.fenetresParBureau
        for bureaux in dependances.espaces.lire() {
            if let bureau = bureaux.numerotes.first(where: { (index[$0.id] ?? []).contains { $0.id == fenetre.id } }) {
                retenir(bureau.id, ecran: bureaux.identifiant)
                dependances.bascule.aller(vers: bureau.id, ecran: bureaux.identifiant)
                return true
            }
        }
        return false
    }

    /// Écran principal (origine des coordonnées d'AppKit) : celui de l'étagère unifiée.
    var ecranPrincipal: String? {
        dependances.ecrans.ecrans.first { $0.cadre.origin == .zero }?.identifiant
    }

    /// Clic sur une pastille d'un autre écran : cet écran passe sur ce bureau.
    func cliquerAutreEcran(_ contenu: ContenuPastille) {
        guard let ecran = contenu.ecranAutre, !refuserPendantOperation() else { return }
        finirVisiteAutreEcran(resteSur: ecran)
        retenir(contenu.bureau, ecran: ecran)
        dependances.bascule.aller(vers: contenu.bureau, ecran: ecran)
    }

    /// Le clic droit sur la pastille d'un bureau d'un autre écran (son fond, ou le logo de `fenetre`) prend le menu
    /// qu'elle a sur son écran : ses actions passent par la barre de son écran (cet écran, le rang de la pastille :
    /// bureaux créés, fermés ou rangés là-bas), son contenu reste celui de cette pastille-ci, tel qu'on le voit
    /// (fenêtres réunies, icônes placées : chaque barre a ses réglages ; « Fermer la fenêtre » vise la fenêtre sous
    /// la souris). `nil` pour une pastille de cet écran, ou si la barre de son écran n'est pas là (cachée, plein
    /// écran : contenus d'avant) ou n'y montre pas ce bureau ou ce logo.
    func surSonEcran(_ contenu: ContenuPastille, fenetre id: CGWindowID?) -> PastilleDuMenu? {
        guard let ecran = contenu.ecranAutre, let barre = barres[ecran], barre.visible, barre.disposition != nil,
              let index = barre.contenus.firstIndex(where: { !$0.horsRangee && $0.bureau == contenu.bureau })
        else {
            return nil
        }
        if let id {
            let surSaBarre = barre.contenus[index]
            guard surSaBarre.fenetres.contains(where: { $0.id == id })
                || surSaBarre.reunies.values.contains(where: { $0.contains { $0.id == id } })
                // Une icône placée que seul le survol montre : cachée là-bas, elle y a quand même son lieu.
                || contenu.placees[id] != nil
            else {
                return nil
            }
        }
        noter(.menu, "menu \(id.map { "du logo \($0)" } ?? "du fond") comme sur \(ecran), pastille \(index)")
        var telQuOnLeVoit = contenu
        telQuOnLeVoit.ecranAutre = nil
        return PastilleDuMenu(ecran: ecran, index: index, contenu: telQuOnLeVoit)
    }

    /// Menu du clic droit sur une pastille d'un autre écran que la barre de son écran ne montre pas (ou un de ses
    /// logos absent de cette barre ; barre cachée) : y aller, ou mettre la fenêtre devant.
    func menuAutreEcran(_ contenu: ContenuPastille, fenetre id: CGWindowID?) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: String(
            localized: "Écran \(contenu.numeroEcran) · Bureau \(contenu.numero)",
            comment: "Menu section: display number, then desktop number"
        )))
        menus.ajouter(menu, String(localized: "Aller au bureau")) { [weak self] in self?.cliquerAutreEcran(contenu) }
        if let fenetre = id.flatMap({ id in contenu.fenetres.first { $0.id == id } }),
           contenu.placees[fenetre.id] == nil
        {
            menus.ajouter(menu, String(localized: "Afficher la fenêtre")) { [weak self] in
                self?.rejoindreEtAfficher(fenetre, bureau: contenu.bureau)
            }
        }
        return menu
    }
}

extension BarresController.Barre {
    /// La pastille `index` est un bureau de l'écran (ni l'étagère, ni un autre écran).
    func dansLaRangee(_ index: Int) -> Bool {
        contenus[safe: index]?.horsRangee == false
    }
}
