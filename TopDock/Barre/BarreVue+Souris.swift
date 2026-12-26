import AppKit

// MARK: - Souris

extension BarreVue {
    private static let pointsParLigne: CGFloat = 12
    /// Bas de la barre où une souris qui arrive de l'extérieur ne survole encore rien : frôler la barre en
    /// allant vers ce qui est dessous ne change pas de bureau. Les clics y restent reçus.
    static let margeBasSurvol: CGFloat = 4

    override func mouseEntered(with evenement: NSEvent) {
        guard !geleeParMenu else { return }
        sortieIgnoree = false
        presence?()
        noterArrivee(a: convert(evenement.locationInWindow, from: nil))
        suivre(evenement)
    }

    /// Tant que la loupe suit la souris, un mouvement au plus par image : une souris rapide en envoie
    /// plusieurs, et chacun serait une transaction de plus pour WindowServer (`RythmeMouvements`).
    override func mouseMoved(with evenement: NSEvent) {
        let point = convert(evenement.locationInWindow, from: nil)
        if rythmeMouvements.differer(point, a: evenement.timestamp, horlogeActive: horlogeMouvements != nil) {
            return
        }
        suivre(point: point)
    }

    /// Mouvement vu par le moniteur de la loupe, là où la fenêtre est transparente : au même rythme.
    func suivreDepuisMoniteur(_ point: NSPoint) {
        let instant = ProcessInfo.processInfo.systemUptime
        if rythmeMouvements.differer(point, a: instant, horlogeActive: horlogeMouvements != nil) {
            return
        }
        suivre(point: point)
    }

