import AppKit

/// Cibles demandées pour la pastille d'un bureau pendant un glisser-déposer : à gauche (dupliquer), à
/// droite de gauche à droite (cisaille, poubelle). Leur place vient de `ParametresMiseEnPage.ouvrirCibles`.
struct DemandeCibles: Equatable {
    let bureau: UInt64
    let gauche: [GenreCible]
    let droite: [GenreCible]
}

/// Une cible à placer : à l'abscisse `x` du repère de la pastille, en partant de `depart` (le bord de
/// la place d'origine de la pastille) si elle apparaît.
struct PlaceCible: Equatable {
    let genre: GenreCible
    let x: CGFloat
    let depart: CGFloat
}

/// Cibles d'un glisser-déposer dans la pastille d'origine : petites pastilles arrondies au symbole
/// SF Symbols, sous-calques du fond de la pastille (elles la suivent à chaque image). Elles apparaissent
/// comme le « + » : en sortant du bord de la place d'origine de la pastille, en fondu, avec les ressorts
/// de la barre (« Réduire les animations » : fondu seul, sans glissement) ; elles disparaissent en fondu à
/// la fin du geste. La cible survolée s'allume ; le logo visé pour grouper reçoit un halo.
@MainActor
final class CiblesPastille {
    private struct Calques {
        let fond: CALayer
        let symbole: CALayer
    }

    private let ressorts: Ressorts
    private weak var pastille: CALayer?
    private var calques: [GenreCible: Calques] = [:]
    /// Cibles affichées (`nil` : aucune), dans l'ordre de gauche à droite.
    private(set) var montrees: [GenreCible] = []
    private(set) var allumee: GenreCible?
    private let halo: CALayer
    /// Anneau de chargement de la cible en cours de maintien (un seul, déplacé d'une cible à l'autre).
    private var anneau: CAShapeLayer?
    private(set) var logoEnEvidence: CGWindowID?
    private let echelle: CGFloat
    /// Couleur des textes de la pastille : fond et symbole des cibles, halo.
    var couleur: CGColor = .white {
        didSet {
            guard couleur != oldValue else { return }
            changerCalques(anime: false) { colorer() }
        }
    }

    /// « Augmenter le contraste » : bordure de 1 pt et opacités relevées.
    var contraste = false {
        didSet {
            guard contraste != oldValue else { return }
            changerCalques(anime: false) { colorer() }
        }
    }

    /// Opacité du fond d'une cible éteinte et allumée, et du halo (puis avec « Augmenter le contraste »).
    static let opaciteFond: CGFloat = 0.16
    static let opaciteAllumee: CGFloat = 0.38
    static let opaciteHalo: CGFloat = 0.3
    static let opaciteFondContraste: CGFloat = 0.3
    static let opaciteAllumeeContraste: CGFloat = 0.6
    static let opaciteHaloContraste: CGFloat = 0.55

    /// Symboles des cibles, créés une seule fois.
    private static let images: [GenreCible: NSImage] = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        var images: [GenreCible: NSImage] = [:]
        for genre in GenreCible.allCases {
            images[genre] = NSImage(systemSymbolName: genre.symbole, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        }
        return images
    }()

    init(ressorts: Ressorts, pastille: CALayer, echelle: CGFloat) {
        self.ressorts = ressorts
        self.pastille = pastille
        self.echelle = echelle
        halo = .barre(ressorts)
        halo.cornerRadius = 6
        halo.opacity = 0
        // Au-dessus du numéro, sous les logos (plans 1 et plus).
        halo.zPosition = 0.5
        pastille.addSublayer(halo)
    }

