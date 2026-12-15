import XCTest
@testable import TopDock

/// Fluidité des aperçus : le panneau ne monte et ne descend plus avec la loupe, garde son haut d'une
/// app à l'autre, finit à sa place après une descente interrompue, et l'aperçu taille réelle passe d'une
/// miniature à l'autre sans trou. Chaque test affiche sa mesure (`Fluidité …`).
@MainActor
final class FluiditeApercusTests: XCTestCase {
    private func monterApercus(attente: AttenteFactice? = nil) -> MontageApercus {
        let montage = MontageApercus(attente: attente)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testLoupeQuiSOuvreEtSeFerme_lePanneauNeRemontePas() throws {
        let mt = monterApercus()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        // La loupe s'ouvre : le panneau descend sous elle.
        mt.barres.agrandir(identifiant: "A", true)
        let bas = try XCTUnwrap(apercus.ouverts?.haut)
        var hauteurs: [CGFloat] = [bas]
        // La souris descend vers le panneau (loupe refermée), revient sur les logos, passe d'une pastille
        // à l'autre : la loupe se ferme et se rouvre.
        for _ in 0 ..< 5 {
            mt.barres.agrandir(identifiant: "A", false)
            try hauteurs.append(XCTUnwrap(apercus.ouverts?.haut))
            mt.barres.agrandir(identifiant: "A", true)
            try hauteurs.append(XCTUnwrap(apercus.ouverts?.haut))
        }
        let deplacements = zip(hauteurs, hauteurs.dropFirst()).count(where: { $0 != $1 })
        print(
            "Fluidité aperçus : \(deplacements) déplacements du panneau pour 5 fermetures et réouvertures de la loupe"
        )
        XCTAssertEqual(deplacements, 0, "le panneau reste sous la place de la loupe")
        XCTAssertEqual(try XCTUnwrap(apercus.cadrePanneau).maxY, bas, accuracy: 0.5, "cadre voulu du panneau")
    }

    func testAutreAppApresLaLoupe_lePanneauGardeSonHaut() async throws {
        let attente = AttenteFactice()
        let mt = monterApercus(attente: attente)
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        mt.barres.agrandir(identifiant: "A", true)
        let bas = try XCTUnwrap(apercus.ouverts?.haut)
        mt.barres.agrandir(identifiant: "A", false)
        // Logo d'une autre app, la loupe refermée : le panneau est remplacé au même haut.
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 12)
        await attente.avancer(Apercus.visee + .milliseconds(10))
        XCTAssertEqual(apercus.ouverts?.fenetre.id, 12)
        print("Fluidité aperçus : haut \(apercus.panel.corps.maxY) après l'autre app (sous la loupe : \(bas))")
        XCTAssertEqual(apercus.ouverts?.haut, bas)
        XCTAssertEqual(apercus.panel.corps.maxY, bas, accuracy: 0.5)
    }

