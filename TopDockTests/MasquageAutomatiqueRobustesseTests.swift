import AppKit
import XCTest
@testable import TopDock

/// Masquage automatique : ce qui doit rester garanti. Apparaître ne change pas de bureau, la pause
/// au bord exige un arrêt, et la barre reste juste à travers les écrans, le plein écran, les messages et les
/// glissements de fenêtres.
@MainActor
final class MasquageAutomatiqueRobustesseTests: XCTestCase {
    private let banc = BancMasquage()

    private var attente: AttenteFactice {
        banc.attente
    }

    private func barre(_ mt: Montage, _ identifiant: String = "A") throws -> BarresController.Barre {
        try banc.barre(mt, identifiant)
    }

    /// B posé au-dessus de A.
    private func dessusDeA(_ mt: Montage) -> Ecran {
        Ecran(
            identifiant: "B",
            cadre: CGRect(x: mt.ecranA.cadre.minX, y: 1080, width: 1920, height: 1080),
            cadreHaut: CGRect(x: mt.ecranA.cadre.minX, y: -1080, width: 1920, height: 1080),
            hauteurBarreMenus: 24
        )
    }

    private func pleinEcranSurA(_ mt: Montage, _ plein: Bool) {
        mt.espaces.ecrans = [
            plein
                ? BureauxEcran(
                    identifiant: "A",
                    tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
                    actif: 9
                )
                : Fabrique.bureaux("A", [1, 2, 3], actif: 1),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        mt.barres.rafraichir(force: true)
    }

    // MARK: Apparaître ne change pas de bureau

    func testPremierSurvol_attend_etRedescendreNeChangeRien() async throws {
        let mt = banc.monter(self)
        try await banc.apparaitre(mt)
        XCTAssertTrue(mt.barres.masquage.premierSurvol.contains("A"))
        try mt.sourisSurLaBarre("A")
        // La souris redescend sur la pastille 3 pour quitter la barre : son bureau attend.
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [], "pas tout de suite")
        await attente.avancer(.milliseconds(150))
        banc.sourisAilleurs(mt)
        mt.barres.quitterPastille()
        await attente.avancer(TempsMasquage.cachee)
        XCTAssertEqual(mt.demandes, [], "un coup d'œil ne change pas de bureau")
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)

