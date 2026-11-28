import XCTest
@testable import TopDock

/// Lignes « Glissement … » de `--diagnostic` : ce que l'écoute, la barre et la bascule emportée ont vu
/// du dernier glissement, pour comprendre un glissement raté sans le refaire.
@MainActor
final class DiagnosticGlissementTests: XCTestCase {
    private let bande = CGRect(x: 800, y: 0, width: 300, height: 24)
    private let depart = CGPoint(x: 400, y: 312)

    private func suivi() -> SuiviGlissement {
        var suivi = SuiviGlissement()
        suivi.bandes = [bande]
        return suivi
    }

    // MARK: - Écoute

    func testConstat_fenetreTenueVueBougerPuisRelachee() throws {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        XCTAssertNil(suivi.prendreConstat(), "rien avant le premier appui")
        _ = suivi.traiter(.appui, en: depart, fenetre: 42, instant: 0, lecteur: lecteur)
        XCTAssertEqual(suivi.prendreConstat()?.appui.numeroMacOS, 42)
        _ = suivi.traiter(.glisse, en: CGPoint(x: 500, y: 200), fenetre: 42, instant: 0.05, lecteur: lecteur)
        XCTAssertEqual(suivi.prendreConstat()?.appui.lue, true, "fenêtre tenue lue au premier glissement")
        _ = suivi.traiter(.glisse, en: CGPoint(x: 510, y: 190), fenetre: 42, instant: 0.06, lecteur: lecteur)
        XCTAssertNil(suivi.prendreConstat(), "hors des bandes : rien de nouveau à publier")
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        _ = suivi.traiter(.glisse, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.2, lecteur: lecteur)
        _ = suivi.traiter(.relache, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.3, lecteur: lecteur)
        let constat = try XCTUnwrap(suivi.prendreConstat()?.glissement)
        XCTAssertTrue(constat.bougee)
        XCTAssertTrue(constat.relache)
        XCTAssertEqual(constat.glissements, 3)
        XCTAssertEqual(constat.derniereEtape, .fin)
        XCTAssertEqual(constat.tenue?.numero, 42)
        XCTAssertTrue(constat.description.contains("vue bouger"))
        XCTAssertTrue(constat.description.contains("dernière étape : fin"))
        XCTAssertTrue(constat.description.hasPrefix("appui x 400.0 y 312.0 (fenêtre 42 selon macOS)"))
    }

    func testConstat_fenetreQuiNeBougePas_dernierCadreDit() throws {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice()
        _ = suivi.traiter(.appui, en: depart, fenetre: 42, instant: 0, lecteur: lecteur)
        _ = suivi.traiter(.glisse, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.1, lecteur: lecteur)
        let constat = try XCTUnwrap(suivi.prendreConstat()?.appui)
        XCTAssertFalse(constat.bougee)
        XCTAssertEqual(constat.dernierCadre, lecteur.cadre)
        XCTAssertTrue(constat.description.contains("pas vue bouger (dernier cadre x 100.0 y 300.0 l 600.0 h 400.0)"))
        XCTAssertTrue(constat.description.contains("aucune étape rendue à la barre"))
        XCTAssertTrue(constat.description.hasSuffix("bouton enfoncé"))
    }

    func testConstat_aucuneFenetreTenue_motifDuLecteur() throws {
        var suivi = suivi()
        let lecteur = LecteurFenetresFactice(tenue: nil)
        _ = suivi.traiter(.appui, en: depart, fenetre: 0, instant: 0, lecteur: lecteur)
        _ = suivi.traiter(.glisse, en: CGPoint(x: 900, y: 10), fenetre: 0, instant: 0.1, lecteur: lecteur)
        let constat = try XCTUnwrap(suivi.prendreConstat()?.appui)
        XCTAssertNil(constat.tenue)
        XCTAssertEqual(constat.refus, "pas une fenêtre d'app")
        XCTAssertTrue(constat.description.contains("aucune fenêtre tenue (pas une fenêtre d'app)"))
    }

