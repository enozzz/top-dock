import CoreGraphics
import XCTest
@testable import TopDock

@MainActor
private final class SourisZonesFactice: SourisMouvements {
    var rappel: (@MainActor (CGPoint) -> Void)?
    var boutonsEnfonces = false
    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void) {
        rappel = deplacee
    }

    func arreter() {
        rappel = nil
    }
}

/// Recouvrement des menus et des icônes, et survol qui dégage une zone. Écran de 1920 pt à l'abscisse 50000 :
/// menus sur 900 pt, icônes sur 500 pt, la barre n'a que 400 pt de place stricte (avec 60 pt de marge).
@MainActor
final class ZonesBarreMenusTests: XCTestCase {
    private let attente = AttenteFactice()
    private let souris = SourisZonesFactice()

    private func monter() -> Montage {
        let mt = Montage(attente: attente, sourisZones: souris)
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 900, debutIcones: 500)
        // Le bureau affiché veut 700 pt d'icônes, bien plus que la place stricte.
        mt.index.fenetresParBureau = [1: (0 ..< 30).map { Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "a") }]
        mt.miseEnPage.parametres.largeurMaxPastille = 1000
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func gauche(_ mt: Montage) -> CGFloat {
        (mt.barres.barres["A"]?.cadre.minX ?? 0) - mt.ecranA.cadre.minX
    }

    private func droite(_ mt: Montage) -> CGFloat {
        (mt.barres.barres["A"]?.cadre.maxX ?? 0) - mt.ecranA.cadre.minX
    }

    private func recouvrirMenus(_ mt: Montage, limite: CGFloat = 200) {
        mt.barres.reglages.zones.recouvrirMenus = true
        mt.barres.reglages.zones.limiteMenus = limite
    }

    /// Souris dans la barre de menus de l'écran A, à `x` points de son bord gauche.
    private func aller(_ x: CGFloat, y: CGFloat = 10) {
        souris.rappel?(CGPoint(x: 50000 + x, y: y))
    }

    private func passer(_ duree: Duration) async {
        await attente.avancer(duree)
    }

    func testSansOption_laBarreResteDansLaPlaceStricte() {
        let mt = monter()
        XCTAssertGreaterThanOrEqual(gauche(mt), 930)
        XCTAssertLessThanOrEqual(droite(mt), 1390)
        XCTAssertNil(souris.rappel, "rien ne recouvre : la souris n'est pas écoutée")
    }

    func testRecouvrement_ouvreLaPlaceJusquALaLimite_etEcouteLaSouris() throws {
        let mt = monter()
        recouvrirMenus(mt)
        XCTAssertLessThan(gauche(mt), 900, "les icônes passent avant les menus par défaut")
        XCTAssertGreaterThanOrEqual(gauche(mt), 200)
        XCTAssertLessThanOrEqual(droite(mt), 1420, "la droite n'est pas autorisée")
        XCTAssertNotNil(souris.rappel)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(mt.barres.dansLaPlaceLibre(barre), "la place retenue compte le recouvrement")
        XCTAssertTrue(mt.barres.lignesZones().first?.hasPrefix("Zones A : menus recouverts sur ") == true)
    }

    func testMenusAvantLesIcones_pasDeRecouvrementPourElles() {
        let mt = monter()
        recouvrirMenus(mt)
        mt.barres.reglages.importance = [.menusVisibles, .iconesBureauCourant, .autresBureaux]
        XCTAssertGreaterThanOrEqual(gauche(mt), 930)
        XCTAssertNil(souris.rappel)
    }

    func testSurvolDeLaPartieVisible_degageLaZone_puisLaRend() async {
        let mt = monter()
        recouvrirMenus(mt)
        let recouvrante = gauche(mt)

        aller(50)
        await passer(.milliseconds(100))
        XCTAssertEqual(gauche(mt), recouvrante, "pas encore : une souris qui passe ne fait rien reculer")
        await passer(.milliseconds(100))
        XCTAssertGreaterThanOrEqual(gauche(mt), 900, "zone entièrement révélée")
        XCTAssertEqual(mt.barres.lignesZones().first?.hasSuffix("dégagée gauche"), true)

        // Toujours sur les menus : ils restent dégagés, même sur ce qui était sous la barre.
        aller(700)
        await passer(.seconds(1))
        XCTAssertGreaterThanOrEqual(gauche(mt), 900)

        aller(700, y: 400)
        await passer(.milliseconds(300))
        aller(700)
        await passer(.seconds(1))
        XCTAssertGreaterThanOrEqual(gauche(mt), 900, "retour sur la zone avant la fin de la pause")

        aller(700, y: 400)
        await passer(.milliseconds(500))
        XCTAssertEqual(gauche(mt), recouvrante, "la priorité reprend")
    }

    func testSourisEnRoute_laPauseRepart() async {
        let mt = monter()
        recouvrirMenus(mt)
        var maintenant = Date(timeIntervalSinceReferenceDate: 1000)
        mt.barres.horloge = { maintenant }
        let recouvrante = gauche(mt)
        // 300 pt/s dans la zone, pendant 0,4 s : elle n'y reste pas sans bouger.
        for pas in 0 ..< 8 {
            maintenant += 0.05
            aller(40 + CGFloat(pas) * 15)
            await passer(.milliseconds(50))
        }
        XCTAssertEqual(gauche(mt), recouvrante, "une souris en route ne fait rien reculer")
        maintenant += 0.2
        await passer(.milliseconds(200))
        XCTAssertGreaterThanOrEqual(gauche(mt), 900, "arrêtée, elle dégage")
    }

    func testToutPresDeLaBarre_onLaVise() async {
        let mt = monter()
        recouvrirMenus(mt)
        let recouvrante = gauche(mt)
        aller(recouvrante - 10)
        await passer(.seconds(1))
        XCTAssertEqual(gauche(mt), recouvrante)
    }

    func testDegagementRefuse_repartAuMouvementSuivant() async throws {
        let mt = monter()
        recouvrirMenus(mt)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        aller(50)
        await passer(.milliseconds(200))
        XCTAssertNil(mt.barres.etatZones.survolee, "refusé pendant le survol : la zone sera revue")
    }

    func testFenetrePosePourDeBon_neRetientPasLaZonePlusDe30s() async {
        let mt = monter()
        recouvrirMenus(mt)
        let recouvrante = gauche(mt)
        aller(50)
        await passer(.milliseconds(200))
        mt.fenetres.affichage = [Fabrique.description(
            9,
            pid: 4242,
            couche: 101,
            cadre: CGRect(x: 50040, y: 24, width: 200, height: 300)
        )]
        aller(50, y: 300)
        await passer(.seconds(31))
        XCTAssertEqual(gauche(mt), recouvrante)
    }

    func testPauseEtRetour_plusRienDeDegage() async {
        let mt = monter()
        recouvrirMenus(mt)
        let recouvrante = gauche(mt)
        aller(50)
        await passer(.milliseconds(200))
        XCTAssertFalse(mt.barres.etatZones.degagees.isEmpty)

        mt.barres.masquer()
        XCTAssertNil(souris.rappel)
        XCTAssertTrue(mt.barres.etatZones.degagees.isEmpty)
        mt.barres.afficher()
        XCTAssertEqual(gauche(mt), recouvrante)
        XCTAssertNotNil(souris.rappel)
    }

    func testMesureDesIcones_cesseAvecLaZone() async {
        let mt = monter()
        mt.barres.reglages.zones.recouvrirIcones = true
        mt.barres.reglages.zones.limiteIcones = 100
        aller(1900)
        await passer(.milliseconds(200))
        let avant = mt.miseEnPage.mesuresIcones
        mt.barres.masquer()
        await passer(.seconds(1))
        XCTAssertEqual(mt.miseEnPage.mesuresIcones, avant, "rien n'est sondé en pause")
    }

    func testPassageRapide_rienNeBouge() async {
        let mt = monter()
        recouvrirMenus(mt)
        let recouvrante = gauche(mt)
        aller(50)
        await passer(.milliseconds(50))
        aller(50, y: 300)
        await passer(.seconds(1))
        XCTAssertEqual(gauche(mt), recouvrante)
        XCTAssertEqual(attente.enCours, 0)
    }

    func testMenuOuvert_laZoneResteDegagee() async {
        let mt = monter()
        recouvrirMenus(mt)
        let recouvrante = gauche(mt)
        aller(50)
        await passer(.milliseconds(200))

        mt.fenetres.affichage = [Fabrique.description(
            9,
            pid: 4242,
            couche: 101,
            cadre: CGRect(x: 50040, y: 24, width: 200, height: 300)
        )]
        aller(50, y: 300)
        await passer(.seconds(2))
        XCTAssertGreaterThanOrEqual(gauche(mt), 900, "la souris est dans le menu ouvert")

        mt.fenetres.affichage = []
        await passer(.milliseconds(600))
        XCTAssertEqual(gauche(mt), recouvrante)
    }

    func testIconesDegagees_remesurees() async {
        let mt = monter()
        mt.barres.reglages.zones.recouvrirIcones = true
        mt.barres.reglages.zones.limiteIcones = 100
        XCTAssertGreaterThan(droite(mt), 1420)
        let avant = mt.miseEnPage.mesuresIcones
        aller(1900)
        await passer(.milliseconds(200))
        XCTAssertLessThanOrEqual(droite(mt), 1420)
        await passer(.milliseconds(500))
        XCTAssertEqual(mt.miseEnPage.mesuresIcones, avant + 1)
    }

    func testPasDeDegagementPendantUnSurvol() async throws {
        let mt = monter()
        recouvrirMenus(mt)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let etendue = gauche(mt)
        aller(50)
        await passer(.milliseconds(200))
        XCTAssertEqual(gauche(mt), etendue)
        XCTAssertTrue(mt.barres.etatZones.degagees.isEmpty)
    }

    func testBarreQuiNeTiendraitPlus_secacheLeTempsDuDegagement() async {
        let mt = monter()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 1300, debutIcones: 600)
        recouvrirMenus(mt)
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true)
        aller(50)
        await passer(.milliseconds(200))
        XCTAssertEqual(mt.barres.barres["A"]?.visible, false)
        aller(50, y: 300)
        await passer(.milliseconds(500))
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true)
    }

    func testBarreQuiRecouvreLesIcones_neLesSupposePasJusquASonBord() {
        let mt = monter()
        XCTAssertEqual(mt.barres.cadresHorsSurvol()?.count, 2)
        mt.barres.reglages.zones.recouvrirIcones = true
        XCTAssertEqual(mt.barres.cadresHorsSurvol()?.count, 1, "la sonde ne doit pas la faire reculer")
    }
}
