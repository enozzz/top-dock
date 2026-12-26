import AppKit

// MARK: - Survol, clic et menus

/// Entrée sur une pastille, sortie de la barre et clics.
extension BarresController {
    struct Survol: Equatable {
        /// Bureau de départ (avant le premier survol).
        var origine: UInt64
        let ecran: String
        var vu: UInt64
        /// Un bureau de cet écran a été montré au survol : la sortie y ramène `origine`. Faux en « clic seulement »
        /// (le survol révèle sans changer de bureau), et pour un survol commencé sur l'étagère ou la pastille d'un
        /// autre écran tant qu'aucune pastille de cet écran n'a changé de bureau (le délai de survol vaut alors
        /// encore).
        var bascule = true
    }

    var enSurvol: Bool {
        survol != nil
    }

    /// Un bureau montré le temps d'un survol, autre que celui d'où l'on vient : on ne fait que regarder.
    var enVisite: Bool {
        visiteApercu != nil || visiteAutreEcran.map { $0.vu != $0.origine } ?? false
            || survol.map { $0.bascule && $0.vu != $0.origine } ?? false
    }

    /// Entrée sur une pastille : on passe tout de suite sur ce bureau pour le voir (au début d'un survol,
    /// après le délai réglé, si la souris y est restée ; `differee` : ce délai est passé). En « clic
    /// seulement », on reste sur le bureau affiché, mais le survol commence quand même : tout ce que le
    /// manque de place cachait se révèle (`etendre`).
    func entrer(identifiant: String, index: Int, differee: Bool = false) {
        // L'étagère n'est pas un bureau : le survol reste sur le bureau qu'il montre.
        guard let barre = barres[identifiant], index < barre.contenus.count, !barre.contenus[index].horsRangee else {
            entrerHorsRangee(identifiant: identifiant, index: index, differee: differee)
            return
        }
        let visitait = visiteAutreEcran != nil
        finirVisiteAutreEcran()
        // Retour sur la barre pendant une sélection : son échéance est annulée.
        retourSurLesBarres()
        guard entreePermise(barre, bureau: barre.contenus[index].bureau) else {
            refuserEntree(barre, identifiant: identifiant, index: index)
            return
        }
        // Sous Mission Control, qui montre déjà tous les bureaux, le survol n'en change pas (comme en « clic
        // seulement »).
        let bascule = reglages(de: identifiant).survol == .basculeInstantanee && !survolSousMissionControl
        if bascule, !differee, retarderEntree(barre, index: index, visitait: visitait) {
            return
        }
        pastilleSurvolee = PastilleSurvolee(ecran: identifiant, bureau: barre.contenus[index].bureau)
        // Bureau affiché : celui du survol en cours, sinon celui de macOS (lu une fois, aussi bureau de départ).
        let actifLu = survol?.ecran == identifiant ? nil : dependances.espaces.lire().pour(identifiant)?.actif
        let affiche = survol?.ecran == identifiant ? survol?.vu : actifLu.map { bureauAffiche(identifiant, actif: $0) }
        let cible = bascule ? barre.contenus[index].bureau : affiche ?? barre.contenus[index].bureau
        // Vers un autre bureau seulement : une fenêtre qui attend encore de passer devant n'y passe plus
        // (repasser sur la pastille du bureau affiché n'annule rien).
        if cible != affiche {
            dependances.actions.annulerPremiersPlansEnAttente()
            apercus?.arreterRelais()
        }
        verificationSortie?.cancel()
        verificationSortie = nil
        // Survol commencé sur l'autre écran sans sortie : retour au bureau de départ de celui-là,
        // puis on repart d'un survol propre.
        if let ancien = survol, ancien.ecran != identifiant {
            abandonner(ancien)
        }
        if survol == nil {
            survol = Survol(
                origine: origine(identifiant: identifiant, actif: actifLu, sinon: cible),
                ecran: identifiant,
                vu: cible,
                bascule: bascule
            )
            outilsBureaux.ecranAjout = nil
            etendre(identifiant: identifiant, ancre: index)
        } else {
            suivreAjout(identifiant: identifiant, index: index)
        }
        // Des pastilles révélées à gauche ont pu décaler son rang.
        let rang = barres[identifiant]?.contenus.firstIndex { $0.bureau == barre.contenus[index].bureau } ?? index
        revelerGardeesPastille(identifiant: identifiant, index: rang)
        noter(.survol, "pastille \(index) de \(identifiant) : bureau \(cible)")
        survol?.vu = cible
        // De retour sur une pastille : le « + » effacé avant la fin du survol revient.
        barre.panel.vue.plusEstompes = false
        if bascule {
            survol?.bascule = true
            dependances.bascule.aller(vers: cible, ecran: identifiant)
        }
        // Les bureaux gardés pour le survol : pendant la loupe, une lecture attendrait le serveur de fenêtres. Un
        // changement de bureau redispose, et les relit.
        colorer(espaces: espacesDuSurvol())
    }

