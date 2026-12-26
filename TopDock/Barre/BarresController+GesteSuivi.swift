import AppKit

// MARK: - Pendant le geste

/// Fantôme confiné à sa pastille, cibles ouvertes dans la pastille, et ce qu'on défait à la fin.
extension BarresController {
    func commencerGeste(_ prise: PriseGeste, depart: CGPoint, point: CGPoint) {
        guard let barre = barres[prise.ecran], case let .logo(ecran, index, bureau, fenetre) = prise else {
            oublierGeste("barre de l'écran introuvable")
            return
        }
        fermerApercus()
        // Un geste abandonne la décision d'un clic sur un logo groupé encore en attente.
        groupesBarres.decisionClic?.cancel()
        groupesBarres.decisionClic = nil
        // Le « + » attendu n'apparaîtra pas pendant le geste : il redisposerait la barre sous les cibles.
        outilsBureaux.apparitionAjout?.cancel()
        outilsBureaux.apparitionAjout = nil
        if barre.loupeOuverte || barre.panel.vue.loupeActive {
            barre.panel.vue.fermerLoupe()
            agrandir(identifiant: prise.ecran, false)
        }
        // Pas de loupe pendant le geste (`loupeAutorisee`) : un mouvement reçu par la vue ne la rouvre pas.
        barre.panel.vue.pastilleLoupe = nil
        barre.panel.vue.loupe.surToutes = false
        geste.prise = prise
        // Les cibles s'ouvrent dans la barre entière, même sans survol.
        actualiserFondus()
        geste.cible = .aucune
        geste.option = false
        geste.arretCurseur = ArretCurseur()
        // ⌥ figé au début du geste pour un logo groupé (sans ⌥ tout son groupe, avec ⌥ lui seul) : il
        // décide des cibles.
        groupesBarres.optionAuDebut = optionTenue
        let prises = fenetresPrises(fenetre, ecran: ecran, bureau: bureau).map(\.id)
        geste.annulation = annulerFermetures(Set(prises + (groupeEmporte(prise)?.ids ?? [])))
        ouvrirCibles(prise, ecran: ecran, index: index, bureau: bureau)
        geste.geometrie = geometrieGeste(prise, fenetre: fenetre)
        creerFantome(prise, barre: barre, point: point)
        if !geste.indiceOptionDonne, !priseDansSelection(prise), groupeEmporte(prise) != nil {
            // Une fois par lancement : comment sortir un logo seul de son groupe.
            geste.indiceOptionDonne = true
            annoncerEtMontrer(EtatGeste.indiceOption, ecran: ecran)
        }
        selectionAuDebutDuGeste(prise)
        suivreGeste(point)
    }

    /// Cibles de la prise : dupliquer à gauche (sans sélection, et si l'app ou le groupe peut l'être),
    /// cisaille pour un groupe, « sortir du groupe » pour un logo groupé pris seul (⌥), poubelle tout à
    /// droite.
    func ciblesDe(_ prise: PriseGeste) -> (gauche: [GenreCible], droite: [GenreCible]) {
        if priseDansSelection(prise) {
            return ([], [.poubelle])
        }
        if groupeEmporte(prise) != nil {
            return (refusDuplication == nil ? [.dupliquer] : [], [.cisaille, .poubelle])
        }
        let dupliquer: [GenreCible] = dependances.menusApps?.autorise == true ? [.dupliquer] : []
        if groupePris(prise) != nil {
            return (dupliquer, [.sortir, .poubelle])
        }
        return (dupliquer, [.poubelle])
    }

