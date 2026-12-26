import AppKit

// MARK: - Aperçus des fenêtres

/// Branchement des aperçus (`Apercus`) sur les barres : survol des logos, souris sur le panneau des
/// miniatures (le survol de la barre continue), clics interceptés, zones publiées, et fermeture quand
/// la barre de l'écran se cache ou que les fenêtres changent.
extension BarresController {
    /// Ce dont les aperçus ont besoin, tiré des dépendances des barres (`nil` sans captures).
    func dependancesApercus() -> DependancesApercus? {
        guard let captures = dependances.captures else { return nil }
        return DependancesApercus(
            captures: captures,
            fenetres: dependances.fenetres,
            actions: dependances.actions,
            apparence: dependances.apparence,
            ecrans: dependances.ecrans,
            ressorts: ressorts,
            bureauAffiche: { [weak self] ecran, bureau in self?.bureauAfficheOuVu(ecran, bureau) ?? false },
            mouvementsSouris: dependances.sourisApercus ?? SourisSysteme(),
            murSouris: dependances.murSouris,
            attendre: dependances.attendre,
            molette: molette
        )
    }

    /// Crée les aperçus (à la création du contrôleur ; les tests en passent d'autres dépendances).
    func brancherApercus(_ choisies: DependancesApercus? = nil) {
        apercus?.fermer()
        apercus?.arreterRelais()
        guard let dependancesApercus = choisies ?? dependancesApercus().map(avecBarreMenusRetenue) else { return }
        let apercus = Apercus(dependances: dependancesApercus)
        apercus.clic = { [weak self] fenetre, identifiant, bureau in
            self?.cliquerApercu(fenetre, identifiant: identifiant, bureau: bureau)
        }
        apercus.clicBureau = { [weak self] place, identifiant in
            self?.cliquerBureauApercu(place, identifiant: identifiant)
        }
        apercus.clicDroit = { [weak self] fenetre, identifiant, bureau, point in
            self?.menuApercu(fenetre, identifiant: identifiant, bureau: bureau, point: point)
        }
        apercus.clicMilieu = { [weak self] fenetre, identifiant, bureau in
            self?.cliquerMilieuApercu(fenetre, identifiant: identifiant, bureau: bureau) ?? false
        }
        apercus.sortie = { [weak self] in self?.quitterApercus() }
        apercus.edition = { [weak self] groupe, identifiant, cadre in
            self?.renommerGroupe(groupe, identifiant: identifiant, pres: cadre)
        }
        apercus.changement = { [weak self] in self?.apercusChanges() }
        apercus.visiterBureau = { [weak self] bureau, ecran in self?.visiterBureau(bureau, ecran: ecran) }
        apercus.finirVisite = { [weak self] resteSur in self?.finirVisite(resteSur: resteSur) }
        apercus.bureauSuivi = { [weak self] bureau in self?.suivreBureauApercus(bureau) }
        apercus.logosBarre = { [weak self] logo in self?.logosBarre(logo) }
        apercus.contenuBureau = { [weak self] ecran, bureau in self?.contenuBureau(ecran: ecran, bureau: bureau) }
        apercus.logoFenetre = { [weak self] ecran, bureau, id in
            self?.logoFenetre(ecran: ecran, bureau: bureau, fenetre: id)
        }
        apercus.cacherLogos = { [weak self] logo, ids, cache, anime in
            self?.cacherLogosAlignes(logo, ids, cache, anime: anime)
        }
        apercus.journal = { [weak self] texte in self?.noter(.survol, texte) }
        apercus.cotesAttente = { [weak self] logo in self?.cotesEnAttente(logo) ?? [] }
        apercus.faireEntrer = { [weak self] in self?.faireEntrerApercus() ?? false }
        apercus.faireDeLaPlace = { [weak self] logo in self?.faireDeLaPlace(logo) ?? false }
        apercus.pastilleBarre = { [weak self] logo in self?.cadrePastille(logo) }
        apercus.rangerSousLaBarre = { [weak self] identifiant in self?.rangerApercusSousLaBarre(identifiant) }
        apercus.accueilRepris = { [weak self] in self?.accueillirDansLesApercus() }
        brancherFermetures(apercus)
        apercus.reglerPour = { [weak self] apercus, logo in self?.reglerApercus(apercus, pour: logo) }
        self.apercus = apercus
    }

