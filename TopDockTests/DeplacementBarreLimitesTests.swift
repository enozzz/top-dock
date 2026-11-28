import XCTest
@testable import TopDock

/// Cas limites du déplacement de la barre : sans place, en butée, aimant, relâchement pas vu,
/// ⌥, position propre d'un seul écran, position en part de l'écran, écran retiré.
@MainActor
final class DeplacementBarreLimitesTests: BancDeplacement {
    /// Lâchée à quelques points de son départ, elle y revient : pas de position choisie pour si peu.
    func testRelacheeToutPresDuDepart_elleYRevient() async throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 50), vers(depart, dx: -5)])
        await image()
        XCTAssertEqual(try cadre(mt).minX, avant.minX - 5)
        relacher(vers(depart, dx: -5))
        XCTAssertTrue(recues.isEmpty)
        XCTAssertEqual(try cadre(mt).minX, avant.minX)
    }

    /// Une barre qui remplit déjà sa place ne peut pas bouger : la pastille reste un clic, relâchée sur elle-même.
    func testSansPlacePourBouger_laPastilleResteUnClic() throws {
        let mt = monter()
        retenir(mt)
        let largeur = try cadre(mt).width
        let marge = mt.barres.parametresMiseEnPage(de: "A").margeReduite
        let bord = (mt.ecranA.cadre.width - largeur) / 2 - marge
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: mt.ecranA.cadre.width, finMenus: bord, debutIcones: bord)
        mt.barres.rafraichir(force: true)
        let avant = try cadre(mt)
        let point = try pastille(mt, "A", 1)
        glisser([point, vers(point, dx: 12)])
        XCTAssertFalse(mt.barres.geste.decideur.deplaceBarre)
        relacher(vers(point, dx: 12))
        XCTAssertEqual(mt.demandes, [2], "un clic sur la pastille 2")
        XCTAssertEqual(try cadre(mt), avant)
        XCTAssertTrue(recues.isEmpty)
    }

    func testCourse_nulleQuandLaBarreRemplitSaPlace() {
        let course = DeplacementBarre.course(repos:affichee:place:zone:)
        let serree = course(100 ... 500, 100 ... 500, 100 ... 500, 0 ... 1920)
        XCTAssertEqual(serree, 0 ... 0)
        XCTAssertFalse(DeplacementBarre(ecran: "A", depart: 0, x: 100, repos: 100 ... 500, course: serree).mobile)
        XCTAssertEqual(course(200 ... 500, 200 ... 500, 100 ... 600, 0 ... 1920), -100 ... 100)
        // Étendue par un survol, la barre affichée reste dans la barre de menus.
        XCTAssertEqual(course(200 ... 500, 50 ... 650, 100 ... 600, 0 ... 700), -50 ... 50)
    }

    func testAvecOption_laBarreNeBougePas() throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let point = try pastille(mt, "A", 1)
        interception.option = true
        glisser([point, vers(point, dx: 60)])
        XCTAssertFalse(mt.barres.geste.decideur.deplaceBarre)
        XCTAssertEqual(try cadre(mt).minX, avant.minX)
        relacher(vers(point, dx: 60))
        XCTAssertTrue(recues.isEmpty)
    }

    /// En butée contre le bord de sa place et tirée de ce côté, elle ne bouge pas : relâchée sur sa pastille, c'est
    /// encore un clic.
    func testEnButee_tireeVersSonBord_resteUnClic() throws {
        let mt = monter()
        retenir(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: -5000)])
        mt.sourisAilleurs()
        relacher(vers(depart, dx: -5000))
        let collee = try cadre(mt)
        let retenues = recues.count
        let point = try pastille(mt, "A", 1)
        // Tirée vers son bord, puis relâchée sur elle-même : rien n'a bougé.
        glisser([point, vers(point, dx: -12), point])
        XCTAssertTrue(mt.barres.geste.decideur.deplaceBarre)
        relacher(point)
        XCTAssertEqual(mt.demandes, [2], "un clic sur la pastille 2")
        XCTAssertEqual(try cadre(mt), collee)
        XCTAssertEqual(recues.count, retenues, "rien de plus retenu")
    }

    /// Relâchement pas vu (le filet voit le bouton relevé) : la barre est posée là où elle était.
    func testRelachementManque_laBarreEstPosee() async throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 45)])
        bouton = false
        await attente.avancer(EtatGeste.periodeFilet * 3)
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertNil(mt.barres.geste.deplacement)
        XCTAssertNotNil(recues.last?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(try cadre(mt).minX, avant.minX + 45)
        XCTAssertFalse(echap.active)
    }

    /// Un seul écran qui a déjà sa propre position : elle reste la sienne.
    func testUnSeulEcranAvecSaPosition_laGarde() throws {
        let mt = monter()
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.reglages.surchargesEcrans["A", default: SurchargesEcran()]
            .position = PositionBarre(cible: .centreEcran)
        mt.barres.rafraichir(force: true)
        retenir(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: -40)])
        relacher(vers(depart, dx: -40))
        XCTAssertEqual(recues.last?.surchargesEcrans["A"]?.position?.cible, .manuelle)
        XCTAssertEqual(recues.last?.zones.position, PositionBarre(), "le général ne change pas")
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, "Position retenue")
    }

    /// Une position choisie en part de l'écran le reste, au point près.
    func testPositionEnPourcentage_resteEnPourcentage() throws {
        let mt = monter()
        mt.barres.reglages.zones.position = PositionBarre(cible: .manuelle, valeur: 0.5, unite: .pourcentage)
        mt.barres.rafraichir(force: true)
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 27)])
        relacher(vers(depart, dx: 27))
        let position = try XCTUnwrap(recues.last?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(position.unite, .pourcentage)
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(try cadre(mt).minX, avant.minX + 27, "au point près")
    }

    /// L'écran retiré pendant le déplacement : tout s'arrête, rien n'est retenu.
    func testEcranRetire_pendantLeDeplacement() throws {
        let mt = monter()
        retenir(mt)
        let depart = try pastille(mt, "B", 0)
        glisser([depart, vers(depart, dx: -40)])
        XCTAssertTrue(mt.barres.geste.decideur.deplaceBarre)
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir(force: true)
        XCTAssertNil(mt.barres.barres["B"])
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertNil(mt.barres.geste.deplacement)
        relacher(vers(depart, dx: -40))
        XCTAssertTrue(recues.isEmpty)
    }
}