    /// Ouvre les cibles dans la pastille d'origine : elle s'élargit (comme pour le « + »), ses logos
    /// restent en place, les cibles en sortent.
    private func ouvrirCibles(_ prise: PriseGeste, ecran: String, index: Int, bureau: UInt64) {
        guard let barre = barres[ecran], let disposition = barre.disposition else { return }
        let (gauche, droite) = ciblesDe(prise)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        guard let ouverte = parametresMiseEnPage(de: ecran).ouvrirCibles(
            disposition,
            pastille: index,
            gauche: gauche.count,
            droite: droite.count,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound
        ) else {
            return
        }
        let demande = DemandeCibles(bureau: bureau, gauche: gauche, droite: droite)
        geste.demandeCibles = demande
        geste.ecranCibles = ecran
        barre.panel.vue.demandeCibles = demande
        appliquerExtension(ouverte, identifiant: ecran)
    }

    /// Fin du geste : les cibles disparaissent et la pastille reprend sa largeur (même pendant un survol,
    /// où la disposition reste figée).
    func fermerCibles() {
        annulerAttenteLogo()
        viserPastille(.aucune)
        // Groupe éclairé et halo éteints même si les cibles ne se sont pas ouvertes (pas de disposition).
        for barre in barres.values {
            barre.panel.vue.eteindreReperesGeste()
        }
        guard let ecran = geste.ecranCibles else { return }
        geste.ecranCibles = nil
        let demande = geste.demandeCibles
        geste.demandeCibles = nil
        guard let barre = barres[ecran] else { return }
        let vue = barre.panel.vue
        if let demande {
            vue.allumerCible(nil, bureau: demande.bureau)
            vue.mettreEnEvidence(logo: nil, bureau: demande.bureau)
            vue.eclairerGroupe(nil, bureau: demande.bureau)
        }
        vue.demandeCibles = nil
        guard barre.visible, let disposition = barre.disposition,
              let fermee = parametresMiseEnPage(de: ecran).fermerCibles(disposition)
        else {
            return
        }
        appliquerExtension(fermee, identifiant: ecran)
        // La pastille rétrécit sous une souris immobile : la pastille voisine qui arrive sous elle n'est
        // pas prévisualisée avant une sortie de la barre, comme après un dépôt.
        if sourisSurUneBarre() {
            ignorerJusquaSortie = true
        }
    }

    /// Logos de la pastille redisposés pendant le geste (une fenêtre fermée) : la géométrie est relue, la
    /// cible et son délai repartent de zéro.
    func actualiserGeometrieGeste(ecran identifiant: String) {
        guard let prise = geste.prise, prise.ecran == identifiant, let fenetre = prise.fenetre else {
            actualiserZonesBureaux(ecran: identifiant)
            return
        }
        geste.geometrie = geometrieGeste(prise, fenetre: fenetre)
        annulerAttenteLogo()
        if geste.cible.receveur {
            geste.cible = .aucune
            montrer(.aucune, prise: prise)
        }
    }

    /// Fantôme centré sous la souris (il y reste « aimanté »), au-dessus des barres. Un groupe emporté
    /// part tout entier : ses logos de la pastille, dans leur ordre, dans un seul fantôme.
    func creerFantome(_ prise: PriseGeste, barre: Barre, point: CGPoint) {
        guard case let .logo(_, index, bureau, fenetre) = prise else { return }
        let vue = barre.panel.vue
        let ids = logosEmportes(prise, fenetre: fenetre, contenu: barre.contenus[safe: index])
        let copie = ids.count > 1 ? vue.copieLogos(ids, bureau: bureau) : vue.copieLogo(fenetre.id, bureau: bureau)
        guard let objet = copie else { return }
        for id in ids {
            vue.cacherLogo(id, bureau: bureau, true)
        }
        let autres = ids.filter { $0 != fenetre.id }
        geste.compagnons[fenetre.id] = autres.isEmpty ? nil : autres
        geste.fantome = FantomeGeste(
            objet: objet,
            prise: CGPoint(x: objet.bounds.width / 2, y: objet.bounds.height / 2),
            point: pointFantome(point),
            hautPrincipal: barre.ecran.cadreHaut.minY + barre.ecran.cadre.maxY,
            echelle: barre.panel.backingScaleFactor
        )
    }

