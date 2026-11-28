import XCTest
@testable import TopDock

private final class BarreMenusFactice: BarreMenusSysteme, @unchecked Sendable {
    var masquageAuto = false
    var cadres: [CGRect] = []
    var lue: () -> Void = {}
    func cadresAffiches() -> [CGRect] {
        lue()
        return cadres
    }
}

/// Barre de menus masquée automatiquement : Top Dock se cache et revient avec elle.
@MainActor
final class SuiviBarreMenusTests: XCTestCase {
    private let ecranA = Fabrique.ecran("A", x: 0, largeur: 2560)
    private let ecranB = Fabrique.ecran("B", x: -1920, largeur: 1920)
    private let barreA = CGRect(x: 0, y: 0, width: 2560, height: 30)
    private let barreB = CGRect(x: -1920, y: 0, width: 1920, height: 30)

    private func suivi(
        _ systeme: BarreMenusFactice?,
        suivi lesquels: Set<String> = ["A", "B"],
        changement: @escaping (Set<String>, Bool) -> Void = { _, _ in }
    ) -> SuiviBarreMenus {
        let suivi = SuiviBarreMenus(
            systeme: systeme,
            ecrans: EcransFactices(ecrans: [ecranA, ecranB]),
            suivi: { lesquels.contains($0) },
            changement: changement,
            dormir: { _ in try await Task.sleep(for: .seconds(3600)) }
        )
        addTeardownBlock { @MainActor in suivi.arreter() }
        return suivi
    }

    func testDecalage_ecranParEcran() {
        let systeme = BarreMenusFactice()
        XCTAssertEqual(systeme.decalage(sur: ecranA, cadres: [barreA]), 0)
        XCTAssertNil(systeme.decalage(sur: ecranB, cadres: [barreA]), "chaque écran a la sienne")
        XCTAssertNil(systeme.decalage(sur: ecranA, cadres: []))
        XCTAssertEqual(systeme.decalage(sur: ecranA, cadres: [barreA.offsetBy(dx: 0, dy: -25)]), 25)
    }

    func testEcransEmpiles_chacunSaBarre() {
        let systeme = BarreMenusFactice()
        let dessus = Ecran(
            identifiant: "D",
            cadre: CGRect(x: 0, y: 1440, width: 2560, height: 1080),
            cadreHaut: CGRect(x: 0, y: -1080, width: 2560, height: 1080),
            hauteurBarreMenus: 30
        )
        let dessous = Ecran(
            identifiant: "S",
            cadre: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            cadreHaut: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            hauteurBarreMenus: 30
        )
        XCTAssertEqual(systeme.decalage(sur: dessous, cadres: [barreA]), 0)
        XCTAssertNil(systeme.decalage(sur: dessus, cadres: [barreA]))
    }

    func testSansMasquageAuto_rienNeTourne() {
        let systeme = BarreMenusFactice()
        let suivi = suivi(systeme)
        suivi.verifier()
        XCTAssertFalse(suivi.enLecture)
        XCTAssertEqual(suivi.ligneDiagnostic, "Barre de menus : toujours affichée")
    }

    func testAucunEcranNeSuit_rienNeTourne() {
        let systeme = BarreMenusFactice()
        systeme.masquageAuto = true
        let suivi = suivi(systeme, suivi: [])
        suivi.verifier()
        XCTAssertFalse(suivi.enLecture)
        XCTAssertTrue(suivi.cachees.isEmpty)
    }

    func testSansAPI_rienNeSeCache() {
        let suivi = suivi(nil)
        suivi.verifier()
        XCTAssertFalse(suivi.enLecture)
        XCTAssertTrue(suivi.cachees.isEmpty)
    }

    func testCacheePuisRevenue_changementsSignales() {
        let systeme = BarreMenusFactice()
        systeme.masquageAuto = true
        var recus: [(Set<String>, Bool)] = []
        let suivi = suivi(systeme) { recus.append(($0, $1)) }
        suivi.verifier()
        XCTAssertTrue(suivi.enLecture)
        XCTAssertEqual(recus.last?.0, ["A", "B"])
        XCTAssertEqual(recus.last?.1, false)

        systeme.cadres = [barreA]
        suivi.lire()
        XCTAssertEqual(recus.last?.0, ["B"])
        XCTAssertEqual(recus.last?.1, true, "à mesurer une fois descendue")
        let nombre = recus.count
        suivi.lire()
        XCTAssertEqual(recus.count, nombre, "rien de nouveau, rien de signalé")

        systeme.masquageAuto = false
        suivi.verifier()
        XCTAssertFalse(suivi.enLecture)
        XCTAssertEqual(recus.last?.0, [], "plus de masquage : tout revient")
    }