    /// Signale aux aperçus le logo survolé dans une barre (à la création de son panneau).
    func brancherApercus(_ panel: BarrePanel, identifiant: String) {
        panel.suiviLogos.deplacement = { [weak self] abscisse, trajet in
            guard let apercus = self?.apercus, apercus.ouverts?.ecran.identifiant == identifiant else { return }
            apercus.suivreSouris(abscisse, trajet: trajet)
        }
        panel.suiviLogos.rappel = { [weak self] index, id in
            self?.survolerLogo(identifiant: identifiant, index: index, fenetre: id)
        }
    }

    /// Le bureau de la pastille `index` est le bureau courant de cet écran (celui de départ pendant un
    /// survol) : il prend les réglages d'aperçus « Bureau courant », les autres « Autres bureaux ».
    func pastilleCourante(_ identifiant: String, _ index: Int?) -> Bool {
        index.flatMap { barres[identifiant]?.contenus[safe: $0] }.map { pastilleCourante(identifiant, $0) } ?? false
    }

    func pastilleCourante(
        _ identifiant: String,
        _ contenu: ContenuPastille,
        espaces: [BureauxEcran]? = nil
    ) -> Bool {
        // Le bureau affiché d'un autre écran est le bureau courant de cet écran-là.
        contenu.bureau == bureauCourant(contenu.ecranAutre ?? identifiant, espaces: espaces)
    }

    /// Pastille et logo sous la souris dans la barre `identifiant` (`nil` : sur aucun logo, ou sur aucune
    /// pastille). Bureau en miniature (réglage) : la pastille suffit, le logo passe sa fenêtre devant.
    func survolerLogo(identifiant: String, index: Int?, fenetre id: CGWindowID?) {
        // Hors des pastilles : le prochain survol relit les bureaux.
        if index == nil {
            espacesSurvol.oublier()
        }
        guard let apercus, !tirageEnCours else { return }
        // Mission Control montre déjà chaque bureau et ses fenêtres ; la pastille tenue sous les aperçus changerait le
        // cadre de la barre (`BarresController+MissionControl`).
        guard !survolSousMissionControl else {
            apercus.survoler(nil, loupe: false)
            return
        }
        let courant = pastilleCourante(identifiant, index)
        // L'étagère n'a pas d'aperçus : ses icônes sont des apps sans fenêtre (une fenêtre fermée non plus).
        if let index, let contenu = barres[identifiant]?.contenus[safe: index],
           contenu.etagere || id.map({ sansApercu($0, contenu, courant: courant) }) == true
        {
            guard id.map(apercus.resterOuverts(sur:)) != true else { return }
            apercus.survoler(nil, loupe: false)
            return
        }
        // Une rangée d'icônes seules n'a pas de pastille à montrer en miniature.
        if reglages.reglagesApercus(courant: courant).mode == .bureau
            && reglages(de: identifiant).contenu != .iconesSeules
            || bureauVideEnApercu(identifiant, index: index, fenetre: id, courant: courant)
        {
            survolerPastilleApercu(identifiant: identifiant, index: index, fenetre: id)
            return
        }
        // Ni pendant une opération, ni pendant un appui retenu (un appui long et immobile n'ouvre pas les
        // miniatures), ni pendant un geste.
        let propres = reglages(de: identifiant)
        guard actif, propres.apercus, propres.logosAffiches, !apercusVerrouilles(fenetre: id), !menuOuvert,
              !glissementFenetreEnCours(), !selectionFigee, !operationExclusive, !geste.decideur.attendRelachement,
              let index, let id, let barre = barres[identifiant], barre.visible, index < barre.contenus.count,
              let fenetre = barre.contenus[index].fenetres.first(where: { $0.id == id }),
              // Bureau courant ou autre bureau : chacun ses réglages.
              propres.apercusPermis(courant: courant)
        else {
            apercus.survoler(nil, loupe: false)
            return
        }
        reglerApercus(apercus, courant: courant)
        let profil = reglages.reglagesApercus(courant: courant)
        var survole = LogoSurvole(
            ecran: barre.ecran,
            contenu: barre.contenus[index],
            fenetre: fenetre,
            ancre: ancreApercu(id, contenu: barre.contenus[index], barre: barre, profil: profil),
            haut: hautApercus(barre),
            pont: barre.cadre.minY,
            groupe: profil.quoi == .toutes ? nil : apercuGroupe(id, barre: barre),
            ecartMax: hauteurLoupe(barre, avecBulle: false),
            appVisee: fenetre.bundle,
            quoi: profil.quoi
        )
        rangerAilleurs(&survole, barre: barre, profil: profil)
        apercus.survoler(survole, loupe: barre.panel.vue.loupeActive)
    }

