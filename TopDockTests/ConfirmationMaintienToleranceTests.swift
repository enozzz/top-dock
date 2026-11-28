import XCTest
@testable import TopDock

/// Confirmation par maintien, cas limites : tolérance au-delà du bord, relâchement loin de la pastille,
/// aucun travail de l'anneau à chaque mouvement, étiquettes et indice.
@MainActor
final class ConfirmationMaintienToleranceTests: BancGeste {
    /// Point à `dx` points au-delà du bord droit de la pastille (côté poubelle), à la hauteur de la cible.
    private func auDela(_ mt: Montage, dx: CGFloat) throws -> CGPoint {
        let pastille = try XCTUnwrap(mt.barres.geste.geometrie?.pastille)
        let poubelle = try cible(mt, .poubelle)
        return CGPoint(x: pastille.maxX + dx, y: poubelle.y)
    }

    private func avancer(_ secondes: TimeInterval) {
        horloge.date = horloge.date.addingTimeInterval(secondes)
    }

    func testTolerance_aDouzePoints_armeeEnZeroVirguleHuit_jamaisParLaVoieRapide() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let point = try auDela(mt, dx: 12)
        _ = interception.simuler(.glisse, en: point)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2), .poubelle, "chargement normal")
        avancer(0.3)
        _ = interception.simuler(.glisse, en: point)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "0,3 s arrêté : la voie rapide ne joue pas hors de la pastille")
        avancer(0.55)
        _ = interception.simuler(.glisse, en: point)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle), "armée après 0,8 s")
    }

    /// Souris plaquée contre le bord haut de l'écran, au-dessus de la poubelle : comme le reste de la barre,
    /// la pastille compte depuis le haut de l'écran, la poubelle s'arme.
    func testSourisContreLeBordHaut_auDessusDeLaPoubelle_armee() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        let haut = try XCTUnwrap(mt.barres.barres["A"]?.ecran.cadreHaut.minY)
        let point = CGPoint(x: poubelle.x, y: haut)
        _ = interception.simuler(.glisse, en: point)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2), .poubelle, "elle charge")
        avancer(0.85)
        _ = interception.simuler(.glisse, en: point)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle), "armée")
        // Une pastille qui commence 4 pt sous le bord haut (barre de menus plus haute) : la souris tout en
        // haut y est encore, au-dessus d'elle ; plus loin sous la bande, non.
        let geometrie = try XCTUnwrap(mt.barres.geste.geometrie)
        let descendue = GeometrieGeste(
            pastille: geometrie.pastille.offsetBy(dx: 0, dy: 4),
            cibles: geometrie.cibles.map {
                GeometrieGeste.ZoneCible(genre: $0.genre, cadre: $0.cadre.offsetBy(dx: 0, dy: 4), zone: $0.zone)
            },
            logos: geometrie.logos
        )
        XCTAssertGreaterThan(descendue.pastille.minY, haut)
        XCTAssertTrue(mt.barres.placeMaintien(point, genre: .poubelle, geometrie: descendue).dedans)
        let dessous = CGPoint(x: poubelle.x, y: descendue.pastille.maxY + 30)
        XCTAssertEqual(mt.barres.placeMaintien(dessous, genre: .poubelle, geometrie: descendue).dedans, false)
    }

    func testTolerance_aQuatreCentsPoints_rienNeCharge() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2), .poubelle)
        let loin = try auDela(mt, dx: 400)
        avancer(0.5)
        _ = interception.simuler(.glisse, en: loin)
        XCTAssertEqual(mt.barres.geste.etatChargement, .aucun, "l'anneau se vide")
        XCTAssertNil(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2))
        avancer(2)
        _ = interception.simuler(.glisse, en: loin)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "même longtemps")
    }

    /// Armée sur la poubelle, puis relâchée loin de la pastille sans glissement entre les deux : rien.
    func testArmeePuisRelacheeLoin_rienNestFerme() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        tenirSurLaCible(poubelle)
        avancer(0.8)
        _ = interception.simuler(.glisse, en: poubelle)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle), "armée")
        try relacher(auDela(mt, dx: 400))
        await attente.avancer(.seconds(1))
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    /// Des petits mouvements au-dessus d'une cible en chargement : l'anneau n'est pas relancé, il ne
    /// recule pas, et chaque mouvement tient en 8 ms.
    /// Une dérive lente de 5 pt en 5 pt sur l'icône (la voie rapide repart à chaque pas) ne
    /// relance pas l'anneau : il suit le maintien de base (début + 0,8 s).
    func testDeriveDeCinqPointsSurLIcone_lAnneauNEstPasRelance() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        let debut = vers(poubelle, dx: -8)
        _ = interception.simuler(.glisse, en: debut)
        avancer(0.05)
        _ = interception.simuler(.glisse, en: debut)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let lancees = vue.animationsAnneau(bureau: 2)
        XCTAssertGreaterThan(lancees, 0, "l'anneau se remplit")
        for pas in 1 ... 3 {
            avancer(0.05)
            _ = interception.simuler(.glisse, en: vers(debut, dx: CGFloat(pas) * 5))
            XCTAssertNotEqual(mt.barres.geste.cible, .cible(.poubelle), "pas \(pas) : pas encore armée")
        }
        XCTAssertEqual(vue.animationsAnneau(bureau: 2), lancees, "aucune relance de l'anneau")
    }

    /// « Augmenter le contraste » : l'anneau a un trait de 3 pt.
    func testContrasteAugmente_anneauDeTroisPoints() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let cibles = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: 2)?.cibles)
        cibles.contraste = true
        _ = try interception.simuler(.glisse, en: cible(mt, .poubelle))
        XCTAssertEqual(cibles.largeurAnneau, 3)
    }

    func testMouvementsSurUneCibleEnChargement_aucunTravailDeLAnneau() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let lancees = vue.animationsAnneau(bureau: 2)
        let etat = mt.barres.geste.etatChargement
        var pire = Duration.zero
        let mesure = ContinuousClock()
        // 0,06 s en tout : moins que la voie rapide (0,15 s), la cible reste en chargement.
        for rang in 0 ..< 60 {
            avancer(0.001)
            let point = vers(poubelle, dx: CGFloat(rang % 2) * 0.3)
            pire = max(pire, mesure.measure { _ = interception.simuler(.glisse, en: point) })
        }
        XCTAssertEqual(vue.animationsAnneau(bureau: 2), lancees, "aucune animation relancée")
        XCTAssertEqual(mt.barres.geste.etatChargement, etat, "même chargement, il ne recule pas")
        XCTAssertLessThan(pire, .milliseconds(8), "pire glissement : \(pire)")
    }

    func testEtiquettes_maintenirPuisRelacher() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Maintenir pour fermer")
        tenirSurLaCible(poubelle)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer")
    }

    func testLacheTropTot_indiceUneSeuleFois() async throws {
        let mt = monter()
        for _ in 0 ..< 2 {
            let depart = try logo(mt, "A", f20, bureau: 2)
            glisser([depart, vers(depart, dy: 6)])
            let poubelle = try cible(mt, .poubelle)
            _ = interception.simuler(.glisse, en: poubelle)
            relacher(poubelle)
            await attente.avancer(.seconds(1))
            // La pastille reprend sa largeur en glissant (en temps réel) : l'appui suivant vise sa place d'arrivée.
            let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
            for _ in 0 ..< 200 where vue.enGlissement {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertFalse(vue.enGlissement)
        }
        XCTAssertTrue(mt.barres.geste.indiceMaintienDonne)
        XCTAssertEqual(bulles.filter { $0 == BarresController.indiceMaintien }.count, 1, "\(bulles)")
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    /// Anneau concentrique : il part du haut au centre de la cible.
    func testCheminDeLAnneau_partDuHautAuCentre() {
        let cadre = CGRect(x: 0, y: 0, width: 20, height: 16)
        let chemin = CiblesPastille.cheminAnneau(cadre, rayon: 6.5)
        var premier: CGPoint?
        chemin.applyWithBlock { element in
            if premier == nil, element.pointee.type == .moveToPoint {
                premier = element.pointee.points[0]
            }
        }
        XCTAssertEqual(premier, CGPoint(x: 10, y: 0))
        XCTAssertEqual(chemin.boundingBoxOfPath, cadre)
    }
}
