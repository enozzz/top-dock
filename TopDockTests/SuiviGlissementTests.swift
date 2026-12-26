import XCTest
@testable import TopDock

/// Détection d'une fenêtre glissée sur les barres (fil de l'écoute) et écoute qui n'avale rien.
final class SuiviGlissementTests: XCTestCase {
    /// Bande d'une barre en haut de l'écran, en coordonnées du haut.
    private let bande = CGRect(x: 800, y: 0, width: 300, height: 24)
    private let depart = CGPoint(x: 400, y: 312)

    private func suivi() -> SuiviGlissement {
        var suivi = SuiviGlissement()
        suivi.bandes = [bande]
        return suivi
    }

    /// Appui sur la barre de titre de la fenêtre 42, puis glissement jusqu'à `point`.
    private func glisser(
        _ suivi: inout SuiviGlissement,
        _ lecteur: LecteurFenetresFactice,
        vers points: [CGPoint],
        debut: TimeInterval = 0
    ) -> [EvenementGlissement] {
        var etapes: [EvenementGlissement] = []
        for (rang, point) in points.enumerated() {
            let instant = debut + Double(rang) * 0.06
            if let etape = suivi.traiter(.glisse, en: point, fenetre: 42, instant: instant, lecteur: lecteur) {
                etapes.append(etape)
            }
        }
        return etapes
    }

    private func appuyer(_ suivi: inout SuiviGlissement, _ lecteur: LecteurFenetresFactice) {
        XCTAssertNil(suivi.traiter(.appui, en: depart, fenetre: 42, instant: 0, lecteur: lecteur))
    }

