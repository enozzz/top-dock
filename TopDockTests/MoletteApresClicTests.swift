import XCTest
@testable import TopDock

/// Coups de molette juste après un clic du milieu : ignorés, sur les aperçus comme sur la barre.
@MainActor
final class MoletteApresClicTests: XCTestCase {
    private let debut = Date(timeIntervalSinceReferenceDate: 1000)

    private func apres(_ secondes: TimeInterval) -> Date {
        debut.addingTimeInterval(secondes)
    }

    func testSansClic_rienNEstIgnore() {
        XCTAssertFalse(MoletteApresClic().ignore(a: debut))
    }

    func testJusteApresLeClic_ignorePuisDeNouveauPermis() {
        let molette = MoletteApresClic()
        molette.noterClic(a: debut)
        XCTAssertTrue(molette.ignore(a: apres(0)))
        XCTAssertTrue(molette.ignore(a: apres(0.3)))
        XCTAssertFalse(molette.ignore(a: apres(0.7)), "un vrai défilement, plus tard")
        XCTAssertFalse(molette.ignore(a: apres(0.71)))
    }

    /// Un cran adouci par la souris s'étale sur plusieurs événements : le même coup est ignoré jusqu'au bout, sans
    /// bloquer un défilement voulu plus d'une seconde.
    func testCoupQuiSEtale_ignoreJusquaSaFin_uneSecondeAuPlus() {
        let molette = MoletteApresClic()
        molette.noterClic(a: debut)
        for rang in 40 ... 99 {
            XCTAssertTrue(molette.ignore(a: apres(Double(rang) / 100)), "à \(rang) centièmes")
        }
        XCTAssertFalse(molette.ignore(a: apres(1.01)))
    }

    func testHorlogeReculee_nIgnoreRien() {
        let molette = MoletteApresClic()
        molette.noterClic(a: debut)
        XCTAssertFalse(molette.ignore(a: apres(-5)))
    }

    /// Clic du milieu sur une miniature, puis un cran de molette : la rangée reste où elle est.
    func testApercus_leCranQuiSuitLeClicNeDefilePas() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let horloge = mt.horloge
        mt.barres.horloge = { horloge.maintenant }
        mt.regler { $0.apercusQuoi = .toutes }
        try mt.survolerLogo(10)
        try mt.sourisSurLePanneau()
        let apercus = try XCTUnwrap(mt.apercus)
        mt.espaces.afficher(2, ecran: "A")
        let origine = apercus.origineRangee
        apercus.cliquerMilieu(0)
        apercus.defiler(30)
        XCTAssertEqual(apercus.origineRangee, origine, "le cran du clic est ignoré")
        horloge.maintenant = horloge.maintenant.addingTimeInterval(0.8)
        let delta: CGFloat = 30
        apercus.defiler(delta)
        apercus.defiler(-2 * delta)
        XCTAssertNotEqual(apercus.origineRangee, origine, "un défilement voulu, ensuite, marche")
    }

    func testBarre_leCranQuiSuitLeClicNeDefilePas() throws {
        let interception = InterceptionFactice()
        let mt = MontageApercus(interception: interception)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var maintenant = debut
        mt.barres.horloge = { maintenant }
        try mt.sourisSurLaBarre()
        mt.barres.recevoir(ClicIntercepte(bouton: .milieu, point: CGPoint(x: -500, y: -500)))
        mt.barres.defiler(identifiant: "A", delta: 5)
        XCTAssertNil(mt.barres.barreDefilee)
        maintenant = apres(0.8)
        mt.barres.defiler(identifiant: "A", delta: 5)
        XCTAssertEqual(mt.barres.barreDefilee, "A")
    }
}