    /// Logos de la pastille que le fantôme emporte : ceux du groupe emporté (hors sélection), ceux de la
    /// sélection qui se réordonne, sinon le logo pris seul.
    private func logosEmportes(_ prise: PriseGeste, fenetre: Fenetre, contenu: ContenuPastille?) -> [CGWindowID] {
        if priseDansSelection(prise) {
            return contenu.flatMap { selectionReordonnable(contenu: $0) } ?? [fenetre.id]
        }
        guard let groupe = groupeEmporte(prise), let contenu else { return [fenetre.id] }
        let ids = contenu.fenetres.map(\.id).filter { groupe.contient($0) }
        return ids.contains(fenetre.id) ? ids : [fenetre.id]
    }

    /// Centre du fantôme pour une souris en `point` : la souris, bornée au cadre de la pastille d'origine ;
    /// au-dessus de la pastille d'un autre bureau (où l'envoyer), la souris elle-même.
    func pointFantome(_ point: CGPoint) -> CGPoint {
        guard let geometrie = geste.geometrie else { return point }
        if bureauVise(point, geometrie: geometrie) != nil {
            return point
        }
        return ChoixCible.borner(point, dans: geometrie.pastille)
    }

    func suivreGeste(_ point: CGPoint) {
        guard let prise = geste.decideur.prise else { return }
        let centre = pointFantome(point)
        geste.fantome?.placer(en: centre)
        suivreOption(prise)
        let cible = cible(au: point, armer: true)
        suivreReordre(prise, centre: centre, cible: cible)
        guard cible != geste.cible else { return }
        geste.cible = cible
        montrer(cible, prise: prise)
    }

    /// Cible pour une souris en `point` : aucune tant qu'elle est à moins de `deplacementClic` de l'appui ;
    /// un logo ou un groupe seulement après un arrêt de `arretSurLogo` au-dessus de lui (`armer` : le délai
    /// part ici).
    func cible(au point: CGPoint, armer: Bool) -> CibleDepot {
        guard let geometrie = geste.geometrie, let depart = geste.depart,
              hypot(point.x - depart.x, point.y - depart.y) >= EtatGeste.deplacementClic
        else {
            annulerAttenteLogo()
            if armer {
                chargerCible(nil, point: point, geometrie: nil)
            }
            return .aucune
        }
        if let zone = bureauVise(point, geometrie: geometrie) {
            // La pastille d'un autre bureau : cible aussitôt (seul le relâchement envoie), et rien ne charge.
            annulerAttenteLogo()
            if armer {
                chargerCible(nil, point: point, geometrie: geometrie)
            }
            return .bureau(barre: zone.barre, bureau: zone.bureau)
        }
        let brute = ChoixCible.cible(en: pointFantome(point), geometrie: geometrie)
        if case let .cible(genre) = brute, genre.demandeMaintien {
            annulerAttenteLogo()
            // Poubelle, dupliquer, cisaille : cible seulement une fois armée par un maintien.
            let etat = armer ? chargerCible(genre, point: point, geometrie: geometrie)
                : geste.chargement.etat(a: horloge())
            // Au relâchement aussi : la souris partie loin de la pastille ne ferme rien, même armée.
            let place = placeMaintien(point, genre: genre, geometrie: geometrie)
            return etat.genreArme == genre && (place.dedans || place.tolerance) ? brute : .aucune
        }
        // Chaque mouvement compte pour l'arrêt du curseur, receveur ou non (sa vitesse se mesure depuis le précédent).
        let repart = armer ? geste.arretCurseur.suivre(point, a: horloge()) : false
        if armer {
            chargerCible(nil, point: point, geometrie: geometrie)
        }
        guard brute.receveur else {
            annulerAttenteLogo()
            return brute
        }
        // Souris partie loin de la pastille (sous la barre, à côté) : plus de receveur, même armé ; au
        // relâchement, l'objet revient.
        guard receveurAPortee(point, geometrie: geometrie) else {
            annulerAttenteLogo()
            return .aucune
        }
        if geste.cible == brute {
            return brute
        }
        if armer {
            attendreSur(brute, relancer: repart)
        }
        return .aucune
    }

