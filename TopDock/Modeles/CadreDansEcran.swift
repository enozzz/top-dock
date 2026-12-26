import CoreGraphics

/// Une fenêtre envoyée sur le bureau d'un autre écran garde sa taille : venue d'un écran plus grand, elle
/// peut dépasser par le haut (barre de titre hors d'atteinte), par le bas ou par les côtés. Elle est ramenée
/// dans la zone utile de son nouvel écran : plus petite si elle n'y tient pas, déplacée juste assez pour y
/// entrer. Pur, en coordonnées du haut.
enum CadreDansEcran {
    /// Écart toléré (arrondis de l'accessibilité) : en deçà, la fenêtre n'est pas touchée.
    static let tolerance: CGFloat = 1

    /// Zone utile d'un écran : son cadre visible (sans le Dock), jamais sous la barre de menus, même
    /// masquée automatiquement. `visible` en coordonnées d'AppKit, comme `NSScreen.visibleFrame`.
    static func zone(_ ecran: Ecran, visible: CGRect) -> CGRect {
        let haut = max(ecran.cadre.maxY - visible.maxY, ecran.hauteurBarreMenus, 0)
        let bas = max(visible.minY - ecran.cadre.minY, 0)
        let gauche = max(visible.minX - ecran.cadre.minX, 0)
        let droite = max(ecran.cadre.maxX - visible.maxX, 0)
        return CGRect(
            x: ecran.cadreHaut.minX + gauche,
            y: ecran.cadreHaut.minY + haut,
            width: max(0, ecran.cadreHaut.width - gauche - droite),
            height: max(0, ecran.cadreHaut.height - haut - bas)
        )
    }

    /// Le cadre voulu pour `cadre` dans `zone` ; `nil` s'il y tient déjà, à `tolerance` près.
    static func ajuster(_ cadre: CGRect, dans zone: CGRect) -> CGRect? {
        guard zone.width > 0, zone.height > 0, cadre.width > 0, cadre.height > 0 else { return nil }
        let taille = CGSize(width: min(cadre.width, zone.width), height: min(cadre.height, zone.height))
        let voulu = placer(CGRect(origin: cadre.origin, size: taille), dans: zone)
        return proches(voulu, cadre) ? nil : voulu
    }

    /// Déplacé seulement, juste assez pour entrer dans `zone`. Plus grand qu'elle (taille refusée par son
    /// app), son coin haut gauche y reste : la barre de titre se saisit toujours. Entièrement hors de la
    /// zone, centré dedans.
    static func placer(_ cadre: CGRect, dans zone: CGRect) -> CGRect {
        let depart = cadre.intersects(zone)
            ? cadre.origin
            : CGPoint(x: zone.midX - cadre.width / 2, y: zone.midY - cadre.height / 2)
        return CGRect(
            x: borner(depart.x, longueur: cadre.width, entre: zone.minX, et: zone.maxX),
            y: borner(depart.y, longueur: cadre.height, entre: zone.minY, et: zone.maxY),
            width: cadre.width,
            height: cadre.height
        )
    }

    /// Les deux cadres ne diffèrent que d'arrondis.
    static func proches(_ premier: CGRect, _ second: CGRect) -> Bool {
        abs(premier.minX - second.minX) <= tolerance && abs(premier.minY - second.minY) <= tolerance
            && abs(premier.width - second.width) <= tolerance && abs(premier.height - second.height) <= tolerance
    }

    private static func borner(_ debut: CGFloat, longueur: CGFloat, entre bas: CGFloat, et haut: CGFloat) -> CGFloat {
        longueur >= haut - bas ? bas : min(max(debut, bas), haut - longueur)
    }
}

/// Où ramener une fenêtre : la zone utile de son écran, le cadre de cet écran et ceux des autres écrans
/// (coordonnées du haut).
struct EcranCible: Equatable, Sendable {
    let zone: CGRect
    let cadre: CGRect
    let autres: [CGRect]

    /// La fenêtre est tout entière sur un autre écran : elle n'est pas à tirer dans celui-ci. Une fenêtre qui
    /// le touche, même si elle déborde surtout sur un écran posé au-dessus, y reste à ramener, comme une
    /// fenêtre hors de tout écran.
    func ailleurs(_ fenetre: CGRect) -> Bool {
        !cadre.intersects(fenetre) && autres.contains { $0.intersects(fenetre) }
    }
}