    func abandonner(_ ancien: Survol) {
        ramenerAuDepart(ancien)
        survol = nil
        rafraichir()
    }

    /// L'écran d'un survol revient au bureau d'où il était parti (rien sans changement de bureau au survol).
    func ramenerAuDepart(_ ancien: Survol) {
        guard ancien.bascule else { return }
        retenir(ancien.origine, ecran: ancien.ecran)
        dependances.bascule.aller(vers: ancien.origine, ecran: ancien.ecran)
    }

    /// Un clic sur cette barre termine le survol en cours. Sur un autre écran, sans entrée ici (clic qui referme un
    /// menu, souris immobile depuis), cet écran-là revient à son bureau de départ, comme à une entrée ici ; sans
    /// redisposer sous la souris : le clic redispose peu après. Cet écran visité depuis la barre d'un autre (le
    /// menu d'un de ses logos y a été ouvert) : la visite s'arrête là, l'écran reste sur le bureau du clic.
    private func finirSurvol(pourUnClicSur identifiant: String) {
        if let ancien = survol, ancien.ecran != identifiant {
            ramenerAuDepart(ancien)
        }
        if visiteAutreEcran?.ecran == identifiant {
            finirVisiteAutreEcran(resteSur: identifiant)
        }
        survol = nil
        pastilleSurvolee = nil
    }

    /// Bureau de départ d'un survol : un retour (ou un clic) récent, peut-être pas encore arrivé,
    /// sinon le bureau affiché.
    private func origine(identifiant: String, actif: UInt64?, sinon cible: UInt64) -> UInt64 {
        if let retenu = retenus[identifiant], Date().timeIntervalSince(retenu.date) < 1.2 {
            return retenu.bureau
        }
        return actif ?? dependances.espaces.lire().pour(identifiant)?.actif ?? cible
    }

    /// Sortie d'une pastille : si la souris a quitté la barre, retour immédiat au bureau de départ ;
    /// si elle est passée sur la pastille voisine, rien ; dans le doute, on revérifie peu après.
    func quitterPastille() {
        oublierEntreeDifferee()
        if ignorerJusquaSortie {
            apres(.milliseconds(50)) { [weak self] in
                guard let self, !sourisSurUneBarre() else { return }
                ignorerJusquaSortie = false
            }
        }
        sortir()
    }

