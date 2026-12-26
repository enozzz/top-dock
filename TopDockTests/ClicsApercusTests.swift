import XCTest
@testable import TopDock

/// Clics sur le panneau et sur la pastille étendue au-dessus, et état du panneau quand sa rangée ou ses
/// fenêtres changent.
@MainActor
final class ClicsApercusTests: XCTestCase {
    private func monter(_ reglage: ((inout Reglages) -> Void)? = nil) throws -> (MontageApercus, Apercus) {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        if let reglage {
            mt.regler(reglage)
        }
        try mt.survolerLogo(10)
        return try (mt, XCTUnwrap(mt.apercus))
    }

    func testClicEnHautEtEnBasDUneMiniature_tombeSurElle() throws {
        for bord in [CGRectEdge.minYEdge, .maxYEdge] {
            let (_, apercus) = try monter()
            var clics: [CGWindowID] = []
            apercus.clic = { fenetre, _, _ in clics.append(fenetre.id) }
            let zone = try XCTUnwrap(apercus.zoneClic?.cadre)
            let cellule = try XCTUnwrap(apercus.panel.vue.disposition?.cellules[1])
            let attendue = apercus.elements[1].fenetre.id
            let y = bord == .minYEdge ? cellule.minY + 2 : cellule.maxY - 2
            let point = CGPoint(x: zone.minX + cellule.midX, y: zone.minY + y)
            XCTAssertTrue(apercus.recevoir(ClicIntercepte(bouton: .gauche, point: point)), "bord \(bord)")
            XCTAssertEqual(clics, [attendue], "bord \(bord)")
        }
    }

    /// La pastille tenue étendue au-dessus du panneau appartient à la barre : un clic y vise son bureau.
    func testPastilleTenue_cliquableDansLaBarre_pasDansLePanneau() throws {
        let (mt, apercus) = try monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let forme = try XCTUnwrap(vue.contenu.layer).convert(calques.cadreForme, from: calques.fond)
        let bas = NSPoint(x: forme.midX, y: forme.maxY - 2)
        XCTAssertGreaterThan(bas.y, vue.hauteurBarre, "sous la bande de la barre de menus")
        XCTAssertEqual(vue.pastille(a: bas), 1, "la pastille du bureau 2")
        XCTAssertTrue(vue.zonesClic.contains { $0.contains(bas) })
        let zone = try XCTUnwrap(apercus.zoneClic?.cadre)
        let panneau = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let aLEcran = panneau.convertToScreen(vue.convert(NSRect(origin: bas, size: .zero), to: nil)).origin
        let enHaut = CGPoint(x: aLEcran.x, y: Apercus.hautPrincipal(mt.ecranA) - aLEcran.y)
        XCTAssertLessThan(enHaut.y, zone.minY, "au-dessus du panneau")
        XCTAssertFalse(apercus.recevoir(ClicIntercepte(bouton: .gauche, point: enHaut)))
    }

    func testRangeeRemplaceePendantLeSuivi_lHorlogeSArrete() throws {
        let (_, apercus) = try monter { $0.apercusQuoi = .toutes }
        let dernier = try XCTUnwrap(apercus.suiviRangee?.points.last?.logo)
        apercus.suivreCurseur(dernier)
        XCTAssertNotNil(apercus.horlogeSuivi, "la rangée rejoint le curseur")
        apercus.rangee = nil
        apercus.avancerSuivi(0.016)
        XCTAssertNil(apercus.horlogeSuivi, "rien ne tourne sans rangée à poser")
    }

    func testFenetreFermee_plusDeBoutonPourVoiceOver() throws {
        let (_, apercus) = try monter()
        let vue = apercus.panel.vue
        let boutons = vue.boutons
        vue.estomper([0.35, 1], fermees: [true, false])
        let lus = try XCTUnwrap(vue.accessibilityChildren())
        XCTAssertFalse(lus.contains { $0 as AnyObject === boutons[0] }, "son appui ne ferait rien")
        XCTAssertTrue(lus.contains { $0 as AnyObject === boutons[1] })
    }

    func testMiniatureDUnGroupe_VoiceOverAnnonceLeGroupe() throws {
        let (_, apercus) = try monter()
        let vue = apercus.panel.vue
        vue.construireAccessibilite(apercus.elements, reste: 0, groupes: [0, nil])
        XCTAssertEqual(vue.boutons[0].accessibilityHelp(), TextesApercus.aideGroupe)
        XCTAssertNotEqual(vue.boutons[1].accessibilityHelp(), TextesApercus.aideGroupe)
    }

    /// Des pastilles poussées par le « + » pendant que les bureaux sont côte à côte
    /// dans les aperçus, leur suivi gardait les anciennes places, et les cases ne revenaient plus sous leurs
    /// pastilles. Il les rejoint.
    func testPastillesPousseesParLePlus_leSuiviLesRejoint() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a")],
            2: [Fenetre(id: 20, pid: 4, bundle: "app.a")],
            3: [Fenetre(id: 30, pid: 4, bundle: "app.a")],
        ]
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusOu = .bureauxDeLEcran
        }
        mt.barres.ressorts.animationsReduites = true
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let apercus = try XCTUnwrap(mt.apercus)
        let rangee = try XCTUnwrap(apercus.rangee, "bureaux côte à côte")
        let caseTrois = try XCTUnwrap(rangee.groupesInclus.first { $0.bureau == 3 }?.cadre)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        // Le « + » entre les pastilles des bureaux 2 et 3 : celle du bureau 3 glisse vers la droite.
        let poussee = try XCTUnwrap(mt.barres.parametresMiseEnPage(de: "A").etendre(
            disposition,
            logos: barre.contenus.map(\.fenetres.count),
            ancre: 1,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound,
            boutonAjout: 1,
            logosEntiers: false
        ))
        let aLEcran = { () throws -> CGRect in
            let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
            let cadre = try XCTUnwrap(panel.vue.cadrePastille(bureau: 3))
            return panel.convertToScreen(panel.vue.convert(cadre, to: nil))
        }
        let avant = try aLEcran()
        mt.barres.appliquerExtension(poussee, identifiant: "A", ancrer: false)
        let centre = try aLEcran().midX
        XCTAssertGreaterThan(centre - avant.midX, 20, "la pastille du bureau 3 a glissé")
        let perimee = try XCTUnwrap(apercus.suiviRangee?.origine(curseur: centre))
        XCTAssertGreaterThan(abs(perimee + caseTrois.midX - centre), 10, "suivi resté aux anciennes places")
        mt.barres.recollerApercus(identifiant: "A")
        let suivie = try XCTUnwrap(apercus.suiviRangee?.origine(curseur: centre))
        XCTAssertEqual(suivie + caseTrois.midX, centre, accuracy: 1, "la case sous sa pastille")
    }
}
