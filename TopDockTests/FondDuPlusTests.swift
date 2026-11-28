import XCTest
@testable import TopDock

/// Le « + » sous la loupe : il n'a pas de loupe à lui, mais il reste collé à ce qui
/// l'entoure, son fond s'élargit de ce que la rangée étirée gagne autour de lui ; et il s'éclaircit sous la souris
/// comme une pastille survolée.
extension SurvolDuPlusTests {
    /// Bords affichés (repère de la vue) de la pastille du bureau `bureau`, loupe comprise.
    private func bords(_ vue: BarreVue, bureau: UInt64) throws -> ClosedRange<CGFloat> {
        let calques = try XCTUnwrap(vue.calques(du: bureau))
        let debut = vue.rangee.frame.minX + calques.fond.frame.minX
        return (debut + calques.forme.frame.minX) ... (debut + calques.forme.frame.maxX)
    }

    /// De la pastille du bureau 3 au « + », puis à l'étagère qui le suit, point par point : à chaque point, il reste à
    /// un écart de chacune, et son signe au milieu de son fond. Avant, il était au milieu de l'écart qui s'étirait :
    /// la souris venue de la pastille 3, il s'en éloignait.
    func testEntreLesBureauxEtLEtagere_lePlusResteColleAuxDeux() async throws {
        let (mt, attente) = monter(etagere: true, autreEcran: false)
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let bouton = vue.boutonAjout
        XCTAssertFalse(bouton.dernier, "l'étagère le suit")
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.last { $0.etagere }?.bureau)
        let ecart = mt.barres.parametresMiseEnPage(de: "A").ecartPastilles
        let rangEtagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.lastIndex { $0.etagere })
        var x = try centre(mt, bureau: 3)
        var surLePlus = 0
        var elargi: CGFloat = 0
        // Jusqu'à quelques points sur l'étagère.
        var surLEtagere = 0
        while surLEtagere < 4, x < vue.bounds.width {
            x += 1
            try souris(mt, a: x)
            if vue.survolee == rangEtagere {
                surLEtagere += 1
            }
            let plus = bouton.cadreDansRangee(affiche: false).offsetBy(dx: vue.rangee.frame.minX, dy: 0)
            let avant = try bords(vue, bureau: 3).upperBound
            let apres = try bords(vue, bureau: etagere).lowerBound
            XCTAssertEqual(plus.minX - avant, ecart, accuracy: 0.5, "collé à la pastille 3, souris en \(x)")
            XCTAssertEqual(apres - plus.maxX, ecart, accuracy: 0.5, "collé à l'étagère, souris en \(x)")
            let signe = try XCTUnwrap(bouton.fond.sublayers?.first?.frame)
            XCTAssertEqual(signe.midX, plus.width / 2, accuracy: 0.5, "le signe au milieu du fond")
            elargi = max(elargi, plus.width - mt.barres.parametresMiseEnPage(de: "A").largeurBoutonAjout)
            if vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)) {
                surLePlus += 1
                XCTAssertTrue(bouton.survole, "éclairci sous la souris")
            } else {
                XCTAssertFalse(bouton.survole, "souris en \(x), hors du « + »")
            }
        }
        XCTAssertGreaterThan(surLePlus, 0, "la souris est passée sur le « + »")
        XCTAssertGreaterThan(elargi, 4, "son fond s'est élargi avec la rangée")
    }

    /// Sous la souris, le fond du « + » prend la teinte d'une pastille survolée ; il la perd quand elle le quitte.
    func testSurvolDuPlus_sonFondSEclaircitCommeUnePastille() async throws {
        let (mt, attente) = monter(etagere: false, autreEcran: false)
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let bouton = vue.boutonAjout
        let etat = try XCTUnwrap(vue.dernierEtat)
        let couleurs = etat.couleurs
        let auRepos = couleurs.couleur(couleurs.fond, attenuation: etat.attenuation)
        let survolee = couleurs.couleur(couleurs.survol, attenuation: etat.attenuation)
        XCTAssertNotEqual(auRepos, survolee)
        XCTAssertEqual(bouton.fond.backgroundColor, auRepos, "souris sur la pastille 3")
        var x = try centre(mt, bureau: 3)
        while !vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x < vue.bounds.width {
            x += 1
            try souris(mt, a: x)
        }
        XCTAssertTrue(bouton.survole)
        XCTAssertEqual(bouton.fond.backgroundColor, survolee, "la teinte d'une pastille survolée")
        while vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x > 0 {
            x -= 1
            try souris(mt, a: x)
        }
        XCTAssertFalse(bouton.survole)
        XCTAssertEqual(bouton.fond.backgroundColor, auRepos, "revenue sur la pastille")
    }
}