    func sortir() {
        oublierSurvolSousMissionControl()
        // Sélection : la barre revient au repos si la souris a quitté les barres et les aperçus.
        verifierSortieSelection()
        appliquerDispositionDifferee()
        // Vers ses aperçus, la pastille reste en valeur ; ailleurs, elle reprend sa teinte.
        if !sourisSurApercus() {
            oublierPastilleSurvolee()
        }
        ramenerBarreDefilee()
        finirVisiteAutreEcranSiPartie()
        // Menu contextuel ouvert : on reste sur le bureau prévisualisé jusqu'à sa fermeture.
        // Objet glissé : on reste sur le bureau prévisualisé jusqu'au dépôt.
        guard let survol, !menuOuvert, !gesteEnCours, !tirageEnCours else { return }
        verificationSortie?.cancel()
        verificationSortie = nil
        // Souris sur les miniatures : elles rappellent `sortir` en se refermant.
        guard !sourisSurApercus() else { return }
        // Seule la barre de l'écran prévisualisé compte : en partant vers l'autre écran, on revient
        // tout de suite (le changement de bureau agit sur l'écran sous la souris).
        if let barre = barres[survol.ecran], barre.visible,
           Self.contient(barre.panel.frame, dependances.ecrans.souris)
        {
            // Souris hors de la barre affichée (fenêtre plus grande pendant un glissement) : le « + »
            // s'efface tout de suite, sans attendre la fin du survol ; il revient si elle y revient.
            barre.panel.vue.plusEstompes = !Self.contient(barre.cadre, dependances.ecrans.souris)
            verificationSortie = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                verificationSortie = nil
                sortir()
            }
            return
        }
        terminerSortie(survol)
    }

    /// Fin du survol `survol` à la sortie de la barre : retour au bureau de départ.
    func terminerSortie(_ survol: Survol) {
        noter(.survol, "sortie de la barre : retour au bureau \(survol.origine) de \(survol.ecran)")
        let ramene = fermerAvantLeRetour(survol)
        self.survol = nil
        barreDefilee = nil
        if !ramene {
            ramenerAuDepart(survol)
        }
        // Retour à la taille normale à la sortie, sans recouvrir les icônes qui ont grandi sous la
        // barre étendue (les sonder attend la fin du survol ; l'icône de Top Dock, elle, se lit tout de suite).
        dependances.miseEnPage.prendreBorneIcones()
        rafraichir()
        finSurvol?()
        suivreFermetures()
    }

    func sourisSurUneBarre() -> Bool {
        let souris = dependances.ecrans.souris
        // Cachée par le masquage automatique, sa fenêtre transparente garde un point en haut de l'écran : ce n'est pas
        // la barre.
        return barres.contains { identifiant, barre in
            barre.visible && Self.contient(barre.panel.frame, souris) && phaseMasquage(identifiant) != .cachee
        }
    }

    /// Comme `NSRect.contains`, mais le bord haut compte : la souris collée en haut de l'écran est
    /// exactement à `maxY`, et elle est encore sur la barre.
    static func contient(_ cadre: NSRect, _ point: NSPoint) -> Bool {
        point.x >= cadre.minX && point.x < cadre.maxX && point.y >= cadre.minY && point.y <= cadre.maxY
    }

    /// Démarre le filet quand un survol commence (ou après un clic), l'arrête quand il n'a plus lieu
    /// d'être : aucune minuterie au repos.
    func surveillerSouris() {
        // Aussi pendant une sélection à la souris, barre figée : une sortie manquée est rattrapée.
        guard filetUtile else {
            filetSurvol?.cancel()
            filetSurvol = nil
            return
        }
        guard filetSurvol == nil else { return }
        toursFiletSansChangement = 0
        let attendre = dependances.attendre
        filetSurvol = Task { [weak self] in
            while !Task.isCancelled {
                try? await attendre(.milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                verifierSouris()
                // Plus rien à surveiller (loupe refermée sans que le filet l'apprenne) : aucune minuterie au repos.
                guard filetUtile else {
                    filetSurvol = nil
                    return
                }
                guard filetSeulementPourLeClic else { continue }
                // Seul un clic le garde, souris restée sur la barre : environ 2 s après le dernier
                // changement des zones (une barre qui bouge sous la souris le relance), puis plus rien.
                toursFiletSansChangement += 1
                if toursFiletSansChangement >= Self.toursFiletApresClic {
                    filetSurvol = nil
                    return
                }
            }
        }
    }

    /// Tours du filet (250 ms) gardés après un clic sans changement des zones : environ 2 s.
    static let toursFiletApresClic = 8

    /// Le filet ne tourne que parce qu'un clic attend la sortie de la souris.
    var filetSeulementPourLeClic: Bool {
        ignorerJusquaSortie && survol == nil && visiteAutreEcran == nil && apercus?.ouvert != true && !selectionFigee
            && !loupeOuverteQuelquePart && !fermetures.aSuivre
    }

    /// Les zones des barres ont changé : le filet d'après un clic repart pour 2 s (la barre a pu bouger
    /// sous la souris sans sortie vue).
    func zonesChangeesPourLeFilet() {
        toursFiletSansChangement = 0
        if filetSurvol == nil {
            surveillerSouris()
        }
    }

    /// Filet : souris sur aucune barre sans que la sortie ait été vue (prévisualisation orpheline,
    /// barre déplacée sous une souris immobile) → retour en moins de 0,5 s, et les entrées sont de
    /// nouveau acceptées.
    func verifierSouris() {
        defer { suivreFermetures() }
        finirVisiteAutreEcranSiPartie()
        fermerLoupesOubliees()
        // Sans moniteur, ou le passage venu sous une souris immobile : elle y est vue ici (et l'écoute qui aurait
        // manqué l'ouverture des aperçus démarre).
        suivreSourisPassage()
        if !menuOuvert {
            apercus?.rattraperSortieSousLaFrise()
        }
        guard !menuOuvert, !sourisSurBarreOuApercus() else { return }
        oublierSurvolSousMissionControl()
        verifierSortieSelection()
        // Aperçus orphelins (souris partie sans sortie vue) : fermés.
        fermerApercus()
        oublierPastilleSurvolee()
        ignorerJusquaSortie = false
        if survol != nil, verificationSortie == nil {
            sortir()
        }
        ramenerBarreDefilee()
        appliquerDispositionDifferee()
    }

    /// Clic sur une pastille : on reste sur ce bureau, le focus va à sa fenêtre la plus en avant.
    /// `garderSelection` : une action d'un groupe, qui ne vide pas la sélection.
    func cliquer(identifiant: String, index: Int, focus: Bool = true, garderSelection: Bool = false) {
        // Pendant une opération, aucun changement de bureau : ni clic, ni menu « Aller au bureau », ni
        // VoiceOver, ni le filet de la fenêtre de la barre.
        guard !refuserPendantOperation(), let barre = barres[identifiant], index < barre.contenus.count,
              !barre.contenus[index].horsRangee
        else {
            if let contenu = barres[identifiant]?.contenus[safe: index], contenu.ecranAutre != nil {
                cliquerAutreEcran(contenu)
            }
            return
        }
        // Un clic sur une pastille abandonne la décision d'un clic sur un logo groupé encore en attente.
        groupesBarres.decisionClic?.cancel()
        groupesBarres.decisionClic = nil
        let cible = barre.contenus[index].bureau
        noter(.clic, "pastille \(index) de \(identifiant) : bureau \(cible)")
        noterClicAvantFermetures()
        // Les mises au premier plan en attente sont abandonnées, ainsi que le focus différé d'un clic
        // précédent ; celle d'un clic sur un logo est demandée juste après, avec le jeton lu ici.
        dependances.actions.annulerPremiersPlansEnAttente()
        let jeton = dependances.actions.jetonPremierPlan
        focusDiffere?.cancel()
        focusDiffere = nil
        // Un clic (ou son équivalent : aperçu, menu, VoiceOver) vide la sélection ; la disposition est
        // reprise après le clic.
        if !garderSelection {
            viderSelection(redisposer: false)
        }
        retenir(cible, ecran: identifiant)
        // Les pastilles peuvent glisser sous la souris : plus de prévisualisation avant la sortie de la barre.
        ignorerJusquaSortie = true
        verificationSortie?.cancel()
        verificationSortie = nil
        finirSurvol(pourUnClicSur: identifiant)
        barre.panel.vue.oublierSurvol()
        fermerApercus()
        dependances.bascule.aller(vers: cible, ecran: identifiant)
        colorer()
        let ecran = barre.ecran
        let focaliseur = dependances.focaliseur
        if focus {
            // Vérifié deux fois : le changement de bureau peut arriver un peu après. Avec le jeton de ce
            // clic : le clic suivant l'abandonne (et annule cette tâche).
            let attendre = dependances.attendre
            focusDiffere = Task {
                for delai in [150, 300] {
                    do {
                        try await attendre(.milliseconds(delai))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    focaliseur.donner(ecran: ecran, bureau: cible, jeton: jeton)
                }
            }
        }
        // Menus et icônes mesurés une fois l'app du bureau au premier plan, puis un seul mouvement.
        apres(.milliseconds(220)) { [weak self] in
            guard let self else { return }
            dependances.miseEnPage.mesurerTout()
            // Pastilles et logos réordonnés après le clic : seulement quand la souris quitte la barre.
            rafraichir(force: true, deFond: true)
        }
    }

    /// Logo du bureau retenu ou visité : valide le bureau et met cette fenêtre au premier plan ; un logo
    /// groupé y met tout son groupe d'un coup (`premierPlanGroupe`). Ailleurs, le clic vaut pour la
    /// pastille.
    func cliquerLogo(identifiant: String, index: Int, fenetre id: CGWindowID) {
        guard !refuserPendantOperation(), let barre = barres[identifiant], index < barre.contenus.count else {
            return
        }
        let contenu = barre.contenus[index]
        let app = contenu.fenetres.first { $0.id == id }?.bundle ?? "?"
        noter(.clic, "logo de la fenêtre \(id) (\(app)), pastille \(index) de \(identifiant)")
        if contenu.etagere {
            contenu.fenetres.first { $0.id == id }.map(ouvrirDepuisEtagere)
            return
        }
        // Une fenêtre de l'app est demandée : l'app, qui attendait d'être quittée depuis l'étagère, sert encore.
        annulerFermeture(app: app)
        if let icone = contenu.placees[id] {
            ouvrirPlacee(icone, identifiant: identifiant, index: index)
            return
        }
        // Fenêtre réduite, « Rester ici » : rouverte sur son bureau sans y aller (le survol revient au départ).
        if contenu.reduites.contains(id), reglages.rouvrirReduite == .resterIci,
           let fenetre = contenu.fenetres.first(where: { $0.id == id })
        {
            dependances.actions.rouvrirSurPlace(fenetre)
            return
        }
        if contenu.ecranAutre != nil {
            contenu.fenetres.first { $0.id == id }.map { rejoindreEtAfficher($0, bureau: contenu.bureau) }
            return
        }
        // « Logos des autres bureaux actifs » : un clic amène la fenêtre de n'importe quelle pastille ;
        // sinon, seulement celle du bureau courant (le bureau visité par le survol n'en fait pas partie).
        let cliquable = contenu.bureau == bureauCourant(identifiant) || reglages.logosAutresBureauxActifs
        guard cliquable, let fenetre = contenu.fenetres.first(where: { $0.id == id }) else {
            cliquer(identifiant: identifiant, index: index)
            return
        }
        if let membres = contenu.cycle(de: fenetre, sans: fermetures.estompees),
           etatGroupes.groupe(de: fenetre.id) == nil
        {
            cyclerReunie(fenetre, membres: membres, identifiant: identifiant, index: index)
            return
        }
        // Une autre icône : le clic suivant sur une icône réunie ne part plus de sa dernière demande.
        if contenu.cycle(de: fenetre) == nil {
            groupesBarres.cycleReunies?.demandee = nil
        }
        afficherOuGroupe(fenetre, identifiant: identifiant, index: index)
    }

    /// Une fenêtre groupée amène tout son groupe (celle de gauche devant, avec le focus ; `enTete` :
    /// celle-ci devant, avec le focus, pour une miniature de l'aperçu groupé) ; une autre passe seule au
    /// premier plan (`afficher`). Comme pour un logo seul, la sélection est vidée.
    func afficherOuGroupe(_ fenetre: Fenetre, identifiant: String, index: Int, enTete: Bool = false) {
        guard let groupe = etatGroupes.groupe(de: fenetre.id),
              let bureau = barres[identifiant]?.contenus[safe: index]?.bureau
        else {
            afficher(fenetre, identifiant: identifiant, index: index)
            return
        }
        // Le bureau est validé tout de suite, comme pour tout clic (la sélection est vidée, sans redisposer
        // sous la souris) : la souris qui sort ou passe sur une autre pastille pendant la décision ne perd
        // pas le clic, et la décision ne change plus de bureau (ni aller-retour).
        guard !refuserPendantOperation() else { return }
        // Ordre des logos tel qu'on le voit au clic : le survol finit ici, et la barre peut se redisposer
        // (usage récent) avant la fin de la décision.
        let logos = logosGaucheADroite(identifiant)
        cliquer(identifiant: identifiant, index: index, focus: false)
        rejoindreBureau(de: fenetre, identifiant: identifiant, index: index)
        // Groupe déjà devant (ses fenêtres au-dessus de toute autre sur ce bureau, ordre de CGWindowList lu
        // hors du fil principal) : seule cette fenêtre passe en tête, ou rien si elle y est déjà. Sinon tout
        // le groupe.
        let membres = Set(groupe.ids)
        // Icônes seules : le groupe est sur son propre bureau, pas forcément l'affiché.
        let bureauGroupe = reglages(de: identifiant).contenu == .iconesSeules
            ? bureauDe(fenetre.id, ecran: identifiant) ?? bureau
            : bureau
        let duBureau = Set((dependances.index.fenetresParBureau[bureauGroupe] ?? []).map(\.id))
        let fenetres = dependances.fenetres
        // Icône réunie dans son groupe : le groupe déjà devant, clics répétés d'une fenêtre à la suivante.
        let clic = ClicLogoGroupe.Contexte(
            fenetre: fenetre,
            groupe: groupe.id,
            identifiant: identifiant,
            enTete: enTete,
            logos: logos,
            reunies: enTete ? nil : barres[identifiant]?.contenus[safe: index]?.cycle(de: fenetre),
            cle: cleCycle(fenetre, identifiant: identifiant, bureau: bureau),
            // Jeton de ce clic, lu après la validation : un clic, un geste ou une nouvelle demande l'abandonnent.
            jeton: dependances.actions.jetonPremierPlan
        )
        groupesBarres.decisionClic = Task { [weak self] in
            let (affichees, devant) = await Task.detached(priority: .userInitiated) {
                (fenetres.affichees().filter(\.estFenetreDApp), fenetres.pidAppDevant)
            }.value
            let ordre = affichees.filter { duBureau.contains($0.id) }.map(\.id)
            let premiere = affichees.first { $0.pid == fenetre.pid }?.id
            guard let self else { return }
            // Annulée, une autre décision l'a déjà remplacée ; sinon elle est finie dans tous les cas.
            if !Task.isCancelled {
                groupesBarres.decisionClic = nil
            }
            guard !Task.isCancelled, actif, dependances.actions.jetonPremierPlan == clic.jeton else { return }
            let decision = OrdreGroupes.clicSurLogoGroupe(fenetre.id, groupe: membres, ordre: ordre)
            decider(
                clic,
                decision: decision,
                lecture: ClicLogoGroupe.Lecture(ordre: ordre, devant: devant, premiere: premiere)
            )
        }
    }
}
