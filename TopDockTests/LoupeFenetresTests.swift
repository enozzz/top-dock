import XCTest
@testable import TopDock

/// Loupe des fenêtres d'un bureau en miniature (`LoupeFenetres`) : gain en points, cran commun, marges du bureau,
/// fenêtres rapprochées entre elles.
final class LoupeFenetresTests: XCTestCase {
    // MARK: Fenêtres ancrées

    /// Bureau de 300 × 200 (marge de 5 points, gain de 30 points à ×1,3), fenêtres écartées : une moyenne au milieu,
    /// une grande collée au bord gauche, une petite au-dessus, une collée au coin bas droit.
    private let zone = CGRect(x: 0, y: 0, width: 300, height: 200)
    private let interieur = CGRect(x: 5, y: 5, width: 290, height: 190)
    private let fenetres = [
        CGRect(x: 120, y: 80, width: 60, height: 40),
        CGRect(x: 5, y: 60, width: 100, height: 80),
        CGRect(x: 135, y: 30, width: 30, height: 40),
        CGRect(x: 245, y: 170, width: 50, height: 25),
    ]

    private func loupe(_ cible: Int, facteur: CGFloat = 1.3) -> [CGRect] {
        LoupeFenetres.cadres(fenetres, cible: cible, zone: zone, facteur: facteur)
    }

    private func ecart(_ un: CGRect, _ autre: CGRect) -> CGFloat {
        max(un.minX - autre.maxX, autre.minX - un.maxX, un.minY - autre.maxY, autre.minY - un.maxY)
    }

    func testAncree_laViseeGagneLeMemeNombreDePoints_quelleQueSoitSaTaille() {
        for visee in [CGRect(x: 100, y: 80, width: 40, height: 20), CGRect(x: 50, y: 40, width: 150, height: 100)] {
            let grossie = LoupeFenetres.cadres([visee], cible: 0, zone: zone, facteur: 1.3)[0]
            XCTAssertEqual(grossie.width - visee.width, 30, accuracy: 0.01, "30 points sur son grand côté")
            XCTAssertEqual(grossie.width / grossie.height, visee.width / visee.height, accuracy: 0.001)
            XCTAssertEqual(grossie.midX, visee.midX, accuracy: 0.01, "à sa place")
            XCTAssertEqual(grossie.midY, visee.midY, accuracy: 0.01)
        }
        // Jamais plus grande que le bureau moins sa marge, et dedans.
        let grande = LoupeFenetres.cadres(
            [CGRect(x: 10, y: 50, width: 270, height: 100)],
            cible: 0,
            zone: zone,
            facteur: 2
        )[0]
        XCTAssertEqual(grande.width, 290, accuracy: 0.01)
        XCTAssertTrue(interieur.insetBy(dx: -0.01, dy: -0.01).contains(grande))
    }

    func testAncree_laViseeGardeLaMargeDuBureau() {
        // La grande, collée au bord gauche, grossit vers la droite ; la petite du coin bas droit, vers le haut et
        // la gauche : aucune ne mange la marge.
        for cible in fenetres.indices {
            let grossie = loupe(cible, facteur: 1.6)[cible]
            XCTAssertTrue(interieur.insetBy(dx: -0.01, dy: -0.01).contains(grossie), "\(cible) : \(grossie)")
            XCTAssertGreaterThan(grossie.width, fenetres[cible].width)
        }
    }

    func testAncree_bureauNonEcarte_lesAutresReculentSansQuitterLesBordsQuEllesTouchaient() {
        // Deux fenêtres qui se recouvrent, collées aux coins du cadre, et une petite à part.
        let fenetres = [
            CGRect(x: 5, y: 5, width: 150, height: 100),
            CGRect(x: 120, y: 80, width: 175, height: 115),
            CGRect(x: 10, y: 120, width: 60, height: 40),
        ]
        XCTAssertNil(LoupeFenetres.Decoupe.de(fenetres), "enchevêtrées : pas de découpe")
        let cadres = LoupeFenetres.cadres(fenetres, cible: 2, zone: zone, facteur: 1.6)
        let cran = cadres[0].width / fenetres[0].width
        XCTAssertLessThan(cran, 1, "elles reculent")
        XCTAssertEqual(cadres[1].width / fenetres[1].width, cran, accuracy: 0.001, "du même cran")
        XCTAssertEqual(cadres[0].minX, 5, accuracy: 0.01, "collée au bord gauche, elle y reste")
        XCTAssertEqual(cadres[0].minY, 5, accuracy: 0.01)
        XCTAssertEqual(cadres[1].maxX, 295, accuracy: 0.01, "collée au coin bas droit, elle y reste")
        XCTAssertEqual(cadres[1].maxY, 195, accuracy: 0.01)
        XCTAssertTrue(interieur.insetBy(dx: -0.01, dy: -0.01).contains(cadres[2]))
    }

    // MARK: Fenêtres rapprochées