    /// Fenêtres de l'icône, bureaux côte à côte : une pastille vide n'a pas de logo, son fond ouvre la rangée.
    private func bureauVideEnApercu(
        _ identifiant: String,
        index: Int?,
        fenetre id: CGWindowID?,
        courant: Bool
    ) -> Bool {
        let profil = reglages.reglagesApercus(courant: courant)
        guard id == nil, bureauxVidesEnRangee(identifiant, profil: profil),
              let contenu = index.flatMap({ barres[identifiant]?.contenus[safe: $0] }), !contenu.etagere
        else {
            return false
        }
        return contenu.fenetres.isEmpty && fenetresAvecReduites(contenu.bureau).isEmpty
    }

    /// Les fenêtres d'ailleurs d'un logo, à leur place dans l'ordre des bureaux.
    func rangerAilleurs(_ survole: inout LogoSurvole, barre: Barre, profil: ReglagesApercus) {
        let identifiant = barre.ecran.identifiant
        let ici = survole.contenu
        let ailleurs = fenetresAilleurs(
            survole.fenetre,
            contenu: ici,
            ecran: identifiant,
            profil: profil,
            app: survole.appVisee,
            espaces: espacesDuSurvol
        )
        survole.ailleurs = ailleurs
        let ecran = ici.ecranAutre ?? identifiant
        survole.ailleursAvant = ailleursAvant(ailleurs, bureau: ici.bureau, ecran: ecran, espaces: espacesDuSurvol)
        // Plusieurs fenêtres : les groupes parmi elles, de ce bureau comme d'ailleurs, suivent le réglage.
        inclure(ailleurs, dans: &survole, barre: barre, profil: profil)
    }

    /// Abscisse sous laquelle placer l'aperçu : la souris ; le groupe seul en un cadre, le centre de
    /// l'ensemble de ses logos, quel que soit celui survolé.
    private func ancreApercu(
        _ id: CGWindowID,
        contenu: ContenuPastille,
        barre: Barre,
        profil: ReglagesApercus
    ) -> CGFloat {
        let souris = dependances.ecrans.souris.x
        guard profil.quoi != .toutes, profil.groupes == .cadre,
              let groupe = apercuGroupe(id, barre: barre)
        else {
            return souris
        }
        let vue = barre.panel.vue
        let centres = groupe.fenetres.compactMap { membre -> CGFloat? in
            vue.cadreReposLogo(membre.fenetre.id, bureau: contenu.bureau).map { cadre in
                barre.panel.convertToScreen(vue.convert(cadre, to: nil)).midX
            }
        }
        return centres.isEmpty ? souris : centres.reduce(0, +) / CGFloat(centres.count)
    }

    /// L'écran passe sur ce bureau le temps d'un aperçu en taille réelle ; une visite déjà en cours sur cet
    /// écran garde son bureau de départ. Rien si la fenêtre est déjà sur le bureau affiché.
    private func visiterBureau(_ bureau: UInt64, ecran: String) {
        if visiteApercu?.ecran != ecran {
            finirVisite(resteSur: nil)
            let affiche = survol?.ecran == ecran ? survol?.vu
                : visiteAutreEcran?.ecran == ecran ? visiteAutreEcran?.vu
                : dependances.espaces.lire().pour(ecran).map { bureauAffiche(ecran, actif: $0.actif) }
            guard let affiche, affiche != bureau else { return }
            visiteApercu = (ecran, affiche)
        }
        noter(.survol, "aperçu en taille réelle : \(ecran) sur le bureau \(bureau)")
        aller(vers: bureau, ecran: ecran)
    }

    /// Fin de la visite : l'écran revient à son bureau de départ, sauf `resteSur`, où un clic va.
    private func finirVisite(resteSur: String?) {
        // Un clic dans les aperçus sur l'écran visité depuis une pastille d'un autre écran : il y reste.
        if let resteSur, visiteAutreEcran?.ecran == resteSur {
            visiteAutreEcran = nil
        }
        guard let visite = visiteApercu else { return }
        visiteApercu = nil
        if visite.ecran != resteSur {
            aller(vers: visite.origine, ecran: visite.ecran)
        }
    }

