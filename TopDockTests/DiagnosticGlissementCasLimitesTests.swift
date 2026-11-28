import XCTest
@testable import TopDock

/// Diagnostic du glissement : un clic n'efface pas le dernier glissement, une
/// seule lecture de la fenêtre refusée, journal de la barre (bouton relâché, fin de la bascule, étape
/// ignorée hors glissement).
@MainActor
final class DiagnosticGlissementCasLimitesTests: XCTestCase {
    private let bande = CGRect(x: 800, y: 0, width: 300, height: 24)
    private let depart = CGPoint(x: 400, y: 312)

    private func suivi() -> SuiviGlissement {
        var suivi = SuiviGlissement()
        suivi.bandes = [bande]
        return suivi
    }

    func testUnClicNEffacePasLeDernierGlissement() throws {
        let lecteur = LecteurFenetresFactice()
        let etat = EtatGlissements(lecteur: lecteur) { _ in }
        etat.bandes = [bande]
        etat.traiter(.leftMouseDown, en: depart, fenetre: 42, instant: 0)
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        etat.traiter(.leftMouseDragged, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.1)
        etat.traiter(.leftMouseUp, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.2)
        // Un simple clic ailleurs, sans glissement.
        let clic = CGPoint(x: 50, y: 600)
        etat.traiter(.leftMouseDown, en: clic, fenetre: 7, instant: 1)
        etat.traiter(.leftMouseUp, en: clic, fenetre: 7, instant: 1.1)
        XCTAssertEqual(etat.constat?.appui, clic, "dernier appui : le clic")
        let glissement = try XCTUnwrap(etat.dernierGlissement)
        XCTAssertEqual(glissement.appui, depart, "le glissement reste")
        XCTAssertTrue(glissement.bougee)
        XCTAssertTrue(glissement.relache)
        XCTAssertEqual(glissement.derniereEtape, .fin)
    }

    func testTenue_uneSeuleLectureDonneFenetreOuMotif() {
        let cadre = CGRect(x: 0, y: 0, width: 100, height: 100)
        let app = FenetreVisible(numero: 1, pid: 10, couche: 0, proprietaire: "Safari", cadre: cadre)
        let menus = FenetreVisible(numero: 2, pid: 11, couche: 24, proprietaire: "Window Server", cadre: cadre)
        let (tenue, refus) = LecteurCGWindowList.tenue(app, numero: 1, notrePid: 99)
        XCTAssertEqual(tenue, CadreFenetre(numero: 1, cadre: cadre))
        XCTAssertNil(refus)
        let (aucune, motif) = LecteurCGWindowList.tenue(menus, numero: 2, notrePid: 99)
        XCTAssertNil(aucune)
        XCTAssertEqual(motif, "fenêtre 2 : Window Server, couche 24, pas une fenêtre d'app")
    }

    func testConstat_pasRelueSurUneBarre() throws {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        _ = suivi.traiter(.appui, en: depart, fenetre: 42, instant: 0, lecteur: lecteur)
        _ = suivi.traiter(.glisse, en: CGPoint(x: 500, y: 200), fenetre: 42, instant: 0.1, lecteur: lecteur)
        let constat = try XCTUnwrap(suivi.prendreConstat()?.appui)
        XCTAssertTrue(constat.description.contains("fenêtre tenue 42"))
        XCTAssertTrue(constat.description.contains("pas relue sur une barre"))
    }

    private func montage(_ glissements: GlissementsFactice) -> Montage {
        let mt = Montage(interception: InterceptionFactice(), glissements: glissements)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.publierZones()
        return mt
    }

    private func milieu(_ mt: Montage, pastille index: Int) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zone = try XCTUnwrap(barre.panel.vue.zonesPastilles.dropFirst(index).first)
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + zone.midX, y: origine.y + zone.midY)
    }

    private func ligneBarre(_ mt: Montage) -> String? {
        mt.barres.lignesDiagnostic().first { $0.hasPrefix("Glissement (barre) : ") }
    }

    func testJournal_boutonReleveSelonNSEvent() throws {
        let glissements = GlissementsFactice()
        let mt = montage(glissements)
        // Boîte de référence : la fermeture lit l'état du bouton au moment de l'appel.
        final class Bouton: @unchecked Sendable {
            var enfonce = true
        }
        let bouton = Bouton()
        mt.barres.glissementFenetre.boutonEnfonce = { bouton.enfonce }
        try glissements.simuler(.dedans(milieu(mt, pastille: 1)))
        bouton.enfonce = false
        XCTAssertFalse(mt.barres.glissementFenetreEnCours())
        XCTAssertEqual(
            ligneBarre(mt)?.hasSuffix("bouton relâché selon NSEvent.pressedMouseButtons, relâchement pas vu : fin"),
            true
        )
    }

    func testJournal_arriveeEtAbandonDeLaBascule() throws {
        let glissements = GlissementsFactice()
        let mt = montage(glissements)
        var date = Date(timeIntervalSinceReferenceDate: 1000)
        mt.barres.horloge = { date }
        mt.barres.glissementFenetre.boutonEnfonce = { true }
        try glissements.simuler(.dedans(milieu(mt, pastille: 1)))
        date = date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [2])
        mt.emportee.fin?(.arrivee(bureau: 2, ecran: "A"))
        XCTAssertEqual(
            ligneBarre(mt)?.hasSuffix("bascule demandée vers le bureau 2 → arrivé sur le bureau 2"),
            true,
            "\(ligneBarre(mt) ?? "")"
        )
        try glissements.simuler(.dedans(milieu(mt, pastille: 2)))
        date = date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
        mt.emportee.dernierConstat = "abandon : Ctrl + → sans effet"
        mt.emportee.fin?(.abandon)
        XCTAssertEqual(ligneBarre(mt)?.hasSuffix("bascule abandonnée (abandon : Ctrl + → sans effet)"), true)
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Glissement (bascule) : abandon : Ctrl + → sans effet"))
    }

    func testJournal_etapeIgnoreeHorsGlissementRemplaceLeJournal() throws {
        let glissements = GlissementsFactice()
        let mt = montage(glissements)
        mt.barres.glissementFenetre.boutonEnfonce = { true }
        try glissements.simuler(.dedans(milieu(mt, pastille: 1)))
        glissements.simuler(.fin)
        var reglages = mt.barres.reglages
        reglages.glisserFenetres = false
        mt.barres.reglages = reglages
        glissements.simuler(.dedans(CGPoint(x: 10, y: 10)))
        XCTAssertEqual(ligneBarre(mt), "Glissement (barre) : étape ignorée : réglage coupé")
    }
}
