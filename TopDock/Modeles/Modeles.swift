import CoreGraphics

/// Un bureau (Space) tel que le décrit le serveur de fenêtres.
struct Bureau: Equatable, Sendable {
    enum Genre: Equatable, Sendable {
        case utilisateur
        case pleinEcran
        case autre
    }

    let id: UInt64
    let genre: Genre
}

/// Les bureaux d'un écran, dans l'ordre de Mission Control.
struct BureauxEcran: Equatable, Sendable {
    /// Identifiant de l'écran (UUID), ou « Main » quand les écrans partagent les mêmes bureaux.
    let identifiant: String
    /// Tous les bureaux, y compris les bureaux plein écran.
    let tous: [Bureau]
    let actif: UInt64

    /// Bureaux numérotés comme dans Mission Control (plein écran exclus).
    var numerotes: [Bureau] {
        tous.filter { $0.genre == .utilisateur }
    }

    var actifEstPleinEcran: Bool {
        tous.first { $0.id == actif }?.genre == .pleinEcran
    }

    /// Position (à partir de 0) d'un bureau parmi tous ceux de l'écran, comme l'attend ISS.
    func index(de bureau: UInt64) -> Int? {
        tous.firstIndex { $0.id == bureau }
    }
}

extension [BureauxEcran] {
    /// Bureaux d'un écran ; quand les écrans partagent les mêmes bureaux, il n'y a qu'une entrée.
    func pour(_ identifiant: String) -> BureauxEcran? {
        first { $0.identifiant == identifiant } ?? (count == 1 ? first : nil)
    }

    /// Bureaux de cet écran seulement : l'entrée unique ne vaut que si elle est « Main » (bureaux
    /// partagés). Pour créer ou fermer un bureau, jamais celui d'un autre écran.
    func strictementPour(_ identifiant: String) -> BureauxEcran? {
        first { $0.identifiant == identifiant } ?? (count == 1 && first?.identifiant == "Main" ? first : nil)
    }
}

/// Une fenêtre d'app affichée par un logo dans une pastille.
struct Fenetre: Equatable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    let bundle: String
}

extension Fenetre {
    /// Numéros fictifs des repères de bureaux vides (au-delà de ceux de macOS, à part des icônes fictives).
    static let premierIdBureauVide: CGWindowID = 0xD000_0000
    private static let bundleBureauVide = "io.github.enozzz.topdock.bureau-vide"

    /// Ce qui tient la place de ses fenêtres dans l'aperçu d'un bureau vide : l'aperçu garde ainsi son rang
    /// parmi les autres, mais rien ne le dessine et rien ne le vise (`DispositionApercus.sansBureauxVides`).
    static func bureauVide(_ bureau: UInt64) -> Fenetre {
        Fenetre(
            id: premierIdBureauVide | CGWindowID(truncatingIfNeeded: bureau) & 0x0FFF_FFFF,
            pid: 0,
            bundle: bundleBureauVide
        )
    }

    var estBureauVide: Bool {
        bundle == Self.bundleBureauVide
    }
}

/// Ce que le serveur de fenêtres dit d'une fenêtre.
struct DescriptionFenetre: Equatable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    let couche: Int
    /// Cadre en coordonnées globales, origine en haut à gauche de l'écran principal.
    let cadre: CGRect
    let opacite: CGFloat

    /// Vraie fenêtre d'app : couche 0, au moins 80 × 60 pt, visible.
    var estFenetreDApp: Bool {
        couche == 0 && cadre.width >= 80 && cadre.height >= 60 && opacite > 0
    }

    /// Peut recevoir le focus : une vraie fenêtre d'app ; de Top Dock, seulement une de `miennes`
    /// (Préférences, Autorisations), jamais un panneau, même redescendu en couche 0 (renommage d'un groupe).
    func recoitLeFocus(monPid: pid_t, miennes: Set<CGWindowID>) -> Bool {
        estFenetreDApp && (pid != monPid || miennes.contains(id))
    }
}

/// Encoche de la caméra (MacBook) : rien ne s'affiche devant elle, et la souris y disparaît. Elle coupe
/// la barre de menus en deux : les menus d'une app la sautent, les icônes de droite ne la passent pas
/// (macOS cache celles de trop).
struct Encoche: Equatable, Sendable {
    /// Bord gauche, en points depuis le bord gauche de l'écran.
    let debut: CGFloat
    /// Bord droit, de même.
    let fin: CGFloat

    /// Écart gardé entre la barre et l'encoche (une pastille n'a pas besoin de la marge des menus).
    static let marge: CGFloat = 8

    var largeur: CGFloat {
        fin - debut
    }

    /// Partie de la barre de menus à gauche de l'encoche.
    var zoneGauche: ClosedRange<CGFloat> {
        0 ... max(0, debut - Self.marge)
    }

    /// Partie de la barre de menus à droite de l'encoche, sur un écran de cette largeur.
    func zoneDroite(largeurEcran: CGFloat) -> ClosedRange<CGFloat> {
        let debutZone = fin + Self.marge
        return debutZone ... max(debutZone, largeurEcran)
    }
}

/// Un écran, en valeurs simples.
struct Ecran: Equatable, Sendable {
    /// UUID de l'écran, au format des bureaux.
    let identifiant: String
    /// Cadre en coordonnées d'AppKit (origine en bas à gauche de l'écran principal).
    let cadre: CGRect
    /// Cadre en coordonnées globales du haut (accessibilité, CGWindowList).
    let cadreHaut: CGRect
    /// Hauteur de la barre de menus.
    let hauteurBarreMenus: CGFloat
    /// Encoche de la caméra, s'il y en a une.
    var encoche: Encoche?

    /// Un autre écran touche le bord haut de celui-ci : la souris y passe au lieu de s'y coller.
    func aUnEcranAuDessus(parmi ecrans: [Ecran]) -> Bool {
        ecrans.contains {
            $0.identifiant != identifiant && abs($0.cadreHaut.maxY - cadreHaut.minY) < 1
                && $0.cadreHaut.minX < cadreHaut.maxX && $0.cadreHaut.maxX > cadreHaut.minX
        }
    }

    /// Partie de l'écran où une barre placée en `x` (depuis le bord gauche) peut s'étendre : tout l'écran,
    /// ou le côté de l'encoche où elle se trouve (une pastille sous l'encoche serait invisible).
    func zoneBarre(a x: CGFloat) -> ClosedRange<CGFloat> {
        guard let encoche else { return 0 ... max(0, cadre.width) }
        return x >= encoche.debut ? encoche.zoneDroite(largeurEcran: cadre.width) : encoche.zoneGauche
    }
}

/// Une app au premier plan.
struct AppInfo: Equatable, Sendable {
    let pid: pid_t
    let nom: String
}