    func testDescenteEnCours_puisAutreApp_lePanneauFinitALaPlaceDeLAutre() async throws {
        let attente = AttenteFactice()
        let mt = monterApercus(attente: attente)
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        // La loupe s'ouvre : le panneau descend en glissant (0,3 s)…
        mt.barres.agrandir(identifiant: "A", true)
        // … et une autre app le remplace pendant la descente.
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 12)
        await attente.avancer(Apercus.visee + .milliseconds(10))
        let voulu = try XCTUnwrap(apercus.cadrePanneau)
        XCTAssertEqual(apercus.panel.corps, voulu, "placé aussitôt")
        // Fil principal libre plus longtemps que la descente : rien ne le ramène vers l'ancien cadre.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(apercus.panel.corps, voulu)
        XCTAssertFalse(apercus.deplacementPanneau)
    }

    func testAutreEcran_lePanneauSuitSaBarre() throws {
        let mt = monterApercus()
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        mt.barres.agrandir(identifiant: "A", true)
        mt.quitterLogo()
        apercus.fermer()
        try mt.survolerLogo(80, pastille: 1, ecran: "B")
        let barreB = try XCTUnwrap(mt.barres.barres["B"])
        XCTAssertEqual(
            apercus.ouverts?.haut,
            barreB.cadre.minY - mt.barres.hauteurExtension(barreB) - Apercus.ecartBarre,
            "le haut de l'autre écran n'est pas gardé"
        )
    }

    func testDUneMiniatureALautre_lAperçuReelResteSansTrou() async throws {
        let attente = AttenteFactice()
        let mt = monterApercus(attente: attente)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        try await mt.finirCaptures()
        apercus.panel.vue.surligner(0)
        apercus.survolerMiniature(0)
        await attente.avancer(Apercus.pauseReelle + .milliseconds(10))
        try await mt.finirCaptures()
        await attente.laisserTourner()
        XCTAssertEqual(apercus.reel.fenetre, 10)

        var trous = 0
        // Entre deux miniatures (l'écart de 8 pt), puis sur la voisine.
        apercus.panel.vue.surligner(nil)
        apercus.survolerMiniature(nil)
        trous += apercus.reel.isVisible ? 0 : 1
        XCTAssertEqual(apercus.panel.vue.surbrillance(0), 1, "sa miniature reste en surbrillance")
        apercus.panel.vue.surligner(1)
        apercus.survolerMiniature(1)
        trous += apercus.reel.isVisible ? 0 : 1
        // Pas de nouvelle pause de 0,4 s : la voisine remplace l'aperçu après un court arrêt.
        await attente.avancer(Apercus.pauseVoisine + .milliseconds(10))
        try await mt.finirCaptures()
        await attente.laisserTourner()
        print("Fluidité aperçus : \(trous) disparitions de l'aperçu taille réelle d'une miniature à l'autre")
        XCTAssertEqual(trous, 0)
        XCTAssertEqual(apercus.reel.fenetre, 11, "la voisine, sans attendre une nouvelle pause")
        XCTAssertTrue(apercus.reel.isVisible)

        // Hors du panneau : l'aperçu s'en va.
        apercus.quitterPanneau()
        XCTAssertFalse(apercus.reel.isVisible)
    }

    func testBalayageRapide_pasDeCapturePleineTailleParMiniatureTraversee() async throws {
        let attente = AttenteFactice()
        let mt = monterApercus(attente: attente)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        try await mt.finirCaptures()
        apercus.panel.vue.surligner(0)
        apercus.survolerMiniature(0)
        await attente.avancer(Apercus.pauseReelle + .milliseconds(10))
        try await mt.finirCaptures()
        await attente.laisserTourner()
        XCTAssertEqual(apercus.reel.fenetre, 10)
        // La souris traverse la voisine sans s'y arrêter, puis revient.
        for _ in 0 ..< 3 {
            apercus.panel.vue.surligner(1)
            apercus.survolerMiniature(1)
            await attente.avancer(.milliseconds(50))
            apercus.panel.vue.surligner(0)
            apercus.survolerMiniature(0)
            await attente.avancer(.milliseconds(50))
        }
        await attente.avancer(Apercus.pauseVoisine + .milliseconds(10))
        try await mt.finirCaptures()
        let pleineTaille = mt.captureur.appels.filter { $0.fenetre == 11 && $0.boite == nil }.count
        print("Fluidité aperçus : \(pleineTaille) captures pleine taille de la voisine traversée 3 fois")
        XCTAssertEqual(pleineTaille, 0)
        XCTAssertEqual(apercus.reel.fenetre, 10)
    }

    func testEcartPlusGrandQueLaLoupe_lePanneauRemonte() throws {
        let mt = monterApercus()
        let apercus = try XCTUnwrap(mt.apercus)
        var bas = try mt.logo(haut: 1000)
        bas.ecartMax = 44
        apercus.ouvrir(bas)
        var proche = try mt.logo(rang: 1, haut: 1040)
        proche.ecartMax = 44
        apercus.ouvrir(proche)
        XCTAssertEqual(apercus.ouverts?.haut, 1000, "à moins d'une loupe : le haut est gardé")
        apercus.placer(haut: 1044, ecran: "A")
        XCTAssertEqual(apercus.ouverts?.haut, 1000, "loupe refermée : il ne remonte pas")
        apercus.placer(haut: 1060, ecran: "A")
        XCTAssertEqual(apercus.ouverts?.haut, 1060, "barre de menus déplacée : il remonte")
        var loin = try mt.logo(haut: 1120)
        loin.ecartMax = 44
        apercus.ouvrir(loin)
        XCTAssertEqual(apercus.ouverts?.haut, 1120, "plus loin qu'une loupe : il suit la barre")
        apercus.fermer()
        XCTAssertNil(apercus.cadrePanneau, "cadre voulu oublié à la fermeture")
    }

    func testPanneauOuvert_laLoupeNeGardePasLaPlaceDeLaBulle() throws {
        let mt = monterApercus()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        mt.barres.agrandir(identifiant: "A", true)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let avecBulle = Loupe.hauteurSousBarre(
            parametres: mt.barres.dependances.miseEnPage.parametres,
            agrandissement: mt.barres.reglages.agrandissementLoupe,
            hauteurBarre: barre.cadre.height,
            echelle: barre.panel.backingScaleFactor
        )
        let ecart = barre.cadre.minY - (apercus.ouverts?.haut ?? 0)
        print("Fluidité aperçus : écart barre-panneau \(ecart) pt sous la loupe (\(avecBulle) avec la bulle)")
        XCTAssertLessThan(ecart, avecBulle, "sans la place de la bulle, masquée")
        XCTAssertEqual(
            barre.panel.frame.minY,
            (apercus.ouverts?.haut ?? 0) + Apercus.ecartBarre,
            "la fenêtre de la barre s'arrête juste au-dessus du panneau"
        )
        apercus.fermer()
        let rouverte = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(rouverte.cadre.minY - rouverte.panel.frame.minY, avecBulle, "panneau fermé : la bulle revient")
    }

    func testEntreDeuxMiniatures_puisRetour_pasDeNouvelleCapture() async throws {
        let attente = AttenteFactice()
        let mt = monterApercus(attente: attente)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        try await mt.finirCaptures()
        apercus.panel.vue.surligner(0)
        apercus.survolerMiniature(0)
        await attente.avancer(Apercus.pauseReelle + .milliseconds(10))
        try await mt.finirCaptures()
        await attente.laisserTourner()
        let avant = mt.captureur.appels.count
        apercus.panel.vue.surligner(nil)
        apercus.survolerMiniature(nil)
        apercus.panel.vue.surligner(0)
        apercus.survolerMiniature(0)
        await attente.avancer(Apercus.pauseReelle + .milliseconds(10))
        try await mt.finirCaptures()
        XCTAssertTrue(apercus.reel.isVisible)
        XCTAssertEqual(apercus.reel.fenetre, 10)
        XCTAssertEqual(mt.captureur.appels.count, avant, "même miniature : rien n'est recapturé")
    }
}
