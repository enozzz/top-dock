import AppKit

// MARK: - Apps gardées

/// « App gardée » : une app que Top Dock garde à des lieux, même sans fenêtre. Sans bureau (le défaut),
/// elle va dans l'étagère ; sur un ou plusieurs bureaux, ou dans un groupe, elle y a son icône (« icône
/// placée ») tant qu'elle n'y a pas de fenêtre. Un seul sous-menu « Garder l'app » choisit ses lieux, et
/// trois réglages disent quand elle se montre : toujours, ou seulement au survol de la barre, à part pour
/// le bureau courant, les autres bureaux et l'étagère. Les données restent celles de `DonneesApps`
/// (`gardees` pour sans bureau, `placees` pour les bureaux et les groupes) : rien n'est à migrer.
/// Ce qu'un survol révèle des apps gardées : sur toute la barre, ou dans les pastilles survolées.
struct RevelationGardees: Equatable {
    var ecran: String
    var barre = false
    var bureaux: Set<UInt64> = []
}

extension BarresController {
    /// Les apps gardées sur le bureau `bureau` (le courant ou un autre) se montrent-elles maintenant ?
    func gardeesVisibles(courant: Bool, ecran: String, bureau: UInt64? = nil) -> Bool {
        let visibilite = courant ? reglages.gardeesCourant : reglages.gardeesAutres
        guard let revelees = gardeesRevelees, revelees.ecran == ecran else { return visibilite == .toujours }
        switch visibilite {
        case .toujours: return true
        case .auSurvol: return revelees.barre
        case .auSurvolPastille: return bureau.map(revelees.bureaux.contains) ?? false
        }
    }

    /// Se montrent-elles au survol de la barre ? Un autre écran les a alors aussi dans la barre survolée.
    func gardeesAuSurvol(courant: Bool) -> Bool {
        (courant ? reglages.gardeesCourant : reglages.gardeesAutres) == .auSurvol
    }

    /// Révélation en cours sur cet écran, ou une neuve.
    private func revelation(_ identifiant: String) -> RevelationGardees {
        gardeesRevelees?.ecran == identifiant ? gardeesRevelees ?? RevelationGardees(ecran: identifiant)
            : RevelationGardees(ecran: identifiant)
    }

    /// Apps gardées sans bureau que l'étagère montre : toutes, au survol seulement (réglage), et sans celles
    /// déjà gardées sur un bureau (« sans doublon »). L'étagère cachée au repos les montre chaque fois qu'elle
    /// l'est elle-même (`etagereMontree`), VoiceOver compris.
    var gardeesSansBureauMontrees: [String] {
        guard let apps = dependances.apps,
              reglages.gardeesSansBureau == .toujours || reglages.etagereAuSurvol || gardeesRevelees?.barre == true
        else { return [] }
        guard reglages.gardeesSansDoublon else { return apps.gardees }
        let surUnBureau = Set(apps.placees.compactMap { icone -> String? in
            if case .bureau = icone.lieu {
                return icone.bundle
            }
            return nil
        })
        return apps.gardees.filter { !surUnBureau.contains($0) }
    }

    /// « Seulement au survol de la barre » : l'étagère n'est montrée que révélée par le survol de cette barre
    /// (`revelerGardees`), sauf avec VoiceOver, dont le curseur ne survole pas.
    func etagereMontree(ecran: String?) -> Bool {
        guard reglages.etagereAuSurvol, !voiceOverActif() else { return true }
        guard let revelees = gardeesRevelees, revelees.barre else { return false }
        return ecran.map { $0 == revelees.ecran } ?? true
    }

