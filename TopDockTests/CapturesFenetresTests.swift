import XCTest
@testable import TopDock

/// File, cache et limite de fréquence des captures, sans ScreenCaptureKit.
@MainActor
final class CapturesFenetresTests: XCTestCase {
    private var captureur = CaptureurFactice()
    private var horloge = HorlogeFactice()
    private var autorise = true
    private var recues = Recues()

    override func setUp() async throws {
        captureur = CaptureurFactice()
        horloge = HorlogeFactice()
        autorise = true
        recues = Recues()
        let image = try XCTUnwrap(CaptureurFactice.image())
        captureur.images = Dictionary(uniqueKeysWithValues: (1 ... 20).map { (CGWindowID($0), image) })
    }

    /// `attente` : l'oubli des miniatures ne passe qu'avec `avancer` (sinon, en temps réel).
    private func cache(
        maxMiniatures: Int = 16,
        dureeOubli: Duration = .seconds(180),
        attente: AttenteFactice? = nil
    ) -> CapturesEnCache {
        let horloge = horloge
        return CapturesEnCache(
            captureur: captureur,
            autorise: { [weak self] in self?.autorise ?? false },
            horloge: { horloge.maintenant },
            intervalle: 1,
            maxMiniatures: maxMiniatures,
            dureeOubli: dureeOubli,
            attendre: { duree in
                if let attente {
                    try await attente.attendre(duree)
                } else {
                    try await Task.sleep(for: duree)
                }
            }
        )
    }

    /// Attend que la file ait fini.
    private func finir(_ captures: CapturesEnCache) async throws {
        await attendreQue("file terminée") { !captures.occupee }
    }

    // MARK: - File

    func testAucuneCaptureSansDemande() async throws {
        let captures = cache()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(captures.connue(1, qualite: .miniature))
        XCTAssertTrue(captureur.appels.isEmpty, "rien n'est capturé au repos")
    }

    func testUneCaptureALaFois_tailleReelleDAbord() async throws {
        captureur.delai = .milliseconds(20)
        let captures = cache()
        captures.demander([1, 2, 3].map { recues.demande($0) }, qualite: .miniature)
        captures.demander([recues.demande(4)], qualite: .reelle)
        try await finir(captures)
        XCTAssertEqual(captureur.maxEnCours, 1, "jamais deux captures en même temps")
        XCTAssertEqual(captureur.appels.map(\.fenetre), [4, 1, 2, 3], "la taille réelle passe devant")
        XCTAssertEqual(
            captureur.appels.map(\.boite),
            [nil] + Array(repeating: CapturesEnCache.boiteMiniature, count: 3)
        )
        XCTAssertEqual(Set(recues.fenetres), [1, 2, 3, 4])
    }

    func testNouvelleListe_remplaceLesDemandesInutiles() async throws {
        captureur.bloque = true
        let captures = cache()
        captures.demander([1, 2, 3].map { recues.demande($0) }, qualite: .miniature)
        await attendreQue("capture de 1 en cours") { captureur.enCours == 1 }
        // Balayage vers une autre app pendant la capture de 1.
        captures.demander([7, 8].map { recues.demande($0) }, qualite: .miniature)
        captureur.bloque = false
        try await finir(captures)
        XCTAssertEqual(captureur.appels.map(\.fenetre), [1, 7, 8], "2 et 3 sont jetées")
        XCTAssertEqual(captureur.maxEnCours, 1)
    }

    func testListeVide_jetteLesDemandes() async throws {
        captureur.delai = .milliseconds(20)
        let captures = cache()
        captures.demander([recues.demande(1)], qualite: .reelle)
        captures.demander([], qualite: .reelle)
        try await finir(captures)
        XCTAssertTrue(captureur.appels.isEmpty, "souris partie de la miniature avant la capture")
    }

    func testCaptureRecente_rendueSansNouvelleCapture() async throws {
        let captures = cache()
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        horloge.avancer(0.5)
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(captureur.appels.count, 1, "limite de fréquence")
        XCTAssertEqual(recues.fenetres, [1, 1], "la capture récente est rendue")
        horloge.avancer(0.6)
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(captureur.appels.count, 2, "plus d'une seconde : nouvelle capture")
    }

