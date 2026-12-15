import AppKit

// MARK: - Bureau en miniature, sans la barre de menus

/// Un bureau en miniature, seul ou côte à côte, montre l'écran sans la bande de la barre de menus : elle n'y
/// est pas dessinée, et une fenêtre agrandie y touche les quatre bords au lieu de laisser un jour en haut. Le
/// fond d'écran perd la même bande. Barre de menus masquée automatiquement : l'écran entier. Une fenêtre posée
/// sous la bande (sans bordure, ou restée là depuis un masquage) déborde du haut de l'aperçu, comme une fenêtre
/// plus grande que l'écran déborde de ses côtés.
extension Apercus {
    /// Clé d'un fond recadré : son image, la taille de l'écran (points) et la bande retirée.
    struct FondRogne: Hashable {
        let url: URL
        let largeur: CGFloat
        let hauteur: CGFloat
        let bande: CGFloat
    }

    /// Fonds recadrés gardés au plus (vidés avec les fonds réduits).
    static let fondsRognesMax = 16

    /// Hauteur que la barre de menus réserve en haut de cet écran : celle que retiennent les barres (vue même
    /// quand un autre bureau de l'écran la cache, une app en plein écran), sinon celle du cadre visible du
    /// moment. Bornée au quart de l'écran contre une valeur aberrante.
    func bandeBarreMenus(_ ecran: Ecran) -> CGFloat {
        let bande = dependances.bandeBarreMenus?(ecran)
            ?? Self.bandeBarreMenus(ecran, visible: dependances.cadreVisible(ecran))
        return min(max(0, bande), ecran.cadre.height / 4)
    }

    /// Ce que montre un bureau de cet écran en miniature, en coordonnées du haut.
    func cadreEnMiniature(_ ecran: Ecran) -> CGRect {
        Self.cadreEnMiniature(ecran, bande: bandeBarreMenus(ecran))
    }

    /// Fond de ce bureau (`image`, lue à `url`), sans la bande de la barre de menus. Le même recadrage est rendu
    /// d'une ouverture à l'autre et pour chaque case qui partage le fond : une image nouvelle serait recopiée à
    /// chaque fois pour l'affichage.
    func fondSansBarre(_ image: CGImage, url: URL, ecran: Ecran) -> CGImage {
        let cle = FondRogne(
            url: url,
            largeur: ecran.cadre.width,
            hauteur: ecran.cadre.height,
            bande: bandeBarreMenus(ecran)
        )
        if let connu = fondsRognes[cle] {
            return connu
        }
        if fondsRognes.count >= Self.fondsRognesMax {
            fondsRognes.removeAll()
        }
        let rogne = Self.fondSansBarre(image, ecran: ecran.cadre.size, bande: cle.bande)
        fondsRognes[cle] = rogne
        return rogne
    }

    /// Hauteur que réserve en haut de l'écran son cadre visible (`visible`, en coordonnées d'AppKit) : celle où
    /// une fenêtre agrandie s'arrête.
    nonisolated static func bandeBarreMenus(_ ecran: Ecran, visible: CGRect) -> CGFloat {
        max(0, ecran.cadre.maxY - visible.maxY)
    }

    nonisolated static func cadreEnMiniature(_ ecran: Ecran, bande: CGFloat) -> CGRect {
        CGRect(
            x: ecran.cadreHaut.minX,
            y: ecran.cadreHaut.minY + bande,
            width: ecran.cadreHaut.width,
            height: ecran.cadreHaut.height - bande
        )
    }

    /// Partie du fond que l'écran montre sous la barre de menus. macOS remplit l'écran (`ecran`, en points) avec
    /// l'image, centrée, sans la déformer : la partie de l'image à l'écran est ainsi réduite, puis la `bande` du
    /// haut en est retirée (les lignes d'une `CGImage` se comptent depuis le haut). Le calque qui la reçoit la
    /// remplit sans rien en couper de plus (même proportion que le bureau en miniature). Le recadrage partage les
    /// pixels de l'image.
    nonisolated static func fondSansBarre(_ image: CGImage, ecran: CGSize, bande: CGFloat) -> CGImage {
        let largeur = CGFloat(image.width)
        let hauteur = CGFloat(image.height)
        guard bande > 0, ecran.width > 0, ecran.height > bande, largeur > 0, hauteur > 0 else { return image }
        // Points de l'écran par pixel de l'image.
        let echelle = max(ecran.width / largeur, ecran.height / hauteur)
        let montree = CGSize(width: ecran.width / echelle, height: ecran.height / echelle)
        let retiree = bande / echelle
        let cadre = CGRect(
            x: (largeur - montree.width) / 2,
            y: (hauteur - montree.height) / 2 + retiree,
            width: montree.width,
            height: montree.height - retiree
        )
        return image.cropping(to: cadre.integral.intersection(CGRect(x: 0, y: 0, width: largeur, height: hauteur)))
            ?? image
    }
}

extension BarresController {
    /// Les aperçus de l'app lisent la hauteur de la barre de menus que retiennent les barres (`hauteurBarreMenus`),
    /// rien si macOS la masque : le cadre visible ne la réserve plus quand l'écran montre une app en plein écran,
    /// et les bureaux en miniature de cet écran changeaient de taille.
    func avecBarreMenusRetenue(_ dependances: DependancesApercus) -> DependancesApercus {
        var dependances = dependances
        dependances.bandeBarreMenus = { [weak self] ecran in
            self?.barreMenusMasqueeParMacOS() == true ? 0 : ecran.hauteurBarreMenus
        }
        return dependances
    }
}
