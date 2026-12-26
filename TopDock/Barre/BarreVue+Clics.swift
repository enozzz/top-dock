import AppKit

// MARK: - Clics

/// Clics reçus par la fenêtre de la barre, ou interceptés avant elle (`InterceptionClics`) : les deux
/// passent par `cliquer` et `cliquerDroit`. Un appui avalé n'atteint jamais la fenêtre : elle reste le
/// filet des clics que l'interception laisse passer (sans perte de focus, elle n'active pas l'app).
extension BarreVue {
    override func mouseDown(with evenement: NSEvent) {
        let point = convert(evenement.locationInWindow, from: nil)
        // Ctrl + clic vaut clic droit, comme ailleurs dans macOS.
        if evenement.modifierFlags.contains(.control) {
            cliquerDroit(a: point, evenement: evenement)
        } else if clicModifie?(point, ModificateursClic(evenement.modifierFlags)) != true {
            cliquer(a: point)
        }
    }

    override func rightMouseDown(with evenement: NSEvent) {
        cliquerDroit(a: convert(evenement.locationInWindow, from: nil), evenement: evenement)
    }

    /// Clic à `point` (coordonnées de la vue), reçu par la fenêtre ou intercepté avant elle.
    func cliquer(a point: NSPoint) {
        // Pendant un glissement, la zone du « + » du milieu de la rangée est déjà à son arrivée, sur la pastille
        // suivante qui n'a pas fini de glisser : la pastille vue sous la souris passe d'abord.
        let vue = enGlissement && boutonAjout.visible && !boutonAjout.dernier ? pastille(a: point) : nil
        if vue == nil, boutonAjout.cliquer(a: point, hauteur: hauteurBarre)
            || plusGardes.cliquer(a: point, hauteur: hauteurBarre)
        {
            return
        }
        guard let index = vue ?? pastille(a: point) else { return }
        let fenetre = fenetre(a: point, pastille: index)
        guard clicPrioritaire?(index, fenetre, point.y < Self.bandeBureauHaut) != true else { return }
        // Sous la barre de menus, le fond d'une pastille étendue par la loupe est encore la pastille.
        if let fenetre {
            clicLogo?(index, fenetre)
        } else {
            clic?(index)
        }
    }

    /// Hauteur de la bande tout en haut de la barre où un clic vise le bureau, pas le logo dessous : la
    /// souris collée au bord haut de l'écran y est sans viser.
    static let bandeBureauHaut: CGFloat = 1

    /// Clic droit à `point` (coordonnées de la vue) ; `evenement` place le menu.
    func cliquerDroit(a point: NSPoint, evenement: NSEvent) {
        guard let index = pastille(a: point) else { return }
        clicDroit?(index, fenetre(a: point, pastille: index), evenement)
    }

    /// Zones sensibles de chaque pastille, sur toute la hauteur de la barre de menus (coordonnées
    /// de la vue, bord haut à 0).
    var zonesPastilles: [CGRect] {
        zones.map { CGRect(x: $0.lowerBound, y: 0, width: $0.upperBound - $0.lowerBound, height: hauteurBarre) }
    }

    /// Zones où un clic compte : les pastilles, les « + », et sous la barre les pastilles étendues et la bulle de la
    /// loupe.
    var zonesClic: [CGRect] {
        zonesPastilles + [boutonAjout.zone(hauteur: hauteurBarre)].compactMap(\.self)
            + plusGardes.zones(hauteur: hauteurBarre) + zonesVague
    }
}

// MARK: - Zones sensibles

extension BarreVue {
    /// Zones sensibles : toute la hauteur de la barre, jusqu'au milieu des écarts, sans trou. Une place plus large
    /// qu'un écart (un « + », une pastille partie) reste hors des zones ; la dernière va jusqu'à `largeur`.
    static func zones(
        _ pastilles: [(x: CGFloat, largeur: CGFloat)],
        decalage: CGFloat,
        largeur: CGFloat,
        ecart: CGFloat
    ) -> [ClosedRange<CGFloat>] {
        let nombre = pastilles.count
        return pastilles.enumerated().map { index, pastille in
            let debut = index == 0 ? decalage : decalage + pastille.x - ecart / 2
            let fin = index == nombre - 1
                ? decalage + largeur
                : decalage + pastille.x + pastille.largeur + ecart / 2
            return debut ... max(fin, debut)
        }
    }

    /// Le « + » de la barre et ceux des bureaux qu'il a quittés (`PlusGardes`) : qui prend la place de l'autre le
    /// fait d'un coup, sans que rien ne se voie. Appelé une fois les pastilles posées : le « + » qui apparaît glisse
    /// avec celle qu'il suit (`glissementsBord`).
    func placerBoutonsAjout(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        parametres: ParametresMiseEnPage,
        anime: Bool
    ) {
        let suivie = disposition.boutonAjout.flatMap { contenus[safe: $0.apres] }
        // Lus avant de placer : ce que chacun montrait, d'où part celui qui prend sa place.
        let ancien = boutonAjout.suivie.flatMap { bureau in boutonAjout.relais.map { (bureau: bureau, relais: $0) } }
        let gardes = Set(disposition.placesAjoutGardees.compactMap { contenus[safe: $0]?.bureau })
        boutonAjout.placer(
            disposition,
            suivie: suivie,
            parametres: parametres,
            bordSuivi: { [weak self] in self?.glissementsBord(de: suivie?.bureau) ?? [] },
            anime: anime,
            depuis: suivie.flatMap { plusGardes.boutons[$0.bureau]?.relais },
            cede: ancien.map { gardes.contains($0.bureau) } ?? false
        )
        plusGardes.placer(disposition, contenus: contenus, parametres: parametres, anime: anime, ancien: ancien)
    }
}