    /// Le logo ou le groupe survolé devient cible après `arretSurLogo` de curseur presque immobile
    /// (`ArretCurseur` : `relancer`, le curseur vient de bouger trop vite ou trop loin, et le délai repart),
    /// si le centre du fantôme ne l'a pas quitté ; il est alors annoncé à VoiceOver (« Entrer dans
    /// Travail », « Grouper avec Safari »).
    private func attendreSur(_ receveur: CibleDepot, relancer: Bool) {
        guard geste.attenteReceveur != receveur || relancer else { return }
        annulerAttenteLogo()
        geste.attenteReceveur = receveur
        geste.debutAttente = horloge()
        let attendre = dependances.attendre
        let generation = geste.generation
        geste.armementReceveur = Task { [weak self] in
            try? await attendre(EtatGeste.arretSurLogo)
            guard let self, !Task.isCancelled, geste.generation == generation, geste.decideur.enGlissement,
                  geste.attenteReceveur == receveur, let prise = geste.decideur.prise
            else {
                return
            }
            geste.armementReceveur = nil
            geste.attenteReceveur = nil
            geste.debutAttente = nil
            geste.cible = receveur
            montrer(receveur, prise: prise)
            // VoiceOver dit la cible armée, comme l'étiquette du fantôme.
            switch receveur {
            case let .groupe(_, nom): geste.annoncer(Self.texteEntrer(nom))
            case let .logo(id): geste.annoncer(etiquetteGrouper(avec: id, prise: prise))
            case .aucune, .bureau, .cible: break
            }
        }
    }

    func annulerAttenteLogo() {
        geste.armementReceveur?.cancel()
        geste.armementReceveur = nil
        geste.attenteReceveur = nil
        geste.debutAttente = nil
    }

    /// « Entrer dans Travail » : étiquette du fantôme et annonce VoiceOver d'un groupe visé.
    nonisolated static func texteEntrer(_ nom: String) -> String {
        String(localized: "Entrer dans \(nom)", comment: "Drop caption: the dragged logo joins this group")
    }

    /// ⌥ lu à chaque glissement : le nombre de fenêtres emportées s'affiche sur le fantôme.
    func suivreOption(_ prise: PriseGeste) {
        // Un logo de la sélection emporte toute la sélection ; pour un logo groupé, ⌥ (figé au début du
        // geste) veut dire tout son groupe, jamais les fenêtres de son app.
        guard case let .logo(ecran, _, bureau, fenetre) = prise, fenetresEmportees(prise) == nil,
              groupePris(prise) == nil
        else {
            return
        }
        let option = optionTenue
        guard option != geste.option else { return }
        geste.option = option
        let nombre = fenetresPrises(fenetre, ecran: ecran, bureau: bureau).count
        geste.fantome?.montrerNombre(nombre > 1 ? nombre : nil)
        // L'étiquette dit combien de fenêtres partent : sur la poubelle ou sur la pastille d'un autre bureau.
        if geste.cible == .cible(.poubelle) || geste.cible.bureauVise != nil {
            montrer(geste.cible, prise: prise)
        }
    }