    /// Au début d'un survol : la barre reçoit les apps gardées « au survol » (logos de ses pastilles
    /// redisposés, étagère ajoutée au bout s'il le faut), et l'étagère cachée au repos. Rend vrai si quelque
    /// chose change ; `etendre` applique la disposition.
    func revelerGardees(identifiant: String) -> Bool {
        let pastilles = [reglages.gardeesCourant, reglages.gardeesAutres].contains(.auSurvol)
        let etagere = reglages.gardeesSansBureau == .auSurvol || reglages.etagereAuSurvol
        guard pastilles || etagere, gardeesRevelees?.barre != true, var barre = barres[identifiant], barre.visible,
              var disposition = barre.disposition, disposition.pastilles.count == barre.contenus.count
        else {
            return false
        }
        var revelees = revelation(identifiant)
        revelees.barre = true
        gardeesRevelees = revelees
        // Comparées sans leurs badges, reposés ensuite sur toute la barre.
        var nouveaux = Self.sansBadges(barre.contenus)
        var change = false
        if pastilles {
            change = revelerPlacees(&nouveaux, disposition: &disposition, ecran: identifiant)
        }
        if etagere {
            change = revelerEtagere(&nouveaux, disposition: &disposition, ecran: barre.ecran) || change
        }
        guard change, disposition.valide(pour: nouveaux.count) else { return false }
        barre.contenus = avecBadges(nouveaux, affiche: survol?.origine ?? bureauCourant(identifiant))
        barre.disposition = disposition
        barres[identifiant] = barre
        return true
    }

    private static func sansBadges(_ contenus: [ContenuPastille]) -> [ContenuPastille] {
        contenus.map { contenu in
            var contenu = contenu
            contenu.badges = [:]
            return contenu
        }
    }

    /// Les pastilles des bureaux que la barre `identifiant` peut montrer, celles des autres écrans comprises, avec ce
    /// que le survol révèle maintenant.
    private func pastillesRevelees(_ identifiant: String, montrees: [ContenuPastille]) -> [ContenuPastille] {
        let espaces = dependances.espaces.lire()
        guard let bureaux = espaces.pour(identifiant) else { return [] }
        return contenus(
            bureaux,
            affiche: survol?.origine ?? bureauCourant(identifiant, espaces: espaces) ?? bureaux.actif,
            tousLesBureaux: montrees.count(where: { !$0.horsRangee }) > 1,
            ecran: identifiant
        ) + contenusAutresEcrans(ecran: identifiant, survol: true, espaces: espaces)
    }

    /// Les pastilles, celles des autres écrans comprises, avec leurs icônes placées « au survol », serrées dans la
    /// largeur qu'elles ont.
    private func revelerPlacees(
        _ nouveaux: inout [ContenuPastille],
        disposition: inout DispositionBarre,
        ecran identifiant: String
    ) -> Bool {
        let revelees = pastillesRevelees(identifiant, montrees: nouveaux)
        let parametres = parametresMiseEnPage(de: identifiant)
        var change = false
        for (rang, ancienne) in nouveaux.enumerated() where !ancienne.etagere {
            guard let neuve = revelees.first(where: { Self.memePastille($0, ancienne) }), neuve != ancienne
            else { continue }
            nouveaux[rang] = neuve
            disposition.pastilles[rang].logos = parametres.disposerLogos(
                neuve.fenetres.count,
                dans: disposition.pastilles[rang]
            )
            change = true
        }
        return change
    }

    /// L'étagère avec les apps gardées sans bureau « au survol », ou cachée au repos : mise à jour, ou ajoutée au
    /// bout (étagère unifiée : sur l'écran principal seul).
    private func revelerEtagere(
        _ nouveaux: inout [ContenuPastille],
        disposition: inout DispositionBarre,
        ecran: Ecran
    ) -> Bool {
        guard reglages.porteeEtagere == .parEcran || ecranPrincipal == nil || ecranPrincipal == ecran.identifiant
        else {
            return false
        }
        let parametres = parametresMiseEnPage(de: ecran.identifiant)
        var change = false
        if let rang = nouveaux.firstIndex(where: \.etagere), let etagere = contenuEtagere(ecran: ecran.identifiant),
           etagere != nouveaux[rang]
        {
            nouveaux[rang] = etagere
            disposition.pastilles[rang].logos = parametres.disposerLogos(
                etagere.fenetres.count,
                dans: disposition.pastilles[rang]
            )
            change = true
        } else if !nouveaux.contains(where: \.etagere), let etagere = contenuEtagere(ecran: ecran.identifiant) {
            guard let avec = ajouterEtagereAuSurvol(etagere, a: disposition, ecran: ecran) else {
                noter(.survol, "étagère sans place au survol de \(ecran.identifiant)")
                return change
            }
            nouveaux.append(etagere)
            disposition = avec
            change = true
        }
        return change
    }

