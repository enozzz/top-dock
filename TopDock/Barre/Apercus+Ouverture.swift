import AppKit

// MARK: - Ouverture des miniatures

/// Ouverture, captures, mise à jour et placement du panneau des miniatures.
extension Apercus {
    /// Ouvre (ou remplace) les miniatures du logo : d'abord les captures connues (ou l'icône), puis
    /// des captures neuves par la file.
    func ouvrir(_ survole: LogoSurvole) {
        // Miniatures remplacées sous la souris : les logos se recalent sur les nouvelles.
        let realigner = logosAlignes != nil && iconesAlignees.alignement != nil
        desaligner(anime: false)
        repere.cacher()
        disparues = []
        let logo = hautGarde(survole)
        let choisies = fenetresChoisies(logo)
        retenirAilleurs(logo)
        let (plafonnees, reste) = plafonner(choisies, logo)
        // Groupe : un seul cadre, les fenêtres superposées de la plus en arrière à la plus en avant ; côte à
        // côte, dans l'ordre de ses logos.
        let fenetres = logo.groupe.map { groupe in
            enMiniatures(logo) ? Self.dansLOrdreDesLogos(plafonnees, contenu: logo.contenu)
                : groupe.derriereDevant(plafonnees)
        } ?? GroupesInclusApercus.ordonner(plafonnees, groupes: logo.groupesInclus, superposes: !groupesCoteACote)
        toutes = choisies.map(\.id)
        // Une seule lecture de CGWindowList pour les cadres et les titres.
        let lues = dependances.fenetres.descriptionsEtTitres(fenetres.map(\.id))
        cadres = lues.mapValues(\.cadre)
        let nomVide = logo.fenetre.estBureauVide ? logo.groupesInclus.first?.nom : nil
        let nomApp = logo.groupe?.nom ?? nomVide ?? dependances.actions.nomApp(logo.fenetre.pid) ?? logo.fenetre.bundle
        elements = elementsMarques(fenetres, titres: lues.mapValues(\.titre))
        let disposition = disposition(logo, fenetres: fenetres, reste: reste)
        let premiere = ouverts == nil
        ouverts = logo
        cacherReel()
        oublierSansClic()
        tacheMaintien?.cancel()
        tacheMaintien = nil
        oublierLanguette()
        preparerLanguettes(logo)
        panneauDeBase = disposition.panneau
        // Le verre du panneau prend la variante des couleurs (contraste, transparence réduite).
        panel.vue.fond.accessibilite = dependances.apparence.couleurs.accessibilite
        placerPanneau(disposition.panneau, anime: false)
        panel.vue.afficher(
            contenu(logo, disposition: disposition, reste: reste, nomApp: nomApp),
            accessibilite: dependances.apparence.couleurs.accessibilite,
            deploiement: premiere
        )
        poserFondsCases(logo)
        panel.vue.marquer(self.logo.flatMap { survole in
            survole.marque ? elements.firstIndex { $0.fenetre.id == survole.fenetre.id } : nil
        })
        panel.orderFrontRegardless()
        rangerSousLaBarre?(logo.ecran.identifiant)
        if premiere {
            apparaitre()
        }
        // À chaque ouverture, panneau remplacé compris (autre app, autre groupe).
        panel.vue.annoncer()
        demanderMiniatures()
        if realigner {
            aligner()
        }
        changement?()
    }

    /// Bureau de chaque miniature, et ce qui est montré d'ailleurs.
    func retenirAilleurs(_ logo: LogoSurvole) {
        bureauDe = logo.groupe?.bureaux ?? Dictionary(logo.ailleurs.map { ($0.fenetre.id, $0.bureau) }) { premier, _ in
            premier
        }
        ailleurs = Dictionary(logo.ailleurs.map { ($0.fenetre.id, $0) }) { premier, _ in premier }
    }

    /// Fond d'écran de chaque bureau montré côte à côte (connu tout de suite, ou posé à son arrivée).
    private func poserFondsCases(_ logo: LogoSurvole) {
        for case let bureau? in logo.groupesInclus.map(\.caseBureau) {
            guard let sonEcran = ecran(bureau.ecran) else { continue }
            panel.vue.blocs.poserFond(fondBureau(sonEcran, bureau: bureau.bureau), bureau: bureau.bureau)
        }
    }

