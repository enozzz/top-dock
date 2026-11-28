import CoreGraphics
@testable import TopDock

/// Descriptions de fenêtres, écrans et bureaux pour les tests.
enum Fabrique {
    static func description(
        _ id: CGWindowID,
        pid: pid_t = 1,
        couche: Int = 0,
        cadre: CGRect = CGRect(x: 100, y: 100, width: 800, height: 600),
        opacite: CGFloat = 1
    ) -> DescriptionFenetre {
        DescriptionFenetre(id: id, pid: pid, couche: couche, cadre: cadre, opacite: opacite)
    }

    static func ecran(_ identifiant: String, x: CGFloat = 0, largeur: CGFloat = 1920) -> Ecran {
        Ecran(
            identifiant: identifiant,
            cadre: CGRect(x: x, y: 0, width: largeur, height: 1080),
            cadreHaut: CGRect(x: x, y: 0, width: largeur, height: 1080),
            hauteurBarreMenus: 24
        )
    }

    static func bureaux(_ identifiant: String, _ ids: [UInt64], actif: UInt64) -> BureauxEcran {
        BureauxEcran(identifiant: identifiant, tous: ids.map { Bureau(id: $0, genre: .utilisateur) }, actif: actif)
    }
}
