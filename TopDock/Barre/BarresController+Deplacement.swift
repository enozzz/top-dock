import AppKit

/// Barre emmenée de côté par une pastille tenue (`DecideurGeste.Etat.barre`) : elle suit la souris d'un bloc.
struct DeplacementBarre: Equatable {
    let ecran: String
    /// Abscisse de l'appui, globale.
    let depart: CGFloat
    /// Abscisse de la barre affichée à l'appui (au repos, ou étendue par un survol), depuis le bord gauche de l'écran.
    let x: CGFloat
    /// Bords de la barre au repos à l'appui, depuis le bord gauche de l'écran.
    let repos: ClosedRange<CGFloat>
    /// Déplacement permis depuis l'appui (`course(repos:affichee:place:zone:)`) : il comprend toujours 0.
    let course: ClosedRange<CGFloat>
    /// Déplacement de la barre depuis l'appui, dans `course`.
    var delta: CGFloat = 0
    /// Dernier point de la souris (coordonnées du haut).
    var point: CGPoint = .zero
    /// La barre a bougé au moins une fois : sinon, relâchée sur sa pastille, c'est encore un clic (barre en butée
    /// tirée vers son bord).
    var bougee = false
    /// Heure de la dernière image dessinée.
    var derniereImage: Date?
    /// Position retenue pour cet écran (plusieurs écrans, ou une position propre) ; décidé à l'appui : un écran
    /// débranché pendant le geste ne fait pas passer la position aux autres.
    var propre = false
    /// Plusieurs écrans à l'appui (la bulle dit « pour cet écran »).
    var plusieurs = false

    /// Relâchée à moins de `aimant` points de son départ, la barre y revient : rien n'est retenu (une barre remise
    /// « à peu près » à sa place ne passe pas en position choisie pour quelques points).
    static let aimant: CGFloat = 6

    /// La barre peut bouger d'un côté au moins.
    var mobile: Bool {
        course.lowerBound < 0 || course.upperBound > 0
    }

    /// Déplacement pour une souris à l'abscisse globale `x`.
    func delta(pour x: CGFloat) -> CGFloat {
        min(max((x - depart).rounded(), course.lowerBound), course.upperBound)
    }

    /// Déplacement permis : la barre au repos `repos` reste dans `place` (sa place, jusqu'à la marge réduite, comme
    /// une position choisie), la barre affichée `affichee` dans `zone` (la barre de menus, de son côté de l'encoche).
    /// Abscisses depuis le bord gauche de l'écran. Comprend toujours 0 : une barre déjà serrée ne saute pas. Pur.
    static func course(
        repos: ClosedRange<CGFloat>,
        affichee: ClosedRange<CGFloat>,
        place: ClosedRange<CGFloat>,
        zone: ClosedRange<CGFloat>
    ) -> ClosedRange<CGFloat> {
        let bas = max(place.lowerBound - repos.lowerBound, zone.lowerBound - affichee.lowerBound)
        let haut = min(place.upperBound - repos.upperBound, zone.upperBound - affichee.upperBound)
        return min(0, bas.rounded(.up)) ... max(0, haut.rounded(.down))
    }
}

// MARK: - Barre déplacée à la souris