        // Revenue, puis arrêtée sur une pastille : son bureau vient, puis le survol suit aussitôt les autres.
        try await banc.apparaitre(mt)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(mt.demandes, [2])
        XCTAssertFalse(mt.barres.masquage.premierSurvol.contains("A"))
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [2, 3])
    }

    func testPauseAuBord_glisserLeLongDuBordNeFaitRienApparaitre() async throws {
        let mt = banc.monter(self)
        let milieu = try barre(mt).cadreRepos.midX
        let pas = TempsMasquage.avantApparition
        banc.sourisAuBord(mt, x: milieu - 30)
        await attente.avancer(pas)
        banc.sourisAuBord(mt, x: milieu - 10)
        await attente.avancer(pas)
        banc.sourisAuBord(mt, x: milieu + 10)
        await attente.avancer(pas)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "la pause reprend à chaque sortie de son rayon")
        banc.sourisAuBord(mt, x: milieu + 13)
        await attente.avancer(TempsMasquage.enApparition - pas)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition, "arrêtée dans le rayon : elle apparaît")
    }

    func testMissionControl_unRefusParVisiteDuBord() async throws {
        let mt = banc.monter(self)
        mt.fenetres.missionControl = true
        let milieu = try barre(mt).cadreRepos.midX
        banc.sourisAuBord(mt, x: milieu)
        await attente.avancer(.milliseconds(300))
        let lectures = mt.fenetres.lectures
        mt.fenetres.missionControl = false
        banc.sourisAuBord(mt, x: milieu + 20)
        await attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "rien n'est retenté au bord")
        XCTAssertEqual(mt.fenetres.lectures, lectures, "CGWindowList n'est pas relu")
        banc.sourisAilleurs(mt)
        banc.sourisAuBord(mt, x: milieu)
        await attente.avancer(.milliseconds(600))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "revenue au bord : elle apparaît")
    }

    func testMissionControlRefermeSourisAuBord_leRafraichissementRedonneUneChance() async throws {
        let mt = banc.monter(self)
        mt.fenetres.missionControl = true
        let milieu = try barre(mt).cadreRepos.midX
        banc.sourisAuBord(mt, x: milieu)
        await attente.avancer(.milliseconds(300))
        mt.fenetres.missionControl = false
        mt.barres.rafraichir(force: true)
        banc.sourisAuBord(mt, x: milieu + 2)
        await attente.avancer(.milliseconds(600))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
    }

    // MARK: Écrans et plein écran

    func testEcranPoseAuDessus_laBarreCacheePasseSurPlace() throws {
        let mt = banc.monter(self)
        XCTAssertEqual(try barre(mt).panel.frame.minY, mt.ecranA.cadre.maxY - 1)
        mt.ecrans.ecrans = [mt.ecranA, dessusDeA(mt)]
        mt.barres.rafraichir(force: true)
        let cachee = try barre(mt)
        XCTAssertEqual(cachee.panel.frame.maxY, mt.ecranA.cadre.maxY, "rien sur l'écran du dessus")
        XCTAssertEqual(cachee.panel.alphaValue, 0)
    }

    func testSousUnEcran_bandeDe6Points_fonduSurPlace() async throws {
        let mt = banc.monter(self, ecrans: [Fabrique.ecran("A", x: 50000)])
        mt.ecrans.ecrans = [mt.ecranA, dessusDeA(mt)]
        mt.barres.rafraichir(force: true)
        let cachee = try barre(mt)
        XCTAssertEqual(cachee.panel.frame.maxY, mt.ecranA.cadre.maxY, "sur place")
        banc.sourisAuBord(mt, x: cachee.cadreRepos.midX, y: 7)
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "7 pt sous le bord : rien")
        banc.sourisAuBord(mt, x: cachee.cadreRepos.midX, y: 5)
        await attente.avancer(.milliseconds(250))
        XCTAssertNotEqual(mt.barres.phaseMasquage("A"), .cachee)
    }

    func testDebrancheEnPleineApparition_puisRebranche_naitCachee() async throws {
        let mt = banc.monter(self)
        try banc.sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(TempsMasquage.enApparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        mt.ecrans.ecrans = [mt.ecranB]
        mt.barres.rafraichir(force: true)
        XCTAssertNil(mt.barres.barres["A"])
        XCTAssertNil(mt.barres.masquage.images["A"], "son animation s'arrête")
        await attente.avancer(.milliseconds(400))
        mt.ecrans.ecrans = [mt.ecranA, mt.ecranB]
        mt.barres.rafraichir(force: true)
        let rebranchee = try barre(mt)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
        XCTAssertEqual(rebranchee.panel.alphaValue, 0)
        XCTAssertTrue(rebranchee.panel.ignoresMouseEvents)
        await attente.avancer(.milliseconds(600))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "rien de l'ancienne barre ne la touche")
    }

    func testPanneauRecree_resteCache() throws {
        let mt = banc.monter(self)
        let ancien = try barre(mt).panel
        mt.barres.remplacerPanneau("A", espaces: mt.espaces.ecrans)
        let nouvelle = try barre(mt)
        XCTAssertFalse(nouvelle.panel === ancien)
        XCTAssertEqual(nouvelle.panel.alphaValue, 0)
        XCTAssertTrue(nouvelle.panel.ignoresMouseEvents)
        XCTAssertEqual(nouvelle.panel.frame.minY, mt.ecranA.cadre.maxY - 1)
    }

    func testPanneauRecreeEnPleineApparition_lAnimationContinueSurLeNouveau() async throws {
        let mt = banc.monter(self)
        let vues = VuesAnimees()
        let lanceur = mt.barres.imagesMasquage
        mt.barres.imagesMasquage = { vue, image in
            vues.liste.append(vue)
            return lanceur(vue, image)
        }
        try banc.sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(TempsMasquage.enApparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        mt.barres.remplacerPanneau("A", espaces: mt.espaces.ecrans)
        let nouvelle = try barre(mt)
        XCTAssertTrue(vues.liste.last === nouvelle.panel.vue, "l'horloge de l'ancienne vue s'arrête avec elle")
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        XCTAssertEqual(try barre(mt).panel.frame.maxY, mt.ecranA.cadre.maxY)
    }

    func testPleinEcran_quitte_revientCachee() async throws {
        let mt = banc.monter(self)
        try await banc.apparaitre(mt)
        pleinEcranSurA(mt, true)
        XCTAssertFalse(try barre(mt).visible)
        pleinEcranSurA(mt, false)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
        XCTAssertTrue(try barre(mt).panel.ignoresMouseEvents)
    }

    func testAllumePendantLePleinEcran_revientCachee() {
        let mt = Montage(
            interception: banc.interception,
            glissements: banc.glissements,
            attente: attente,
            sourisZones: banc.souris
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        banc.brancher(mt)
        pleinEcranSurA(mt, true)
        mt.barres.reglages.masquageAutomatique = true
        pleinEcranSurA(mt, false)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "plein écran quitté : elle revient cachée")
        XCTAssertEqual(mt.barres.phaseMasquage("B"), .affichee, "déjà là : elle glissera une fois la souris partie")
    }

    // MARK: Ce qui retient la barre

    func testCoupeEnPleineDisparition_revientEntiere() async throws {
        let mt = banc.monter(self)
        try await banc.apparaitre(mt)
        banc.sourisAilleurs(mt)
        await attente.avancer(TempsMasquage.enDisparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .disparition)
        mt.barres.reglages.masquageAutomatique = false
        await attente.avancer(.milliseconds(800))
        let revenue = try barre(mt)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        XCTAssertEqual(revenue.panel.alphaValue, 1)
        XCTAssertFalse(revenue.panel.ignoresMouseEvents)
        XCTAssertEqual(revenue.panel.frame.maxY, mt.ecranA.cadre.maxY)
        mt.barres.publierZones()
        XCTAssertFalse(banc.interception.zones.cadres.isEmpty)
        XCTAssertNil(mt.barres.observationVoiceOver, "coupé : VoiceOver n'est plus observé")
    }

    func testEnTrainDeSeCacher_aucuneZoneDeClic() async throws {
        let mt = banc.monter(self)
        try await banc.apparaitre(mt)
        mt.barres.publierZones()
        XCTAssertFalse(banc.interception.zones.cadres.isEmpty, "affichée : ses clics sont interceptés")
        banc.sourisAilleurs(mt)
        await attente.avancer(TempsMasquage.enDisparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .disparition)
        mt.barres.publierZones()
        XCTAssertTrue(banc.interception.zones.cadres.isEmpty, "en route vers le haut : les clics vont à macOS")
        XCTAssertTrue(try barre(mt).panel.ignoresMouseEvents)
    }

    func testSourisPartieEnRoute_seCacheUneFoisArrivee() async throws {
        let mt = banc.monter(self)
        try banc.sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(TempsMasquage.enApparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        banc.sourisAilleurs(mt)
        await attente.avancer(.milliseconds(1200))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
        XCTAssertFalse(try barre(mt).panel.vue.apparueSousLaSouris)
    }

    func testSortieDuSurvol_retourAuBureauDeDepartPuisCachee() async throws {
        let mt = banc.monter(self)
        try await banc.apparaitre(mt)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(mt.demandes, [2])
        banc.sourisAilleurs(mt)
        mt.barres.quitterPastille()
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.demandes, [2, 1], "retour au bureau de départ, comme sans masquage")
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
    }

    func testMessage_faitApparaitreLaBarreEtLaRetient() async throws {
        let mt = banc.monter(self)
        let cachee = try barre(mt)
        mt.barres.montrerBulle(Signalement(ecran: "A", texte: "Essai", reglages: false, breve: true))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        let bulle = mt.barres.outilsBureaux.bulle
        XCTAssertEqual(bulle.ecran, "A")
        XCTAssertLessThan(
            bulle.cadreVise.maxY,
            mt.ecranA.cadre.maxY - mt.ecranA.hauteurBarreMenus + 1,
            "sous la place de la barre, pas sous son point gardé"
        )
        XCTAssertEqual(cachee.panel.frame.minX, try barre(mt).panel.frame.minX)
        banc.sourisAilleurs(mt)
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "retenue par la bulle")
        bulle.retirer()
        await attente.avancer(.milliseconds(800))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
    }

    func testBullePasseeAUnAutreEcran_laPremiereBarreSeCache() async {
        let mt = banc.monter(self)
        mt.barres.montrerBulle(Signalement(ecran: "A", texte: "Un", reglages: false, breve: false))
        banc.sourisAilleurs(mt)
        await attente.avancer(.milliseconds(600))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        mt.barres.montrerBulle(Signalement(ecran: "B", texte: "Deux", reglages: false, breve: false))
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "sans attendre un mouvement ni le filet")
        XCTAssertEqual(mt.barres.phaseMasquage("B"), .affichee, "retenue par la bulle")
        mt.barres.outilsBureaux.bulle.retirer()
    }

    func testHorlogeQuiNeBatPas_leFiletFinitLAnimation() async throws {
        let mt = banc.monter(self)
        mt.barres.imagesMasquage = { _, _ in {} }
        try banc.sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(.milliseconds(250))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        await attente.avancer(.milliseconds(900))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        XCTAssertEqual(try barre(mt).panel.frame.maxY, mt.ecranA.cadre.maxY)
    }
}

