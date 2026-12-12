import XCTest
@testable import TopDock

/// Souris tenue entre la barre et ses aperçus ouverts : Top Dock se referme comme à une sortie, pour laisser
/// la place à ce qui est dessous ; la navette entre la barre et les aperçus le garde ouvert.
@MainActor
final class SortiePassageTests: XCTestCase {
    private struct Banc {
        let mt: MontageApercus
        let attente: AttenteFactice
        let souris: SourisLoupeFactice?
    }

    /// Aperçus ouverts sous la pastille du bureau 2 (bureau de départ : 1), montré par le survol (sauf en « clic
    /// seulement »).
    private func monter(moniteur: Bool = true, clicSeulement: Bool = false) async throws -> Banc {
        let attente = AttenteFactice()
        let souris = moniteur ? SourisLoupeFactice() : nil
        let mt = MontageApercus(attente: attente, sourisPassage: souris)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let horloge = mt.horloge
        mt.barres.horloge = { horloge.maintenant }
        if clicSeulement {
            mt.regler { $0.survol = .clicSeulement }
        }
        try mt.survolerLogo()
        await attente.laisserTourner()
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), clicSeulement ? [] : [2], "le survol montre le bureau 2")
        if moniteur {
            XCTAssertNotNil(souris?.rappel, "la souris est écoutée, aperçus ouverts")
        }
        return Banc(mt: mt, attente: attente, souris: souris)
    }

    /// La souris va à `point` (coordonnées d'AppKit) ; le moniteur le signale, s'il y en a un.
    private func bouger(_ banc: Banc, vers point: CGPoint) {
        banc.mt.ecrans.souris = point
        banc.souris?.rappel?(point)
    }

    /// Le temps passe, par pas de 10 ms, pour l'horloge et pour les attentes.
    private func passer(_ banc: Banc, _ secondes: TimeInterval) async {
        for _ in 0 ..< Int((secondes * 100).rounded()) {
            banc.mt.horloge.avancer(0.01)
            await banc.attente.avancer(.milliseconds(10))
        }
    }

    /// Points du passage, au milieu de sa hauteur, que la barre ne couvre pas.
    private func pointsDuPassage(_ banc: Banc) throws -> [CGPoint] {
        let passage = try XCTUnwrap(banc.mt.apercus?.cadrePassage, "un passage sous la barre")
        let points = stride(from: passage.minX + 1, to: passage.maxX, by: 2)
            .map { CGPoint(x: $0, y: passage.midY) }
            .filter { banc.mt.barres.lieuPassage($0) == .passage }
        XCTAssertGreaterThan(points.count, 20)
        return points
    }

    private func surLePanneau(_ banc: Banc) throws -> CGPoint {
        let corps = try XCTUnwrap(banc.mt.apercus?.panel.corps)
        return CGPoint(x: corps.midX, y: corps.midY)
    }

    private func verifierRefermes(_ banc: Banc, fichier: StaticString = #filePath, ligne: UInt = #line) throws {
        XCTAssertEqual(banc.mt.apercus?.ouvert, false, "aperçus refermés", file: fichier, line: ligne)
        let vue = try XCTUnwrap(banc.mt.barres.barres["A"]?.panel.vue)
        XCTAssertNil(vue.pastilleTenue, "la pastille remonte", file: fichier, line: ligne)
        XCTAssertFalse(vue.loupeActive, file: fichier, line: ligne)
        XCTAssertNil(banc.souris?.rappel, "plus d'écoute sans aperçus", file: fichier, line: ligne)
    }

    func testArretDansLePassageAvantLesApercus_refermeEtRevientAuBureauDeDepart() async throws {
        let banc = try await monter()
        let point = try XCTUnwrap(pointsDuPassage(banc).first)
        bouger(banc, vers: point)
        await passer(banc, 0.1)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true, "pas encore")
        XCTAssertEqual(banc.mt.barres.ligneSortiePassage(), "Sortie par le passage : aucune")
        await passer(banc, 0.1)
        try verifierRefermes(banc)
        XCTAssertNil(banc.mt.barres.survol)
        XCTAssertEqual(banc.mt.bascule.demandes.map(\.0), [2, 1], "comme une sortie : retour au bureau de départ")
        let ligne = banc.mt.barres.ligneSortiePassage()
        XCTAssertTrue(ligne.hasPrefix("Sortie par le passage : 1, dernière il y a "), ligne)
        XCTAssertTrue(ligne.hasSuffix(" ms dans le passage (avant les aperçus)"), ligne)
    }

    /// Juste à côté de la pastille tenue, la souris est encore dans la fenêtre de la barre, gardée agrandie le temps
    /// que la pastille remonte : le retour au bureau de départ n'attend pas qu'elle en sorte (un appui irait sinon à
    /// une fenêtre du bureau survolé, puis l'écran changerait de bureau sous lui).
    func testArretDansLaFenetreDeLaBarre_retourAussitot() async throws {
        let banc = try await monter()
        let barre = try XCTUnwrap(banc.mt.barres.barres["A"])
        let point = try XCTUnwrap(pointsDuPassage(banc).first { BarresController.contient(barre.panel.frame, $0) })
        bouger(banc, vers: point)
        await passer(banc, 0.2)
        try verifierRefermes(banc)
        XCTAssertNil(banc.mt.barres.survol)
        XCTAssertEqual(banc.mt.bascule.demandes.map(\.0), [2, 1])
    }

    /// Survol qui montre aussi un bureau d'un autre écran : cet écran revient à son bureau de départ avec la
    /// fermeture, sans attendre que la souris quitte la fenêtre de la barre.
    func testVisiteDUnAutreEcran_finieAvecLaFermeture() async throws {
        let banc = try await monter()
        banc.mt.barres.visiteAutreEcran = .init(source: "A", ecran: "B", origine: 7, vu: 8)
        let barre = try XCTUnwrap(banc.mt.barres.barres["A"])
        let point = try XCTUnwrap(pointsDuPassage(banc).first { BarresController.contient(barre.panel.frame, $0) })
        bouger(banc, vers: point)
        await passer(banc, 0.2)
        try verifierRefermes(banc)
        XCTAssertNil(banc.mt.barres.visiteAutreEcran)
        XCTAssertTrue(banc.mt.bascule.demandes.contains { $0.0 == 7 && $0.1 == "B" }, "B reprend son bureau")
    }

    /// En « clic seulement », le survol n'a pas changé de bureau : la fermeture non plus.
    func testClicSeulement_aucunChangementDeBureau() async throws {
        let banc = try await monter(clicSeulement: true)
        try bouger(banc, vers: XCTUnwrap(pointsDuPassage(banc).first))
        await passer(banc, 0.2)
        try verifierRefermes(banc)
        XCTAssertNil(banc.mt.barres.survol)
        XCTAssertTrue(banc.mt.bascule.demandes.isEmpty)
    }

    func testTraverseeVersLesApercus_resteOuvert_puisNavette() async throws {
        let banc = try await monter()
        let points = try pointsDuPassage(banc)
        // Vers les aperçus, sans s'arrêter dans le passage : 10 pt toutes les 50 ms.
        for rang in stride(from: 0, through: 20, by: 5) {
            bouger(banc, vers: points[rang])
            await passer(banc, 0.05)
        }
        XCTAssertEqual(banc.mt.apercus?.ouvert, true, "en route")
        try bouger(banc, vers: surLePanneau(banc))
        await passer(banc, 1.5)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true, "sur les aperçus")
        // Retour vers la barre : la souris s'arrête un instant dans le passage, la navette continue.
        bouger(banc, vers: points[0])
        await passer(banc, 0.3)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true, "arrêtée, après les aperçus : rien avant 0,4 s")
        try bouger(banc, vers: surLePanneau(banc))
        await passer(banc, 0.1)
        bouger(banc, vers: points[0])
        await passer(banc, 0.3)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true, "le séjour repart de chaque arrivée")
        await passer(banc, 0.15)
        try verifierRefermes(banc)
    }

    /// La pastille tenue qui descend dans le passage reste une pastille : la souris peut y rester.
    func testSurLaPastilleTenue_resteOuvert() async throws {
        let banc = try await monter()
        let barre = try XCTUnwrap(banc.mt.barres.barres["A"])
        let vue = barre.panel.vue
        let couche = try XCTUnwrap(vue.contenu.layer)
        let tenue = try XCTUnwrap(vue.pastilleTenue)
        let calques = try XCTUnwrap(vue.pastilles[vue.ordre[tenue]])
        let forme = couche.convert(calques.cadreForme, from: calques.fond)
        let bas = CGPoint(x: forme.midX, y: forme.maxY - 3)
        XCTAssertGreaterThan(bas.y, vue.hauteurBarre, "sous la bande de la barre")
        let ecran = barre.panel.convertPoint(toScreen: vue.convert(bas, to: nil))
        let passage = try XCTUnwrap(banc.mt.apercus?.cadrePassage)
        XCTAssertTrue(passage.contains(ecran), "dans la hauteur du passage")
        XCTAssertEqual(banc.mt.barres.lieuPassage(ecran), .ailleurs)
        bouger(banc, vers: ecran)
        await passer(banc, 2)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true)
    }

    /// Juste sous la pastille tenue, entre elle et le panneau : le chemin de ses logos vers les miniatures, qu'une
    /// descente lente ne voit pas se refermer.
    func testSousLaPastilleTenue_descenteLente_resteOuvert() async throws {
        let banc = try await monter()
        let barre = try XCTUnwrap(banc.mt.barres.barres["A"])
        let vue = barre.panel.vue
        let couche = try XCTUnwrap(vue.contenu.layer)
        let calques = try XCTUnwrap(vue.pastilleTenue.flatMap { vue.pastilles[vue.ordre[$0]] })
        let forme = barre.panel.convertToScreen(vue.convert(
            couche.convert(calques.cadreForme, from: calques.fond),
            to: nil
        ))
        let corps = try XCTUnwrap(banc.mt.apercus?.panel.corps)
        XCTAssertGreaterThan(forme.minY, corps.maxY, "un écart entre la pastille tenue et le panneau")
        let pont = CGPoint(x: forme.midX, y: (forme.minY + corps.maxY) / 2)
        XCTAssertEqual(banc.mt.barres.lieuPassage(pont), .ailleurs)
        bouger(banc, vers: pont)
        await passer(banc, 2)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true)
    }

    /// Bouton enfoncé (une fenêtre saisie, un glisser) : rien ne se referme.
    func testBoutonEnfonce_resteOuvert() async throws {
        let banc = try await monter()
        banc.souris?.boutonsEnfonces = true
        try bouger(banc, vers: XCTUnwrap(pointsDuPassage(banc).first))
        await passer(banc, 1.5)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true)
    }

    /// Un menu ouvert depuis la barre est une interaction voulue, comme une visite des aperçus : refermé, la souris
    /// restée dans le passage, seul le séjour compte.
    func testMenuReferme_commeApresLesApercus() async throws {
        let banc = try await monter()
        banc.mt.barres.menuOuvert = true
        let point = try XCTUnwrap(pointsDuPassage(banc).first)
        bouger(banc, vers: point)
        await passer(banc, 0.5)
        banc.mt.barres.menuOuvert = false
        bouger(banc, vers: point)
        await passer(banc, 0.3)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true, "pas d'arrêt de 0,15 s après un menu")
        await passer(banc, 0.15)
        try verifierRefermes(banc)
    }

    /// Sans moniteur (ou le passage venu sous une souris immobile), le filet voit la souris.
    func testSansMoniteur_leFiletSuffit() async throws {
        let banc = try await monter(moniteur: false)
        try bouger(banc, vers: XCTUnwrap(pointsDuPassage(banc).first))
        await passer(banc, 0.6)
        try verifierRefermes(banc)
    }

    /// Menu contextuel ouvert par-dessus le passage : rien ne se referme.
    func testMenuOuvert_resteOuvert() async throws {
        let banc = try await monter()
        banc.mt.barres.menuOuvert = true
        try bouger(banc, vers: XCTUnwrap(pointsDuPassage(banc).first))
        await passer(banc, 1.5)
        XCTAssertEqual(banc.mt.apercus?.ouvert, true)
        XCTAssertEqual(banc.mt.bascule.demandes.map(\.0), [2])
    }
}