    /// L'étagère au bout de la barre survolée : dans la place du repos, sinon (« Élargir la barre pour tout montrer »)
    /// dans la zone de l'écran, comme les pastilles qu'un survol étend. Cachée au repos, elle n'a pas fait céder les
    /// pastilles : sans cela, elle ne viendrait jamais dans une place trop juste.
    private func ajouterEtagereAuSurvol(
        _ etagere: ContenuPastille,
        a disposition: DispositionBarre,
        ecran: Ecran
    ) -> DispositionBarre? {
        let parametres = parametresMiseEnPage(de: ecran.identifiant)
        let logos = etagere.fenetres.count
        let repos = etatZones.places[ecran.identifiant] ?? dependances.miseEnPage.place(pour: ecran)
        if let avec = parametres.ajouterEtagere(disposition, logos: logos, place: repos) {
            noter(.survol, "étagère révélée au survol de \(ecran.identifiant)")
            return avec
        }
        guard reglages.extensionAuSurvol else { return nil }
        let zone = ecran.zoneBarre(a: disposition.x)
        let largeur = ecran.cadre.width
        let ecranEntier = PlaceBarre(
            largeurEcran: largeur,
            finMenus: zone.lowerBound,
            debutIcones: largeur - zone.upperBound
        )
        let avec = parametres.ajouterEtagere(disposition, logos: logos, place: ecranEntier)
        if avec != nil {
            noter(.survol, "étagère révélée au survol de \(ecran.identifiant), hors de la place du repos")
        }
        return avec
    }

    /// Entrée dans une pastille dont les apps gardées se montrent « au survol de leur pastille » : elles y
    /// entrent après ses logos, sans que ceux-ci bougent sous la souris (`ajouterLogos` : la pastille
    /// s'élargit vers la droite et les suivantes s'écartent).
    func revelerGardeesPastille(identifiant: String, index: Int) {
        guard [reglages.gardeesCourant, reglages.gardeesAutres].contains(.auSurvolPastille),
              !survolSousMissionControl,
              var barre = barres[identifiant], barre.visible, let ancien = barre.contenus[safe: index],
              !ancien.etagere, let disposition = barre.disposition,
              disposition.pastilles.count == barre.contenus.count
        else {
            return
        }
        // Le bureau affiché de son écran, qui n'est pas toujours celui de la barre.
        let courant = bureauCourant(ancien.ecranAutre ?? identifiant)
        let visibilite = ancien.bureau == courant ? reglages.gardeesCourant : reglages.gardeesAutres
        var revelees = revelation(identifiant)
        guard visibilite == .auSurvolPastille, !revelees.bureaux.contains(ancien.bureau) else { return }
        revelees.bureaux.insert(ancien.bureau)
        gardeesRevelees = revelees
        guard let neuf = pastillesRevelees(identifiant, montrees: barre.contenus)
            .first(where: { Self.memePastille($0, ancien) }),
            neuf.fenetres.count > ancien.fenetres.count,
            neuf.fenetres.prefix(ancien.fenetres.count).map(\.id) == ancien.fenetres.map(\.id),
            let elargie = parametresMiseEnPage(de: identifiant).ajouterLogos(
                neuf.fenetres.count - ancien.fenetres.count,
                a: index,
                dans: disposition,
                finZone: barre.ecran.encoche == nil ? .infinity : barre.ecran.zoneBarre(a: disposition.x).upperBound
            )
        else {
            return
        }
        var contenus = Self.sansBadges(barre.contenus)
        contenus[index] = neuf
        barre.contenus = avecBadges(contenus, affiche: bureauCourant(identifiant))
        barre.disposition = elargie
        barres[identifiant] = barre
        appliquerExtension(elargie, identifiant: identifiant)
    }