    func testEchec_pasDeNouvelEssaiAvantLIntervalle() async throws {
        let captures = cache()
        captures.demander([recues.demande(99)], qualite: .miniature)
        try await finir(captures)
        captures.demander([recues.demande(99)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(captureur.appels.count, 1)
        XCTAssertTrue(recues.captures.isEmpty)
        horloge.avancer(1.1)
        captures.demander([recues.demande(99)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(captureur.appels.count, 2)
    }

    func testEchec_rendLaDerniereConnueMarqueeAncienne() async throws {
        let captures = cache()
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        captureur.images[1] = nil
        horloge.avancer(2)
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(recues.captures.last?.capture.ancienne, true)
        XCTAssertEqual(recues.captures.last?.capture.date, recues.captures.first?.capture.date)
    }

    // MARK: - Fraîcheur

    func testBureauNonAffiche_marqueeAncienne_relueAuMomentDeLaCapture() async throws {
        captureur.bloque = true
        let captures = cache()
        // Boîte de référence : la fermeture `@MainActor` de la demande lit la valeur au moment de la capture.
        let affiche = BureauAfficheFactice()
        captures.demander([recues.demande(1)], qualite: .miniature)
        // 1 est en cours (bloquée) quand 2 est demandée.
        await attendreQue("capture de 1 en cours") { captureur.enCours == 1 }
        captures.demander([recues.demande(2) { affiche.valeur }], qualite: .reelle)
        // Le bureau n'est plus affiché quand vient le tour de 2.
        affiche.valeur = false
        captureur.bloque = false
        try await finir(captures)
        XCTAssertEqual(recues.captures.first { $0.fenetre == 2 }?.capture.ancienne, true)
        XCTAssertEqual(recues.captures.first { $0.fenetre == 1 }?.capture.ancienne, false)
    }

    func testImageAncienne_refaiteQuandLeBureauEstAffiche() async throws {
        let captures = cache()
        captures.demander([recues.demande(1) { false }], qualite: .miniature)
        try await finir(captures)
        horloge.avancer(0.2)
        captures.demander([recues.demande(1) { true }], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(captureur.appels.count, 2, "pas de partage entre fraîcheurs différentes")
        XCTAssertEqual(recues.captures.last?.capture.ancienne, false)
    }

    // MARK: - Génération

    func testTerminerPendantUneCapture_rienNEstRange() async throws {
        captureur.bloque = true
        let captures = cache()
        captures.demander([recues.demande(1)], qualite: .reelle)
        await attendreQue("capture en cours") { captureur.enCours == 1 }
        captures.terminer()
        captureur.bloque = false
        try await finir(captures)
        XCTAssertNil(captures.connue(1, qualite: .reelle), "image en taille réelle pas rangée après la fermeture")
        XCTAssertTrue(recues.captures.isEmpty)
        XCTAssertEqual(captureur.annulees, 1, "capture annulée")
    }

    func testFenetreDisparuePendantSaCapture_pasRangee() async throws {
        captureur.bloque = true
        let captures = cache()
        captures.demander([recues.demande(1), recues.demande(2)], qualite: .miniature)
        await attendreQue("capture de 1 en cours") { captureur.enCours == 1 }
        captures.garder([2])
        captureur.bloque = false
        try await finir(captures)
        XCTAssertNil(captures.connue(1, qualite: .miniature))
        XCTAssertNotNil(captures.connue(2, qualite: .miniature))
    }

    // MARK: - Autorisation

    func testModeReduit_aucuneCapture() {
        autorise = false
        let captures = cache()
        XCTAssertFalse(captures.verifierAutorisation())
    }

    func testRefusDeMacOS_couperJusquAuChangementDAutorisation() async throws {
        captureur.refus = true
        let captures = cache()
        var refus = 0
        captures.refusee = { refus += 1 }
        captures.demander([recues.demande(1), recues.demande(2)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(refus, 1)
        XCTAssertEqual(captureur.appels.count, 1, "plus rien après le refus")
        XCTAssertFalse(captures.verifierAutorisation(), "mode réduit tant que l'autorisation ne change pas")
        captures.demander([recues.demande(3)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(captureur.appels.count, 1)
        captureur.refus = false
        autorise = false
        XCTAssertFalse(captures.verifierAutorisation())
        autorise = true
        XCTAssertTrue(captures.verifierAutorisation(), "autorisation de nouveau accordée")
    }

    func testRefusPuisAccordSansChangementVisible_repriseApresDixMinutes() async throws {
        captureur.refus = true
        let captures = cache()
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        // L'utilisateur accorde de nouveau sans que l'autorisation lue change (toujours accordée).
        captureur.refus = false
        horloge.avancer(599)
        XCTAssertFalse(captures.verifierAutorisation())
        horloge.avancer(2)
        XCTAssertTrue(captures.verifierAutorisation(), "pas coupé jusqu'au redémarrage")
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        XCTAssertEqual(recues.fenetres, [1])
    }

    func testAutorisationRetiree_cacheVide() async throws {
        let captures = cache()
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        autorise = false
        XCTAssertFalse(captures.verifierAutorisation())
        XCTAssertEqual(captures.nombreEnCache, 0)
    }

    // MARK: - Mémoire

    func testMemoireBornee_lesPlusAnciennesOubliees() async throws {
        let captures = cache(maxMiniatures: 2)
        for fenetre: CGWindowID in [1, 2, 3] {
            captures.demander([recues.demande(fenetre)], qualite: .miniature)
            try await finir(captures)
            horloge.avancer(0.1)
        }
        XCTAssertNil(captures.connue(1, qualite: .miniature))
        XCTAssertNotNil(captures.connue(3, qualite: .miniature))
        XCTAssertEqual(CapturesEnCache.maxMiniaturesStandard, 16)
    }

    func testTailleReelle_deuxGardees_libereesALaFin() async throws {
        let captures = cache()
        for fenetre: CGWindowID in [1, 2, 3] {
            captures.demander([recues.demande(fenetre)], qualite: .reelle)
            try await finir(captures)
        }
        XCTAssertNil(captures.connue(1, qualite: .reelle))
        XCTAssertNotNil(captures.connue(2, qualite: .reelle))
        XCTAssertNotNil(captures.connue(3, qualite: .reelle))
        captures.terminer()
        XCTAssertNil(captures.connue(3, qualite: .reelle))
        await attendreQue("liste oubliée") { captureur.oublis > 0 }
        XCTAssertEqual(captureur.oublis, 1, "liste des fenêtres de macOS oubliée")
    }

    func testMiniatures_oublieesApresLaFermeture_saufReouverture() async throws {
        let attente = AttenteFactice()
        let captures = cache(dureeOubli: .milliseconds(60), attente: attente)
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        captures.terminer()
        await attente.avancer(.milliseconds(20))
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        await attente.avancer(.milliseconds(80))
        XCTAssertNotNil(captures.connue(1, qualite: .miniature), "rouvert entre-temps")
        captures.terminer()
        await attente.avancer(.milliseconds(50))
        XCTAssertNotNil(captures.connue(1, qualite: .miniature), "pas avant la durée d'oubli")
        await attente.avancer(.milliseconds(20))
        XCTAssertNil(captures.connue(1, qualite: .miniature))
    }

    func testListeVide_nAnnulePasLOubliDesMiniatures() async throws {
        let attente = AttenteFactice()
        let captures = cache(dureeOubli: .milliseconds(60), attente: attente)
        captures.demander([recues.demande(1)], qualite: .miniature)
        try await finir(captures)
        captures.terminer()
        // Souris passée sur une miniature après la fermeture : liste vide de taille réelle.
        captures.demander([], qualite: .reelle)
        await attente.avancer(.milliseconds(120))
        XCTAssertNil(captures.connue(1, qualite: .miniature), "l'oubli a eu lieu")
    }

    func testFenetresDisparues_oubliees() async throws {
        let captures = cache()
        captures.demander([recues.demande(1), recues.demande(2)], qualite: .miniature)
        try await finir(captures)
        captures.garder([1])
        XCTAssertNotNil(captures.connue(1, qualite: .miniature))
        XCTAssertNil(captures.connue(2, qualite: .miniature))
    }

    func testImageVide_detectee() throws {
        XCTAssertTrue(try CaptureurSCK.estVide(XCTUnwrap(CaptureurFactice.image(opaque: false))))
        XCTAssertFalse(try CaptureurSCK.estVide(XCTUnwrap(CaptureurFactice.image())))
        XCTAssertEqual(CaptureurSCK.pixelsMaxReelle, 15_000_000)
    }
}

/// Bureau affiché ou non, changé par le test pendant qu'une capture attend son tour.
@MainActor
private final class BureauAfficheFactice {
    var valeur = true
}
