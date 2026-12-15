import CoreGraphics
import XCTest
@testable import TopDock

/// Loupe des bureaux côte à côte : calcul pur de la rangée grossie.
final class LoupeCasesTests: XCTestCase {
    /// Trois bureaux de 100 × 60, à 10 pt du haut et 8 pt l'un de l'autre ; une fenêtre de 40 × 30 dans chacun.
    private func rangee() -> DispositionApercus {
        let cases = [10, 118, 226].map { CGRect(x: CGFloat($0), y: 10, width: 100, height: 60) }
        let fenetres = cases.map { CGRect(x: $0.minX + 20, y: $0.minY + 10, width: 40, height: 30) }
        var rangee = DispositionApercus(
            panneau: CGRect(x: 0, y: 0, width: 336, height: 80),
            cellules: fenetres,
            images: fenetres,
            plus: nil,
            cadreCommun: nil,
            legende: nil,
            bande: nil
        )
        rangee.groupesInclus = cases.enumerated().map { rang, cadre in
            GroupeInclus(
                nom: "",
                rangs: [rang],
                cadre: cadre,
                place: cadre,
                superpose: true,
                bureau: UInt64(rang + 1)
            )
        }
        return rangee
    }

    func testAucune_laRangeeTelleQuelle() {
        let rangee = rangee()
        XCTAssertEqual(LoupeCases.aucune.appliquer(rangee), LoupeCases.Rangee(rangee: rangee, decalage: 0))
    }

    func testCaseGrossie_grossitVersLeBasEtResteCentree() {
        let rangee = rangee()
        let grossie = LoupeCases(facteurs: [2: 1.5]).appliquer(rangee)
        XCTAssertEqual(grossie.decalage, -25, "la moitié du surplus de chaque côté")
        XCTAssertEqual(grossie.rangee.panneau.width, 386)
        let cadres = grossie.rangee.groupesInclus.map { $0.cadre.offsetBy(dx: grossie.decalage, dy: 0) }
        XCTAssertEqual(cadres[0], CGRect(x: -15, y: 10, width: 100, height: 60), "la voisine de gauche s'écarte")
        XCTAssertEqual(cadres[1], CGRect(x: 93, y: 10, width: 150, height: 90), "même milieu, même haut")
        XCTAssertEqual(cadres[2], CGRect(x: 251, y: 10, width: 100, height: 60), "la voisine de droite s'écarte")
        // Sa fenêtre grossit avec elle, à la même place dans la case.
        let fenetre = grossie.rangee.images[1].offsetBy(dx: grossie.decalage, dy: 0)
        XCTAssertEqual(fenetre, CGRect(x: 123, y: 25, width: 60, height: 45))
        XCTAssertEqual(grossie.rangee.cellules[1], grossie.rangee.images[1])
        XCTAssertEqual(grossie.rangee.images[0].width, 40, "les autres fenêtres gardent leur taille")
    }

    func testDeuxCasesEnRoute_lesBoutsNeBougentPas() {
        let rangee = rangee()
        // À mi-chemin d'une case à sa voisine : le surplus total est le même qu'une case grossie seule.
        let seule = LoupeCases(facteurs: [1: 1.5]).appliquer(rangee)
        let enRoute = LoupeCases(facteurs: [1: 1.25, 2: 1.25]).appliquer(rangee)
        let gauche = { (grossie: LoupeCases.Rangee) in grossie.rangee.groupesInclus[0].cadre.minX + grossie.decalage }
        let droite = { (grossie: LoupeCases.Rangee) in grossie.rangee.groupesInclus[2].cadre.maxX + grossie.decalage }
        XCTAssertEqual(gauche(seule), gauche(enRoute))
        XCTAssertEqual(droite(seule), droite(enRoute))
    }

    func testProfondeur_laPlusHauteCaseDescendToute() {
        XCTAssertEqual(LoupeCases.profondeur(rangee(), facteur: 1.5), 30)
        XCTAssertEqual(LoupeCases.profondeur(rangee(), facteur: 1), 0)
    }

    func testAmortie_auMemeRythmeQueLaRangee_etArriveeEnsemble() {
        // La rangée et la case partent ensemble, une image toutes les 16 ms : à chaque image, la même part de leur
        // course ; la rangée posée, la case l'est aussi.
        var cases = LoupeCases.aucune
        var origine: CGFloat = 0
        let (but, facteur): (CGFloat, CGFloat) = (-240, 1.5)
        var images = 0
        while origine != but, images < 200 {
            cases = cases.amortie(vers: 2, facteur: facteur, duree: 1.0 / 60)
            origine = SuiviRangee.amorti(de: origine, vers: but, duree: 1.0 / 60)
            images += 1
            let partRangee = origine / but
            let partCase = ((cases.facteurs[2] ?? 1) - 1) / (facteur - 1)
            XCTAssertEqual(partCase, partRangee, accuracy: 0.01, "image \(images)")
        }
        XCTAssertEqual(origine, but)
        XCTAssertTrue(cases.arrivee(vise: 2, facteur: facteur), "la case a fini de grossir avec la rangée")
    }