    /// Ce que la cible montre : la cible allumée (ou le halo du logo visé), et ce que ferait le dépôt sous
    /// le fantôme (estompé au-dessus de la poubelle).
    func montrer(_ cible: CibleDepot, prise: PriseGeste) {
        let vue = barres[prise.ecran]?.panel.vue
        let bureau = prise.bureau
        viserPastille(cible)
        switch cible {
        case let .cible(genre):
            vue?.allumerCible(genre, bureau: bureau)
            vue?.mettreEnEvidence(logo: nil, bureau: bureau)
            vue?.eclairerGroupe(nil, bureau: bureau)
            let texte = etiquetteMaintien(genre, prise: prise, armee: true)
            geste.fantome?.montrerEtiquette(texte, estompe: genre == .poubelle)
        case let .logo(id):
            vue?.allumerCible(nil, bureau: bureau)
            vue?.eclairerGroupe(nil, bureau: bureau)
            vue?.mettreEnEvidence(logo: id, bureau: bureau)
            geste.fantome?.montrerEtiquette(etiquetteGrouper(avec: id, prise: prise), estompe: false)
        case let .groupe(id, nom):
            // Tout le fond commun du groupe s'éclaire, pas un halo sous un de ses logos.
            vue?.allumerCible(nil, bureau: bureau)
            vue?.mettreEnEvidence(logo: nil, bureau: bureau)
            vue?.eclairerGroupe(id, bureau: bureau)
            geste.fantome?.montrerEtiquette(Self.texteEntrer(nom), estompe: false)
        case let .bureau(_, vise):
            vue?.allumerCible(nil, bureau: bureau)
            vue?.mettreEnEvidence(logo: nil, bureau: bureau)
            vue?.eclairerGroupe(nil, bureau: bureau)
            let texte = etiquetteEnvoi(prise, vers: vise)
            geste.fantome?.montrerEtiquette(texte, estompe: false)
            geste.annoncer(texte)
        case .aucune:
            vue?.allumerCible(nil, bureau: bureau)
            vue?.mettreEnEvidence(logo: nil, bureau: bureau)
            vue?.eclairerGroupe(nil, bureau: bureau)
            geste.fantome?.montrerEtiquette(nil, estompe: false)
        }
    }

    /// Fenêtres jetées sur la poubelle quand il y en a plus d'une (la sélection, ou les fenêtres de
    /// l'app avec ⌥) ; `nil` : la seule fenêtre du logo (« Fermer »).
    func nombreJete(_ prise: PriseGeste) -> Int? {
        if let selection = nombreSelection(prise) {
            return selection
        }
        guard case let .logo(ecran, _, bureau, fenetre) = prise else { return nil }
        let nombre = fenetresPrises(fenetre, ecran: ecran, bureau: bureau).count
        return nombre > 1 ? nombre : nil
    }

    /// « Grouper avec <App> » sur un logo seul (un groupe visé dit « Entrer dans Travail »).
    func etiquetteGrouper(avec id: CGWindowID, prise: PriseGeste) -> String {
        let pastille = barres[prise.ecran]?.contenus.first { $0.bureau == prise.bureau && !$0.horsRangee }
        guard let fenetre = pastille?.fenetres.first(where: { $0.id == id }) else {
            return String(localized: "Grouper", comment: "Drop caption: group with the targeted logo")
        }
        let app = dependances.actions.nomApp(fenetre.pid) ?? fenetre.bundle
        return String(localized: "Grouper avec \(app)", comment: "Drop caption; app name")
    }

    /// Défait ce que le geste montrait ; `revenir` : le fantôme rejoint la place de l'objet.
    func defaireGeste(revenir: Bool) {
        oublierChargement()
        let ordreGarde = finirReordre()
        // Après Échap, le relâchement est encore attendu : le filet le garde (relâchement manqué).
        if !geste.decideur.attendRelachement {
            finirFilet()
        }
        if !operationEnCours {
            arreterSurveillanceSaufSelection()
        }
        // La pastille reprend sa largeur avant que le fantôme vise la place de son logo.
        fermerCibles()
        ordreGarde.map(poserOrdre)
        let prise = geste.prise
        geste.prise = nil
        let fantome = geste.fantome
        geste.fantome = nil
        geste.cible = .aucune
        geste.geometrie = nil
        guard let prise else {
            fantome?.fermer()
            return
        }
        retablirLoupe(prise.ecran)
        guard revenir, let fantome, let cadre = cadreHaut(de: prise) else {
            fantome?.fermer()
            remontrer(prise)
            return
        }
        let reduites = animationsReduites
        sortir(fantome) { fantome, fin in
            fantome.rejoindre(cadre, reduites: reduites, fondu: false) { [weak self] in
                fin()
                self?.remontrer(prise)
            }
        }
        // L'objet réapparaît quand le fantôme arrive, ou peu après si l'animation ne se termine pas
        // (sauf s'il a été repris entre-temps : `remontrer`).
        let attendre = dependances.attendre
        let cle = UUID()
        taches[cle] = Task { [weak self] in
            try? await attendre(.milliseconds(400))
            self?.taches[cle] = nil
            self?.remontrer(prise)
        }
    }