/// Une pastille tenue puis emmenée de côté emmène toute la barre, comme la barre de titre d'une fenêtre :
/// sans conflit avec le reste, puisqu'une pastille ne se glisse pas. Un logo se glisse
/// toujours dans sa pastille, un bord ou un trait se tire toujours (`BarresController+Endroits`), le « + » reste un
/// bouton. La barre reste dans sa place ; pendant un survol, la barre étendue se déplace d'un bloc et le survol
/// continue. Au relâchement, sa position est retenue (`PositionBarre`, abscisse choisie) pour cet écran quand il y
/// en a plusieurs, pour tous sinon ; Échap la ramène.
extension BarresController {
    /// Un appui sur cette pastille peut emmener la barre : sans touche (⌘ et ⇧ choisissent, ⌥ garde son action),
    /// une pastille non sélectionnée (une pastille sélectionnée se range), pas sur le « + », sur une barre visible
    /// dont la place est connue et qui a de la place pour bouger (sinon la pastille reste un clic, relâchée sur
    /// elle-même).
    func barreDeplacable(_ prise: PriseGeste, clic: ClicIntercepte) -> Bool {
        guard case .pastille = prise, clic.modificateurs.isEmpty, !clic.option,
              !selection.contenu.contient(bureau: prise.bureau),
              let barre = barres[prise.ecran], barre.visible
        else {
            return false
        }
        let origine = origineHaut(barre)
        guard !barre.panel.vue.surLePlus(NSPoint(x: clic.point.x - origine.x, y: clic.point.y - origine.y)) else {
            return false
        }
        return nouveauDeplacement(ecran: prise.ecran, depart: clic.point)?.mobile ?? false
    }

    /// La pastille tenue est partie de côté : la barre suit la souris. Ce qui démarre sur la barre s'arrête (loupe,
    /// aperçus, « + » attendu) ; un survol continue, sur le bureau qu'il montre. Une sélection reste jusqu'à ce que
    /// la barre soit posée ailleurs (`poserBarre`) : ramenée (Échap, à sa place), elle n'a rien changé.
    func commencerDeplacement(_ prise: PriseGeste, depart: CGPoint, point: CGPoint) {
        let identifiant = prise.ecran
        guard let deplacement = nouveauDeplacement(ecran: identifiant, depart: depart) else {
            geste.journal.noter("barre introuvable : elle ne bouge pas")
            return
        }
        geste.deplacement = deplacement
        fermerApercus()
        outilsBureaux.apparitionAjout?.cancel()
        outilsBureaux.apparitionAjout = nil
        entreeDifferee?.cancel()
        entreeDifferee = nil
        if let barre = barres[identifiant] {
            if barre.loupeOuverte || barre.panel.vue.loupeActive {
                barre.panel.vue.fermerLoupe()
                agrandir(identifiant: identifiant, false)
            }
            // Pas de loupe pendant le déplacement (`loupeAutorisee`).
            barre.panel.vue.pastilleLoupe = nil
            barre.panel.vue.loupe.surToutes = false
            barre.panel.vue.oublierSurvol()
        }
        actualiserFondus()
        let etat = survol?.ecran == identifiant ? "au survol" : "au repos"
        let course = "\(Int(deplacement.course.lowerBound)) à \(Int(deplacement.course.upperBound))"
        geste.journal.noter("barre emmenée (course de \(course) pt)")
        noter(.geste, "barre de \(identifiant) emmenée \(etat), course de \(course) pt")
        suivreDeplacement(point)
    }

    /// Déplacement de la barre affichée, au repos ou étendue par un survol, pour un appui en `depart` (coordonnées
    /// du haut).
    private func nouveauDeplacement(ecran identifiant: String, depart: CGPoint) -> DeplacementBarre? {
        guard let barre = barres[identifiant], barre.visible, let disposition = barre.disposition,
              let place = etatZones.places[identifiant]
        else {
            return nil
        }
        let ecran = barre.ecran.cadre.minX
        // Comme la position choisie qu'il retiendra (`positionner`) : jusqu'à la marge réduite.
        let marge = min(disposition.marge, parametresMiseEnPage(de: identifiant).margeReduite)
        let gauche = place.bordGauche(marge: marge)
        let plusieurs = dependances.ecrans.ecrans.count > 1
        return DeplacementBarre(
            ecran: identifiant,
            depart: depart.x,
            x: disposition.x,
            repos: barre.cadreRepos.minX - ecran ... barre.cadreRepos.maxX - ecran,
            course: DeplacementBarre.course(
                repos: barre.cadreRepos.minX - ecran ... barre.cadreRepos.maxX - ecran,
                affichee: barre.cadre.minX - ecran ... barre.cadre.maxX - ecran,
                place: gauche ... max(gauche, place.bordDroit(marge: marge)),
                zone: barre.ecran.zoneBarre(a: disposition.x)
            ),
            point: depart,
            propre: plusieurs || reglages.surchargesEcrans[identifiant]?.position != nil,
            plusieurs: plusieurs
        )
    }