    /// Montre ces cibles, de gauche à droite ; les autres disparaissent en fondu.
    func placer(_ places: [PlaceCible], taille: CGFloat, hauteur: CGFloat, anime: Bool) {
        let voulues = places.map(\.genre)
        for genre in montrees where !voulues.contains(genre) {
            if let calque = calques[genre] {
                changerCalques(anime: anime) { calque.fond.opacity = 0 }
            }
        }
        let y = ((hauteur - taille) / 2).rounded(.down)
        for place in places {
            let (genre, x, depart) = (place.genre, place.x, place.depart)
            let cadre = CGRect(x: x, y: y, width: taille, height: taille)
            let calque = calques[genre] ?? creer(genre)
            if !montrees.contains(genre) {
                changerCalques(anime: false) {
                    calque.fond.frame = cadre.offsetBy(dx: depart - x, dy: 0)
                    placerSymbole(calque, taille: taille)
                    calque.fond.opacity = 0
                    colorer(genre)
                }
            }
            changerCalques(anime: anime) {
                calque.fond.frame = cadre
                placerSymbole(calque, taille: taille)
                calque.fond.opacity = 1
            }
        }
        montrees = voulues
        if allumee.map({ !voulues.contains($0) }) == true {
            allumer(nil)
        }
    }

    /// Fin du geste : les cibles et le halo disparaissent en fondu.
    func retirer(anime: Bool) {
        viderAnneau()
        guard !montrees.isEmpty || logoEnEvidence != nil else { return }
        allumer(nil)
        mettreEnEvidence(nil)
        changerCalques(anime: anime) {
            for genre in montrees {
                calques[genre]?.fond.opacity = 0
            }
        }
        montrees = []
    }

    /// Allume la cible survolée (ou aucune).
    func allumer(_ genre: GenreCible?) {
        guard genre != allumee else { return }
        let ancienne = allumee
        allumee = genre
        changerCalques(anime: true) {
            [ancienne, genre].compactMap(\.self).forEach(colorer)
        }
    }

    /// Halo sous le logo visé pour grouper (`cadre` : son cadre dans la pastille), ou plus de halo.
    func mettreEnEvidence(_ logo: (id: CGWindowID, cadre: CGRect)?) {
        guard logo?.id != logoEnEvidence else { return }
        logoEnEvidence = logo?.id
        guard let logo else {
            changerCalques(anime: true) { halo.opacity = 0 }
            return
        }
        let cadre = logo.cadre.insetBy(dx: -3, dy: -2)
        if halo.opacity == 0 {
            changerCalques(anime: false) { halo.frame = cadre }
        }
        changerCalques(anime: true) {
            halo.frame = cadre
            halo.opacity = 1
        }
    }

    /// Cadre d'une cible affichée (repère de la pastille).
    func cadre(_ genre: GenreCible) -> CGRect? {
        guard montrees.contains(genre) else { return nil }
        return calques[genre]?.fond.frame
    }

    // MARK: - Calques

    private func creer(_ genre: GenreCible) -> Calques {
        let fond = CALayer.barre(ressorts)
        fond.cornerRadius = 5
        fond.opacity = 0
        let symbole = CALayer.barre(ressorts)
        let masque = CALayer()
        masque.contentsGravity = .resizeAspect
        masque.contentsScale = echelle
        masque.contents = Self.images[genre]
        symbole.mask = masque
        fond.addSublayer(symbole)
        pastille?.addSublayer(fond)
        // Au-dessus des logos qui passeraient dessous pendant leur glissement.
        fond.zPosition = 50
        let calque = Calques(fond: fond, symbole: symbole)
        calques[genre] = calque
        return calque
    }

    private func placerSymbole(_ calque: Calques, taille: CGFloat) {
        let marge = (taille * 0.2).rounded(.down)
        let cadre = CGRect(x: marge, y: marge, width: taille - 2 * marge, height: taille - 2 * marge)
        calque.symbole.frame = cadre
        calque.symbole.mask?.frame = CGRect(origin: .zero, size: cadre.size)
    }

    private func colorer() {
        calques.keys.forEach(colorer)
        halo.backgroundColor = couleur.copy(alpha: contraste ? Self.opaciteHaloContraste : Self.opaciteHalo)
        halo.borderWidth = contraste ? 1 : 0
        halo.borderColor = couleur
    }

