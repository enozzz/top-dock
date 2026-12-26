import XCTest
@testable import TopDock

/// La vraie fenêtre est arrivée devant, d'après l'ordre des fenêtres affichées. Logique pure.
final class RelaisReelGeometrieTests: XCTestCase {
    private let cadre = CGRect(x: 100, y: 100, width: 800, height: 500)

    private func fenetre(_ id: CGWindowID, couche: Int = 0, cadre: CGRect? = nil) -> DescriptionFenetre {
        Fabrique.description(id, couche: couche, cadre: cadre ?? self.cadre)
    }

    func testDevant_rienNePasseDevantElle() {
        XCTAssertTrue(RelaisReel.estDevant(10, parmi: [fenetre(10), fenetre(11)]))
        XCTAssertFalse(RelaisReel.estDevant(10, parmi: [fenetre(11), fenetre(10)]), "encore recouverte")
        XCTAssertFalse(RelaisReel.estDevant(10, parmi: [fenetre(11)]), "pas affichée (autre bureau)")
        XCTAssertFalse(RelaisReel.estDevant(10, parmi: []))
    }

    func testDevant_seulesLesFenetresDAppQuiLaRecouvrentComptent() {
        let aCote = CGRect(x: 2000, y: 100, width: 800, height: 500)
        XCTAssertTrue(
            RelaisReel.estDevant(10, parmi: [fenetre(11, cadre: aCote), fenetre(10)]),
            "devant, mais sur un autre écran"
        )
        XCTAssertTrue(RelaisReel.estDevant(10, parmi: [fenetre(90, couche: 25), fenetre(10)]), "barre, aperçu")
    }
}

/// Une fenêtre choisie dans les aperçus alors qu'elle est montrée en taille réelle ne disparaît pas : son image
/// reste à sa place jusqu'à ce que la vraie fenêtre soit devant.
@MainActor
final class RelaisReelTests: XCTestCase {
    private func monter(interception: InterceptionFactice? = nil) -> MontageApercus {
        let mt = MontageApercus(interception: interception)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler { $0.delaiTailleReelle = 0.1 }
        // La fenêtre 12 recouvre celle que l'on va choisir.
        mt.fenetres.affichage = ordre(12, 10)
        return mt
    }

    /// Fenêtres affichées sur le même écran, de la plus en avant à la plus en arrière.
    private func ordre(_ ids: CGWindowID...) -> [DescriptionFenetre] {
        ids.map { Fabrique.description($0, cadre: CGRect(x: 50100, y: 100, width: 800, height: 500)) }
    }

    /// Aperçus ouverts, souris sur la première miniature (fenêtre 10) jusqu'à la voir en taille réelle.
    private func montrerEnTailleReelle(_ mt: MontageApercus) async throws -> Apercus {
        try mt.survolerLogo(10)
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        let cellule = try XCTUnwrap(apercus.panel.vue.disposition?.cellules.first)
        apercus.panel.vue.entrer(point: CGPoint(x: cellule.midX, y: cellule.midY))
        await attendreQue("taille réelle") { apercus.reel.fenetre == 10 && apercus.reel.alphaValue == 1 }
        return apercus
    }

    /// Les aperçus sont fermés, et l'image de la fenêtre 10 n'a pas quitté sa place.
    private func verifierGardee(_ apercus: Apercus, _ quand: String, line: UInt = #line) {
        XCTAssertFalse(apercus.ouvert, quand, line: line)
        XCTAssertFalse(apercus.reel.isVisible, quand, line: line)
        XCTAssertTrue(apercus.reelRelais.isVisible, quand, line: line)
        XCTAssertEqual(apercus.reelRelais.fenetre, 10, quand, line: line)
        XCTAssertNotNil(apercus.reelRelais.image, quand, line: line)
        XCTAssertEqual(apercus.reelRelais.alphaValue, 1, quand, line: line)
        XCTAssertFalse(apercus.reelRelais.ignoresMouseEvents, "un clic irait à la fenêtre cachée", line: line)
        XCTAssertEqual(
            apercus.reelRelais.frame, CGRect(x: 50100, y: 480, width: 800, height: 500), quand, line: line
        )
    }

