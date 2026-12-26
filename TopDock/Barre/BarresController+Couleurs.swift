import AppKit

// MARK: - Couleurs

/// Couleurs des barres, bureau retenu et minuteries conservées.
extension BarresController {
    /// Bureau demandé (retour ou clic) sur un écran, et quand.
    struct Retenu {
        let bureau: UInt64
        let date: Date
    }

    /// Durée pendant laquelle une demande (retour ou clic) l'emporte sur ce que macOS signale.
    static let dureeRetenu: TimeInterval = 0.6

    func colorer(espaces: [BureauxEcran]? = nil) {
        // Une seule transaction pour toutes les barres : chaque `changerCalques` (couleurs, repères,
        // traits) n'envoie plus son propre commit au serveur de rendu (≈ 0,2 ms chacun). Ne jamais
        // redisposer de façon synchrone ici (transaction unique) : une redisposition attend la fin du tour.
        CATransaction.begin()
        defer { CATransaction.commit() }
        let espaces = espaces ?? dependances.espaces.lire()
        // La sélection garde ce qui existe encore ; ses repères sont posés avec les couleurs.
        actualiserSelection(espaces: espaces)
        // Les groupes oublient les fenêtres disparues ; leurs repères sont posés avec les couleurs.
        actualiserGroupes()
        for identifiant in barres.keys {
            colorer(identifiant, espaces: espaces, anime: true)
        }
        // Après chaque changement des barres : les aperçus suivent (ou se ferment).
        actualiserApercus()
    }

    /// Couleurs d'une barre visible.
    func colorer(_ identifiant: String, espaces: [BureauxEcran], anime: Bool) {
        let couleurs = dependances.apparence.couleurs
        let ecranActif = dependances.miseEnPage.ecranActif
        if let barre = barres[identifiant], barre.visible {
            CATransaction.begin()
            defer { CATransaction.commit() }
            let actif = espaces.pour(identifiant)?.actif ?? 0
            let etat = etatCouleurs(
                identifiant: identifiant,
                actif: actif,
                ecranActif: ecranActif,
                couleurs: couleurs
            )
            let vue = barre.panel.vue
            vue.opacitesLogos = (reglages.opaciteLogoActif, reglages.opaciteLogoAutre)
            // Les menus ou les icônes ont pu s'élargir sous la barre.
            vue.fondVisible = fondFlou(barre)
            if let avant = vue.dernierEtat?.attenuation, avant != etat.attenuation {
                noter(.survol, "atténuation de \(identifiant) : \(avant) → \(etat.attenuation), animée : \(anime)")
            }
            vue.colorer(etat, anime: anime)
            // Loupe sur la pastille du bureau courant (celui de départ pendant un survol : les logos du
            // bureau visité restent inertes sans « Logos des autres bureaux actifs »).
            let courant = survol?.ecran == identifiant ? survol?.origine : bureauAffiche(identifiant, actif: actif)
            poserLoupe(barre, affiche: courant)
            vue.loupe.agrandissementMax = agrandissementLoupe(identifiant)
            poserReperes(identifiant)
            estomperPastilles(barre)
        }
    }

    /// Repères posés sur les logos après chaque coloration : sélection, groupes, fenêtre au focus, étagère et
    /// icônes placées.
    private func poserReperes(_ identifiant: String) {
        guard let barre = barres[identifiant] else { return }
        marquerSelection(identifiant)
        marquerGroupes(identifiant)
        marquerFocus(identifiant)
        barre.panel.vue.marquerEtagere(
            barre.contenus,
            contraste: dependances.apparence.couleurs.accessibilite.contrasteAugmente,
            opacite: reglages.opaciteEtagere,
            enCouleur: reglages.eteintesEnCouleur
        )
    }

    /// Branche une barre (à la création de sa fenêtre) : le fond passé du clair au sombre, ou l'inverse, recolore
    /// ses pastilles, puis ses repères changent de teinte avec elles.
    func suivreApparence(_ vue: BarreVue, identifiant: String) {
        let pastilles = vue.fond.apparenceChangee
        vue.fond.apparenceChangee = { [weak self] in
            pastilles?()
            self?.poserReperes(identifiant)
        }
    }

    /// Bureaux unifiés : les pastilles des autres écrans à l'opacité du réglage, les autres pleines. Celle d'un bureau
    /// qui va se fermer s'estompe d'un bloc, comme les logos des fenêtres qui vont se fermer.
    func estomperPastilles(_ barre: Barre) {
        for contenu in barre.contenus {
            guard let calques = barre.panel.vue.calques(du: contenu.bureau) else { continue }
            var opacite: Float = contenu.ecranAutre == nil ? 1 : Float(reglages.opaciteAutresEcrans)
            if fermetures.bureauxEstompes.contains(contenu.bureau) {
                opacite *= FermeturesEnAttente.opacite
            }
            if calques.fond.opacity != opacite {
                calques.fond.opacity = opacite
            }
            estomperLogos(contenu, calques)
        }
    }