    private func aller(vers bureau: UInt64, ecran: String) {
        if survol?.ecran == ecran {
            survol?.vu = bureau
        }
        if visiteAutreEcran?.ecran == ecran {
            visiteAutreEcran?.vu = bureau
        }
        retenir(bureau, ecran: ecran)
        dependances.bascule.aller(vers: bureau, ecran: ecran)
    }

    /// Réglages lus par les aperçus à chaque survol, ceux du bureau courant ou des autres bureaux.
    func reglerApercus(_ apercus: Apercus, courant: Bool) {
        let profil = reglages.reglagesApercus(courant: courant)
        apercus.delai = TimeInterval(reglages.delaiApercus)
        apercus.delais = reglages.delaisApercus
        apercus.tailleReelle = profil.tailleReelle
        apercus.tailleReelleSurSonBureau = profil.tailleReelleSurSonBureau
        apercus.bureauTailleReelle = profil.bureauTailleReelle
            && reglages.visiteBureauPossible(courant: courant, ecrans: Array(barres.keys))
        apercus.languette = profil.languette
        apercus.forceMur = profil.forceMur
        apercus.superposition = profil.superposition
        apercus.taille = profil.taille
        apercus.memeApp = profil.memeApp
        apercus.sansClic = reglages.optionsSansClic
        apercus.fermeAussitot = reglages.momentFermeture == .aussitot
        apercus.alignerIcones = profil.iconesAlignees
        apercus.loupeIcones = profil.loupeIconesPosees
        apercus.visee = profil.visee
        apercus.groupesCoteACote = profil.groupes == .coteACote
        // Pour les deux réglages, une seule profondeur d'encoche et une seule taille de captures (pas d'oubli d'une
        // pastille à l'autre ; un bureau en miniature agrandit ses fenêtres, ses captures sont plus grandes).
        let profils = [true, false].map(reglages.reglagesApercus(courant:))
        apercus.loupeBureauxMax = profils.compactMap(\.visee.loupeBureaux).max()
        dependances.captures?.echelleMiniatures = profils
            .map { $0.taille * ($0.mode == .bureau || $0.bureauxCoteACote ? 2 : 1) }.max() ?? 1
    }

    /// Souris sur une barre, ou sur le panneau des miniatures (ou entre les deux).
    func sourisSurBarreOuApercus() -> Bool {
        sourisSurUneBarre() || sourisSurApercus()
    }

    func sourisSurApercus() -> Bool {
        apercus?.contient(dependances.ecrans.souris) == true
    }

    func fermerApercus() {
        apercus?.fermer()
    }

    /// La barre de cet écran se cache ou s'en va : ses aperçus aussi, et une ouverture qui attendait
    /// son délai pour un logo de cette barre.
    func fermerApercus(sur identifiant: String) {
        apercus?.oublierRepere(sur: identifiant)
        guard let apercus,
              apercus.ouverts?.ecran.identifiant == identifiant || apercus.logo?.ecran.identifiant == identifiant
        else {
            return
        }
        apercus.logo = nil
        apercus.desaligner(anime: false)
        apercus.fermer()
    }

    /// Fenêtres qui existent selon l'index : sur un bureau, réduites, ou secondaires rattachées à un logo.
    var fenetresOuvertes: Set<CGWindowID> {
        let index = dependances.index
        return Set(index.fenetresParBureau.values.joined().map(\.id))
            .union(index.fenetresReduites.values.joined().map(\.id))
            .union(index.secondaires.values.joined().map(\.id))
    }

    /// Les pastilles ont pu changer (fenêtre fermée, app quittée) : les miniatures suivent, et les
    /// captures des fenêtres disparues sont oubliées, même panneau ouvert.
    func actualiserApercus() {
        // Captures et noms des fenêtres disparues oubliés, seulement quand l'index a changé : rien n'est refait à
        // chaque coloration. Les fenêtres réduites gardent leur dernière capture (macOS ne les capture plus) : leurs
        // aperçus la montrent, marquée ancienne. Les fenêtres secondaires gardent aussi la leur (dans l'aperçu de leur
        // app). Comparé sans l'ordre : un changement de récence ne jette aucune capture en attente.
        let ouvertes = fenetresOuvertes.union(fermetures.parties)
        if ouvertes != capturesGardees {
            capturesGardees = ouvertes
            dependances.captures?.garder(ouvertes)
            let index = dependances.index
            let fenetres = [index.fenetresParBureau, index.fenetresReduites].flatMap { $0.values.joined() }
                + index.secondaires.values.joined()
            nomsApps.garder(Set(fenetres.map(\.pid)))
        }
        guard let apercus else { return }
        // Réglages changés (`reglages` redispose les barres) : aperçus désactivés ou logos masqués.
        let propres = apercus.ouverts.map { reglages(de: $0.ecran.identifiant) } ?? reglages
        if !propres.apercus || !propres.logosAffiches && apercus.ouverts?.groupe?.bureauEntier != true {
            apercus.fermer()
        }
        guard let ecran = apercus.ouverts?.ecran.identifiant else { return }
        guard let barre = barres[ecran], barre.visible else {
            apercus.fermer()
            return
        }
        // Souris sur la barre ou les miniatures : rien ne se réarrange sous elle (seules les fenêtres
        // fermées s'estompent) ; la prochaine ouverture repart de l'état du moment.
        apercus.actualiser(contenus: barre.contenus, ecran: ecran, fige: sourisSurBarreOuApercus(), ouvertes: ouvertes)
    }

