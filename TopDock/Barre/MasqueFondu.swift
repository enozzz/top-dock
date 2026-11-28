import AppKit

/// Masque posé sur la vue d'une barre en mode « fondu » : un dégradé à chaque bord de la zone libre, plein entre
/// les deux, rien au-delà, et un fond plein qui rend toute la barre le temps de la lever (`BarresController+Fondu`).
/// Aucun masque quand rien n'est fondu : la barre n'a pas à passer par un rendu hors écran pour rien.
///
/// Les bords glissent par des animations additives : le modèle est aussitôt à l'arrivée, l'animation ne porte que
/// l'écart avec l'affiché. La fenêtre peut donc changer pendant un glissement, et un nouveau trajet s'ajoute à
/// l'ancien, sans saut.
@MainActor
final class MasqueFondu {
    /// Dernière pose, gardée sans masque : les bords en repartent.
    private(set) var pose: Pose?
    private let conteneur = CALayer()
    private let gauche = CAGradientLayer()
    private let milieu = CALayer()
    private let droite = CAGradientLayer()
    private let plein = CALayer()

    private static let nombreArrets = 9

    init() {
        let rangs = (0 ..< Self.nombreArrets).map { CGFloat($0) / CGFloat(Self.nombreArrets - 1) }
        let montee = rangs.map { CGColor(gray: 0, alpha: $0 * $0 * (3 - 2 * $0)) }
        for (degrade, couleurs) in [(gauche, montee), (droite, Array(montee.reversed()))] {
            degrade.startPoint = CGPoint(x: 0, y: 0.5)
            degrade.endPoint = CGPoint(x: 1, y: 0.5)
            degrade.colors = couleurs
            degrade.locations = rangs.map { NSNumber(value: Double($0)) }
        }
        milieu.backgroundColor = CGColor(gray: 0, alpha: 1)
        plein.backgroundColor = CGColor(gray: 0, alpha: 1)
        plein.opacity = 0
        for calque in [gauche, milieu, droite, plein] {
            calque.anchorPoint = .zero
            conteneur.addSublayer(calque)
        }
        conteneur.anchorPoint = .zero
    }

    /// Ce que le masque doit montrer.
    struct Pose: Equatable {
        var zone: ZoneFondu
        /// Fenêtre, depuis le bord gauche de l'écran.
        var fenetre: ClosedRange<CGFloat>
        var hauteur: CGFloat
        /// Faux : pas de masque, la zone est seulement retenue.
        var masquer: Bool
    }

    /// Pose le masque sur `calque`. `glisser` : les bords vont de leur place à la nouvelle en glissant.
    func poser(_ nouvelle: Pose, glisser: Bool, sur calque: CALayer?) {
        guard nouvelle != pose else { return }
        let depart = pose?.zone
        pose = nouvelle
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard nouvelle.masquer else {
            calque?.mask = nil
            return
        }
        placer(nouvelle.zone, fenetre: nouvelle.fenetre, hauteur: nouvelle.hauteur)
        calque?.mask = conteneur
        if glisser, let depart {
            glisserBords(depuis: depart, vers: nouvelle.zone)
        }
    }

    /// Retire le masque et oublie la zone : le prochain masque ne glisse de nulle part.
    func oublier(sur calque: CALayer?) {
        guard pose != nil else { return }
        pose = nil
        calque?.mask = nil
    }

    private func placer(_ zone: ZoneFondu, fenetre: ClosedRange<CGFloat>, hauteur: CGFloat) {
        let largeur = fenetre.upperBound - fenetre.lowerBound
        let debut = zone.debut - fenetre.lowerBound
        let fin = zone.fin - fenetre.lowerBound
        let degrade = ZoneFondu.longueur
        conteneur.frame = CGRect(x: 0, y: 0, width: largeur, height: hauteur)
        plein.frame = conteneur.frame
        gauche.frame = CGRect(x: debut, y: 0, width: degrade, height: hauteur)
        milieu.frame = CGRect(x: debut + degrade, y: 0, width: max(0, fin - debut - 2 * degrade), height: hauteur)
        droite.frame = CGRect(x: fin - degrade, y: 0, width: degrade, height: hauteur)
    }

    private func glisserBords(depuis depart: ZoneFondu, vers arrivee: ZoneFondu) {
        let ecartDebut = depart.debut - arrivee.debut
        let ecartFin = depart.fin - arrivee.fin
        glisser(gauche, "position.x", de: ecartDebut)
        glisser(milieu, "position.x", de: ecartDebut)
        glisser(milieu, "bounds.size.width", de: ecartFin - ecartDebut)
        glisser(droite, "position.x", de: ecartFin)
    }

    private func glisser(_ calque: CALayer, _ chemin: String, de ecart: CGFloat) {
        guard ecart != 0 else { return }
        let ressort = CASpringAnimation(perceptualDuration: 0.2, bounce: 0)
        ressort.keyPath = chemin
        ressort.isAdditive = true
        ressort.fromValue = ecart
        ressort.toValue = 0
        ressort.duration = MasqueFondu.dureeGlissement
        // Clé unique : un nouveau glissement s'ajoute à ceux en cours au lieu de les remplacer.
        calque.add(ressort, forKey: "fondu.\(chemin).\(UUID().uuidString)")
    }

    /// Durée du glissement des bords, celle des glissements de la barre.
    static let dureeGlissement: CFTimeInterval = 0.3

    /// Le masque est sur la vue.
    var masque: Bool {
        pose?.masquer == true
    }

    /// Le fond plein recouvre le dégradé, ou y va.
    var releve: Bool {
        plein.opacity > 0
    }

    /// Rend toute la barre (`vrai`) ou revient au dégradé, en `duree` secondes.
    func relever(_ releve: Bool, duree: CFTimeInterval) {
        plein.fondre(vers: releve ? 1 : 0, duree: duree)
    }
}

extension CALayer {
    /// Va de l'opacité affichée à `voulue` en `duree` secondes, sans saut si un fondu est déjà en route.
    func fondre(vers voulue: Float, duree: CFTimeInterval) {
        guard opacity != voulue else { return }
        let depart = presentation()?.opacity ?? opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        opacity = voulue
        CATransaction.commit()
        removeAnimation(forKey: "opacity")
        guard duree > 0, depart != voulue else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = depart
        animation.toValue = voulue
        animation.duration = duree
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        add(animation, forKey: "opacity")
    }
}