// MARK: - Glissement de fenêtre et redispositions

extension MasquageAutomatiqueRobustesseTests {
    func testGlissementDeFenetre_deBoutEnBout() async throws {
        let mt = banc.monter(self)
        mt.barres.glissementFenetre.boutonEnfonce = { true }
        let cachee = try barre(mt)
        let bande = mt.barres.bandeRepos(cachee)
        XCTAssertTrue(banc.glissements.bandes.contains(bande))
        let zone = cachee.panel.vue.zonesPastilles[1]
        mt.barres.recevoir(glissement: .dedans(CGPoint(x: bande.minX + zone.midX, y: bande.minY + zone.midY)))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        XCTAssertEqual(mt.barres.glissementFenetre.decideur.surlignee?.index, 1, "la pastille 2, à sa place au repos")
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        mt.barres.recevoir(glissement: .dehors)
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "le glissement continue : elle reste")
        mt.barres.glissementFenetre.boutonEnfonce = { false }
        mt.barres.recevoir(glissement: .fin)
        banc.sourisAilleurs(mt)
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
    }

    func testRedisposition_dUneBarreCachee_sansAnimation() throws {
        let mt = banc.monter(self)
        mt.index.fenetresParBureau = [1: [Fenetre(id: 10, pid: 1, bundle: "a")]]
        mt.barres.rafraichir(force: true)
        let cachee = try barre(mt)
        XCTAssertNil(cachee.finAnimation, "aucune animation sur une fenêtre transparente")
        XCTAssertEqual(cachee.panel.alphaValue, 0)
        XCTAssertTrue(cachee.panel.ignoresMouseEvents)
        XCTAssertEqual(cachee.panel.frame.minY, mt.ecranA.cadre.maxY - 1)
    }
}

/// Vues dont l'animation du masquage a pris l'horloge, dans l'ordre.
@MainActor
private final class VuesAnimees {
    var liste: [NSView] = []
}