    /// La fenêtre de la barre a changé de hauteur (loupe) : le panneau se recale dessous.
    func barreRedimensionnee(_ identifiant: String) {
        guard let barre = barres[identifiant] else { return }
        apercus?.placer(haut: hautApercus(barre), ecran: identifiant)
    }

    /// Haut du panneau sous une barre : sous la place de la pastille étendue par la loupe (sans la bulle,
    /// masquée tant que le panneau est ouvert), que la loupe soit ouverte ou non et que la pastille ait des
    /// logos ou non : le panneau est toujours à la même hauteur, juste sous elle (`Apercus.ecartBarre`).
    func hautApercus(_ barre: Barre) -> CGFloat {
        barre.cadre.minY - hauteurExtension(barre) - Apercus.ecartBarre
    }

    /// Place sous la barre de menus de la pastille étendue par la loupe et de son verre (sans loupe : la pastille au
    /// repos, qui ne déborde que de son verre) ; la fenêtre de la barre grandit d'autant pour la pastille tenue.
    func hauteurExtension(_ barre: Barre) -> CGFloat {
        hauteurLoupe(barre, avecBulle: false)
    }

    private func apercusChanges() {
        let ecran = apercus?.ouverts?.ecran.identifiant
        // Aperçus fermés, souris partie : aucune sortie de barre ne viendra plus. Au tour suivant : une
        // fermeture peut venir de `colorer`.
        if ecran == nil, pastilleSurvolee != nil, !sourisSurBarreOuApercus() {
            Task { [weak self] in
                guard let self, !sourisSurBarreOuApercus() else { return }
                oublierPastilleSurvolee()
            }
        }
        for identifiant in barres.keys {
            guard let panel = barres[identifiant]?.panel else { continue }
            // La bulle de la loupe ne passe pas devant le panneau. Avant la pastille tenue : la fenêtre
            // agrandie pour elle ne garde pas la place de la bulle.
            let masquee = identifiant == ecran
            let changee = panel.bulleMasquee != masquee
            panel.bulleMasquee = masquee
            tenirPastille(identifiant, ouverte: masquee)
            // Loupe encore ouverte (relue : la pastille relâchée a pu la fermer) : la fenêtre perd ou retrouve la
            // place de la bulle.
            if changee, let barre = barres[identifiant], barre.loupeOuverte {
                placerFenetre(barre)
            }
        }
        demanderZones()
        surveillerSouris()
        suivreSourisPassage()
    }

    /// Fenêtre de barre recréée : si les aperçus sont ouverts sous elle, elle masque la bulle et tient leur
    /// pastille, comme l'ancienne.
    func reprendreApercus(_ identifiant: String) {
        guard apercus?.ouverts?.ecran.identifiant == identifiant, let barre = barres[identifiant] else { return }
        barre.panel.bulleMasquee = true
        tenirPastille(identifiant, ouverte: true)
    }

    /// La pastille des aperçus ouverts sous cette barre reste étendue vers le bas, et la fenêtre de la barre
    /// agrandie pour elle, tant qu'ils sont ouverts : elle relie la barre au panneau.
    private func tenirPastille(_ identifiant: String, ouverte: Bool) {
        guard let barre = barres[identifiant] else { return }
        let vue = barre.panel.vue
        let tenue = ouverte ? apercus?.ouverts.flatMap { logo in
            barre.contenus.firstIndex { $0.bureau == logo.contenu.bureau && $0.ecranAutre == logo.contenu.ecranAutre }
        } : nil
        guard tenue != vue.pastilleTenue else { return }
        // La fenêtre grandit avant que la pastille descende, et rétrécit après qu'elle est remontée (`retenirCadre`).
        if tenue != nil {
            agrandir(identifiant: identifiant, barre.loupeDemandee, tenue: true)
        }
        vue.tenir(tenue)
        if tenue == nil {
            agrandir(identifiant: identifiant, barre.loupeDemandee, tenue: false)
        }
    }