    func testMotif_fenetreSousLAppui() {
        let cadre = CGRect(x: 0, y: 0, width: 100, height: 100)
        let menus = FenetreVisible(numero: 2, pid: 11, couche: 24, proprietaire: "Window Server", cadre: cadre)
        let nous = FenetreVisible(numero: 3, pid: 99, couche: 0, proprietaire: "Top Dock", cadre: cadre)
        XCTAssertEqual(
            LecteurCGWindowList.motif(menus, numero: 2, notrePid: 99),
            "fenêtre 2 : Window Server, couche 24, pas une fenêtre d'app"
        )
        XCTAssertEqual(LecteurCGWindowList.motif(nous, numero: 0, notrePid: 99), "fenêtre 3 de Top Dock")
        XCTAssertEqual(LecteurCGWindowList.motif(nil, numero: 7, notrePid: 99), "fenêtre 7 sans description")
        XCTAssertTrue(LecteurCGWindowList.motif(nil, numero: 0, notrePid: 99).contains("aucune au point"))
    }

    /// Sans numéro donné par macOS : la surcouche plein écran d'un autre processus (Centre de
    /// notifications, couche 21) est sautée, la fenêtre d'app dessous est tenue.
    func testSousLAppui_surcouchePleinEcranSautee() {
        let ecran = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let surcouche = FenetreVisible(
            numero: 67240,
            pid: 13,
            couche: 21,
            proprietaire: "Centre de notifications",
            cadre: ecran
        )
        let app = FenetreVisible(
            numero: 5,
            pid: 40,
            couche: 0,
            proprietaire: "Notes",
            cadre: CGRect(x: 100, y: 100, width: 400, height: 300)
        )
        let point = CGPoint(x: 200, y: 110)
        let vue = LecteurCGWindowList.sousLAppui([surcouche, app], en: point, ecrans: [ecran], notrePid: 99)
        XCTAssertEqual(vue, app)
        XCTAssertEqual(LecteurCGWindowList.tenue(vue, numero: 0, notrePid: 99).0?.numero, 5)
    }

    func testSousLAppui_coucheNonNulleQuiNeCouvrePasLEcran_toujoursRefusee() {
        let ecran = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let menus = FenetreVisible(
            numero: 2,
            pid: 11,
            couche: 24,
            proprietaire: "Window Server",
            cadre: CGRect(x: 0, y: 0, width: 1920, height: 30)
        )
        let app = FenetreVisible(numero: 5, pid: 40, couche: 0, proprietaire: "Notes", cadre: ecran)
        let vue = LecteurCGWindowList.sousLAppui([menus, app], en: CGPoint(x: 50, y: 10), ecrans: [ecran], notrePid: 99)
        XCTAssertEqual(vue, menus, "pas une surcouche plein écran : elle reste la fenêtre au point")
        XCTAssertNil(LecteurCGWindowList.tenue(vue, numero: 0, notrePid: 99).0, "et elle n'est pas tenue")
    }

    func testSousLAppui_notreFenetrePleinEcranNonSautee_etRefusee() {
        let ecran = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let nous = FenetreVisible(numero: 3, pid: 99, couche: 26, proprietaire: "Top Dock", cadre: ecran)
        let app = FenetreVisible(numero: 5, pid: 40, couche: 0, proprietaire: "Notes", cadre: ecran)
        let vue = LecteurCGWindowList.sousLAppui([nous, app], en: CGPoint(x: 50, y: 50), ecrans: [ecran], notrePid: 99)
        XCTAssertEqual(vue, nous)
        XCTAssertEqual(LecteurCGWindowList.tenue(vue, numero: 0, notrePid: 99).refus, "fenêtre 3 de Top Dock")
    }

