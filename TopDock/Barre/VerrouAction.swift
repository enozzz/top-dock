import CoreGraphics

/// Après une action restée sur la barre (clic, dépôt, glissement relâché), ce qui est sous la souris
/// ne réagit plus : la pastille ou le logo peut glisser sous une souris immobile, et l'aperçu du logo
/// cliqué ne doit pas se rouvrir aussitôt.
///
/// Le verrou ne vaut que pour l'élément sous la souris au moment de l'action : dès qu'elle a bougé
/// d'au moins `deplacementMin` et qu'elle atteint une autre pastille, le survol revient ; un autre logo,
/// les aperçus reviennent. Avant, il fallait sortir de la barre. Logique pure, testée directement.
struct VerrouAction: Equatable {
    /// Mouvement de la souris (points) qui distingue un geste voulu d'une barre qui bouge sous elle.
    static let deplacementMin: CGFloat = 6

    /// Souris au moment de l'action (coordonnées d'AppKit).
    let souris: CGPoint
    /// Écran et bureau de la pastille sous la souris, s'il y en a une.
    let ecran: String?
    let bureau: UInt64?
    /// Logo sous la souris, s'il y en a un.
    let logo: CGWindowID?
    /// La souris a déjà quitté le logo de l'action après avoir bougé : les aperçus sont libres, même
    /// de retour sur lui.
    private(set) var apercusLibres = false

    init(souris: CGPoint, ecran: String? = nil, bureau: UInt64? = nil, logo: CGWindowID? = nil) {
        self.souris = souris
        self.ecran = ecran
        self.bureau = bureau
        self.logo = logo
    }

    func aBouge(_ point: CGPoint) -> Bool {
        hypot(point.x - souris.x, point.y - souris.y) >= Self.deplacementMin
    }

    /// Entrée sur une pastille : acceptée si la souris a bougé et que ce n'est pas celle de l'action.
    func pastilleLibre(ecran: String, bureau: UInt64, souris point: CGPoint) -> Bool {
        aBouge(point) && (ecran != self.ecran || bureau != self.bureau)
    }

    /// Logo survolé (`nil` : aucun) : vrai si ses aperçus peuvent s'ouvrir. Quitter le logo de l'action
    /// après avoir bougé libère les aperçus pour de bon.
    mutating func logoLibre(_ id: CGWindowID?, souris point: CGPoint) -> Bool {
        if !apercusLibres, aBouge(point), id != logo {
            apercusLibres = true
        }
        return apercusLibres && id != nil
    }
}