    /// « Garder leur place même ouvertes » : l'app gardée `bundle` a-t-elle toutes ses fenêtres dans la
    /// portée réglée, vue de l'écran `ecran` (ce bureau : le bureau affiché de cet écran) ?
    func gardeeResteOuverte(_ bundle: String, ecran: String?) -> Bool {
        let portee = reglages.gardeesRestent
        guard portee != .jamais else { return false }
        let espaces = dependances.espaces.lire()
        let permis: Set<UInt64>? = switch portee {
        case .jamais: []
        case .ceBureau: Set(ecran.flatMap { espaces.pour($0) }.map { [$0.actif] } ?? [])
        case .cetEcran: Set(ecran.flatMap { espaces.pour($0) }.map { $0.tous.map(\.id) } ?? [])
        case .bureauxAffiches: Set(espaces.map(\.actif))
        case .partout: nil
        }
        guard let permis else { return true }
        return dependances.index.fenetresParBureau.allSatisfy { bureau, fenetres in
            permis.contains(bureau) || !fenetres.contains { $0.bundle == bundle }
        }
    }

    /// Sous-menu « Garder l'app » : sans bureau (l'étagère), sur chaque bureau de cet écran, dans le groupe
    /// du logo ; une coche par lieu où elle est gardée, et « Ne plus garder » pour tous. `separateur` : un
    /// séparateur avant lui (sans : il rejoint les options qui le précèdent).
    func ajouterAppGardee(_ menu: NSMenu, bundle: String, identifiant: String, groupe: UUID?, separateur: Bool = true) {
        guard let apps = dependances.apps else { return }
        let sousMenu = NSMenu()
        sousMenu.autoenablesItems = false
        let sansBureau = menus.ajouter(sousMenu, String(localized: "Sans bureau (étagère)")) {
            if apps.gardees.contains(bundle) {
                apps.neplusGarder(bundle)
            } else {
                apps.garder(bundle)
            }
        }
        sansBureau.state = apps.gardees.contains(bundle) ? .on : .off
        sansBureau.isEnabled = reglages(de: identifiant).appsSansFenetre == .ouvertesEtGardees
        if !sansBureau.isEnabled {
            sansBureau.toolTip = String(localized: "Demande « Apps ouvertes et apps gardées » (Icônes).")
        }
        var lieux: [IconePlacee.Lieu] = []
        let nombre = dependances.espaces.lire().pour(identifiant)?.numerotes.count ?? 0
        if nombre > 0 {
            sousMenu.addItem(.separator())
            lieux += (1 ... nombre).map { IconePlacee.Lieu.bureau(ecran: identifiant, numero: $0) }
        }
        if let groupe {
            lieux.append(.groupe(groupe))
        }
        for lieu in lieux {
            let icone = IconePlacee(bundle: bundle, lieu: lieu)
            let element = menus.ajouter(sousMenu, titreLieu(lieu)) {
                if apps.placees.contains(icone) {
                    apps.retirer(icone)
                } else {
                    apps.placer(icone)
                }
            }
            element.state = apps.placees.contains(icone) ? .on : .off
        }
        let gardee = apps.gardees.contains(bundle) || apps.placees.contains { $0.bundle == bundle }
        if gardee {
            sousMenu.addItem(.separator())
            menus.ajouter(sousMenu, String(localized: "Ne plus garder")) {
                apps.neplusGarder(bundle)
                apps.placees.filter { $0.bundle == bundle }.forEach(apps.retirer)
            }
        }
        if separateur {
            menu.addItem(.separator())
        }
        let element = NSMenuItem(title: String(localized: "Garder l'app"), action: nil, keyEquivalent: "")
        element.submenu = sousMenu
        menu.addItem(element)
    }

    private func titreLieu(_ lieu: IconePlacee.Lieu) -> String {
        switch lieu {
        case let .bureau(_, numero):
            String(localized: "Sur le bureau \(numero)", comment: "Kept app menu; desktop number")
        case let .groupe(id):
            String(
                localized: "Dans le groupe « \(etatGroupes.groupe(id: id)?.nom ?? "") »",
                comment: "Menu; group name"
            )
        }
    }
}