    /// Clic sur une miniature : même chemin que le clic sur un logo (bureau validé, fenêtre au premier plan ; une
    /// fenêtre groupée amène tout son groupe). La pastille est retrouvée au moment du clic ; bureau disparu : rien.
    private func cliquerApercu(_ fenetre: Fenetre, identifiant: String, bureau: UInt64) {
        guard !operationExclusive, let barre = barres[identifiant], barre.visible else {
            apercus?.arreterRelais()
            return
        }
        annulerFermeture(app: fenetre.bundle)
        // Fenêtre d'ailleurs (autre écran, ou pastille repartie) : son bureau, puis elle devant. Bureau disparu : rien.
        guard let index = barre.contenus.firstIndex(where: { $0.bureau == bureau && $0.ecranAutre == nil }) else {
            rejoindreEtAfficher(fenetre, bureau: bureau, enTete: true)
            return
        }
        // Miniature d'un groupe : tout le groupe, la fenêtre cliquée devant avec le focus.
        afficherOuGroupe(fenetre, identifiant: identifiant, index: index, enTete: true)
    }

    /// Clic droit sur une miniature : le menu du logo de cette fenêtre, sous la souris ; dans une icône réunie,
    /// « Fermer la fenêtre » vise celle de la miniature.
    private func menuApercu(_ fenetre: Fenetre, identifiant: String, bureau: UInt64, point: CGPoint) {
        guard !operationExclusive, let barre = barres[identifiant], barre.visible,
              let index = barre.contenus.firstIndex(where: { $0.bureau == bureau }),
              // Une fenêtre d'icône réunie : le menu de son logo.
              let logo = barre.contenus[index].fenetres.first(where: {
                  barre.contenus[index].representees(par: $0).contains(fenetre)
              }),
              let evenement = NSEvent.mouseEvent(
                  with: .rightMouseDown,
                  location: NSPoint(x: point.x - barre.panel.frame.minX, y: point.y - barre.panel.frame.minY),
                  modifierFlags: [],
                  timestamp: ProcessInfo.processInfo.systemUptime,
                  windowNumber: barre.panel.windowNumber,
                  context: nil,
                  eventNumber: 0,
                  clickCount: 1,
                  pressure: 1
              )
        else {
            return
        }
        ouvrirMenu(identifiant: identifiant, index: index, fenetre: logo.id, evenement: evenement, cible: fenetre)
    }

    /// Les aperçus se sont refermés, souris partie : fin du survol si elle n'est plus sur une barre.
    private func quitterApercus() {
        guard !sourisSurUneBarre() else { return }
        if ignorerJusquaSortie {
            ignorerJusquaSortie = false
        }
        sortir()
    }

    /// Zone du panneau ouvert, ajoutée aux zones de l'interception si la barre de son écran est visible.
    func ajouterZonesApercus(_ zones: inout ZonesClic) {
        guard let zone = apercus?.zoneClic, barres[zone.ecran]?.visible == true else { return }
        zones.cadres.append(contentsOf: apercus?.formeClic ?? [zone.cadre])
        zones.fenetres.insert(zone.fenetre)
        if let passage = apercus?.passage {
            zones.passages.append(passage.cadre)
        }
        // Les logos alignés passent devant la barre : un appui sur elle à travers eux reste le sien.
        if apercus?.logosAlignes != nil, let icones = apercus?.iconesAlignees, icones.isVisible {
            zones.fenetres.insert(icones.windowNumber)
        }
    }

    /// Clic intercepté sur le panneau des miniatures : vrai s'il y est traité.
    func recevoirApercus(_ clic: ClicIntercepte) -> Bool {
        // ⌘ ou ⇧ : la sélection, pas une miniature. Pendant une opération, rien n'est traité ici (un appui
        // arrête un rangement, comme ailleurs).
        clic.modificateurs.isEmpty && !operationExclusive && apercus?.recevoir(clic) == true
    }
}