    /// Pendant un enregistrement de l'écran, macOS donne le curseur dessiné en fenêtre comme fenêtre sous la
    /// souris : la vraie fenêtre tenue est celle sous lui (glisser une fenêtre sur une pastille).
    func testCurseurDeLEnregistrement_fenetreDessousTenue() {
        let ecran = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let curseur = FenetreVisible(
            numero: 9,
            pid: 11,
            couche: FenetreVisible.coucheCurseur,
            proprietaire: "Window Server",
            cadre: CGRect(x: 190, y: 100, width: 32, height: 32)
        )
        let app = FenetreVisible(
            numero: 5,
            pid: 40,
            couche: 0,
            proprietaire: "Notes",
            cadre: CGRect(x: 100, y: 100, width: 400, height: 300)
        )
        let point = CGPoint(x: 200, y: 110)
        XCTAssertEqual(LecteurCGWindowList.sousLAppui([curseur, app], en: point, ecrans: [ecran], notrePid: 99), app)
        var lectures = 0
        let vue = LecteurCGWindowList.fenetreSousLAppui(
            decrite: curseur,
            affichees: { lectures += 1; return [curseur, app] },
            en: point,
            ecrans: { [ecran] },
            notrePid: 99
        )
        XCTAssertEqual(vue, app)
        XCTAssertEqual(lectures, 1)
        XCTAssertEqual(LecteurCGWindowList.tenue(vue, numero: 9, notrePid: 99).0?.numero, 5)
        // Une fenêtre d'app donnée par macOS : prise telle quelle, sans lire la liste.
        let directe = LecteurCGWindowList.fenetreSousLAppui(
            decrite: app,
            affichees: { lectures += 1; return [] },
            en: point,
            ecrans: { [ecran] },
            notrePid: 99
        )
        XCTAssertEqual(directe, app)
        XCTAssertEqual(lectures, 1)
    }

    func testSousLAppui_transparenteSautee_rienAuPoint() {
        let ecran = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let transparente = FenetreVisible(numero: 4, pid: 40, couche: 0, proprietaire: "Notes", cadre: ecran, alpha: 0)
        XCTAssertNil(LecteurCGWindowList.sousLAppui(
            [transparente],
            en: CGPoint(x: 5, y: 5),
            ecrans: [ecran],
            notrePid: 99
        ))
    }

    func testLigneDeLEcoute_etatBandesEtDernierGlissement() {
        let vide = GlissementsCGEventTap.ligneDiagnostic(active: false, bandes: [], constat: nil)
        XCTAssertEqual(vide, "Glissement (écoute) : inactive, bandes aucune ; aucun glissement vu depuis le lancement")
        let constat = ConstatGlissement(appui: depart, numeroMacOS: 42)
        let ligne = GlissementsCGEventTap.ligneDiagnostic(active: true, bandes: [bande], constat: constat)
        XCTAssertTrue(ligne.hasPrefix("Glissement (écoute) : active, bandes x 800.0 y 0.0 l 300.0 h 24.0 ; "))
        XCTAssertTrue(ligne.contains("dernier glissement : appui x 400.0 y 312.0"))
    }

    func testEtat_constatPublieSousSonVerrou() {
        let lecteur = LecteurFenetresFactice()
        let etat = EtatGlissements(lecteur: lecteur) { _ in }
        etat.bandes = [bande]
        XCTAssertNil(etat.constat)
        etat.traiter(.leftMouseDown, en: depart, fenetre: 42, instant: 0)
        lecteur.cadre = CGRect(x: 550, y: 25, width: 600, height: 400)
        etat.traiter(.leftMouseDragged, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.1)
        XCTAssertEqual(etat.constat?.derniereEtape, .dedans(CGPoint(x: 900, y: 10)))
        etat.traiter(.leftMouseUp, en: CGPoint(x: 900, y: 10), fenetre: 42, instant: 0.2)
        XCTAssertEqual(etat.constat?.relache, true)
    }

    // MARK: - Bascule emportée

    func testEmpechement_boutonEcranSouris() {
        let ecrans = EcransFactices(ecrans: [Fabrique.ecran("A")])
        ecrans.souris = CGPoint(x: 100, y: 1070)
        XCTAssertNil(BasculeEmportee.empechement("A", bouton: true, ecrans: ecrans))
        XCTAssertEqual(
            BasculeEmportee.empechement("A", bouton: false, ecrans: ecrans),
            "bouton gauche relâché selon NSEvent.pressedMouseButtons"
        )
        XCTAssertEqual(BasculeEmportee.empechement("Z", bouton: true, ecrans: ecrans), "écran Z introuvable")
        ecrans.souris = CGPoint(x: 2500, y: 10)
        XCTAssertEqual(
            BasculeEmportee.empechement("A", bouton: true, ecrans: ecrans),
            "souris hors de l'écran (x 2500.0 y 10.0, repère d'AppKit)"
        )
    }