    /// La souris est en `point` : la barre la suit, au plus une image par image (`TirageEndroit.dureeImage`) :
    /// aussitôt si la dernière date d'au moins une image, sinon au bout de ce qui en reste.
    func suivreDeplacement(_ point: CGPoint) {
        guard var deplacement = geste.deplacement else { return }
        deplacement.point = point
        let delta = deplacement.delta(pour: point.x)
        let change = delta != deplacement.delta
        deplacement.delta = delta
        deplacement.bougee = deplacement.bougee || delta != 0
        geste.deplacement = deplacement
        guard change, geste.imageDeplacement == nil else { return }
        let ecoule = deplacement.derniereImage.map { horloge().timeIntervalSince($0) } ?? .infinity
        guard ecoule < TirageEndroit.dureeImage / .seconds(1) else {
            dessinerImageDeplacement()
            return
        }
        let reste = TirageEndroit.dureeImage - .seconds(max(0, ecoule))
        let attendre = dependances.attendre
        geste.imageDeplacement = Task { [weak self] in
            do {
                try await attendre(reste)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            geste.imageDeplacement = nil
            dessinerImageDeplacement()
        }
    }

    /// Une image, à son heure. Cachée entre-temps (barre de menus masquée, écran retiré) : plus rien à déplacer,
    /// le geste est oublié (la flèche revient).
    private func dessinerImageDeplacement() {
        geste.deplacement?.derniereImage = horloge()
        if !dessinerDeplacement() {
            oublierGeste("barre cachée pendant son déplacement")
        }
    }

    /// Une image : la barre affichée à l'abscisse de l'appui plus le déplacement, sans glissement. Faux : la
    /// barre n'est plus là.
    @discardableResult
    private func dessinerDeplacement() -> Bool {
        guard let deplacement = geste.deplacement, var barre = barres[deplacement.ecran], barre.visible,
              var disposition = barre.disposition
        else {
            return false
        }
        // À chaque image : l'app au premier plan peut avoir remis son propre curseur entre-temps.
        NSCursor.closedHand.set()
        let x = deplacement.x + deplacement.delta
        guard disposition.x != x else { return true }
        let pas = x - disposition.x
        disposition.x = x
        barre.disposition = disposition
        barre.cadre = Self.cadre(disposition, ecran: barre.ecran)
        // La fenêtre retenue au retour de la loupe suit aussi : la fenêtre glisse sans grandir.
        barre.cadreRetenu?.origin.x += pas
        if barre.glissement == nil, barre.finAnimation == nil, translater(barre, de: pas) {
            barres[deplacement.ecran] = barre
            return true
        }
        barre.glissement = nil
        // Un glissement en cours (logo fermé, « + ») ne finit pas en plein déplacement.
        barre.finAnimation?.cancel()
        barre.finAnimation = nil
        placerFenetre(barre)
        barre.panel.vue.appliquer(
            disposition,
            contenus: barre.contenus,
            parametres: parametresMiseEnPage(de: deplacement.ecran),
            decalage: decalageRangee(barre),
            anime: false
        )
        barres[deplacement.ecran] = barre
        // Tout de suite, une fois la rangée remise à sa place dans la fenêtre : les zones publiées par
        // `placerFenetre` la voyaient encore à l'ancienne place à l'écran.
        publierZones()
        return true
    }

    /// Toute la barre décalée de `pas` : la fenêtre glisse avec sa rangée, rien n'est redisposé ni recalculé (ni
    /// endroits, ni verre, ni VoiceOver). Faux si la fenêtre ne fait pas que glisser (sa taille change, ou elle
    /// n'est pas là où la rangée la croit) : il faut tout redisposer.
    private func translater(_ barre: Barre, de pas: CGFloat) -> Bool {
        let panel = barre.panel
        let cadre = cadreFenetre(barre)
        guard let posee = panel.vue.xFenetre, posee == panel.frame.minX, cadre.size == panel.frame.size,
              cadre.minY == panel.frame.minY, cadre.minX == posee + pas
        else {
            return false
        }
        panel.vue.fondVisible = fondFlou(barre)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(cadre, display: true)
        // Posée ailleurs par macOS : la rangée reste là où elle devait être à l'écran.
        panel.vue.decaler(cadre.minX - panel.frame.minX)
        panel.vue.xFenetre = panel.frame.minX
        panel.vue.bordsBarre = bordsBarre(barre)
        poserFondu(barre)
        CATransaction.commit()
        publierZones(remplacant: barre)
        return true
    }

    /// Relâchement de la barre emmenée en `point` : elle reste où on l'a lâchée, sa position est retenue, et une
    /// sélection est vidée, comme par un clic simple (la pastille emmenée n'en fait pas partie). Restée sur la
    /// barre, la souris n'y prévisualise rien avant d'en sortir (comme après un logo glissé) ; hors d'elle, le survol
    /// finit. Une barre qui n'a jamais bougé (en butée, tirée vers son bord) laisse sa pastille faire un
    /// clic si elle y est relâchée (`prise` : l'appui ; sans elle, pas de clic).
    func poserBarre(en point: CGPoint, prise: PriseGeste? = nil, depart: CGPoint? = nil) {
        guard var deplacement = finirImagesDeplacement() else { return }
        geste.deplacement = nil
        NSCursor.arrow.set()
        guard deplacement.bougee else {
            if let prise, let depart {
                cliquerPastilleBougee(prise, depart: depart, relache: point)
            } else {
                rafraichir()
            }
            return
        }
        // La dernière image, que l'attente d'une image aurait pu laisser de côté.
        deplacement.delta = deplacement.delta(pour: point.x)
        if abs(deplacement.delta) < DeplacementBarre.aimant {
            deplacement.delta = 0
        }
        geste.deplacement = deplacement
        let dessinee = dessinerDeplacement()
        geste.deplacement = nil
        // La dernière image remet la main fermée : la flèche après elle.
        NSCursor.arrow.set()
        let identifiant = deplacement.ecran
        // Barre partie avec son écran : rien à retenir.
        guard dessinee else { return }
        guard deplacement.delta != 0, let position = positionDeplacee(deplacement) else {
            geste.journal.noter("barre revenue à sa place : rien de retenu")
            rafraichir()
            retablirLoupe(identifiant)
            suivrePoignee(en: point, ecran: identifiant)
            return
        }
        let origine = position.depuis.rawValue
        geste.journal.noter("barre posée à \(Int(deplacement.delta)) pt de sa place")
        noter(
            .geste,
            "barre de \(identifiant) posée à \(Int(deplacement.delta)) pt : position manuelle depuis \(origine)"
        )
        if selectionActive {
            geste.journal.noter("sélection vidée : la barre est posée ailleurs")
            viderSelection(redisposer: false)
        }
        poserPosition(position, deplacement: deplacement)
        reposDeplace(deplacement)
        if sourisSurUneBarre() {
            ignorerJusquaSortie = true
        } else if survol != nil {
            sortir()
        }
        retablirLoupe(identifiant)
        suivrePoignee(en: point, ecran: identifiant)
    }

    /// Relâchement pas vu (filet) : la barre est posée là où elle était, comme si on l'avait lâchée (rien de
    /// destructeur, et le bouton est bien relevé).
    func poserBarreSansRelachement() {
        guard geste.decideur.deplaceBarre, let deplacement = geste.deplacement else { return }
        geste.journal.noter("relâchement pas vu (\(geste.etatBoutons())) : barre posée là où elle était")
        // Disposition libre pour le rafraîchissement qui suit.
        geste.decideur.oublier()
        poserBarre(en: deplacement.point)
    }

    /// Redisposée pendant un survol, la barre garde sa disposition figée : son repos y est décalé d'autant, pour
    /// qu'un second déplacement (ou un bord tiré) dans le même survol parte de là où on l'a lâchée.
    private func reposDeplace(_ deplacement: DeplacementBarre) {
        guard var barre = barres[deplacement.ecran],
              barre.cadreRepos.minX - barre.ecran.cadre.minX == deplacement.repos.lowerBound
        else {
            return
        }
        barre.cadreRepos.origin.x += deplacement.delta
        barres[deplacement.ecran] = barre
    }

    /// Relâchée sur un bord ou un trait (barre en butée), la souris y retrouve le curseur de redimensionnement.
    func suivrePoignee(en point: CGPoint, ecran identifiant: String) {
        guard let barre = barres[identifiant], barre.visible else { return }
        let origine = origineHaut(barre)
        barre.panel.vue.suivrePoignee(NSPoint(x: point.x - origine.x, y: point.y - origine.y))
    }

    /// Déplacement arrêté sans relâchement vu (Échap, nouvel appui, barres cachées) : rien n'est retenu, la barre
    /// revient où elle était.
    func abandonnerDeplacement() {
        guard var deplacement = finirImagesDeplacement() else { return }
        deplacement.delta = 0
        geste.deplacement = deplacement
        dessinerDeplacement()
        geste.deplacement = nil
        NSCursor.arrow.set()
        noter(.geste, "déplacement de la barre de \(deplacement.ecran) annulé")
        // Peut-être en pleine publication des zones : à la fin de ce tour.
        Task { [weak self] in
            self?.rafraichir()
            self?.retablirLoupe(deplacement.ecran)
        }
    }

    /// Plus d'image attendue ; le déplacement en cours, s'il y en a un.
    private func finirImagesDeplacement() -> DeplacementBarre? {
        geste.imageDeplacement?.cancel()
        geste.imageDeplacement = nil
        return geste.deplacement
    }

    /// Position qui garde la barre au repos là où on l'a lâchée : le même point de la barre que sa position (depuis
    /// la position automatique, son milieu), à une abscisse choisie, comptée de la même façon.
    private func positionDeplacee(_ deplacement: DeplacementBarre) -> PositionBarre? {
        guard let barre = barres[deplacement.ecran] else { return nil }
        let base = reglages(de: deplacement.ecran).zones.position.pourDeplacement
        let largeur = deplacement.repos.upperBound - deplacement.repos.lowerBound
        let etendue = etatZones.etenduesRepos[deplacement.ecran].map { $0.etendue(base.reference) } ?? 0 ... largeur
        let point = etendue.lowerBound + (etendue.upperBound - etendue.lowerBound) * base.alignement.fraction
        return base.manuelle(
            a: deplacement.repos.lowerBound + deplacement.delta + point,
            largeurEcran: barre.ecran.cadre.width
        )
    }

    /// Position retenue pour cet écran quand il y en avait plusieurs à l'appui ou qu'il a déjà la sienne, pour tous
    /// sinon.
    private func poserPosition(_ position: PositionBarre, deplacement: DeplacementBarre) {
        let ecran = deplacement.ecran
        retenirReglages? { reglages in
            if deplacement.propre {
                reglages.surchargesEcrans[ecran, default: SurchargesEcran()].position = position
            } else {
                reglages.zones.position = position
            }
        }
        rafraichir()
        let texte = deplacement.propre && deplacement.plusieurs ? String(localized: "Position retenue pour cet écran")
            : String(localized: "Position retenue")
        montrerBulle(Signalement(ecran: ecran, texte: texte, reglages: false, breve: true))
    }

    /// Ligne de `--diagnostic` pendant un déplacement : `Déplacement (barre) <écran> : décalage D pt, course de A à B`.
    func ligneDeplacement() -> String? {
        guard geste.decideur.deplaceBarre, let deplacement = geste.deplacement else { return nil }
        let course = "\(Int(deplacement.course.lowerBound)) à \(Int(deplacement.course.upperBound))"
        return "Déplacement (barre) \(deplacement.ecran) : décalage \(Int(deplacement.delta)) pt, course de \(course)"
    }
}