    private func colorer(_ genre: GenreCible) {
        guard let calque = calques[genre] else { return }
        let allumee = genre == allumee
        calque.fond.borderWidth = contraste ? 1 : 0
        calque.fond.borderColor = couleur
        if allumee, genre == .poubelle {
            calque.fond.backgroundColor = NSColor.systemRed.cgColor
            calque.symbole.backgroundColor = .white
            return
        }
        let opacite = switch (allumee, contraste) {
        case (true, true): Self.opaciteAllumeeContraste
        case (true, false): Self.opaciteAllumee
        case (false, true): Self.opaciteFondContraste
        case (false, false): Self.opaciteFond
        }
        calque.fond.backgroundColor = couleur.copy(alpha: opacite)
        calque.symbole.backgroundColor = couleur
    }

    /// Fond de la cible (tests : bordure et opacité).
    func fond(_ genre: GenreCible) -> CALayer? {
        calques[genre]?.fond
    }

    // MARK: - Chargement (confirmation par maintien)

    /// Anneau de chargement autour de la cible `genre`, plein à l'instant `fin` (dans `duree` secondes),
    /// sans adoucissement (Core Animation, piloté par l'instant prévu : aucune minuterie) ; `nil` : vidé.
    /// Concentrique à la cible (rayon 6,5), il part du haut au centre, dans le sens horaire. Tant que la
    /// cible reste la même, il ne recule jamais : il repart de la valeur affichée. Il n'est relancé que si
    /// la cible change ou si `fin` est repoussée d'au moins une image ; `duree` nulle le remplit d'un coup.
    /// Trait de 2 pt, 3 pt avec « Augmenter le contraste ».
    func charger(_ genre: GenreCible?, fin: Date, duree: TimeInterval) {
        guard let genre, let calque = calques[genre] else {
            viderAnneau()
            return
        }
        if chargee != genre {
            viderAnneau()
        } else if duree > 0, let actuelle = finChargement, fin.timeIntervalSince(actuelle) < Self.uneImage {
            // Même cible, fin pas repoussée d'au moins une image : l'anneau en cours continue (`duree` nulle :
            // l'armement, il se remplit d'un coup).
            return
        }
        let nouvelle = chargee != genre
        chargee = genre
        finChargement = fin
        let anneau = anneau ?? creerAnneau()
        if anneau.superlayer !== calque.fond {
            calque.fond.addSublayer(anneau)
        }
        let affiche = nouvelle ? 0 : Double((anneau.presentation() ?? anneau).strokeEnd)
        changerCalques(anime: false) {
            if anneau.bounds != calque.fond.bounds {
                anneau.frame = calque.fond.bounds
                anneau.path = Self.cheminAnneau(calque.fond.bounds.insetBy(dx: -1.5, dy: -1.5), rayon: 6.5)
            }
            anneau.strokeColor = genre == .poubelle ? NSColor.systemRed.cgColor : couleur
            // « Augmenter le contraste » : un trait plus épais.
            anneau.lineWidth = contraste ? 3 : 2
            anneau.opacity = 1
            anneau.strokeEnd = 1
        }
        anneau.removeAnimation(forKey: "chargement")
        guard duree > 0, affiche < 1 else { return }
        let animation = CABasicAnimation(keyPath: "strokeEnd")
        animation.fromValue = affiche
        animation.toValue = 1
        animation.duration = duree
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        anneau.add(animation, forKey: "chargement")
        animationsAnneau += 1
    }

