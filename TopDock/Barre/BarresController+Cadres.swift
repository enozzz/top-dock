import AppKit

// MARK: - Cadre des fenêtres des barres

/// Tout changement du cadre d'une fenêtre de barre passe par `placerFenetre` : la place de la barre,
/// élargie à l'ancienne place pendant un glissement, agrandie vers le bas quand la loupe est ouverte.
/// La rangée reste centrée dans la barre de menus, quelle que soit la hauteur de la fenêtre.
extension BarresController {
    /// Cadre de la fenêtre d'une barre : sur toute la hauteur de la barre de menus, jusqu'au bord
    /// haut de l'écran (la souris collée en haut est encore sur une pastille).
    static func cadre(_ disposition: DispositionBarre, ecran: Ecran) -> NSRect {
        NSRect(
            x: ecran.cadre.minX + disposition.x,
            y: ecran.cadre.maxY - ecran.hauteurBarreMenus,
            width: disposition.largeur,
            height: ecran.hauteurBarreMenus
        )
    }

    /// Cadre voulu pour la fenêtre d'une barre : affichée, remontée par le masquage automatique
    /// (`BarresController+MasquageAutomatique`).
    func cadreFenetre(_ barre: Barre) -> NSRect {
        var cadre = cadreFenetreAffichee(barre)
        cadre.origin.y += decalageMasquage(barre, cadre: cadre)
        return cadre
    }

    /// Cadre voulu pour la fenêtre d'une barre affichée, quel que soit son masquage (une bulle se place dessous).
    func cadreFenetreAffichee(_ barre: Barre) -> NSRect {
        var cadre = coupe(barre.glissement ?? barre.cadre, barre: barre)
        // Elle suit la barre de menus qui glisse : vers le haut de l'écran, soit vers les y croissants.
        cadre.origin.y += decalagesBarreMenus[barre.ecran.identifiant] ?? 0
        if barre.loupeOuverte {
            // Le haut reste en place : la fenêtre grandit par le bas.
            let hauteur = hauteurLoupe(barre)
            cadre.origin.y -= hauteur
            cadre.size.height += hauteur
        }
        if barre.loupeDemandee {
            // Et sur les côtés : la rangée étirée par la loupe en dépasse, et le logo sous la souris y reste
            // (`VagueLoupe.debordements`). Autour de la place de la barre, pas de la fenêtre d'un glissement (qui
            // couvre déjà l'ancienne fenêtre, élargie) : la marge ne s'ajoute pas deux fois.
            let (gauche, droite) = margesLoupe(barre)
            let debut = min(cadre.minX, barre.cadre.minX - gauche)
            let fin = max(cadre.maxX, barre.cadre.maxX + droite)
            cadre.origin.x = debut
            cadre.size.width = fin - debut
        }
        if let retenu = barre.cadreRetenu {
            cadre = cadre.union(retenu)
        }
        return cadre
    }

    /// Place prise de chaque côté de la fenêtre pendant la loupe : ce que la rangée étirée peut dépasser de sa
    /// place au repos, sans sortir de l'écran ni passer sur l'encoche (au bord, elle s'y étire moins et y est
    /// gardée, un peu décalée). Comme l'extension au survol, la fenêtre peut alors passer devant les menus ou les
    /// icônes,
    /// transparente : la souris est sur une pastille, et en sortir referme la loupe et la fenêtre avec elle.
    private func margesLoupe(_ barre: Barre) -> (gauche: CGFloat, droite: CGFloat) {
        let voulues = barre.panel.vue.debordementsLoupe
        let origine = barre.ecran.cadre.minX
        let zone = barre.ecran.zoneBarre(a: barre.cadre.minX - origine)
        let gauche = min(voulues.gauche.rounded(.up), barre.cadre.minX - origine - zone.lowerBound)
        let droite = min(voulues.droite.rounded(.up), origine + zone.upperBound - barre.cadre.maxX)
        return (max(0, gauche), max(0, droite))
    }