    func lancerHorlogeMouvements() {
        guard loupeActive, horlogeMouvements == nil, window != nil else { return }
        let horloge = displayLink(target: self, selector: #selector(imageMouvements(_:)))
        horloge.add(to: .main, forMode: .common)
        horlogeMouvements = horloge
    }

    /// Applique le dernier mouvement de l'image ; sans mouvement, la loupe finit de rejoindre la souris,
    /// puis l'horloge s'arrête.
    @objc private func imageMouvements(_: CADisplayLink) {
        if let point = rythmeMouvements.prendre() {
            suivre(point: point)
        } else if loupeLissee, loupeActive, !lissageLoupe.arrive, !ressorts.animationsReduites, !geleeParMenu,
                  pointApresMenu == nil
        {
            // Menu ouvert, ou refermé souris immobile : la loupe reste où elle est, sans finir de rejoindre la
            // souris (une voisine survolée ferait remonter la pastille du menu).
            continuerLoupe()
        } else {
            arreterHorlogeMouvements()
        }
    }

    /// Oublie la pastille survolée (la prochaine entrée sera signalée même sur la même pastille).
    func oublierSurvol() {
        survolee = nil
        boutonAjout.garder(nil)
    }

    override func viewWillMove(toWindow fenetre: NSWindow?) {
        super.viewWillMove(toWindow: fenetre)
        if fenetre == nil {
            arreterHorlogeMouvements()
            verre.arreterHorloge()
        }
    }

    func arreterHorlogeMouvements() {
        horlogeMouvements?.invalidate()
        horlogeMouvements = nil
        rythmeMouvements.oublier()
    }

    override func mouseExited(with _: NSEvent) {
        // La souris passe sur le menu contextuel : la pastille reste descendue, ses logos agrandis. Comme
        // ci-dessous, une sortie que la vue n'aura plus est confiée au filet, qui refermera la loupe la souris
        // partie, une fois le menu fermé.
        guard !geleeParMenu else {
            if loupeActive {
                sortieIgnoree = true
                sortieIgnoreeSignalee?()
            }
            return
        }
        guard !sourisToujoursDessus else {
            // AppKit ne renverra plus de sortie : le contrôleur la guette tant que la loupe est ouverte
            // (`fermerLoupesOubliees`).
            if loupeActive {
                sortieIgnoree = true
                sortieIgnoreeSignalee?()
            }
            return
        }
        sortieIgnoree = false
        pointApresMenu = nil
        oublierAttenteMouvement()
        arreterHorlogeMouvements()
        poignee = nil
        survolee = nil
        boutonAjout.garder(nil)
        boutonAjout.survoler(false)
        arreterLoupe()
        sortie?()
    }

    /// Le défilement le plus marqué compte ; vers le bas vaut vers la droite, pour une molette sans axe horizontal.
    override func scrollWheel(with evenement: NSEvent) {
        let horizontal = abs(evenement.scrollingDeltaX) >= abs(evenement.scrollingDeltaY)
        let brut = horizontal ? evenement.scrollingDeltaX : evenement.scrollingDeltaY
        if evenement.phase == .began {
            defilementEnAttente = 0
        }
        // Une molette compte en lignes, un trackpad en points.
        defilementEnAttente += evenement.hasPreciseScrollingDeltas ? brut : brut * Self.pointsParLigne
        let entier = defilementEnAttente.rounded(.towardZero)
        guard entier != 0 else { return }
        defilementEnAttente -= entier
        defilement?(entier)
    }

    private func suivre(_ evenement: NSEvent) {
        suivre(point: convert(evenement.locationInWindow, from: nil))
    }

    /// Pastille que la souris à `point` survole. Arrivée de l'extérieur sur un bord : aucune, ni survol ni aperçus,
    /// l'extension déroberait le bord sous le curseur. Arrivée dans la marge du bas non plus, tant qu'elle n'en
    /// est pas sortie (`arriveeDansMargeBas`). Ni dans ce que le fondu est en train d'effacer (`horsDuFondu`).
    /// Ni sur une barre que le masquage automatique vient de faire apparaître sous la souris, tant qu'elle n'a pas
    /// bougé (`apparueSousLaSouris`).
    func pastilleSurvolable(a point: NSPoint) -> Int? {
        if poignee != nil && survolee == nil || arriveeDansMargeBas || apparueSousLaSouris
            || survolee == nil && horsDuFondu(point)
        {
            return nil
        }
        return pastille(a: point)
    }

    /// La barre apparaît sous la souris (masquage automatique) : rien n'y sera survolé avant que la souris ait bougé de
    /// `MasquageAutomatique.seuilMouvement` depuis `point`, là où elle était quand la barre est arrivée en place
    /// (`nil` : la barre est encore en route, rien n'est survolé).
    func attendreMouvement(depuis point: NSPoint? = nil) {
        apparueSousLaSouris = true
        pointApparition = point
    }

    func oublierAttenteMouvement() {
        apparueSousLaSouris = false
        pointApparition = nil
    }

    /// La souris à `point` a assez bougé depuis l'arrivée de la barre : le survol reprend.
    private func noterMouvementDepuisApparition(_ point: NSPoint) {
        guard apparueSousLaSouris, let depart = pointApparition,
              hypot(point.x - depart.x, point.y - depart.y) >= MasquageAutomatique.seuilMouvement
        else {
            return
        }
        oublierAttenteMouvement()
    }

    /// Sur le « + », la souris est toujours sur la barre : la pastille qu'elle vient de
    /// quitter reste survolée (rangée étirée, descente, teinte, survol en cours), jusqu'à la pastille suivante ou la
    /// sortie de la barre. Sans cela, la rangée revenait d'un coup au repos, et la loupe se refermait un instant entre
    /// le « + » et sa voisine (un endroit de resize sans pastille survolée compte comme une arrivée de l'extérieur).
    func pastilleGardeeSurLePlus(_ point: NSPoint) -> Int? {
        guard let survolee, ordre.indices.contains(survolee), surLePlus(point) else { return nil }
        return survolee
    }

    /// La pastille survolée `index` reste-t-elle survolée par le « + » sous la souris à `point`
    /// (`BoutonAjout.gardee`) ? Lu après la loupe : la rangée qui s'étire peut avoir glissé le « + » sous la souris.
    /// `dessus` : `surLePlus(point)`, s'il est déjà calculé.
    func noterGardee(_ index: Int?, point: NSPoint, dessus: Bool? = nil) {
        let dessus = dessus ?? surLePlus(point)
        boutonAjout.garder(index.flatMap { dessus ? $0 : nil })
    }

    /// La souris à `point` (coordonnées de la vue) est sur le « + », dans la bande de la barre.
    func surLePlus(_ point: NSPoint) -> Bool {
        boutonAjout.visible && boutonAjout.contient(point, hauteur: hauteurBarre)
    }

    /// Le « + » de la barre et ceux des bureaux qu'il a quittés, effacés ensemble (`BoutonAjout.estompe`).
    var plusEstompes: Bool {
        get { boutonAjout.estompe }
        set {
            boutonAjout.estompe = newValue
            plusGardes.estomper(newValue)
        }
    }

    /// La souris à `point` arrive sur le « + » de bureaux que celui de la barre a quittés (`PlusGardes`) : il vient à
    /// sa place, avant que le survol ne soit lu, pour que la souris y soit sur la barre comme sur lui.
    func viserPlusGarde(_ point: NSPoint) {
        guard !surLePlus(point), let bureau = plusGardes.bureau(sous: point, hauteur: hauteurBarre) else { return }
        plusGardes.vise?(bureau)
    }

    /// Entrée de la souris dans la vue à `point`. Seule une arrivée de l'extérieur compte : un survol en cours,
    /// même sans pastille (retour depuis les aperçus, autre barre, fenêtre redimensionnée sous la souris), garde
    /// toute la hauteur de la barre.
    func noterArrivee(a point: NSPoint) {
        arriveeDansMargeBas = survolee == nil && survolEnCours?() != true && dansMargeBas(point)
    }

    private func dansMargeBas(_ point: NSPoint) -> Bool {
        point.y > hauteurBarre - Self.margeBasSurvol && point.y <= hauteurBarre
    }

    /// Souris à `point` (coordonnées de la vue). Menu ouvert, ou refermé sans que la souris ait bougé depuis
    /// (`retenueApresMenu`) : rien ne bouge.
    func suivre(point: NSPoint) {
        rythmeMouvements.oublier()
        guard !geleeParMenu, !retenueApresMenu(point) else { return }
        arriveeDansMargeBas = arriveeDansMargeBas && dansMargeBas(point)
        noterMouvementDepuisApparition(point)
        suivrePoignee(point)
        viserPlusGarde(point)
        let sousLaSouris = pastilleSurvolable(a: point)
        let provisoire = sousLaSouris ?? pastilleGardeeSurLePlus(point)
        deplacerLoupe(vers: provisoire, point: point)
        let index = suivreLoupeVisee(point, pastille: provisoire)
        boutonAjout.ramener(sous: point, hauteur: hauteurBarre, surUnePastille: sousLaSouris != nil)
        if !boutonAjout.estompe {
            plusGardes.estomper(false)
        }
        // Aussi à l'entrée : une souris qui s'arrête aussitôt laisse la loupe finir de monter.
        lancerHorlogeMouvements()
        // Le point de la loupe : la fenêtre a pu s'élargir à son ouverture, la souris s'est décalée dans la vue.
        let dessus = surLePlus(pointLoupe ?? point)
        let signale = noterSurvol(index, surPlus: dessus)
        if signale {
            recalerMontee()
        }
        // Une entrée, une sortie ou le « + » qui suit sa pastille ont pu changer la disposition : il est relu.
        let pointVu = pointLoupe ?? point
        let surPlus = signale ? surLePlus(pointVu) : dessus
        noterGardee(index, point: pointVu, dessus: surPlus)
        // Comme la pastille gardée : sur le « + », c'est lui que la souris survole.
        boutonAjout.survoler(surPlus)
    }

    /// La souris survole désormais `index` (`nil` : aucune pastille). `surPlus` : elle est sur le « + », où `index`
    /// n'est que la pastille qu'il garde survolée : le « + » qui attend que la souris soit au repos sur cette pastille
    /// pour la suivre attend encore. Il partirait de sous la souris, la barre le suivant jusqu'au bord de l'écran
    /// (la loupe adoucie, en retard sur la souris, la voyait sur le « + » alors qu'au
    /// repos elle était déjà sur la pastille). Rend vrai si quelque chose a été signalé au contrôleur.
    @discardableResult
    func noterSurvol(_ index: Int?, surPlus: Bool) -> Bool {
        guard index != survolee else {
            guard let index, !surPlus, let mouvement = boutonAjout.mouvementSurPastille else { return false }
            mouvement(index)
            return true
        }
        survolee = index
        boutonAjout.garder(nil)
        if let index {
            entree?(index)
        } else {
            sortie?()
        }
        return true
    }
}