    /// Trois fenêtres de même taille écartées : une en haut au milieu, deux collées en bas.
    private let triangle = [
        CGRect(x: 78.75, y: 5, width: 142.5, height: 92.5),
        CGRect(x: 5, y: 102.5, width: 142.5, height: 92.5),
        CGRect(x: 152.5, y: 102.5, width: 142.5, height: 92.5),
    ]

    func testRapprochees_laViseeEnHaut_lesDeuxDuBasRestentCollees_auMilieu() {
        let cadres = LoupeFenetres.cadres(triangle, cible: 0, zone: zone, facteur: 1.3)
        XCTAssertEqual(cadres[0].width, 172.5, accuracy: 0.01, "la visée gagne ses 30 points")
        XCTAssertEqual(cadres[0].midX, 150, accuracy: 0.01)
        XCTAssertEqual(cadres[0].minY, 5, accuracy: 0.01, "sans entrer dans la marge du haut")
        XCTAssertEqual(cadres[2].minX - cadres[1].maxX, 5, accuracy: 0.01, "collées entre elles")
        XCTAssertEqual((cadres[1].maxX + cadres[2].minX) / 2, 150, accuracy: 0.01, "sur l'axe du milieu")
        XCTAssertGreaterThan(cadres[1].minX, 20, "elles s'éloignent des bords")
        XCTAssertLessThan(cadres[2].maxX, 280)
        XCTAssertEqual(cadres[1].minY - cadres[0].maxY, 5, accuracy: 0.01, "collées à la visée")
        XCTAssertEqual(cadres[1].width / 142.5, cadres[2].width / 142.5, accuracy: 0.001, "du même cran")
        for cadre in cadres {
            XCTAssertTrue(interieur.insetBy(dx: -0.01, dy: -0.01).contains(cadre))
        }
    }

    func testRapprochees_uneRangee_lesVoisinesRestentColleesALaVisee() {
        let rangee = [
            CGRect(x: 5, y: 60, width: 93, height: 60),
            CGRect(x: 103, y: 60, width: 94, height: 60),
            CGRect(x: 202, y: 60, width: 93, height: 60),
        ]
        for cible in rangee.indices {
            let cadres = LoupeFenetres.cadres(rangee, cible: cible, zone: zone, facteur: 1.3)
            XCTAssertEqual(cadres[1].minX - cadres[0].maxX, 5, accuracy: 0.01, "collées (visée \(cible))")
            XCTAssertEqual(cadres[2].minX - cadres[1].maxX, 5, accuracy: 0.01, "collées (visée \(cible))")
            XCTAssertGreaterThan(cadres[cible].width, rangee[cible].width)
            for cadre in cadres {
                XCTAssertTrue(interieur.insetBy(dx: -0.01, dy: -0.01).contains(cadre))
            }
        }
        // Visée au milieu : elle reste à sa place, ses voisines se resserrent contre elle.
        let milieu = LoupeFenetres.cadres(rangee, cible: 1, zone: zone, facteur: 1.3)
        XCTAssertEqual(milieu[1].midX, rangee[1].midX, accuracy: 0.2)
        // Visée au bord : les deux autres la suivent, la place libérée va au bord d'en face.
        let bord = LoupeFenetres.cadres(rangee, cible: 0, zone: zone, facteur: 1.3)
        XCTAssertEqual(bord[0].minX, 5, accuracy: 0.01)
        XCTAssertLessThanOrEqual(bord[2].maxX, 295.01)
    }

    func testRapprochees_pasDePlace_leCranSArreteEtLaViseeGrossitMoins() {
        let rangee = [
            CGRect(x: 5, y: 50, width: 93, height: 90),
            CGRect(x: 103, y: 50, width: 94, height: 90),
            CGRect(x: 202, y: 50, width: 93, height: 90),
        ]
        let cadres = LoupeFenetres.cadres(rangee, cible: 1, zone: zone, facteur: 2)
        XCTAssertEqual(cadres[0].width / 93, LoupeFenetres.cranMin, accuracy: 0.001)
        XCTAssertGreaterThan(cadres[1].width, 94)
        XCTAssertLessThan(cadres[1].width, 194, "moins que les 100 points voulus")
        XCTAssertEqual(cadres[1].minX - cadres[0].maxX, 5, accuracy: 0.01)
        XCTAssertEqual(cadres[2].minX - cadres[1].maxX, 5, accuracy: 0.01)
        for cadre in cadres {
            XCTAssertTrue(interieur.insetBy(dx: -0.01, dy: -0.01).contains(cadre))
        }
    }

    func testAncree_dUneViseeALAutre_lesAutresGardentLeurTaille() {
        for configuration in [fenetres, triangle] {
            for (avant, apres) in [(0, 2), (1, 0), (2, 1)] {
                let un = LoupeFenetres.cadres(configuration, cible: avant, zone: zone, facteur: 1.3)
                let deux = LoupeFenetres.cadres(configuration, cible: apres, zone: zone, facteur: 1.3)
                for rang in configuration.indices where rang != avant && rang != apres {
                    XCTAssertEqual(un[rang].size.width, deux[rang].size.width, accuracy: 0.001, "\(rang)")
                    XCTAssertEqual(un[rang].size.height, deux[rang].size.height, accuracy: 0.001, "\(rang)")
                }
                XCTAssertEqual(
                    deux[avant].width / configuration[avant].width,
                    un[apres].width / configuration[apres].width,
                    accuracy: 0.001,
                    "la quittée revient au cran de celle qui grossit"
                )
            }
        }
    }