    /// Le fantôme finit son animation (gardé en vie jusque-là), puis il est retiré.
    func sortir(_ fantome: FantomeGeste, _ animer: (FantomeGeste, @escaping @MainActor () -> Void) -> Void) {
        geste.fantomesSortants.append(fantome)
        animer(fantome) { [weak self] in
            fantome.fermer()
            self?.geste.fantomesSortants.removeAll { $0 === fantome }
            if let prise = self?.geste.prisePrecedente, self?.operationEnCours == false {
                self?.geste.prisePrecedente = nil
                self?.remontrer(prise)
            }
        }
    }

    /// Remontre le logo pris à sa place, sauf s'il est de nouveau pris ou en cours de fermeture.
    func remontrer(_ prise: PriseGeste) {
        guard geste.prise != prise, geste.prisePrecedente != prise, let vue = barres[prise.ecran]?.panel.vue,
              case let .logo(_, _, bureau, fenetre) = prise
        else {
            return
        }
        // Pas un logo que le geste en cours (ou une fermeture) cache encore.
        let encore = [geste.prise, geste.prisePrecedente].compactMap { $0?.fenetre?.id }
            .flatMap { [$0] + (geste.compagnons[$0] ?? []) }
        let compagnons = geste.compagnons[fenetre.id] ?? []
        geste.compagnons[fenetre.id] = nil
        for id in [fenetre.id] + compagnons where !encore.contains(id) {
            vue.cacherLogo(id, bureau: bureau, false)
        }
    }

    /// Cadre réel du logo pris, avec les logos de son groupe emporté (coordonnées du haut).
    func cadreHaut(de prise: PriseGeste) -> CGRect? {
        guard let barre = barres[prise.ecran], case let .logo(_, _, bureau, fenetre) = prise else { return nil }
        let ids = [fenetre.id] + (geste.compagnons[fenetre.id] ?? [])
        let cadres = ids.compactMap { barre.panel.vue.cadreLogo($0, bureau: bureau) }
        guard let premier = cadres.first else { return nil }
        let cadre = cadres.dropFirst().reduce(premier) { $0.union($1) }
        let origine = origineHaut(barre)
        return cadre.offsetBy(dx: origine.x, dy: origine.y)
    }

    /// La fenêtre prise, ou avec ⌥ toutes les fenêtres de son app sur ce bureau. Une icône réunie
    /// prend toutes ses fenêtres, sauf avec ⌥ tenu au début du geste : sa plus récente seule.
    func fenetresPrises(_ fenetre: Fenetre, ecran: String, bureau: UInt64) -> [Fenetre] {
        // Retrouvée par son bureau : le rang a pu changer depuis l'appui.
        guard let contenu = barres[ecran]?.contenus.first(where: { $0.bureau == bureau }) else { return [fenetre] }
        if let reunie = contenu.reunies[fenetre.id] {
            return groupesBarres.optionAuDebut ? [fenetre] : reunie
        }
        guard geste.option else { return [fenetre] }
        return contenu.toutesLesFenetres.filter { $0.pid == fenetre.pid }
    }

    /// Message dans la bulle sous la barre, qui l'annonce aussi à VoiceOver (une seule annonce) ; sans
    /// écran, l'annonce seule.
    func annoncerEtMontrer(_ texte: String, ecran: String?) {
        guard let ecran else {
            geste.annoncer(texte)
            return
        }
        let signalement = Signalement(ecran: ecran, texte: texte, reglages: false)
        if let signaler = geste.signaler {
            signaler(signalement)
        } else {
            montrerBulle(signalement)
        }
    }
}

extension Array {
    /// L'élément à `index`, ou `nil` hors des bornes.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
