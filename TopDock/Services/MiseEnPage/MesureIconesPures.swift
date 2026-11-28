import AppKit

extension MesureIcones {
    /// Abscisse où la sonde s'arrête vers la gauche : la fin des menus (plus la marge) quand elle est
    /// connue et à gauche du milieu, sinon le milieu de l'écran. Des icônes qui passent le milieu ne
    /// réservent plus toute la largeur quand les menus sont courts (constaté : icônes
    /// jusqu'à 935 pt sur l'écran de 1920 pt, menus jusqu'à 504, « icônes sur 1920 », barre cachée).
    /// Avec une encoche : son bord droit, que les icônes ne passent pas (ou la fin des menus qui l'ont sautée).
    nonisolated static func limiteGauche(_ cadre: CGRect, finMenus: CGFloat?, encoche: Encoche? = nil) -> CGFloat {
        if let encoche {
            return max(cadre.minX + encoche.fin, cadre.minX + (finMenus ?? 0) + marge)
        }
        guard let finMenus, finMenus > 0 else { return cadre.midX }
        return min(cadre.midX, cadre.minX + finMenus + marge)
    }
}

// MARK: - Fonctions pures

extension MiseEnPage {
    nonisolated static var margeIcones: CGFloat {
        MesureIcones.marge
    }

    /// Ce que montre une sonde : une icône (`true`), autre chose (`false`), ou une fenêtre de Top Dock
    /// (`nil`, on ne sait pas ce qu'il y a dessous). Un élément d'une autre app que celles du fond de la
    /// barre est une icône (écran sans focus), et un point sans élément lisible aussi : mieux vaut compter
    /// une icône de trop que recouvrir une icône. Sans aucune app du fond connue, tout élément compte.
    /// Un menu d'app, une fenêtre ou un élément plus haut que la barre de menus n'est jamais une icône.
    nonisolated static func estIcone(_ sonde: SondeBarreMenus, fonds: Set<pid_t>) -> Bool? {
        switch sonde {
        case .icone, .rien:
            true
        case let .element(pid):
            fonds.isEmpty || !fonds.contains(pid)
        case .fenetre, .menu, .missionControl:
            false
        case .notrePanneau:
            nil
        }
    }

    /// Bord gauche des icônes de droite, à 4 pt près.
    ///
    /// Avec un bord connu, on part de lui : vers la droite s'il n'y a plus d'icône (icônes plus
    /// étroites) ; sinon on n'avance que vers la gauche. Sans bord connu, on part de la droite.
    /// Vers la gauche, on avance par pas de 16 pt en sautant les trous (séparateurs d'Ice ou de
    /// Bartender) jusqu'à 4 sondes vides de suite, puis on affine par pas de 4 pt.
    nonisolated static func bordGaucheIcones(
        connu: CGFloat,
        droite: CGFloat,
        milieu: CGFloat,
        limite: CGFloat? = nil,
        estIcone: (CGFloat) -> Bool
    ) -> CGFloat? {
        let depart: CGFloat
        if connu > 0 {
            let ancien = droite - connu + MesureIcones.marge
            if estIcone(ancien) {
                depart = ancien
            } else {
                // Icônes plus étroites : première icône vers la droite.
                guard let trouve = stride(from: ancien + 16, to: droite, by: 16).first(where: estIcone) else {
                    return nil
                }
                depart = trouve
            }
        } else {
            guard let trouve = stride(from: droite - 8, through: milieu, by: -16).first(where: estIcone) else {
                return nil
            }
            depart = trouve
        }

        var gauche = depart
        var vides = 0
        var x = depart - 16
        // La première icône se cherche dans la moitié droite (elles sont alignées à droite) ; trouvée, la
        // rangée se suit jusqu'à la limite (fin des menus), qui peut être à gauche du milieu.
        let fin = limite ?? milieu
        while x >= fin, vides < 4 {
            if estIcone(x) {
                gauche = x
                vides = 0
            } else {
                vides += 1
            }
            x -= 16
        }
        // Le bord est entre `gauche - 16` (vide) et `gauche` : trois sondes de 4 pt suffisent.
        var affinages = 0
        while affinages < 3, estIcone(gauche - 4) {
            gauche -= 4
            affinages += 1
        }
        return gauche
    }
}
