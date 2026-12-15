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
        guard let zone = zoneClic, formeClic.contains(where: { FiltreClics.contient($0, clic.point) }) else {
            return false
        }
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
    /// À chaque mouvement de la souris, l'abscisse à l'écran que la rangée des aperçus peut suivre (dans la bande de
    /// la barre, et de côté sur la pastille tenue qui descend jusqu'aux aperçus, `abscisseSuivie` ; `nil` sinon), et
    /// où va la souris (`Apercus.suivreSouris`).
    var deplacement: ((CGFloat?, TrajetSouris) -> Void)?
    private(set) var logo: (index: Int, fenetre: CGWindowID)?
    /// Pastille sous la souris, logo ou non.
    private(set) var pastille: Int?
    /// Derniers points de la souris sur la barre, celui de ce mouvement compris : où elle va, vers les aperçus ou le
    /// long de la barre.
    private(set) var trajet = TrajetSouris()

    /// `ecran` : la souris à l'écran, lue avant que la vue reçoive l'événement (elle peut agrandir sa fenêtre en
    /// ouvrant la loupe, et le point dans la fenêtre ne dirait plus le même endroit).
    func recevoir(_ evenement: NSEvent, ecran: CGPoint, vue: BarreVue) {
        guard rappel != nil else { return }
        switch evenement.type {
        case .mouseEntered, .mouseMoved:
            guard let fenetre = vue.window else { return }
            let point = vue.convert(fenetre.convertPoint(fromScreen: ecran), from: nil)
            suivre(point: point, vue: vue, instant: evenement.timestamp)
            deplacement?(Self.abscisseSuivie(point, ecran: ecran.x, vue: vue, trajet: trajet), trajet)
        case .mouseExited:
            trajet.oublier()
            signaler(nil, pastille: nil)
        default:
            break
        }
    }

    /// Abscisse à l'écran que suit la rangée des aperçus pour la souris à `point` (coordonnées de la vue) et `ecran`
    /// (son abscisse à l'écran), ou `nil` : elle reste où elle est.
    ///
    /// Dans la bande de la barre, la souris elle-même. Sur la partie descendue de la pastille tenue, un geste de côté
    /// (`TrajetSouris.deCote`) fait défiler ses aperçus comme dans la bande, borné à la pastille : étirée par la
    /// loupe, en retard d'une image sur la souris, sa forme dépasse sa place, et la rangée passait aux aperçus
    /// voisins. Ailleurs sous la bande, ou en descendant vers les aperçus (en remontant depuis eux), rien : relevé,
    /// la souris qui y passait en biais faisait filer la rangée jusqu'au dernier bureau, chaque pastille voisine
    /// valant une case entière, et la rangée encore en route arrivait sous la souris en même temps qu'elle.
    static func abscisseSuivie(
        _ point: NSPoint,
        ecran abscisse: CGFloat,
        vue: BarreVue,
        trajet: TrajetSouris
    ) -> CGFloat? {
        if point.y <= vue.hauteurBarre {
            return abscisse
        }
        guard let tenue = vue.pastilleTenue, trajet.deCote, vue.pastilleEtendue(sous: point) == tenue,
              let bureau = vue.ordre[safe: tenue], let place = vue.cadrePastille(bureau: bureau),
              let fenetre = vue.window
        else {
            return nil
        }
        let bornes = fenetre.convertToScreen(vue.convert(place, to: nil))
        return min(max(abscisse, bornes.minX), bornes.maxX)
    }

    /// `nombre` pastilles sont passées devant celle sous la souris : ce sont toujours les mêmes.
    func decaler(_ nombre: Int) {
        pastille = pastille.map { $0 + nombre }
        logo = logo.map { (index: $0.index + nombre, fenetre: $0.fenetre) }
    }

    /// Souris à `point` (coordonnées de la vue). `instant` : celui de l'événement (depuis le démarrage, comme
    /// l'horloge du trajet), pour sa vitesse ; sans lui, ou nul, maintenant, sans vitesse.
    func suivre(point: NSPoint, vue: BarreVue, instant: TimeInterval? = nil) {
        if let fenetre = vue.window {
            let ecran = fenetre.convertPoint(toScreen: vue.convert(point, to: nil))
            trajet.noter(ecran, instant: instant.flatMap { $0 > 0 ? $0 : nil })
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