    /// Rectangle arrondi parcouru depuis le haut au centre, dans le sens horaire à l'écran (repère retourné,
    /// y vers le bas).
    static func cheminAnneau(_ cadre: CGRect, rayon: CGFloat) -> CGPath {
        let chemin = CGMutablePath()
        let (gauche, droite, haut, bas) = (cadre.minX, cadre.maxX, cadre.minY, cadre.maxY)
        chemin.move(to: CGPoint(x: cadre.midX, y: haut))
        chemin.addArc(tangent1End: CGPoint(x: droite, y: haut), tangent2End: CGPoint(x: droite, y: bas), radius: rayon)
        chemin.addArc(tangent1End: CGPoint(x: droite, y: bas), tangent2End: CGPoint(x: gauche, y: bas), radius: rayon)
        chemin.addArc(tangent1End: CGPoint(x: gauche, y: bas), tangent2End: CGPoint(x: gauche, y: haut), radius: rayon)
        chemin.addArc(tangent1End: CGPoint(x: gauche, y: haut), tangent2End: CGPoint(x: droite, y: haut), radius: rayon)
        chemin.closeSubpath()
        return chemin
    }

    /// Épaisseur du trait de l'anneau (tests).
    var largeurAnneau: CGFloat? {
        anneau?.lineWidth
    }

    /// Une image à 60 images/s : en deçà, une fin repoussée ne relance pas l'anneau.
    static let uneImage: TimeInterval = 1.0 / 60

    /// Cible dont l'anneau se remplit ou est plein (tests).
    private(set) var chargee: GenreCible?
    /// Animations de l'anneau lancées depuis la création (tests : aucune de plus à chaque mouvement).
    private(set) var animationsAnneau = 0
    /// Instant où l'anneau en cours sera plein (rien n'est refait tant qu'il ne change pas).
    private var finChargement: Date?

    private func viderAnneau() {
        guard chargee != nil || finChargement != nil else { return }
        chargee = nil
        finChargement = nil
        guard let anneau else { return }
        anneau.removeAnimation(forKey: "chargement")
        changerCalques(anime: false) {
            anneau.strokeEnd = 0
            anneau.opacity = 0
        }
    }

    private func creerAnneau() -> CAShapeLayer {
        let calque = CAShapeLayer()
        calque.fillColor = nil
        calque.lineWidth = 2
        calque.lineCap = .round
        calque.strokeEnd = 0
        calque.opacity = 0
        calque.zPosition = 1
        anneau = calque
        return calque
    }
}

// MARK: - Pastille

extension CalquesPastille {
    /// Cibles de cette pastille d'après sa place (`placement.cibles`) et la demande du geste ; sans l'une
    /// ou l'autre, elles disparaissent.
    func placerCibles(
        _ demande: DemandeCibles?,
        placement: DispositionPastille,
        parametres: ParametresMiseEnPage,
        anime: Bool
    ) {
        guard let demande, let place = placement.cibles, demande.gauche.count == place.gauche,
              demande.droite.count == place.droite
        else {
            cibles?.retirer(anime: anime)
            return
        }
        let cibles = cibles ?? {
            let nouvelles = CiblesPastille(ressorts: ressorts, pastille: fond, echelle: echelle)
            nouvelles.couleur = couleurCibles
            nouvelles.contraste = contrasteCibles
            self.cibles = nouvelles
            return nouvelles
        }()
        let abscisses = parametres.abscissesCibles(place, largeur: placement.largeur)
        let taille = parametres.largeurCible
        // Départ au bord de la place d'origine de la pastille : elles en sortent, comme le « + ».
        let departGauche = parametres.placeGauche(place.gauche)
        let departDroite = placement.largeur - parametres.placeDroite(place.droite) - taille
        let gauche = zip(demande.gauche, abscisses.gauche).map { PlaceCible(genre: $0, x: $1, depart: departGauche) }
        // `abscisses.droite` va de droite à gauche ; `demande.droite` de gauche à droite.
        let droite = zip(demande.droite.reversed(), abscisses.droite)
            .map { PlaceCible(genre: $0, x: $1, depart: departDroite) }
        cibles.placer(gauche + droite.reversed(), taille: taille, hauteur: parametres.hauteurPastille, anime: anime)
    }
}