    private func emportee(
        clavier: ClavierFactice,
        espaces: EspacesFactices,
        peutContinuer: Bool = true,
        arrive: Bool = true
    ) -> BasculeEmportee {
        clavier.apresEnvoi = { _ in
            guard arrive, let actif = espaces.lire().pour("A")?.actif else { return }
            espaces.afficher(actif + 1, ecran: "A")
        }
        return BasculeEmportee(
            clavier: clavier,
            espaces: espaces,
            peutContinuer: { _ in peutContinuer },
            motifArret: { _ in "bouton relâché" },
            attendreArrivee: { ecran, actif in espaces.lire().pour(ecran)?.actif != actif }
        )
    }

    private func finir(_ bascule: BasculeEmportee) async {
        for _ in 0 ..< 200 where bascule.enCours {
            await Task.yield()
        }
    }

    func testConstatDeLaBascule_pasEtArrivee() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 1)])
        let bascule = emportee(clavier: ClavierFactice(), espaces: espaces)
        bascule.aller(vers: 3, ecran: "A")
        await finir(bascule)
        XCTAssertEqual(
            bascule.dernierConstat,
            "vers le bureau 3 de A → Ctrl + → envoyé depuis le bureau 1 → Ctrl + → envoyé depuis le bureau 2"
                + " → arrivé sur le bureau 3"
        )
    }

    func testConstatDeLaBascule_raccourciSansEffet() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let bascule = emportee(clavier: ClavierFactice(), espaces: espaces, arrive: false)
        bascule.aller(vers: 2, ecran: "A")
        await finir(bascule)
        XCTAssertEqual(
            bascule.dernierConstat?.hasSuffix("abandon : Ctrl + → sans effet : toujours sur le bureau 1"),
            true
        )
        bascule.aller(vers: 2, ecran: "A")
        XCTAssertEqual(
            bascule.dernierConstat,
            "bureau 2 refusé : un raccourci est resté sans effet pendant ce glissement"
        )
        bascule.arreter()
    }

    func testConstatDeLaBascule_boutonRelache() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let clavier = ClavierFactice()
        let bascule = emportee(clavier: clavier, espaces: espaces, peutContinuer: false)
        bascule.aller(vers: 2, ecran: "A")
        await finir(bascule)
        XCTAssertTrue(clavier.envoyes.isEmpty)
        XCTAssertEqual(bascule.dernierConstat, "vers le bureau 2 de A → abandon : bouton relâché, avant Ctrl + →")
    }

    // MARK: - Barre

    func testJournalDeLaBarre_etapesSansRepetitionEtBorne() {
        var etat = GlissementFenetre()
        etat.noter("a")
        etat.noter("a")
        etat.noter("b")
        XCTAssertEqual(etat.journal, ["a", "b"])
        for rang in 0 ..< 30 {
            etat.noter("\(rang)")
        }
        XCTAssertEqual(etat.journal.count, GlissementFenetre.tailleJournal)
        XCTAssertEqual(etat.journal.last, "29")
    }

    func testLignesDeLaBarre_dansLeDiagnostic() throws {
        let glissements = GlissementsFactice()
        let mt = Montage(interception: InterceptionFactice(), glissements: glissements)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.glissementFenetre.boutonEnfonce = { true }
        mt.barres.publierZones()
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Glissement (barre) : aucune étape reçue"))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zone = try XCTUnwrap(barre.panel.vue.zonesPastilles.dropFirst().first)
        let origine = mt.barres.origineHaut(barre)
        glissements.simuler(.dedans(CGPoint(x: origine.x + zone.midX, y: origine.y + zone.midY)))
        glissements.simuler(.dehors)
        glissements.simuler(.fin)
        let lignes = mt.barres.lignesDiagnostic()
        XCTAssertTrue(lignes.contains("Glissement (écoute) : active"))
        XCTAssertTrue(lignes.contains(
            "Glissement (barre) : début → sur la pastille du bureau 2 (A) → ressorti de la barre → relâché"
        ), "\(lignes)")
    }

    func testLignesDeLaBarre_reglageCoupe() {
        let glissements = GlissementsFactice()
        let mt = Montage(interception: InterceptionFactice(), glissements: glissements)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var reglages = mt.barres.reglages
        reglages.glisserFenetres = false
        mt.barres.reglages = reglages
        glissements.simuler(.dedans(CGPoint(x: 10, y: 10)))
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Glissement (barre) : étape ignorée : réglage coupé"))
    }
}