    func testAmortie_lAncienneRevientAuMemeRythme() {
        let depart = LoupeCases(facteurs: [1: 1.5])
        let pas = depart.amortie(vers: 2, facteur: 1.5, duree: 0.05)
        XCTAssertEqual((pas.facteurs[1] ?? 1) - 1, 1.5 - (pas.facteurs[2] ?? 1), accuracy: 0.0001)
        var cases = pas
        for _ in 0 ..< 120 {
            cases = cases.amortie(vers: 2, facteur: 1.5, duree: 1.0 / 60)
        }
        XCTAssertEqual(cases, LoupeCases(facteurs: [2: 1.5]))
        XCTAssertEqual(cases.amortie(vers: nil, facteur: 1.5, duree: 10), .aucune)
    }

    func testAvancee_versLaVisee_lAncienneRevient() {
        let depart = LoupeCases(facteurs: [1: 1.5])
        let milieu = depart.avancee(vers: 2, facteur: 1.5, fraction: 0.5)
        XCTAssertEqual(milieu.facteurs[1] ?? 0, 1.25, accuracy: 0.0001)
        XCTAssertEqual(milieu.facteurs[2] ?? 0, 1.25, accuracy: 0.0001)
        XCTAssertFalse(milieu.arrivee(vise: 2, facteur: 1.5))
        let fin = milieu.avancee(vers: 2, facteur: 1.5, fraction: 0.6)
        XCTAssertEqual(fin, LoupeCases(facteurs: [2: 1.5]), "l'ancienne a retrouvé sa taille, rien ne dépasse")
        XCTAssertTrue(fin.arrivee(vise: 2, facteur: 1.5))
        XCTAssertEqual(fin.avancee(vers: nil, facteur: 1.5, fraction: 1), .aucune)
        XCTAssertTrue(LoupeCases.aucune.arrivee(vise: nil, facteur: 1.5))
    }

    func testAvancee_dUnCoup_memeVersAucuneCase() {
        XCTAssertEqual(LoupeCases(facteurs: [2: 1.5]).avancee(vers: nil, facteur: 1, fraction: 1), .aucune)
        XCTAssertEqual(
            LoupeCases(facteurs: [2: 1.7]).avancee(vers: 3, facteur: 1.3, fraction: 1),
            LoupeCases(facteurs: [3: 1.3])
        )
        // La course part du plus grand grossissement en cours, même plus grand que celui voulu.
        let moitie = LoupeCases(facteurs: [2: 1.5]).avancee(vers: nil, facteur: 1, fraction: 0.5)
        XCTAssertEqual(moitie.facteurs[2] ?? 0, 1.25, accuracy: 0.0001)
    }

    func testBorne_laCaseGrossieTientALEcran() {
        let rangee = rangee()
        let ecran = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let borne = { (visible: CGRect) in
            LoupeCases.borne(1.5, rangee: rangee, haut: 500, visible: visible, bord: 8)
        }
        XCTAssertEqual(borne(ecran), 1.5, "de la place : le réglage")
        // Sous le panneau (80 de haut, son haut à 500), 15 points avant le bord : un quart de la case de 60.
        XCTAssertEqual(borne(CGRect(x: 0, y: 397, width: 1000, height: 603)) ?? 0, 1.25, accuracy: 0.0001)
        // 120 points entre les bords pour une case de 100.
        XCTAssertEqual(borne(CGRect(x: 0, y: 0, width: 136, height: 1000)) ?? 0, 1.2, accuracy: 0.0001)
        XCTAssertNil(borne(CGRect(x: 0, y: 412, width: 1000, height: 588)), "plus de place : pas de loupe")
    }

    func testNomSousLaCase_suitSansGrossir() {
        var rangee = rangee()
        rangee.groupesInclus[1].place = CGRect(x: 118, y: 76, width: 100, height: 16)
        let grossie = LoupeCases(facteurs: [2: 1.5]).appliquer(rangee).rangee.groupesInclus[1]
        XCTAssertEqual(grossie.place, CGRect(x: 118, y: 106, width: 150, height: 16))
    }

    func testCaseAbsente_rienNeGrossit() {
        let rangee = rangee()
        XCTAssertEqual(LoupeCases(facteurs: [9: 1.5]).appliquer(rangee).rangee, rangee)
    }
}
