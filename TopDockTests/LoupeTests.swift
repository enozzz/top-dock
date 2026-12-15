import XCTest
@testable import TopDock

final class LoupeTests: XCTestCase {
    private let loupe = Loupe()
    private let positions: [CGFloat] = [0, 23, 46, 69, 92, 115, 138]

    func testLeLogoPointeEstLePlusGrand() {
        let cadres = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 79)
        let tailles = cadres.map(\.width)
        XCTAssertEqual(tailles.firstIndex(of: tailles.max() ?? 0), 3)
        XCTAssertEqual(tailles[3], 40, accuracy: 0.5)
        XCTAssertGreaterThan(tailles[2], tailles[1])
        XCTAssertEqual(tailles[0], 20)
    }

    func testLesLogosNeSeRecouvrentPas() {
        let cadres = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 60)
        for (gauche, droite) in zip(cadres, cadres.dropFirst()) {
            XCTAssertLessThanOrEqual(gauche.maxX, droite.minX + 0.001)
        }
    }

    // MARK: - Groupes soudés

    func testGroupeSoude_memeTailleEtEcartsGardes_pourChaquePosition() {
        let blocs: [Int?] = [nil, 0, 0, 0, nil, 1, nil]
        var pointeur: CGFloat = -40
        while pointeur < 200 {
            let cadres = loupe.cadres(
                positions: positions,
                taille: 20,
                ecart: 3,
                haut: 2,
                pointeur: pointeur,
                blocs: blocs
            )
            XCTAssertEqual(cadres[1].width, cadres[2].width, accuracy: 0.0001, "pointeur \(pointeur)")
            XCTAssertEqual(cadres[2].width, cadres[3].width, accuracy: 0.0001)
            XCTAssertEqual(cadres[2].minX - cadres[1].maxX, 3, accuracy: 0.0001, "écart du repos gardé")
            XCTAssertEqual(cadres[3].minX - cadres[2].maxX, 3, accuracy: 0.0001)
            for (gauche, droite) in zip(cadres, cadres.dropFirst()) {
                XCTAssertLessThanOrEqual(gauche.maxX, droite.minX + 0.001, "aucun recouvrement")
            }
            pointeur += 1.7
        }
    }

    func testGroupeSoude_entierAuMaximumQuandLaSourisEstDessus() {
        let blocs: [Int?] = [nil, 0, 0, 0, nil, nil, nil]
        let cadres = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 33, blocs: blocs)
        XCTAssertEqual(cadres[1].width, 40, accuracy: 0.01)
        XCTAssertEqual(cadres[3].width, 40, accuracy: 0.01, "le bout du groupe aussi : pas de vague")
        let seule = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 33)
        XCTAssertLessThan(seule[3].width, 40, "sans groupe, la vague habituelle")
    }

    func testGroupeSoude_continuAuxBords() {
        let blocs: [Int?] = [nil, 0, 0, nil, nil, nil, nil]
        let avant = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 32.999, blocs: blocs)
        let apres = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 33.001, blocs: blocs)
        for (gauche, droite) in zip(avant, apres) {
            XCTAssertEqual(gauche.width, droite.width, accuracy: 0.01, "aucun saut à l'entrée du groupe")
        }
    }

    func testLesLogosGrossissentVersLeBas() {
        let cadres = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 79)
        XCTAssertTrue(cadres.allSatisfy { $0.minY == 2 })
    }

    func testLePointSousLaSourisResteEnPlace() {
        let cadres = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 79)
        XCTAssertEqual(cadres[3].midX, 79, accuracy: 0.5)
    }

    func testLoinDeLaSourisRienNeBouge() {
        let cadres = loupe.cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 500)
        XCTAssertTrue(cadres.allSatisfy { $0.width == 20 })
    }

    func testUnSeulLogo() throws {
        let cadres = loupe.cadres(positions: [24], taille: 20, ecart: 3, haut: 2, pointeur: 34, zone: 24 ... 44)
        let cadre = try XCTUnwrap(cadres.first)
        XCTAssertEqual(cadres.count, 1)
        XCTAssertEqual(cadre.width, 40, accuracy: 0.5)
        XCTAssertEqual(cadre.minY, 2)
        XCTAssertTrue(loupe.cadres(positions: [], taille: 20, ecart: 3, haut: 2, pointeur: 0).isEmpty)
    }

    /// Pastille active de 7 logos : zone 24 … 185, fenêtre de -3 … 400 dans ses coordonnées.
    func testLaRangeeAgrandieResteDansLaFenetre() {
        let decales = positions.map { $0 + 24 }
        let fenetre: ClosedRange<CGFloat> = -3 ... 400
        for agrandissement in [1.5, 2, 3] as [CGFloat] {
            let loupe = Loupe(agrandissementMax: agrandissement)
            for pas in 0 ... 200 {
                let pointeur = 24 + CGFloat(pas) * 0.8
                let cadres = loupe.cadres(
                    positions: decales,
                    taille: 20,
                    ecart: 3,
                    haut: 2,
                    pointeur: pointeur,
                    zone: 24 ... 185,
                    limite: fenetre
                )
                guard let premier = cadres.first, let dernier = cadres.last else { return XCTFail("aucun cadre") }
                XCTAssertGreaterThanOrEqual(premier.minX, fenetre.lowerBound - 0.001, "pointeur \(pointeur)")
                XCTAssertLessThanOrEqual(dernier.maxX, fenetre.upperBound + 0.001, "pointeur \(pointeur)")
            }
        }
    }

    func testLaRangeeQuiTientResteDansLaPastille() {
        // Trois logos dans une large pastille : la rangée agrandie tient, elle ne sort pas de la zone.
        let loupe = Loupe(agrandissementMax: 3)
        let zone: ClosedRange<CGFloat> = 24 ... 234
        for pointeur in stride(from: CGFloat(0), through: 260, by: 1) {
            let cadres = loupe.cadres(
                positions: [24, 47, 70],
                taille: 20,
                ecart: 3,
                haut: 2,
                pointeur: pointeur,
                zone: zone
            )
            guard let premier = cadres.first, let dernier = cadres.last else { return XCTFail("aucun cadre") }
            XCTAssertGreaterThanOrEqual(premier.minX, zone.lowerBound - 0.001, "pointeur \(pointeur)")
            XCTAssertLessThanOrEqual(dernier.maxX, zone.upperBound + 0.001, "pointeur \(pointeur)")
        }
    }

    func testSuiviContinu_pasDeSaut() {
        let decales = positions.map { $0 + 24 }
        let loupe = Loupe(agrandissementMax: 3)
        var precedents: [CGRect]?
        for pas in 0 ... 2400 {
            let pointeur = CGFloat(pas) * 0.1
            let cadres = loupe.cadres(
                positions: decales,
                taille: 20,
                ecart: 3,
                haut: 2,
                pointeur: pointeur,
                zone: 24 ... 185,
                limite: -3 ... 220
            )
            if let precedents {
                for (avant, apres) in zip(precedents, cadres) {
                    XCTAssertEqual(apres.minX, avant.minX, accuracy: 1, "saut à \(pointeur)")
                    XCTAssertEqual(apres.width, avant.width, accuracy: 1, "saut à \(pointeur)")
                }
            }
            precedents = cadres
        }
    }

    func testLogosChevauchesAuRepos_seSeparentPresDeLaSouris() {
        // Pas de 12 pt pour des logos de 20 pt (étape 6 : pastille active rétrécie).
        let chevauches = (0 ..< 10).map { CGFloat($0) * 12 }
        let cadres = loupe.cadres(positions: chevauches, taille: 20, ecart: 3, haut: 2, pointeur: 46)
        // Le logo pointé (4e) et ses voisins proches ne se recouvrent pas.
        for rang in 3 ... 5 {
            XCTAssertLessThanOrEqual(cadres[rang].maxX, cadres[rang + 1].minX + 0.001, "logos \(rang)-\(rang + 1)")
            XCTAssertLessThanOrEqual(cadres[rang - 1].maxX, cadres[rang].minX + 0.001, "logos \(rang - 1)-\(rang)")
        }
        // Loin de la souris, le pas au repos est gardé.
        let loin = loupe.cadres(positions: chevauches, taille: 20, ecart: 3, haut: 2, pointeur: 400)
        for (cadre, position) in zip(loin, chevauches) {
            XCTAssertEqual(cadre.minX - loin[0].minX, position, accuracy: 0.001)
        }
    }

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