    /// Pastille de la loupe : celle du bureau affiché ; avec « Logos des autres bureaux actifs », ou quand
    /// le survol affiche le bureau de la pastille survolée, la loupe suit la souris sur toutes les pastilles
    /// (celle qu'elle a déjà est gardée tant qu'elle est ouverte, sans saut vers le bureau affiché) : passer
    /// d'une pastille à l'autre ne ferme pas la loupe pour la rouvrir à l'arrivée du bureau (double rebond).
    func poserLoupe(_ barre: Barre, affiche: UInt64?) {
        let vue = barre.panel.vue
        let autorisee = loupeAutorisee(barre.ecran.identifiant)
        vue.loupe.surToutes = autorisee
            &&
            (reglages.logosAutresBureauxActifs || reglages(de: barre.ecran.identifiant)
                .survol == .basculeInstantanee)
        guard !(vue.loupe.surToutes && vue.loupeActive) else { return }
        vue.pastilleLoupe = autorisee ? barre.contenus.firstIndex { $0.bureau == affiche } : nil
    }

    /// Bureau retenu (gris foncé), bureau visité (gris intermédiaire) et atténuation d'une barre.
    func etatCouleurs(identifiant: String, actif: UInt64, ecranActif: String?, couleurs: Couleurs) -> EtatCouleurs {
        // Juste après une demande, macOS peut signaler des bureaux intermédiaires : on montre la demande.
        var retenu = bureauAffiche(identifiant, actif: actif)
        var vu: UInt64?
        if let survol, survol.ecran == identifiant {
            retenu = survol.origine
            vu = survol.vu
        }
        if let visite = visiteAutreEcran, visite.ecran == identifiant {
            retenu = visite.origine
            vu = visite.vu
        }
        let sansFocus = dependances.miseEnPage.clavierAilleurs || (ecranActif != nil && ecranActif != identifiant)
        let attenuation = sansFocus ? Couleurs.ecranInactif : 1
        vu = vu ?? bureauGlisse(identifiant)
        // « Clic seulement », ou délai du survol pas encore écoulé : rien n'est visité, mais la pastille
        // sous la souris répond quand même, avec la même animation.
        if vu == nil || vu == retenu, let survolee = pastilleSurvolee, survolee.ecran == identifiant {
            vu = survolee.bureau
        }
        // Sur le « + », seul lui s'éclaire : la pastille qu'il garde survolée reste
        // descendue, sans sa teinte.
        if let barre = barres[identifiant], let gardee = barre.panel.vue.boutonAjout.gardee,
           barre.contenus[safe: gardee]?.bureau == vu
        {
            vu = nil
        }
        // Souris sur les aperçus : la pastille du bureau qu'elle désigne, même si l'écran en montre un autre.
        if let designe = bureauApercus, designe.ecran == identifiant,
           barres[identifiant]?.contenus.contains(where: { $0.bureau == designe.bureau }) == true
        {
            vu = designe.bureau
        }
        // Logo emmené sur la pastille d'un autre bureau : elle répond comme sous une fenêtre glissée.
        if let visee = geste.pastilleVisee, visee.barre == identifiant {
            vu = visee.bureau
        }
        return EtatCouleurs(retenu: retenu, vu: vu, attenuation: attenuation, couleurs: couleurs)
    }

    /// Bureau courant d'un écran : celui de départ pendant un survol (le bureau visité n'est que montré),
    /// sinon le bureau affiché. Les logos des autres bureaux sont inertes (sauf réglage), et les aperçus
    /// prennent les réglages « Autres bureaux ». `espaces` : les bureaux déjà lus, sinon lus ici.
    func bureauCourant(_ identifiant: String, espaces: [BureauxEcran]? = nil) -> UInt64? {
        if let survol, survol.ecran == identifiant {
            return survol.origine
        }
        if let visite = visiteAutreEcran, visite.ecran == identifiant {
            return visite.origine
        }
        let espaces = espaces ?? dependances.espaces.lire()
        return espaces.pour(identifiant).map { bureauAffiche(identifiant, actif: $0.actif) }
    }

    /// Bureau affiché d'un écran : une demande récente (retour ou clic), peut-être pas encore arrivée,
    /// l'emporte sur ce que macOS signale.
    func bureauAffiche(_ identifiant: String, actif: UInt64) -> UInt64 {
        if let demande = retenus[identifiant], Date().timeIntervalSince(demande.date) < Self.dureeRetenu {
            return demande.bureau
        }
        return actif
    }

    /// Retient une demande ; à son échéance, les barres sont recolorées (et redisposées) d'après macOS.
    func retenir(_ bureau: UInt64, ecran: String) {
        retenus[ecran] = Retenu(bureau: bureau, date: Date())
        echeanceRetenu?.cancel()
        echeanceRetenu = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(Self.dureeRetenu * 1000) + 50))
            guard let self, !Task.isCancelled else { return }
            echeanceRetenu = nil
            rafraichir(deFond: true)
        }
    }

    /// Minuterie conservée jusqu'à son déclenchement (attente injectée : pilotée à la main dans les tests).
    func apres(_ delai: Duration, _ action: @escaping @MainActor () -> Void) {
        let cle = UUID()
        let attendre = dependances.attendre
        taches[cle] = Task { [weak self] in
            try? await attendre(delai)
            self?.taches[cle] = nil
            guard !Task.isCancelled else { return }
            action()
        }
    }
}
