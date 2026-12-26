import XCTest
@testable import TopDock

/// Place de la loupe sous la barre de menus (la rangée étirée sous elle : `VagueLoupeTests`).
final class LoupeTests: XCTestCase {
    func testTroisFoisTientEnHauteur() {
        let parametres = ParametresMiseEnPage.standard
        for hauteurBarre in [24, 33, 37] as [CGFloat] {
            for agrandissement in [1.2, 2, 2.6, 3] as [CGFloat] {
                let place = Loupe.hauteurSousBarre(
                    parametres: parametres,
                    agrandissement: agrandissement,
                    hauteurBarre: hauteurBarre,
                    echelle: 2
                )
                // Même calcul que la vue : rangée centrée dans la barre, pastille qui descend de l'agrandissement
                // de ses logos, bulle dessous.
                let haut = max(-3, ((hauteurBarre - 30) / 2).rounded(.down)) + 3
                let basPastille = haut + 24 + 20 * (agrandissement - 1)
                let basBulle = basPastille + Loupe.ecartBulle + Loupe.hauteurBulle
                XCTAssertLessThanOrEqual(basBulle, hauteurBarre + place, "barre \(hauteurBarre), \(agrandissement)×")
                let sansBulle = Loupe.hauteurSousBarre(
                    parametres: parametres,
                    agrandissement: agrandissement,
                    hauteurBarre: hauteurBarre,
                    echelle: 2,
                    avecBulle: false
                )
                XCTAssertEqual(sansBulle, (basPastille + 3 - hauteurBarre).rounded(.up), "le verre sous la pastille")
            }
        }
        // L'ancienne place fixe (52 pt) ne suffisait pas à 3× : la nouvelle est plus grande.
        XCTAssertGreaterThan(
            Loupe.hauteurSousBarre(parametres: parametres, agrandissement: 3, hauteurBarre: 24, echelle: 2),
            52
        )
    }
}