    func testBarreDeTopDock_suitLaBarreDeMenusSelonLeReglageDeLEcran() {
        let mt = Montage(bureaux: [Fabrique.bureaux("A", [1, 2], actif: 1), Fabrique.bureaux("B", [7], actif: 7)])
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true)

        mt.barres.barresMenusCachees = ["A"]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, false, "cachée aussitôt")
        XCTAssertEqual(mt.barres.barres["B"]?.visible, true, "l'autre écran ne bouge pas")

        var reglages = mt.barres.reglages
        var surcharges = SurchargesEcran()
        surcharges.suivreBarreMenus = false
        reglages.surchargesEcrans["A"] = surcharges
        mt.barres.reglages = reglages
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true, "cet écran garde sa barre")

        reglages.surchargesEcrans = [:]
        mt.barres.reglages = reglages
        mt.barres.barresMenusCachees = []
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true, "revenue avec la barre de menus")
    }

    func testIcones_pasSondeesSurUnEcranDontLaBarreEstCachee() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 7, nom: "App")
        accessibilite.pidFond = 7
        accessibilite.icones = 2200 ... 2560
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [ecranA]),
            evenements: Evenements()
        )
        service.icones.sondesMax = 200
        service.barresMenusCachees = { ["A"] }
        service.mesurerIcones()
        XCTAssertNil(service.debutIcones["A"])
        service.barresMenusCachees = { [] }
        service.mesurerIcones()
        XCTAssertNotNil(service.debutIcones["A"])
    }

    func testReglage_parDefautOuiEtToleranceDuDecodage() throws {
        XCTAssertTrue(Reglages.standard.suivreBarreMenus)
        let vide = try JSONDecoder().decode(Reglages.self, from: Data("{}".utf8))
        XCTAssertTrue(vide.suivreBarreMenus)
        let surcharges = try JSONDecoder().decode(SurchargesEcran.self, from: Data(#"{"suivreBarreMenus":false}"#.utf8))
        XCTAssertEqual(surcharges.suivreBarreMenus, false)
        XCTAssertFalse(surcharges.appliquer(sur: .standard).suivreBarreMenus)
    }

    // MARK: Glissement

    func testPositionPubliee_avantLeRetour() {
        let systeme = BarreMenusFactice()
        systeme.masquageAuto = true
        var journal: [String] = []
        let suivi = SuiviBarreMenus(
            systeme: systeme,
            ecrans: EcransFactices(ecrans: [ecranA]),
            suivi: { _ in true },
            changement: { cachees, _ in journal.append("cachees \(cachees.count)") },
            deplacement: { journal.append("position \($0["A"] ?? -1)") },
            dormir: { _ in try await Task.sleep(for: .seconds(3600)) }
        )
        addTeardownBlock { @MainActor in suivi.arreter() }
        suivi.verifier()
        journal.removeAll()
        systeme.cadres = [barreA.offsetBy(dx: 0, dy: -25)]
        suivi.lire()
        XCTAssertEqual(journal, ["position 25.0", "cachees 0"])
    }

    private struct Rythme {
        let suivi: SuiviBarreMenus
        let ecrans: EcransFactices
        let lectures: () -> Int
    }

    private func montageRythme(_ systeme: BarreMenusFactice) -> Rythme {
        let ecrans = EcransFactices(ecrans: [ecranA])
        ecrans.souris = CGPoint(x: 1000, y: 500)
        var lectures = 0
        systeme.lue = { lectures += 1 }
        let suivi = SuiviBarreMenus(
            systeme: systeme,
            ecrans: ecrans,
            suivi: { _ in true },
            changement: { _, _ in },
            dormir: { _ in try await Task.sleep(for: .seconds(3600)) }
        )
        addTeardownBlock { @MainActor in suivi.arreter() }
        systeme.masquageAuto = true
        return Rythme(suivi: suivi, ecrans: ecrans, lectures: { lectures })
    }

    func testRythme_souris_loin_toutCache_lent() {
        let systeme = BarreMenusFactice()
        let rythme = montageRythme(systeme)
        let (suivi, lectures) = (rythme.suivi, rythme.lectures)
        suivi.lire()
        let avant = lectures()
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteLente)
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteLente)
        XCTAssertEqual(lectures() - avant, 1, "une lecture sur deux")
    }

    func testRythme_sourisAuBordHaut_chaqueImage() {
        let systeme = BarreMenusFactice()
        let rythme = montageRythme(systeme)
        let (suivi, ecrans, lectures) = (rythme.suivi, rythme.ecrans, rythme.lectures)
        suivi.lire()
        ecrans.souris = CGPoint(x: 1000, y: 1079)
        let avant = lectures()
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteRapide)
        XCTAssertEqual(lectures() - avant, 1)
    }

    func testRythme_sourisSurLaBarreDescendue_pasDeLecture() {
        let systeme = BarreMenusFactice()
        let rythme = montageRythme(systeme)
        let (suivi, ecrans, lectures) = (rythme.suivi, rythme.ecrans, rythme.lectures)
        systeme.cadres = [barreA]
        suivi.lire()
        ecrans.souris = CGPoint(x: 1000, y: 1079)
        let avant = lectures()
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteProche)
        XCTAssertEqual(lectures(), avant)
    }

    func testRythme_sourisPoseeAuBordHaut_rapideUneSecondeAuPlus() {
        let systeme = BarreMenusFactice()
        let ecrans = EcransFactices(ecrans: [ecranA])
        ecrans.souris = CGPoint(x: 1000, y: 1079)
        var maintenant = Date(timeIntervalSince1970: 1000)
        let suivi = SuiviBarreMenus(
            systeme: systeme,
            ecrans: ecrans,
            suivi: { _ in true },
            changement: { _, _ in },
            horloge: { maintenant },
            dormir: { _ in try await Task.sleep(for: .seconds(3600)) }
        )
        addTeardownBlock { @MainActor in suivi.arreter() }
        suivi.lire()
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteRapide)
        maintenant.addTimeInterval(1.1)
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteProche, "une barre d'onglets en haut de l'écran")
    }

    func testRythme_sourisSurLaBandeCachee_pasAChaqueImage() {
        let systeme = BarreMenusFactice()
        let rythme = montageRythme(systeme)
        rythme.suivi.lire()
        rythme.ecrans.souris = CGPoint(x: 1000, y: 1060)
        XCTAssertEqual(rythme.suivi.tour(), SuiviBarreMenus.attenteProche)
    }

    func testRythme_sourisQuiPart_rapideUnMoment() {
        let systeme = BarreMenusFactice()
        let rythme = montageRythme(systeme)
        let (suivi, ecrans) = (rythme.suivi, rythme.ecrans)
        systeme.cadres = [barreA]
        suivi.lire()
        ecrans.souris = CGPoint(x: 1000, y: 1079)
        _ = suivi.tour()
        ecrans.souris = CGPoint(x: 1000, y: 500)
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteRapide)
    }

    func testRythme_barreEnMouvement_chaqueImage() {
        let systeme = BarreMenusFactice()
        let suivi = montageRythme(systeme).suivi
        systeme.cadres = [barreA.offsetBy(dx: 0, dy: -10)]
        suivi.lire()
        XCTAssertEqual(suivi.tour(), SuiviBarreMenus.attenteRapide)
    }

    func testBarreDeTopDock_glisseAvecLaBarreDeMenus_sansFondu() throws {
        let mt = Montage(bureaux: [Fabrique.bureaux("A", [1, 2], actif: 1), Fabrique.bureaux("B", [7], actif: 7)])
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let repos = barre.panel.frame.origin.y

        mt.barres.suivreBarreMenus(["A": 12, "B": 0])
        XCTAssertEqual(barre.panel.frame.origin.y, repos + 12)

        // Cachée tout à fait : plus de fondu, la fenêtre est déjà sortie de l'écran.
        mt.barres.suivreBarreMenus(["B": 0])
        mt.barres.barresMenusCachees = ["A"]
        mt.barres.rafraichir()
        XCTAssertFalse(barre.panel.isVisible)

        // Elle revient à la place de la barre de menus, sans fondu.
        mt.barres.suivreBarreMenus(["A": 20, "B": 0])
        mt.barres.barresMenusCachees = []
        mt.barres.rafraichir()
        let revenue = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(revenue.panel.alphaValue, 1)
        XCTAssertEqual(revenue.panel.frame.origin.y, repos + 20)
        mt.barres.suivreBarreMenus(["A": 0, "B": 0])
        XCTAssertEqual(revenue.panel.frame.origin.y, repos)
    }

    func testDispositionFigee_barreCacheeAilleursQueSousLaSouris() throws {
        let mt = Montage(bureaux: [Fabrique.bureaux("A", [1, 2], actif: 1), Fabrique.bureaux("B", [7], actif: 7)])
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertNotNil(mt.barres.survol)
        mt.barres.barresMenusCachees = ["B"]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["B"]?.visible, false)
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true)
    }
}