    func testFenetreTenueSurUneBarre_dedansPuisDehorsPuisFin() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        appuyer(&suivi, lecteur)
        XCTAssertEqual(glisser(&suivi, lecteur, vers: [CGPoint(x: 500, y: 200)]), [])
        // La fenêtre suit la souris (bloquée en haut sous la barre de menus).
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        let dessus = CGPoint(x: 900, y: 10)
        XCTAssertEqual(glisser(&suivi, lecteur, vers: [dessus], debut: 0.1), [.dedans(dessus)])
        XCTAssertEqual(
            glisser(&suivi, lecteur, vers: [CGPoint(x: 900, y: 60)], debut: 0.2),
            [.dehors],
            "ressorti de la barre, bouton enfoncé"
        )
        XCTAssertEqual(
            suivi.traiter(.relache, en: CGPoint(x: 900, y: 60), fenetre: 42, instant: 0.3, lecteur: lecteur),
            .fin
        )
    }

    func testRienHorsDeLaBande_uneSeuleLectureAuDebut() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        appuyer(&suivi, lecteur)
        lecteur.cadre = CGRect(x: 300, y: 200, width: 600, height: 400)
        let points = (0 ..< 50).map { CGPoint(x: 400 + Double($0) * 5, y: 300 - Double($0) * 2) }
        XCTAssertEqual(glisser(&suivi, lecteur, vers: points), [])
        XCTAssertEqual(lecteur.lecturesTenue, 1, "la fenêtre tenue est lue une fois, au début")
        XCTAssertEqual(lecteur.lecturesCadre, 0, "aucune relecture hors de la bande")
        XCTAssertNil(suivi.traiter(.relache, en: .zero, fenetre: 42, instant: 4, lecteur: lecteur))
    }

    func testSelectionDeTexte_laFenetreNeBougePas_sansEffet() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        appuyer(&suivi, lecteur)
        let points = [CGPoint(x: 850, y: 30), CGPoint(x: 900, y: 10), CGPoint(x: 950, y: 5)]
        XCTAssertEqual(glisser(&suivi, lecteur, vers: points), [])
        XCTAssertNil(suivi.traiter(.relache, en: CGPoint(x: 950, y: 5), fenetre: 42, instant: 1, lecteur: lecteur))
    }

    func testRedimensionnement_sansEffet() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        appuyer(&suivi, lecteur)
        lecteur.cadre = CGRect(x: 100, y: 25, width: 900, height: 675)
        XCTAssertEqual(glisser(&suivi, lecteur, vers: [CGPoint(x: 900, y: 10)]), [])
    }

    func testAutreChoseQuUneFenetre_curseurOuBarreDeMenus_sansEffet() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice(tenue: nil)
        appuyer(&suivi, lecteur)
        XCTAssertEqual(glisser(&suivi, lecteur, vers: [CGPoint(x: 900, y: 10), CGPoint(x: 950, y: 10)]), [])
        XCTAssertEqual(lecteur.lecturesCadre, 0)
    }

    func testGlissementSansAppuiVu_rien() {
        // Appui avalé sur une pastille par l'interception des clics : l'écoute, placée après, ne le voit pas.
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        XCTAssertEqual(glisser(&suivi, lecteur, vers: [CGPoint(x: 900, y: 10)]), [])
        XCTAssertEqual(lecteur.lecturesTenue, 0)
    }

    func testFenetreQuiNAPasEncoreBouge_relueAuPlusToutesLes50ms() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        appuyer(&suivi, lecteur)
        for rang in 0 ..< 10 {
            let point = CGPoint(x: 900, y: 10 - Double(rang % 2))
            _ = suivi.traiter(.glisse, en: point, fenetre: 42, instant: 1 + Double(rang) * 0.01, lecteur: lecteur)
        }
        XCTAssertEqual(lecteur.lecturesCadre, 2, "100 ms sur la barre : deux lectures")
        // Elle finit par bouger (mouvement horizontal sur la barre) : le glissement est reconnu.
        lecteur.cadre = CGRect(x: 140, y: 300, width: 600, height: 400)
        let dessus = CGPoint(x: 940, y: 10)
        XCTAssertEqual(suivi.traiter(.glisse, en: dessus, fenetre: 42, instant: 1.2, lecteur: lecteur), .dedans(dessus))
    }

    func testFenetreReconnue_plusAucuneLectureEtPointsIdentiquesNonRepetes() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        appuyer(&suivi, lecteur)
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        let dessus = CGPoint(x: 900, y: 10)
        XCTAssertEqual(glisser(&suivi, lecteur, vers: [dessus, dessus, CGPoint(x: 901, y: 10)]).count, 2)
        XCTAssertEqual(lecteur.lecturesCadre, 1)
    }

    func testAppuiSansRelachementVu_termineLAncienGlissement() {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        appuyer(&suivi, lecteur)
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        XCTAssertEqual(glisser(&suivi, lecteur, vers: [CGPoint(x: 900, y: 10)]).count, 1)
        XCTAssertEqual(suivi.traiter(.appui, en: depart, fenetre: 42, instant: 5, lecteur: lecteur), .fin)
    }

    func testBordHautCompte() {
        XCTAssertTrue(SuiviGlissement.contient(bande, CGPoint(x: 800, y: 0)))
        XCTAssertFalse(SuiviGlissement.contient(bande, CGPoint(x: 800, y: 24)))
    }

    func testDeplacee_tailleEgalePositionChangee() {
        let cadre = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertFalse(SuiviGlissement.deplacee(cadre, cadre.offsetBy(dx: 1, dy: 1)))
        XCTAssertTrue(SuiviGlissement.deplacee(cadre, cadre.offsetBy(dx: 30, dy: 0)))
        XCTAssertFalse(SuiviGlissement.deplacee(cadre, CGRect(x: 30, y: 0, width: 130, height: 100)))
    }

    func testFenetreDApp_coucheZeroDUneAutreApp() {
        let cadre = CGRect(x: 0, y: 0, width: 100, height: 100)
        let app = FenetreVisible(numero: 1, pid: 10, couche: 0, proprietaire: "Safari", cadre: cadre)
        let menus = FenetreVisible(numero: 2, pid: 11, couche: 24, proprietaire: "Window Server", cadre: cadre)
        let nous = FenetreVisible(numero: 3, pid: 99, couche: 0, proprietaire: "Top Dock", cadre: cadre)
        XCTAssertTrue(LecteurCGWindowList.estFenetreDApp(app, notrePid: 99))
        XCTAssertFalse(LecteurCGWindowList.estFenetreDApp(menus, notrePid: 99))
        XCTAssertFalse(LecteurCGWindowList.estFenetreDApp(nous, notrePid: 99))
    }

    // MARK: - Relâchement jamais avalé

    func testEcouteSeule_rienNePeutEtreAvale() {
        XCTAssertEqual(PortEcouteGlissements.options, .listenOnly)
        XCTAssertEqual(PortEcouteGlissements.place, .tailAppendEventTap, "après l'interception des clics")
        XCTAssertEqual(PortEcouteGlissements.types, [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
    }

    func testRelachementDUnGlissementSurUnePastille_laisseParLInterception() {
        // L'appui était sur la barre de titre d'une fenêtre : rien à avaler au relâchement sur une pastille.
        var filtre = FiltreClics()
        filtre.zones = ZonesClic(cadres: [bande], fenetres: [7])
        XCTAssertFalse(filtre.avaler(.appui(.gauche), en: depart, fenetre: 42) { _ in .autre("Safari, couche 0") })
        XCTAssertFalse(filtre.avaler(.relache(.gauche), en: CGPoint(x: 900, y: 10), fenetre: 7) { _ in .notre })
    }

    func testEtat_coupureRelanceLEcouteEtEtapesRendues() {
        let lecteur = LecteurFenetresFactice()
        let recues = EtapesRecues()
        let etat = EtatGlissements(lecteur: lecteur) { recues.ajouter($0) }
        let port = PortFactice()
        port.actif = false
        etat.port = port
        etat.bandes = [bande]
        etat.traiter(.tapDisabledByTimeout, en: .zero, fenetre: 0, instant: 0)
        XCTAssertEqual(port.activations, 1)
        etat.traiter(.leftMouseDown, en: depart, fenetre: 42, instant: 0)
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        etat.traiter(.leftMouseDragged, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.1)
        etat.traiter(.leftMouseUp, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.2)
        XCTAssertEqual(recues.liste, [.dedans(CGPoint(x: 900, y: 10)), .fin])
    }

    @MainActor
    func testEcoute_installeeAvecLAccessibiliteSansFiletEnsuite() {
        var autorise = false
        var ports: [PortFactice] = []
        let ecoute = GlissementsCGEventTap(
            autorise: { autorise },
            lecteur: LecteurFenetresFactice(),
            creerPort: { _ in
                let port = PortFactice()
                ports.append(port)
                return port
            }
        )
        ecoute.demarrer()
        XCTAssertFalse(ecoute.active)
        XCTAssertTrue(ecoute.filetEnMarche, "attend l'Accessibilité")
        ecoute.arreter()
        autorise = true
        ecoute.demarrer()
        XCTAssertTrue(ecoute.active)
        XCTAssertFalse(ecoute.filetEnMarche, "aucune minuterie une fois installée")
        ecoute.demarrer()
        XCTAssertEqual(ports.count, 1, "une seule écoute")
        var recues: [EvenementGlissement] = []
        ecoute.evenement = { recues.append($0) }
        ecoute.livrer(.fin)
        ecoute.arreter()
        ecoute.livrer(.fin)
        XCTAssertEqual(recues, [.fin], "plus rien après l'arrêt")
        XCTAssertEqual(ports.first?.fermetures, 1)
    }

    /// Écoute coupée par macOS : relancée au changement de barres suivant ; invalidée, une neuve la remplace.
    @MainActor
    func testEcouteMorte_refaiteAuChangementDesBandes() {
        var ports: [PortFactice] = []
        let ecoute = GlissementsCGEventTap(
            autorise: { true },
            lecteur: LecteurFenetresFactice(),
            creerPort: { _ in
                let port = PortFactice()
                ports.append(port)
                return port
            }
        )
        ecoute.definirBandes([bande])
        ecoute.demarrer()
        ports[0].actif = false
        ecoute.definirBandes([bande.insetBy(dx: 10, dy: 0)])
        XCTAssertEqual(ports.count, 1)
        XCTAssertTrue(ecoute.active, "coupée : seulement relancée")

        ports[0].invalide = true
        ports[0].actif = false
        ecoute.definirBandes([bande])
        XCTAssertEqual(ports.count, 2)
        XCTAssertEqual(ports[0].fermetures, 1)
        XCTAssertTrue(ecoute.active)
        XCTAssertEqual(ecoute.etat?.bandes, [bande], "les bandes suivent")
        ecoute.arreter()
    }
}

/// Regroupement des envois au fil principal.
final class FileEtapesTests: XCTestCase {
    func testUnSeulEnvoiALaFois_dernierDedansGarde_ordreGarde() {
        let file = FileEtapes()
        XCTAssertTrue(file.ajouter(.dedans(CGPoint(x: 1, y: 0))), "premier : un envoi à prévoir")
        XCTAssertFalse(file.ajouter(.dedans(CGPoint(x: 2, y: 0))))
        XCTAssertFalse(file.ajouter(.dedans(CGPoint(x: 3, y: 0))))
        XCTAssertFalse(file.ajouter(.dehors))
        XCTAssertFalse(file.ajouter(.dedans(CGPoint(x: 4, y: 0))))
        XCTAssertFalse(file.ajouter(.fin))
        XCTAssertEqual(file.vider(), [.dedans(CGPoint(x: 3, y: 0)), .dehors, .dedans(CGPoint(x: 4, y: 0)), .fin])
        XCTAssertTrue(file.ajouter(.dedans(.zero)), "après l'envoi, le suivant est prévu")
    }
}

/// Étapes reçues sur le fil de l'écoute.
private final class EtapesRecues: @unchecked Sendable {
    private let verrou = NSLock()
    private var _liste: [EvenementGlissement] = []

    var liste: [EvenementGlissement] {
        verrou.withLock { _liste }
    }

    func ajouter(_ etape: EvenementGlissement) {
        verrou.withLock { _liste.append(etape) }
    }
}
