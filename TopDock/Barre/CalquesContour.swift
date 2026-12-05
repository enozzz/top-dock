import AppKit

/// Calques du contour de sélection d'une série de pastilles (`ContourPastilles`) : un fond masqué par l'union de
/// ses pièces, puis les traits et les coins du contour, opaques dans un groupe qui a l'opacité du contour (leurs
/// chevauchements ne se voient pas). Chaque pièce porte les ressorts de la rangée : posées dans la transaction
/// qui change les formes des pastilles, elles glissent avec elles, à chaque image, rayons compris
/// (`marquerRayonGlissant`, comme la forme des pastilles).
@MainActor
final class CalquesContour {
    /// Le cadre de la série, sous-calque de la rangée.
    let calque: CALayer
    /// Conteneurs et pièces, lus par les tests (présentation image par image).
    let fond: CALayer
    private let masque: CALayer
    let traits: CALayer
    private(set) var piecesFond: [CALayer] = []
    private(set) var piecesTraits: [CALayer] = []
    private(set) var piecesCoins: [(boite: CALayer, cercle: CALayer)] = []
    private let ressorts: Ressorts
    private(set) var style: StyleCadreSelection?
    /// Dernière géométrie posée (tests).
    private(set) var geometrie: ContourPastilles.Geometrie?

    /// `ressorts` : ceux de la rangée `porteur`, pour glisser avec ses pastilles.
    init(dans porteur: CALayer, ressorts: Ressorts, nom: String, plan: CGFloat) {
        self.ressorts = ressorts
        calque = .barre(ressorts)
        fond = .barre(ressorts)
        masque = .barre(ressorts)
        traits = .barre(ressorts)
        calque.name = nom
        calque.zPosition = plan
        fond.mask = masque
        traits.allowsGroupOpacity = true
        calque.addSublayer(fond)
        calque.addSublayer(traits)
        porteur.addSublayer(calque)
    }

    /// Couleur des traits, opaque dans leur groupe.
    private var couleurTraits: CGColor? {
        style.map { $0.contour.copy(alpha: 1) ?? $0.contour }
    }

    /// Pose ce style ; l'épaisseur des traits est celle de la prochaine géométrie.
    func peindre(_ style: StyleCadreSelection) {
        guard style != self.style else { return }
        self.style = style
        fond.backgroundColor = style.remplissage
        traits.opacity = Float(style.contour.alpha)
        for trait in piecesTraits {
            trait.backgroundColor = couleurTraits
        }
        for coin in piecesCoins {
            peindre(coin.cercle)
        }
    }

    private func peindre(_ cercle: CALayer) {
        cercle.borderColor = couleurTraits
        cercle.borderWidth = style?.epaisseur ?? 1
    }

    /// Pose la géométrie dans la transaction de l'appelant. Une série qui change de nombre de pastilles change de
    /// pièces : tout est alors posé sans glisser de nulle part, conteneurs compris (un reste de leurs glissements
    /// décalerait les nouvelles pièces d'un mouvement qui n'est celui d'aucune pastille).
    func placer(_ geometrie: ContourPastilles.Geometrie) {
        let compte = (geometrie.fond.count, geometrie.traits.count, geometrie.coins.count)
        if compte != (piecesFond.count, piecesTraits.count, piecesCoins.count) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for conteneur in [calque, fond, masque, traits] {
                for cle in conteneur.animationKeys() ?? [] where cle.hasPrefix("glissement.") {
                    conteneur.removeAnimation(forKey: cle)
                }
            }
            reconstruire(fond: compte.0, traits: compte.1, coins: compte.2)
            poser(geometrie)
            CATransaction.commit()
        } else {
            poser(geometrie)
        }
        self.geometrie = geometrie
    }

    func retirer() {
        calque.removeFromSuperlayer()
    }

    private func reconstruire(fond: Int, traits: Int, coins: Int) {
        (piecesFond + piecesTraits + piecesCoins.map(\.boite)).forEach { $0.removeFromSuperlayer() }
        piecesFond = (0 ..< fond).map { _ in
            let piece = CALayer.barre(ressorts)
            piece.marquerRayonGlissant()
            piece.backgroundColor = CGColor(gray: 0, alpha: 1)
            masque.addSublayer(piece)
            return piece
        }
        piecesTraits = (0 ..< traits).map { _ in
            let trait = CALayer.barre(ressorts)
            trait.backgroundColor = couleurTraits
            self.traits.addSublayer(trait)
            return trait
        }
        piecesCoins = (0 ..< coins).map { _ in
            let boite = CALayer.barre(ressorts)
            boite.masksToBounds = true
            let cercle = CALayer.barre(ressorts)
            cercle.marquerRayonGlissant()
            peindre(cercle)
            boite.addSublayer(cercle)
            self.traits.addSublayer(boite)
            return (boite, cercle)
        }
    }

    private func poser(_ geometrie: ContourPastilles.Geometrie) {
        let origine = geometrie.boite.origin
        let local = { (cadre: CGRect) in cadre.offsetBy(dx: -origine.x, dy: -origine.y) }
        Self.changer(calque, geometrie.boite)
        let bornes = CGRect(origin: .zero, size: geometrie.boite.size)
        for porteur in [fond, masque, traits] {
            Self.changer(porteur, bornes)
        }
        for (piece, forme) in zip(piecesFond, geometrie.fond) {
            Self.changer(piece, local(forme.cadre))
            Self.arrondir(piece, forme.rayon)
        }
        for (trait, cadre) in zip(piecesTraits, geometrie.traits) {
            Self.changer(trait, local(cadre))
        }
        for (piece, coin) in zip(piecesCoins, geometrie.coins) {
            let rayon = coin.boite.width
            Self.changer(piece.boite, local(coin.boite))
            // Le cercle dont un quart se montre dans la boîte : son centre est au coin intérieur de la boîte.
            Self.changer(piece.cercle, CGRect(
                x: coin.gauche ? 0 : -rayon,
                y: coin.haut ? 0 : -rayon,
                width: 2 * rayon,
                height: 2 * rayon
            ))
            Self.arrondir(piece.cercle, rayon)
        }
    }

    /// Change le cadre seulement s'il change : un cadre posé à l'identique n'ajoute aucun glissement.
    private static func changer(_ calque: CALayer, _ cadre: CGRect) {
        if calque.frame != cadre {
            calque.frame = cadre
        }
    }

    /// Rayon posé dans la transaction de l'appelant : il glisse avec le cadre (même ressort additif), et un cercle
    /// reste un cercle à chaque image. Seulement s'il change, comme le cadre.
    private static func arrondir(_ calque: CALayer, _ rayon: CGFloat) {
        if calque.cornerRadius != rayon {
            calque.cornerRadius = rayon
        }
    }

    // MARK: - Tests

    /// Cadres des pièces du fond telles qu'elles sont posées (repère du calque).
    var cadresFond: [CGRect] {
        piecesFond.map(\.frame)
    }

    var cadresTraits: [CGRect] {
        piecesTraits.map(\.frame)
    }

    /// Boîtes des coins et rayons de leurs cercles.
    var coins: [(boite: CGRect, rayon: CGFloat)] {
        piecesCoins.map { ($0.boite.frame, $0.cercle.cornerRadius) }
    }

    /// Calques des pièces (tests : glissements en cours).
    var pieces: [CALayer] {
        [calque, fond, masque, traits] + piecesFond + piecesTraits + piecesCoins.flatMap { [$0.boite, $0.cercle] }
    }
}