    /// Éléments des miniatures : les fenêtres d'ailleurs disent leur bureau avant leur titre
    /// (« Bureau 3 · … »).
    private func elementsMarques(_ fenetres: [Fenetre], titres: [CGWindowID: String?]) -> [ElementApercu] {
        elementsApercus(fenetres, titres: titres).map { element in
            guard let ailleurs = ailleurs[element.fenetre.id] else { return element }
            var marque = element
            marque.titre = "\(ailleurs.libelle) · \(element.titre)"
            return marque
        }
    }

    /// Première ouverture : le panneau apparaît en fondu.
    private func apparaitre() {
        panel.alphaValue = 0
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = dependances.ressorts.animationsReduites ? 0.15 : 0.25
            panel.animator().alphaValue = 1
        }
    }

    /// Ce que montre le panneau : miniatures, en-tête et légende d'un groupe, fond d'un bureau.
    private func contenu(
        _ logo: LogoSurvole,
        disposition: DispositionApercus,
        reste: Int,
        nomApp: String
    ) -> ContenuApercus {
        let groupes = groupesDesElements(logo)
        return ContenuApercus(
            elements: elements,
            disposition: disposition,
            reste: reste,
            nomApp: nomApp,
            entete: logo.groupe?.nom,
            legende: logo.groupe.map { groupe in
                let nombre = groupe.fenetres.count(where: { !$0.fenetre.estBureauVide })
                guard nombre > 0 else { return String(localized: "Aucune fenêtre", comment: "Empty desktop preview") }
                let fenetres = EtatGroupes.fenetres(nombre)
                return reste > 0
                    ? String(
                        localized: "\(fenetres), \(reste) non montrées",
                        comment: "Group preview caption: window count, then how many windows are not shown"
                    )
                    : fenetres
            },
            superposition: superposition,
            groupes: groupes.numeros,
            couleursGroupes: groupes.couleurs,
            memeApp: memeApp,
            fond: logo.groupe?.bureauEntier == true ? fondBureau(ecranDe(logo), bureau: logo.contenu.bureau) : nil,
            edition: logo.groupe?.bureauEntier != true,
            bureauSeul: logo.groupe?.bureauEntier == true ? logo.contenu.bureau : nil,
            bureauPastille: logo.contenu.bureau,
            visee: visee
        )
    }

    /// Écran du bureau d'un aperçu : celui de la barre, ou l'autre écran de sa pastille.
    private func ecranDe(_ logo: LogoSurvole) -> Ecran {
        ecran(logo.contenu.ecranAutre ?? logo.ecran.identifiant) ?? logo.ecran
    }

    func ecran(_ identifiant: String) -> Ecran? {
        dependances.ecrans.ecrans.first { $0.identifiant == identifiant }
    }

    /// Fenêtres d'un aperçu : celles du groupe ; sinon celles du bureau du logo parmi celles d'ailleurs,
    /// dans l'ordre réel des bureaux.
    private func fenetresChoisies(_ logo: LogoSurvole) -> [Fenetre] {
        logo.groupe.map { $0.fenetres.map(\.fenetre) } ?? ChoixApercus.dansLOrdreDesBureaux(
            ici: logo.fenetresIci ?? ChoixApercus.fenetres(de: logo.fenetre, dans: logo.contenu, quoi: logo.quoi),
            ailleurs: logo.ailleurs.map(\.fenetre),
            avant: logo.ailleursAvant
        )
    }

    /// Trop de fenêtres : côte à côte, toutes sur la bande qui défile ; superposées, les premières et
    /// « +N ».
    private func plafonner(_ choisies: [Fenetre], _ logo: LogoSurvole) -> (montrees: [Fenetre], reste: Int) {
        enBande(logo, choisies.count) ? (choisies, 0) : ChoixApercus.plafonner(choisies, garder: logo.fenetre)
    }

    /// Miniatures côte à côte plus nombreuses que le maximum : sur une bande qui défile (`BandeApercus`).
    func enBande(_ logo: LogoSurvole, _ nombre: Int) -> Bool {
        nombre > ChoixApercus.maximum && (logo.groupe == nil || enMiniatures(logo))
    }

    /// Groupe montré en miniatures côte à côte (réglage), jamais un bureau en miniature.
    func enMiniatures(_ logo: LogoSurvole) -> Bool {
        groupesCoteACote && logo.groupe.map { !$0.bureauEntier } == true
    }

    /// Disposition à l'ouverture : côte à côte, la rangée entière gardée pour le suivi du curseur, et posée
    /// avec la miniature du logo survolé sous lui ; un aperçu superposé reste un seul cadre.
    private func disposition(_ logo: LogoSurvole, fenetres: [Fenetre], reste: Int) -> DispositionApercus {
        let brute = ecarterBureaux(
            dispositionBrute(logo, fenetres: fenetres, reste: reste).sansBureauxVides(fenetres)
                .avecSeparateursEcrans(ecrans: fenetres
                    .map { ailleurs[$0.id]?.ecran ?? logo.contenu.ecranAutre ?? logo.ecran.identifiant }),
            logo: logo
        )
        guard brute.cadreCommun == nil else {
            rangee = nil
            suiviRangee = nil
            panel.etendue = nil
            oublierCases()
            panel.vue.oublierEncoches()
            return brute
        }
        let bornes = bornesRangee(logo.ecran)
        rangee = brute
        preparerCases(logo, rangee: brute)
        panel.etendue = bornes
        suiviRangee = suivi(logo, rangee: brute)
        let rang = fenetres.firstIndex(of: logo.fenetre) ?? 0
        let gardee = origineGardee?(brute, fenetres)
        let origine = gardee ?? suiviRangee?.origine(curseur: logo.ancre)
            ?? logo.ancre - (brute.cellules[safe: rang]?.midX ?? brute.panneau.width / 2)
        if gardee == nil {
            mouvementsRangee.oublier()
        }
        noterMouvement(gardee == nil ? .ouverture : .elargissement, vers: origine)
        origineRangee = origine
        origineVisee = origine
        return decouper(brute, origine: origine, bornes: bornes)
    }

    /// Miniatures d'une app côte à côte ; d'un groupe, un seul cadre (sous l'en-tête à son nom), ou ses
    /// miniatures côte à côte sous cet en-tête (réglage).
    private func dispositionBrute(_ logo: LogoSurvole, fenetres: [Fenetre], reste: Int) -> DispositionApercus {
        let ecran = dependances.cadreVisible(logo.ecran)
        var parametres = DispositionApercus.Parametres.standard
        parametres.facteur = taille
        guard logo.groupe != nil, !enMiniatures(logo) else {
            guard logo.groupesInclus.isEmpty else {
                return dispositionAvecGroupes(
                    logo,
                    fenetres: fenetres,
                    reste: reste,
                    ecran: ecran,
                    parametres: parametres
                )
            }
            let proportions = fenetres.map { cadres[$0.id].map { $0.width / max(1, $0.height) } ?? 1.6 }
            let miniatures = enBande(logo, fenetres.count)
                ? DispositionApercus.disposerBande(proportions: proportions, haut: logo.haut, parametres: parametres)
                : DispositionApercus.disposer(
                    proportions: proportions,
                    reste: reste,
                    ancre: logo.ancre,
                    haut: logo.haut,
                    ecran: ecran,
                    parametres: parametres
                )
            return logo.groupe == nil ? miniatures : miniatures.avecEntete()
        }
        return DispositionApercus.disposerGroupe(
            cadres: fenetres.map { cadres[$0.id] },
            ancre: logo.ancre,
            haut: logo.haut,
            ecran: ecran,
            bureau: logo.groupe?.bureauEntier == true ? cadreEnMiniature(ecranDe(logo)) : nil,
            parametres: parametres
        ).avecEntete()
    }

    /// Toutes les fenêtres d'un bureau qui a des groupes : la disposition est faite sur les entrées (une
    /// case par groupe superposé), puis dépliée sur les fenêtres ; place pour les noms des groupes côte à
    /// côte au-dessus de leurs miniatures.
    private func dispositionAvecGroupes(
        _ logo: LogoSurvole,
        fenetres: [Fenetre],
        reste: Int,
        ecran: CGRect,
        parametres: DispositionApercus.Parametres
    ) -> DispositionApercus {
        let superposes = !groupesCoteACote
        let entrees = GroupesInclusApercus.entrees(fenetres, groupes: logo.groupesInclus, superposes: superposes)
        let cadresFenetres = fenetres.map { cadres[$0.id] }
        let proportions = entrees.map { GroupesInclusApercus.proportion($0, cadres: cadresFenetres) }
        // Bureaux côte à côte : chacun à la taille de son écran (sans la barre de menus), comme un bureau seul, sur une
        // bande.
        let miniatures = dependances.ecrans.ecrans.map { ($0.identifiant, cadreEnMiniature($0)) }
        let ecrans = Dictionary(miniatures) { premier, _ in premier }
        let ecransCases = entrees.map { entree in
            GroupesInclusApercus.caseDe(entree, fenetres: fenetres, groupes: logo.groupesInclus)
                .flatMap { ecrans[$0.ecran] }
        }
        let avecCases = ecransCases.contains { $0 != nil }
        let tailles = ecransCases.map { ecranCase in
            ecranCase.map { DispositionApercus.tailleBureauSeul(
                $0,
                haut: logo.haut,
                ecran: ecran,
                parametres: parametres
            ) }
        }
        let base = enBande(logo, fenetres.count) || avecCases
            ? DispositionApercus.disposerBande(
                proportions: proportions,
                haut: logo.haut,
                parametres: parametres,
                tailles: tailles
            )
            : DispositionApercus.disposer(
                proportions: proportions,
                reste: reste,
                ancre: logo.ancre,
                haut: logo.haut,
                ecran: ecran,
                parametres: parametres
            )
        let depliee = base.deplier(
            entrees: entrees,
            fenetres: fenetres,
            cadres: cadresFenetres,
            groupes: logo.groupesInclus,
            parametres: parametres.agrandis,
            ecrans: ecrans
        )
        return depliee.groupesInclus.contains { !$0.superpose }
            ? depliee.avecEntete(GroupesInclusApercus.hauteurNom) : depliee
    }

    /// Panneau remplacé sur le même écran (autre app, loupe refermée entre-temps) : il garde son haut
    /// s'il est plus bas que le nouveau d'au plus la place de la loupe, au lieu de sauter vers la barre
    /// puis de redescendre à la prochaine loupe. Plus loin (barre de menus déplacée, réveil), il remonte.
    private func hautGarde(_ survole: LogoSurvole) -> LogoSurvole {
        guard let ouverts, ouverts.ecran.identifiant == survole.ecran.identifiant,
              ouverts.haut < survole.haut, survole.haut - ouverts.haut <= survole.ecartMax
        else {
            return survole
        }
        var logo = survole
        logo.haut = ouverts.haut
        return logo
    }

    /// Captures des miniatures, dans l'ordre, `dAbord` en tête : celles qui entrent dans le cadre n'attendent
    /// pas les autres (la file jette les demandes d'une ouverture précédente).
    func demanderMiniatures(dAbord: Set<Int> = []) {
        guard let ouverts else { return }
        let ecran = ouverts.ecran.identifiant
        let bureauAffiche = dependances.bureauAffiche
        // Bande qui défile : seulement les miniatures dans le cadre (les autres à leur arrivée).
        let visibles = Set(panel.vue.disposition?.visibles ?? Array(elements.indices))
        let choisis = elements.enumerated().filter { visibles.contains($0.offset) }
        let enTete = choisis.filter { dAbord.contains($0.offset) } + choisis.filter { !dAbord.contains($0.offset) }
        let demandes = enTete.map(\.element).filter { !$0.fenetre.estBureauVide }.map { element in
            let id = element.fenetre.id
            let bureau = bureauDe[id] ?? ouverts.contenu.bureau
            // Une fenêtre d'un autre écran : le bureau affiché de son écran.
            let sonEcran = ailleurs[id]?.ecran ?? ouverts.contenu.ecranAutre ?? ecran
            return DemandeCapture(
                fenetre: id,
                bureauAffiche: { bureauAffiche(sonEcran, bureau) },
                recue: { [weak self] capture in self?.recevoirMiniature(id, capture) }
            )
        }
        dependances.captures.demander(demandes, qualite: .miniature)
    }

    private func recevoirMiniature(_ id: CGWindowID, _ capture: CaptureFenetre) {
        guard let rang = elements.firstIndex(where: { $0.fenetre.id == id }) else { return }
        elements[rang].capture = capture
        panel.vue.mettreAJour(rang, capture: capture)
    }

    func icone(_ bundle: String) -> NSImage? {
        if let connue = icones[bundle] {
            return connue
        }
        let lue = dependances.actions.icone(bundle)
        if icones.count >= 32 {
            icones.removeAll()
        }
        icones[bundle] = lue
        return lue
    }

    /// Les pastilles ont changé (fenêtre fermée, app quittée, bureau supprimé) : les miniatures suivent,
    /// et tout se ferme s'il ne reste rien.
    /// `fige` : souris sur la barre ou le panneau, rien ne se réarrange (`estomperDisparues`).
    func actualiser(
        contenus: [ContenuPastille],
        ecran: String,
        fige: Bool = false,
        ouvertes: Set<CGWindowID> = []
    ) {
        guard var logo = ouverts, logo.ecran.identifiant == ecran else { return }
        if fige {
            // Bureau disparu (hors aperçu groupé, qui peut couvrir plusieurs bureaux) : plus rien à montrer.
            let groupeLibre = logo.groupe.map { !$0.bureauEntier } ?? false
            guard groupeLibre || contenus.contains(where: { $0.bureau == logo.contenu.bureau }) else {
                fermerEtSortir()
                return
            }
            estomperDisparues(contenus, ouvertes: ouvertes)
            return
        }
        if logo.groupe?.bureauEntier == true {
            actualiserBureau(logo, contenus: contenus)
            return
        }
        if let groupe = logo.groupe {
            actualiser(logo, groupe: groupe, contenus: contenus)
            return
        }
        guard let contenu = contenus.first(where: { $0.bureau == logo.contenu.bureau }) else {
            fermerEtSortir()
            return
        }
        let restantes = logo.fenetresIci.map { ici in
            ici.filter { $0.estBureauVide || contenu.toutesLesFenetres.contains($0) }
        }
            ?? ChoixApercus.memeApp(que: logo.fenetre, dans: contenu, quoi: logo.quoi)
        logo.fenetresIci = logo.fenetresIci.map { _ in restantes }
        guard let premiere = restantes.first else {
            fermerEtSortir()
            return
        }
        // Mêmes fenêtres dans le même ordre : rien à reconstruire. Un ordre changé (récence, groupe
        // rangé) est suivi : les miniatures restent dans l'ordre des logos. Les fenêtres d'ailleurs
        // (portée des aperçus) ne comptent pas : elles suivent la prochaine ouverture.
        guard restantes.map(\.id) != toutes.filter({ ailleurs[$0] == nil }) else { return }
        if let montree = reel.fenetre, !restantes.contains(where: { $0.id == montree }) {
            cacherReel()
        }
        logo.contenu = contenu
        if !restantes.contains(logo.fenetre) {
            logo.fenetre = premiere
        }
        ouvrir(logo)
    }

    /// La barre de cet écran a grandi vers le bas (loupe ouverte) : le panneau descend sous elle. Il ne
    /// remonte pas quand elle se referme : la souris qui va du logo au panneau referme justement la loupe,
    /// et le panneau qui monte à sa rencontre puis redescend au retour sur les logos sautait à chaque
    /// passage. L'écart avec la barre de menus compte comme le pont (`contient`). Un écart plus grand que
    /// la place de la loupe (`ecartMax`) n'est pas gardé : le panneau remonte.
    func placer(haut: CGFloat, ecran: String) {
        guard var logo = ouverts, logo.ecran.identifiant == ecran, haut != logo.haut,
              haut < logo.haut || haut - logo.haut > logo.ecartMax
        else {
            return
        }
        let decalage = haut - logo.haut
        logo.haut = haut
        ouverts = logo
        panneauDeBase?.origin.y += decalage
        rangee?.panneau.origin.y += decalage
        // Depuis le cadre voulu, pas depuis la position du moment d'un déplacement en cours.
        var cadre = cadrePanneau ?? panel.corps
        cadre.origin.y += decalage
        placerPanneau(cadre, anime: true)
        recalerIcones()
        changement?()
    }

    /// Donne au panneau son cadre, en glissant (`anime`, sauf « Réduire les animations ») ou aussitôt.
    /// Un déplacement animé en cours est d'abord remplacé : sinon il continuerait vers l'ancien cadre
    /// après un `setFrame` direct (autre app ouverte pendant la descente du panneau).
    func placerPanneau(_ cadre: CGRect, anime: Bool) {
        cadrePanneau = cadre
        panel.poser(corps: cadre)
        let fenetre = panel.fenetre(pour: cadre)
        guard anime, !dependances.ressorts.animationsReduites else {
            if deplacementPanneau {
                deplacementPanneau = false
                NSAnimationContext.runAnimationGroup { contexte in
                    contexte.duration = 0
                    panel.animator().setFrame(fenetre, display: false)
                }
            }
            if panel.frame != fenetre {
                // Affiché au prochain tour, une fois les miniatures posées (pas de dessin intermédiaire).
                panel.setFrame(fenetre, display: false)
            }
            panel.ajusterVue()
            return
        }
        deplacementPanneau = true
        NSAnimationContext.runAnimationGroup { contexte in
            // Courbe proche du ressort vif de la barre (0,3 s, sans rebond).
            contexte.duration = 0.3
            contexte.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            panel.animator().setFrame(fenetre, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.cadrePanneau == cadre else { return }
                self.deplacementPanneau = false
            }
        }
    }
}
