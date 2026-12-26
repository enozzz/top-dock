import CoreGraphics

/// Ce qu'a donné une fenêtre ramenée dans un écran (`ActionsFenetres.ramener`).
enum AjustementFenetre: Equatable, Sendable {
    /// Déplacée ou rapetissée : cadres d'avant et d'après, en coordonnées du haut.
    case ajustee(avant: CGRect, apres: CGRect)
    /// Elle y tenait déjà, à cette place : rien n'a été fait.
    case dejaDedans(CGRect)
    /// Pas d'élément d'accessibilité : fenêtre sur un bureau qui n'est pas affiché (macOS ne la donne qu'une
    /// fois son bureau à l'écran), fermée entre-temps, ou app qui ne répond pas ; ou place inconnue du
    /// serveur de fenêtres.
    case inaccessible
    /// Son app n'a changé ni sa position ni sa taille.
    case refusee
    /// Son cadre est sur un autre écran (pas encore à jour juste après l'envoi, ou fenêtre ramenée là à la
    /// main) : rien n'a été fait.
    case ailleurs(CGRect)
}

/// Une fenêtre à ramener dans un écran, lue et posée par son app (coordonnées du haut).
///
/// macOS replace lui-même la fenêtre envoyée sur le bureau d'un autre écran, sans le dire à son app : celle-ci
/// la croit encore à son ancienne place, et c'est cette place que rend l'accessibilité. Seul le serveur de
/// fenêtres dit où elle est vraiment, et une app ignore une position où elle croit déjà sa fenêtre.
struct FenetrePosable {
    /// Où elle est vraiment, d'après le serveur de fenêtres ; `nil` s'il ne la donne pas.
    let place: () -> CGRect?
    /// Où son app la croit ; `nil` si l'app ne la donne pas.
    let crue: () -> CGRect?
    let poserPosition: (CGPoint) -> Void
    /// Le coin haut gauche ne bouge pas.
    let poserTaille: (CGSize) -> Void

    /// Ramène la fenêtre dans la zone utile de `cible`, plus petite si elle n'y tient pas, déplacée juste
    /// assez pour y entrer (`CadreDansEcran`). Vraiment sur un autre écran, elle n'est pas touchée : la poser
    /// dans cette zone la ramènerait sur cet écran.
    func ramener(vers cible: EcranCible) -> AjustementFenetre {
        // Jamais la place que croit son app à défaut de la vraie : c'est celle d'avant l'envoi.
        guard let croyance = crue(), let avant = place() else { return .inaccessible }
        guard !cible.ailleurs(avant) else { return .ailleurs(avant) }
        guard let voulu = CadreDansEcran.ajuster(avant, dans: cible.zone) else { return .dejaDedans(avant) }
        // La position d'abord : la taille voulue tient alors dans l'écran depuis le coin haut gauche.
        let dejaCrue = Self.proches(croyance.origin, voulu.origin)
        let enPlace = dejaCrue && Self.proches(avant.origin, voulu.origin)
        if !enPlace {
            deplacer(vers: voulu.origin, depuis: croyance.origin)
        }
        if voulu.size != avant.size {
            poserTaille(voulu.size)
        }
        // Son app l'a posée elle-même : ce qu'elle en dit est de nouveau juste.
        let lu = crue() ?? voulu
        // Rien n'a changé pour elle : refusé, sauf si elle la croyait déjà là (elle ne dit alors rien d'un
        // refus, la relecture suivante le voit) ou déjà au cadre voulu (elle l'a posée seule, le serveur de
        // fenêtres est en retard).
        guard !CadreDansEcran.proches(lu, croyance) || CadreDansEcran.proches(lu, voulu) || (dejaCrue && !enPlace)
        else {
            return .refusee
        }
        // Taille refusée (taille minimale, fenêtre de taille fixe) : replacée d'après sa taille réelle, sa
        // barre de titre dans l'écran.
        let replacee = CadreDansEcran.placer(lu, dans: cible.zone)
        guard !CadreDansEcran.proches(replacee, lu) else { return .ajustee(avant: avant, apres: lu) }
        deplacer(vers: replacee.origin, depuis: lu.origin)
        return .ajustee(avant: avant, apres: replacee)
    }

    /// L'app croit déjà sa fenêtre à cette place : un point à côté d'abord, sinon elle ne ferait rien.
    private func deplacer(vers voulue: CGPoint, depuis croyance: CGPoint) {
        if Self.proches(voulue, croyance) {
            poserPosition(CGPoint(x: voulue.x, y: voulue.y + CadreDansEcran.tolerance))
        }
        poserPosition(voulue)
    }

    private static func proches(_ premier: CGPoint, _ second: CGPoint) -> Bool {
        abs(premier.x - second.x) <= CadreDansEcran.tolerance && abs(premier.y - second.y) <= CadreDansEcran.tolerance
    }
}