    /// La fenêtre déborde de la barre sur les côtés (glissement, loupe) : ses bords ne sont pas ceux de la barre.
    func fenetreElargie(_ barre: Barre) -> Bool {
        barre.panel.frame.minX < barre.cadre.minX || barre.panel.frame.maxX > barre.cadre.maxX
    }

    /// Bords de la barre dans sa fenêtre (abscisses depuis son bord gauche) : ceux de la fenêtre, qu'elle soit
    /// coupée (fondu) ou non, sauf là où elle s'élargit pour la loupe, qui garde les bords de la barre.
    func bordsBarre(_ barre: Barre) -> ClosedRange<CGFloat> {
        let fenetre = barre.panel.frame
        let gauche = max(0, barre.cadre.minX - fenetre.minX)
        let droite = min(fenetre.width, barre.cadre.maxX - fenetre.minX)
        return gauche <= droite ? gauche ... droite : 0 ... fenetre.width
    }

    /// Donne à la fenêtre son cadre voulu ; la rangée garde sa place à l'écran.
    func placerFenetre(_ barre: Barre) {
        let panel = barre.panel
        let cadre = cadreFenetre(barre)
        panel.vue.hauteurBarre = barre.ecran.hauteurBarreMenus
        panel.vue.fondVisible = fondFlou(barre)
        guard panel.frame != cadre || panel.vue.xFenetre.map({ $0 != cadre.minX }) == true else {
            panel.vue.bordsBarre = bordsBarre(barre)
            poserFondu(barre)
            return
        }
        defer {
            // Tout de suite (la fenêtre a bougé), puis à la fin du tour, une fois la barre rangée.
            publierZones(remplacant: barre)
            demanderZones()
            // La fenêtre a bougé : les copies en route vers ses logos les suivent.
            suivreLogosBientot()
        }
        // Décalage de la rangée et nouveau cadre dans la même transaction : ils s'affichent ensemble.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Depuis là où la rangée a été posée, pas depuis la fenêtre lue : une fenêtre déplacée sans elle (par
        // macOS, à un changement d'écrans) laissait la rangée décalée d'autant, en partie hors de la fenêtre (barre
        // coupée), jusqu'à la prochaine disposition. Et jusqu'à là où macOS l'a vraiment posée.
        let ancienne = panel.vue.xFenetre ?? panel.frame.minX
        if let posee = panel.vue.xFenetre, posee != panel.frame.minX {
            noter(
                .mesures,
                "fenêtre de \(barre.ecran.identifiant) déplacée sans la rangée : x \(panel.frame.minX) "
                    + "au lieu de \(posee)"
            )
        }
        panel.setFrame(cadre, display: true)
        panel.vue.decaler(ancienne - panel.frame.minX)
        panel.vue.xFenetre = panel.frame.minX
        panel.vue.bordsBarre = bordsBarre(barre)
        if panel.frame != cadre {
            noter(.mesures, "fenêtre de \(barre.ecran.identifiant) posée en \(panel.frame) au lieu de \(cadre)")
        }
        poserFondu(barre)
        CATransaction.commit()
    }

    /// Fond flou selon le réglage : toujours, jamais, ou seulement quand la barre (ou son glissement)
    /// passe devant les menus ou les icônes.
    func fondFlou(_ barre: Barre) -> Bool {
        switch reglages(de: barre.ecran.identifiant).fondFlou {
        case .toujours:
            return true
        case .jamais:
            return false
        case .chevauchement:
            let place = dependances.miseEnPage.place(pour: barre.ecran)
            // Au repos, la barre fondue s'arrête avant les menus et les icônes, sauf là où elle passe devant.
            let cadre = coupe(barre.glissement ?? barre.cadre, barre: barre)
            let gauche = cadre.minX - barre.ecran.cadre.minX
            let droite = cadre.maxX - barre.ecran.cadre.minX
            return gauche < place.finMenus || droite > place.largeurEcran - place.debutIcones
        }
    }