    func testAncree_sansRecouvrement_laViseeGardeLEcartDuBureau() {
        for cible in fenetres.indices {
            for facteur: CGFloat in [1.1, 1.3, 2] {
                let cadres = loupe(cible, facteur: facteur)
                XCTAssertGreaterThanOrEqual(cadres[cible].width, fenetres[cible].width)
                for cadre in cadres {
                    XCTAssertTrue(interieur.insetBy(dx: -0.01, dy: -0.01).contains(cadre), "\(cadre) dans le bureau")
                }
                for (rang, cadre) in cadres.enumerated() where rang != cible {
                    let attendu = min(5, ecart(fenetres[rang], fenetres[cible]))
                    XCTAssertGreaterThanOrEqual(
                        ecart(cadre, cadres[cible]),
                        attendu - 0.02,
                        "écart de \(rang) avec la visée \(cible), ×\(facteur)"
                    )
                    XCTAssertGreaterThanOrEqual(cadre.width, fenetres[rang].width * LoupeFenetres.cranMin - 0.01)
                }
                for un in cadres.indices {
                    for autre in cadres.indices where autre > un {
                        XCTAssertFalse(
                            LoupeFenetres.chevauchent(cadres[un].insetBy(dx: 0.01, dy: 0.01), cadres[autre]),
                            "\(un) et \(autre) (visée \(cible), ×\(facteur))"
                        )
                    }
                }
            }
        }
    }

    func testAncree_assezDePlace_rienNeRecule() {
        let loin = [CGRect(x: 10, y: 10, width: 40, height: 30), CGRect(x: 200, y: 140, width: 40, height: 30)]
        let cadres = LoupeFenetres.cadres(loin, cible: 0, zone: zone, facteur: 1.3)
        XCTAssertEqual(cadres[1], loin[1])
        XCTAssertGreaterThan(cadres[0].width, loin[0].width)
        XCTAssertGreaterThanOrEqual(cadres[0].minX, 5 - 0.01, "ramenée dans la marge")
    }

    func testAncree_pasDePlace_laViseeGrossitMoins() {
        let serrees = [CGRect(x: 100, y: 50, width: 100, height: 100), CGRect(x: 202, y: 50, width: 60, height: 100)]
        let cadres = LoupeFenetres.cadres(serrees, cible: 0, zone: zone, facteur: 2)
        XCTAssertGreaterThanOrEqual(cadres[1].width / serrees[1].width, LoupeFenetres.cranMin - 0.001)
        XCTAssertGreaterThan(cadres[0].width, 100)
        XCTAssertLessThan(cadres[0].width, 200, "moins que les 100 points voulus")
        XCTAssertGreaterThanOrEqual(ecart(cadres[0], cadres[1]), 2 - 0.02, "l'écart qu'elles avaient")
    }

    func testAncree_fenetresSuperposees_neSeGenentPas() {
        // Bureau non écarté : une fenêtre qui recouvrait déjà la visée ne l'empêche pas de grossir.
        let superposees = [CGRect(x: 100, y: 50, width: 100, height: 80), CGRect(x: 140, y: 70, width: 120, height: 90)]
        let cadres = LoupeFenetres.cadres(superposees, cible: 0, zone: zone, facteur: 1.3)
        XCTAssertEqual(cadres[1], superposees[1])
        XCTAssertEqual(cadres[0].width, 130, accuracy: 0.01)
    }

    func testRapprochees_bureauNonEcarte_lesFenetresSeResserrentDansLeBureau() {
        // Deux fenêtres disjointes qui touchent le bord du bureau : le cadre va jusqu'au bord, rien n'en sort.
        let collees = [CGRect(x: 0, y: 0, width: 140, height: 90), CGRect(x: 150, y: 100, width: 150, height: 100)]
        for cible in collees.indices {
            let cadres = LoupeFenetres.cadres(collees, cible: cible, zone: zone, facteur: 1.3)
            XCTAssertGreaterThan(cadres[cible].width, collees[cible].width)
            XCTAssertFalse(LoupeFenetres.chevauchent(cadres[0], cadres[1]))
            for cadre in cadres {
                XCTAssertTrue(zone.insetBy(dx: -0.01, dy: -0.01).contains(cadre))
            }
        }
    }

    func testAncree_sansLoupe_rienNeBouge() {
        XCTAssertEqual(loupe(0, facteur: 1), fenetres)
        XCTAssertEqual(LoupeFenetres.cadres(fenetres, cible: 9, zone: zone, facteur: 1.5), fenetres)
        XCTAssertEqual(LoupeFenetres.cadres(fenetres, cible: 0, zone: .null, facteur: 1.5), fenetres)
        XCTAssertEqual(LoupeFenetres.cadres([zone], cible: 0, zone: zone, facteur: 1.5), [zone])
    }
}
