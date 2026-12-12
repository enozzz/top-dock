import AppKit

/// Panneau des aperçus vu par l'interception des clics.
struct ZoneApercus: Equatable {
    /// Écran de la barre sous laquelle le panneau est ouvert.
    let ecran: String
    /// Cadre du panneau, en coordonnées du haut.
    let cadre: CGRect
    /// Numéro de la fenêtre du panneau.
    let fenetre: Int
}

// MARK: - Repères et clics interceptés

extension Apercus {
    // MARK: - Repères

    /// Haut de l'écran principal dans le repère d'AppKit (voir `BarresController.origineHaut`).
    static func hautPrincipal(_ ecran: Ecran) -> CGFloat {
        ecran.cadreHaut.minY + ecran.cadre.maxY
    }

    /// Cadre en coordonnées du haut → coordonnées d'AppKit.
    static func cadreAppKit(_ cadreHaut: CGRect, ecran: Ecran) -> CGRect {
        CGRect(
            x: cadreHaut.minX,
            y: hautPrincipal(ecran) - cadreHaut.maxY,
            width: cadreHaut.width,
            height: cadreHaut.height
        )
    }

    /// Cadre du panneau ouvert en coordonnées du haut, et son numéro de fenêtre (pour l'interception).
    var zoneClic: ZoneApercus? {
        guard let ouverts, panel.isVisible else { return nil }
        // Le corps seul : dans son étendue, la fenêtre est plus large que le panneau.
        let cadre = panel.corps
        let haut = CGRect(
            x: cadre.minX,
            y: Self.hautPrincipal(ouverts.ecran) - cadre.maxY,
            width: cadre.width,
            height: cadre.height
        )
        return ZoneApercus(ecran: ouverts.ecran.identifiant, cadre: haut, fenetre: panel.windowNumber)
    }

    /// Bande entre la barre de menus et le panneau, sur la largeur du panneau (coordonnées du haut) : la souris
    /// peut y rester sans que le panneau se referme (`contient`), et un appui y passe à ce qui est dessous
    /// (une fenêtre saisie par son bord haut) en refermant l'interface (`BarresController.traverser`). La
    /// pastille étendue qui la traverse reste une pastille.
    var passage: ZoneApercus? {
        guard let ouverts, let cadre = cadrePassage else { return nil }
        let haut = CGRect(
            x: cadre.minX,
            y: Self.hautPrincipal(ouverts.ecran) - cadre.maxY,
            width: cadre.width,
            height: cadre.height
        )
        return ZoneApercus(ecran: ouverts.ecran.identifiant, cadre: haut, fenetre: panel.windowNumber)
    }

    /// Le passage en coordonnées d'AppKit : du haut du panneau au bas de la bande de la barre.
    var cadrePassage: CGRect? {
        guard let ouverts, panel.isVisible else { return nil }
        let cadre = panel.corps
        guard ouverts.pont > cadre.maxY else { return nil }
        return CGRect(x: cadre.minX, y: cadre.maxY, width: cadre.width, height: ouverts.pont - cadre.maxY)
    }

    /// Clic intercepté (coordonnées du haut) : vrai s'il tombe sur le panneau, et il est alors traité.
    func recevoir(_ clic: ClicIntercepte) -> Bool {
        guard let zone = zoneClic, FiltreClics.contient(zone.cadre, clic.point) else { return false }
        let point = NSPoint(x: clic.point.x - zone.cadre.minX, y: clic.point.y - zone.cadre.minY)
        switch clic.bouton {
        case .gauche: panel.vue.cliquer(a: point)
        case .droit: panel.vue.cliquerDroit(a: point)
        case .milieu: panel.vue.cliquerMilieu(a: point)
        }
        return true
    }
}

/// Suit le logo sous la souris dans une barre et le signale aux aperçus quand il change. Branché sur
/// les événements de la fenêtre de la barre (après la vue, donc avec la loupe à jour), il ne fait rien
/// sans destinataire.
@MainActor
final class SuiviLogos {
    /// (pastille, fenêtre) sous la souris : la fenêtre est `nil` hors des logos (fond d'une pastille), et
    /// les deux hors des pastilles.
    var rappel: ((Int?, CGWindowID?) -> Void)?
    /// Abscisse à l'écran de chaque mouvement de la souris dans la bande de la barre (la rangée des aperçus la
    /// suit ; plus bas, la souris va vers les aperçus).
    var deplacement: ((CGFloat) -> Void)?
    private(set) var logo: (index: Int, fenetre: CGWindowID)?
    /// Pastille sous la souris, logo ou non.
    private(set) var pastille: Int?
    /// Derniers points de la souris sur la barre, celui de ce mouvement compris : où elle va, vers les aperçus ou le
    /// long de la barre.
    private(set) var trajet = TrajetSouris()

    func recevoir(_ evenement: NSEvent, vue: BarreVue) {
        guard rappel != nil else { return }
        switch evenement.type {
        case .mouseEntered, .mouseMoved:
            let point = vue.convert(evenement.locationInWindow, from: nil)
            suivre(point: point, vue: vue)
            // Sous la bande de la barre (la pastille tenue descend jusqu'aux aperçus), la souris va vers eux : la
            // rangée ne la suit plus. Relevé : la pastille tenue, élargie par la loupe, dépasse sa place au repos,
            // et la souris qui y allait en biais faisait filer la rangée jusqu'au dernier bureau.
            if point.y <= vue.hauteurBarre, let fenetre = vue.window {
                deplacement?(fenetre.convertPoint(toScreen: evenement.locationInWindow).x)
            }
        case .mouseExited:
            trajet.oublier()
            signaler(nil, pastille: nil)
        default:
            break
        }
    }

    /// `nombre` pastilles sont passées devant celle sous la souris : ce sont toujours les mêmes.
    func decaler(_ nombre: Int) {
        pastille = pastille.map { $0 + nombre }
        logo = logo.map { (index: $0.index + nombre, fenetre: $0.fenetre) }
    }

    /// Souris à `point` (coordonnées de la vue).
    func suivre(point: NSPoint, vue: BarreVue) {
        if let fenetre = vue.window {
            trajet.noter(fenetre.convertPoint(toScreen: vue.convert(point, to: nil)))
        }
        let index = vue.pastilleSurvolable(a: point)
        signaler(index.flatMap { index in vue.fenetre(a: point, pastille: index).map { (index, $0) } }, pastille: index)
    }

    func signaler(_ nouveau: (index: Int, fenetre: CGWindowID)?, pastille: Int?) {
        guard nouveau?.index != logo?.index || nouveau?.fenetre != logo?.fenetre || pastille != self.pastille
        else {
            return
        }
        logo = nouveau
        self.pastille = pastille
        rappel?(pastille, nouveau?.fenetre)
    }
}