    /// Glisse vers la nouvelle disposition : la fenêtre couvre l'ancienne et la nouvelle place
    /// pendant l'animation, puis reprend la taille exacte.
    func animer(_ barre: inout Barre, vers cadreVoulu: NSRect, ignorer: Bool = true, ancrer ancrage: Bool = true) {
        let cadre = ancrage ? ancrer(&barre, vers: cadreVoulu) : cadreVoulu
        guard let disposition = barre.disposition else { return }
        let ancien = barre.panel.frame
        let gauche = min(ancien.minX, cadre.minX)
        let union = NSRect(x: gauche, y: cadre.minY, width: max(ancien.maxX, cadre.maxX) - gauche, height: cadre.height)
        barre.glissement = union
        placerFenetre(barre)
        barre.panel.vue.appliquer(
            disposition,
            contenus: barre.contenus,
            parametres: parametresMiseEnPage(de: barre.ecran.identifiant),
            decalage: cadre.minX - barre.panel.frame.minX,
            anime: true
        )
        // Disposition changée sous une souris immobile : pas de prévisualisation pendant l'animation.
        // Une souris hors de la barre (retour d'extension après la sortie) peut y revenir aussitôt.
        if ignorer, Self.contient(ancien.union(cadre), dependances.ecrans.souris) {
            barre.ignorerJusqua = Date().addingTimeInterval(0.5)
        }
        let identifiant = barre.ecran.identifiant
        barre.finAnimation = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled else { return }
            finirGlissement(identifiant)
        }
    }

    /// Fin du glissement : la fenêtre reprend la place de la barre (avec la loupe si elle est ouverte).
    func finirGlissement(_ identifiant: String) {
        guard var barre = barres[identifiant] else { return }
        barre.glissement = nil
        barre.finAnimation = nil
        placerFenetre(barre)
        barres[identifiant] = barre
        reverifierPoignee(barre)
        // Plus de glissement : les zones des pastilles remplacent la bande de la fenêtre.
        publierZones()
    }

    /// Première apparition (ou après un masquage) : en fondu.
    func montrer(_ barre: inout Barre) {
        guard barre.disposition != nil else { return }
        let panel = barre.panel
        poserSansAnimation(&barre)
        let identifiant = barre.ecran.identifiant
        GardeMasquage.journal.notice("Barre \(identifiant, privacy: .public) montrée")
        barre.loupeOuverte = false
        barre.loupeDemandee = false
        oublierRetrait(&barre)
        barre.visible = true
        // Cachée par le masquage automatique, elle revient cachée : transparente, sans clics.
        let opacite = alphaMasquage(identifiant)
        panel.ignoresMouseEvents = sourisIgnoreeMasquage(identifiant)
        // Elle arrive avec la barre de menus : c'est son glissement qui la montre, pas un fondu.
        guard decalagesBarreMenus[identifiant] == nil, opacite > 0 else {
            panel.alphaValue = opacite
            panel.orderFrontRegardless()
            return
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = animationsReduites ? 0.15 : 0.35
            panel.animator().alphaValue = opacite
        }
    }

    /// La barre prend sa disposition d'un coup, fenêtre comprise, sans rien montrer : aussi pour une barre que le
    /// masquage automatique cache, qu'aucune redisposition n'anime.
    func poserSansAnimation(_ barre: inout Barre) {
        guard let disposition = barre.disposition else { return }
        barre.glissement = nil
        barre.loupeOuverte = false
        barre.loupeDemandee = false
        oublierRetrait(&barre)
        barre.panel.vue.fermerLoupe()
        placerFenetre(barre)
        barre.panel.vue.appliquer(
            disposition,
            contenus: barre.contenus,
            parametres: parametresMiseEnPage(de: barre.ecran.identifiant),
            decalage: decalageRangee(barre),
            anime: false
        )
    }

    /// Disparition en fondu. Remontrée avant la fin du fondu, la barre reste affichée. Sans fondu : elle est
    /// déjà sortie de l'écran avec la barre de menus.
    func cacher(_ barre: inout Barre, fondu: Bool = true) {
        guard barre.visible else { return }
        barre.visible = false
        barre.panel.vue.poignee = nil
        fermerApercus(sur: barre.ecran.identifiant)
        // VoiceOver oublie la barre cachée ; à son retour, sa disposition lui est signalée.
        barre.panel.vue.cacherAccessibilite()
        demanderZones()
        barre.disposition = nil
        barre.finAnimation?.cancel()
        barre.finAnimation = nil
        barre.glissement = nil
        barre.loupeOuverte = false
        barre.loupeDemandee = false
        oublierRetrait(&barre)
        barre.panel.vue.fermerLoupe()
        let panel = barre.panel
        let identifiant = barre.ecran.identifiant
        // Masquage automatique : elle reviendra cachée.
        masquageAvecLaBarre(identifiant, vue: panel.vue)
        guard fondu else {
            panel.alphaValue = 0
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = animationsReduites ? 0.15 : 0.35
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                if let barre = self?.barres[identifiant], barre.panel === panel, barre.visible {
                    return
                }
                panel.orderOut(nil)
            }
        }
    }

    /// Extension au survol : tout ce qui était coupé s'affiche en entier (réglage « Étendre au survol ») et le bouton
    /// « + » apparaît à droite des bureaux de l'écran survolé ; la pastille sous la souris ne bouge pas.
    func etendre(identifiant: String, ancre: Int) {
        // Sous Mission Control, la fenêtre de la barre garde son cadre (`BarresController+MissionControl`).
        guard !survolSousMissionControl else { return }
        let bureauAncre = barres[identifiant]?.contenus[safe: ancre]?.bureau
        let horsRangee = barres[identifiant]?.contenus[safe: ancre]?.horsRangee == true
        let revelee = revelerBureaux(identifiant: identifiant)
        let devant = revelerAutresEcrans(identifiant: identifiant)
        let gardees = revelerGardees(identifiant: identifiant) || devant != nil
        guard let barre = barres[identifiant], barre.visible, let disposition = barre.disposition else { return }
        // La pastille sous la souris après les révélations ; une pastille hors rangée (étagère, autre écran) se
        // retrouve par son bureau, la révélation des bureaux rendant le rang du bureau courant.
        let ancre = horsRangee ? barre.contenus.firstIndex { $0.bureau == bureauAncre } ?? ancre
            : (revelee ?? ancre) + (devant ?? 0)
        let parametres = parametresMiseEnPage(de: identifiant)
        let logos = barre.contenus.map(\.fenetres.count)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        let bouton = rangAjout(barre.contenus, barre: identifiant)
        let priorites = prioritesExtension(barre.contenus, ecran: identifiant)
        // Logos coupés : ils s'affichent en entier et le « + » vient avec (un seul glissement). Pastilles révélées
        // seules : de même (`appliquerRevelation`). Rien ne glisse : le « + » n'apparaît qu'après une courte pause du
        // survol (pas de glissement à chaque passage de la souris).
        guard reglages.extensionAuSurvol,
              let logosEtendus = parametres.etendre(
                  disposition,
                  logos: logos,
                  ancre: ancre,
                  largeurEcran: zone.upperBound,
                  debut: zone.lowerBound,
                  priorites: priorites
              )
        else {
            if revelee != nil || gardees {
                appliquerRevelation(disposition, identifiant: identifiant, ancre: ancre, bouton: bouton)
            } else if bouton != nil {
                differerBoutonAjout(identifiant: identifiant)
            }
            return
        }
        let etendue = bouton.flatMap { rang in
            parametres.etendre(
                disposition,
                logos: logos,
                ancre: ancre,
                largeurEcran: zone.upperBound,
                debut: zone.lowerBound,
                boutonAjout: rang,
                priorites: priorites
            )
        } ?? logosEtendus
        appliquerExtension(etendue, identifiant: identifiant)
    }

    /// « Courant seul, les autres au survol » (réglage, ou barre repliée faute de place) : au début d'un
    /// survol, la barre reçoit les pastilles de tous les bureaux, celle du bureau courant à sa place (ses logos ne
    /// bougent pas sous la souris).
    /// Rend l'index de cette pastille dans la nouvelle rangée, `nil` si rien n'est révélé (la
    /// disposition n'est pas encore appliquée : `etendre` le fait, avec l'extension s'il y en a une).
    private func revelerBureaux(identifiant: String) -> Int? {
        guard var barre = barres[identifiant], barre.visible,
              reglages(de: identifiant).bureauxMontres == .courantPuisTousAuSurvol || barre.repliee,
              barre.contenus.count(where: { !$0.horsRangee }) == 1, barre.contenus.first?.horsRangee == false,
              let courant = barre.contenus.first?.bureau,
              let disposition = barre.disposition,
              let bureaux = dependances.espaces.lire().pour(identifiant)
        else {
            return nil
        }
        // L'étagère et les pastilles des autres écrans restent au bout de la rangée révélée. Sans la place de tous
        // les bureaux : ceux qui tiennent, les plus proches du bureau courant ; le défilement amène les autres.
        let rangee = contenus(bureaux, affiche: courant, tousLesBureaux: true, ecran: identifiant)
        let parametres = parametresMiseEnPage(de: identifiant)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        guard let rangComplet = rangee.firstIndex(where: { $0.bureau == courant }),
              let tenus = parametres.bureauxRevelables(
                  disposition,
                  nombre: rangee.count,
                  rang: rangComplet,
                  zone: zone
              )
        else {
            return nil
        }
        let montres = Array(rangee[tenus])
        let rang = rangComplet - tenus.lowerBound
        let tous = montres + barre.contenus.filter(\.horsRangee)
        guard let revelee = parametres.reveler(
            disposition,
            logos: montres.map(\.fenetres.count),
            rang: rang,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound
        )
        else {
            return nil
        }
        barre.contenus = tous
        barre.disposition = revelee
        barres[identifiant] = barre
        return rang
    }

    /// Donne à la barre sa disposition étendue, en glissant.
    func appliquerExtension(_ etendue: DispositionBarre, identifiant: String, ancrer: Bool = true) {
        guard var barre = barres[identifiant], barre.visible else { return }
        commencerMesurePlus(etendue, identifiant: identifiant)
        barre.finAnimation?.cancel()
        if etendue.boutonAjout != nil {
            // Grisé d'après l'écran de ses bureaux, quel que soit le chemin qui l'amène (pause, extension des
            // logos, défilement, passage à un autre écran).
            griserBoutonAjout(
                barre,
                ecran: Self.ecranDuBouton(barre.contenus, disposition: etendue, barre: identifiant)
            )
        }
        barre.disposition = etendue
        barre.cadre = Self.cadre(etendue, ecran: barre.ecran)
        animer(&barre, vers: barre.cadre, ignorer: false, ancrer: ancrer)
        barres[identifiant] = barre
    }

    /// Place sous la barre pour la loupe et la bulle (`demande`), ou pour la pastille tenue sous les aperçus
    /// ouverts (`tenue`, `nil` : celle de la vue) : elle ne bloque jamais les clics le reste du temps.
    func agrandir(identifiant: String, _ demande: Bool, tenue: Bool? = nil) {
        guard var barre = barres[identifiant], barre.visible else { return }
        defer { suivreSourisLoupe() }
        let demandee = barre.loupeDemandee
        barre.loupeDemandee = demande
        let ouvrir = demande || tenue ?? (barre.panel.vue.pastilleTenue != nil)
        if (barre.loupeOuverte && !ouvrir) || (demandee && !demande) {
            retenirCadre(&barre)
        } else if (!barre.loupeOuverte && ouvrir) || (!demandee && demande) {
            barre.finRetrait?.cancel()
            barre.finRetrait = nil
            barre.cadreRetenu = nil
        }
        guard barre.loupeOuverte != ouvrir else {
            barres[identifiant] = barre
            // Déjà ouverte pour la pastille tenue : la loupe de la souris élargit ou rend les côtés.
            if demandee != demande {
                placerFenetre(barre)
            }
            return
        }
        if ouvrir, mesurePlus.active {
            let vue = barre.panel.vue
            mesureLoupe.commencer(
                ecran: identifiant,
                vue: vue,
                largeurs: { [weak vue] in vue?.largeursLoupe() ?? [:] },
                lire: { [weak vue] in vue?.ecartsLoupe() }
            )
        }
        barre.loupeOuverte = ouvrir
        placerFenetre(barre)
        barres[identifiant] = barre
        barreRedimensionnee(identifiant)
    }

    /// Place sous la barre pour la loupe et la bulle : logo agrandi au maximum du réglage, puis la bulle,
    /// sauf quand elle est masquée (panneau des aperçus ouvert sous cette barre, ou `avecBulle` faux).
    func hauteurLoupe(_ barre: Barre, avecBulle: Bool = true) -> CGFloat {
        Loupe.hauteurSousBarre(
            parametres: parametresMiseEnPage(de: barre.ecran.identifiant),
            agrandissement: agrandissementLoupe(barre.ecran.identifiant),
            hauteurBarre: barre.cadre.height,
            echelle: barre.panel.backingScaleFactor,
            avecBulle: avecBulle && !barre.panel.bulleMasquee
        )
    }

    /// Agrandissement de la loupe sur cet écran ; 1 sans loupe : la pastille tenue sous les aperçus ne
    /// descend pas, et le panneau s'ouvre juste sous la barre.
    func agrandissementLoupe(_ identifiant: String) -> CGFloat {
        reglages(de: identifiant).loupe ? reglages.agrandissementLoupe : 1
    }

    /// Fenêtre d'une barre, créée à son cadre et reliée au contrôleur.
    func nouveauPanneau(_ identifiant: String, cadre: NSRect) -> BarrePanel {
        let panel = BarrePanel(ressorts: ressorts, cadre: cadre)
        let vue = panel.vue
        let actions = dependances.actions
        let fenetres = dependances.fenetres
        vue.icone = { actions.icone($0) }
        vue.titre = { [weak self] fenetre in
            // Icône réunie : « Safari, 3 fenêtres ».
            if let reunie = self?.barres[identifiant]?.contenus.lazy.compactMap({ $0.reunies[fenetre.id] }).first {
                return TextesAccessibilite.reunie(app: self?.nomApp(fenetre) ?? fenetre.bundle, nombre: reunie.count)
            }
            let titre = fenetres.titres([fenetre.id])[fenetre.id] ?? ""
            return titre.isEmpty ? self?.nomApp(fenetre) ?? fenetre.bundle : titre
        }
        vue.agrandissement = { [weak self] agrandir in self?.agrandir(identifiant: identifiant, agrandir) }
        // Les tests lisent les cadres d'arrivée sans horloge d'images (le chemin : `LissageLoupeTests`).
        vue.loupeLissee = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        vue.monteeLoupe = { [weak self] bilan in self?.noter(.survol, "loupe de \(identifiant) : \(bilan)") }
        vue.entree = { [weak self] index in self?.entrer(identifiant: identifiant, index: index) }
        vue.sortie = { [weak self] in self?.quitterPastille() }
        vue.sortieIgnoreeSignalee = { [weak self] in self?.surveillerSouris() }
        vue.defilement = { [weak self] delta in self?.defiler(identifiant: identifiant, delta: delta) }
        vue.zonesChangees = { [weak self] in
            self?.demanderZones()
            self?.suivreLogosBientot()
        }
        vue.clic = { [weak self] index in self?.cliquerPastilleGeste(identifiant: identifiant, index: index) }
        vue.clicLogo = { [weak self] index, fenetre in
            self?.cliquerLogoGeste(identifiant: identifiant, index: index, fenetre: fenetre)
        }
        vue.clicPrioritaire = { [weak self] index, fenetre, enHaut in
            self?.cliquerEnPriorite(identifiant: identifiant, index: index, fenetre: fenetre, enHaut: enHaut) ?? false
        }
        vue.clicDroit = { [weak self] index, fenetre, evenement in
            self?.ouvrirMenu(identifiant: identifiant, index: index, fenetre: fenetre, evenement: evenement)
        }
        brancherApercus(panel, identifiant: identifiant)
        brancherBoutonAjout(vue, identifiant: identifiant)
        brancherAccessibilite(vue, identifiant: identifiant)
        brancherSelection(vue, identifiant: identifiant)
        brancherRangementAccessible(vue, identifiant: identifiant)
        brancherGroupes(vue, identifiant: identifiant)
        suivreApparence(vue, identifiant: identifiant)
        return panel
    }
}