    func testClic_lImageResteJusquaLaVraieFenetre_puisSEfface() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        // Une app lente : la demande est faite, la fenêtre n'est pas encore venue.
        mt.actions.retenir = true
        apercus.cliquer(0)
        verifierGardee(apercus, "aussitôt après le clic")
        await attendreQue("demande faite") { mt.actions.attentesRetenues == 1 }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10])
        verifierGardee(apercus, "demande faite, fenêtre pas encore devant")
        mt.fenetres.affichage = ordre(10, 12)
        await attendreQue("image effacée") { !apercus.reelRelais.isVisible }
        XCTAssertNil(apercus.tacheRelais, "plus rien n'attend")
        XCTAssertNil(apercus.reelRelais.image, "mémoire libérée")
        XCTAssertTrue(apercus.reelRelais.ignoresMouseEvents, "prêt pour les aperçus suivants")
        mt.actions.liberer()
    }

    func testModeSansClic_memeRelais() async throws {
        let mt = monter()
        mt.regler {
            $0.modeSansClic = true
            $0.dureeSansClic = 0.1
        }
        let apercus = try await montrerEnTailleReelle(mt)
        await attendreQue("fenêtre retenue") { apercus.panel.vue.miniatureArmee == 0 }
        mt.actions.retenir = true
        let panneau = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        apercus.panel.vue.sortir()
        verifierGardee(apercus, "sortie des aperçus, fenêtre retenue")
        mt.fenetres.affichage = ordre(10, 12)
        await attendreQue("image effacée") { !apercus.reelRelais.isVisible }
        mt.actions.liberer()
    }

    func testSortieSansChoix_lImageSEnVaAussitot() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        mt.sourisAilleurs()
        apercus.quitterPanneau()
        XCTAssertFalse(apercus.reel.isVisible)
        XCTAssertFalse(apercus.reelRelais.isVisible)
        XCTAssertNil(apercus.tacheRelais)
    }

    func testAutreMiniatureCliquee_pasDeRelais() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        apercus.cliquer(1)
        XCTAssertFalse(apercus.reelRelais.isVisible, "l'image d'une autre fenêtre que celle choisie")
        XCTAssertNil(apercus.tacheRelais)
    }

    /// Un dialogue reste devant sa fenêtre : l'image s'en va peu après la demande, sans attendre 1,5 s. Une demande
    /// venue d'ailleurs juste après le choix (focus entre écrans) ne passe pas pour la sienne.
    func testFenetreJamaisSeuleDevant_lImageSEnVaApresLaDemande() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        let debut = ContinuousClock.now
        apercus.cliquer(0)
        mt.actions.mettreAuPremierPlan(Fenetre(id: 80, pid: 1, bundle: "app"), jeton: mt.actions.jetonPremierPlan)
        verifierGardee(apercus, "aussitôt après le clic")
        await attendreQue("image effacée") { !apercus.reelRelais.isVisible }
        let duree = debut.duration(to: .now)
        XCTAssertGreaterThan(duree, RelaisReel.demandeDUnAutre)
        XCTAssertLessThan(duree, .milliseconds(1400))
        XCTAssertTrue(mt.actions.premierPlan.contains { $0.id == 10 }, "pas avant la demande")
    }

    /// Une app qui ne répond pas : l'image ne reste pas devant tout indéfiniment.
    func testAppQuiNeRepondPas_lImageSEnVaALaLimite() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        mt.actions.retenir = true
        let debut = ContinuousClock.now
        apercus.cliquer(0)
        await attendreQue("image effacée") { !apercus.reelRelais.isVisible }
        XCTAssertGreaterThanOrEqual(debut.duration(to: .now), RelaisReel.limite)
        XCTAssertNil(apercus.tacheRelais)
        mt.actions.liberer()
    }

    /// Un second choix avant que la première fenêtre soit venue : son image remplace l'autre.
    func testSecondChoixPendantLAttente_uneSeuleImage() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        mt.actions.retenir = true
        apercus.cliquer(0)
        try apercus.survoler(mt.logo(), loupe: false)
        try mt.sourisSurLePanneau()
        // La fenêtre 11 dépasse sous la 10 : la souris là où elle est seule.
        let cellules = try XCTUnwrap(apercus.panel.vue.disposition?.cellules)
        let point = try CGPoint(x: XCTUnwrap(cellules[safe: 1]).midX, y: cellules[1].maxY - 2)
        XCTAssertFalse(cellules[0].contains(point))
        apercus.panel.vue.entrer(point: point)
        await attendreQue("seconde en taille réelle") { apercus.reel.fenetre == 11 }
        apercus.cliquer(1)
        XCTAssertEqual(apercus.reelRelais.fenetre, 11)
        XCTAssertTrue(apercus.reelRelais.isVisible)
        XCTAssertFalse(apercus.reel.isVisible, "l'image de la première est partie")
        mt.actions.liberer()
    }

    func testClicDansLaBarre_lImageNeRestePasDevant() async throws {
        let mt = monter(interception: InterceptionFactice())
        let apercus = try await montrerEnTailleReelle(mt)
        mt.actions.retenir = true
        apercus.cliquer(0)
        verifierGardee(apercus, "aussitôt après le clic")
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: 50960, y: 10)))
        XCTAssertFalse(apercus.reelRelais.isVisible)
        XCTAssertNil(apercus.tacheRelais)
    }

    /// Le survol mène l'écran à un autre bureau : la fenêtre choisie ne viendra plus, son image non plus.
    func testSurvolDUnAutreBureau_lImageSEnVa() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        mt.actions.retenir = true
        apercus.cliquer(0)
        verifierGardee(apercus, "aussitôt après le clic")
        mt.barres.ignorerJusquaSortie = false
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.barres.survol?.vu, 3)
        XCTAssertFalse(apercus.reelRelais.isVisible)
        XCTAssertNil(apercus.tacheRelais)
    }

    func testBureauDisparu_lImageSEnVa() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        apercus.cliquer(0)
        verifierGardee(apercus, "aussitôt après le clic")
        mt.barres.rejoindreEtAfficher(Fenetre(id: 10, pid: 1, bundle: "app"), bureau: 999)
        XCTAssertFalse(apercus.reelRelais.isVisible)
        XCTAssertNil(apercus.tacheRelais)
    }

    func testBarresCachees_lImageAussi() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        mt.actions.retenir = true
        apercus.cliquer(0)
        verifierGardee(apercus, "aussitôt après le clic")
        mt.barres.masquer()
        XCTAssertFalse(apercus.reelRelais.isVisible)
        XCTAssertNil(apercus.tacheRelais)
    }

    /// Les aperçus rouverts pendant l'attente ont leur propre panneau : l'image gardée ne les gêne pas, et leur
    /// fermeture ne la retire pas.
    func testApercusRouvertsPendantLAttente_chacunSonPanneau() async throws {
        let mt = monter()
        let apercus = try await montrerEnTailleReelle(mt)
        mt.actions.retenir = true
        apercus.cliquer(0)
        try apercus.survoler(mt.logo(), loupe: false)
        XCTAssertTrue(apercus.ouvert)
        apercus.fermer()
        verifierGardee(apercus, "aperçus rouverts puis refermés")
        mt.fenetres.affichage = ordre(10, 12)
        await attendreQue("image effacée") { !apercus.reelRelais.isVisible }
        mt.actions.liberer()
    }
}
