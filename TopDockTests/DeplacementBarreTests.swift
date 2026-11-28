import XCTest
@testable import TopDock

/// Toute la barre déplacée en la saisissant par une pastille, comme une fenêtre par sa barre de titre :
/// elle suit la souris d'un bloc, reste dans sa place, et sa position est retenue. Les
/// logos, les bords, les traits et le clic d'une pastille gardent leur rôle.
@MainActor
class BancDeplacement: BancGeste {
    var recues: [Reglages] = []

    /// Les réglages retenus, appliqués aussitôt.
    func retenir(_ mt: Montage) {
        mt.barres.retenirReglages = { [weak barres = mt.barres, unowned self] changement in
            guard let barres else { return }
            var reglages = barres.reglages
            changement(&reglages)
            recues.append(reglages)
            barres.reglages = reglages
        }
    }

    func cadre(_ mt: Montage, _ ecran: String = "A") throws -> CGRect {
        try XCTUnwrap(mt.barres.barres[ecran]?.cadre)
    }

    /// Une image de la barre qui suit la souris.
    func image() async {
        await attente.avancer(TirageEndroit.dureeImage)
    }
}

/// Le geste lui-même : la barre suit, reste, revient ; logos, clics et survol gardent leur rôle.
@MainActor
final class DeplacementBarreTests: BancDeplacement {
    func testPastilleEmmeneeDeCote_laBarreSuitEtResteOuOnLaLache() async throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 12), vers(depart, dx: 60, dy: 30)])
        XCTAssertTrue(mt.barres.gesteEnCours, "disposition figée, ni survol ni retour")
        await image()
        XCTAssertEqual(try cadre(mt).minX, avant.minX + 60, "elle suit la souris de côté seulement")
        XCTAssertEqual(try cadre(mt).width, avant.width)
        XCTAssertNil(mt.barres.geste.fantome, "rien ne se glisse dans la pastille")
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains { $0.hasPrefix("Déplacement (barre) A : décalage 60 pt") })

        try mt.sourisSurLaBarre("A")
        relacher(vers(depart, dx: 60, dy: 30))
        XCTAssertTrue(mt.demandes.isEmpty, "ni clic ni prévisualisation")
        XCTAssertEqual(try cadre(mt).minX, avant.minX + 60, "relâchée, elle reste où on l'a lâchée")
        // Deux écrans : la position ne vaut que pour celui-ci, et part du milieu de la barre (position automatique).
        let position = try XCTUnwrap(recues.last?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(position.cible, .manuelle)
        XCTAssertEqual(position.reference, .tout)
        XCTAssertEqual(position.alignement, .centre)
        XCTAssertEqual(position.valeur, avant.midX + 60 - mt.ecranA.cadre.minX)
        XCTAssertEqual(recues.last?.zones.position, PositionBarre(), "les autres écrans n'en voient rien")
        XCTAssertNil(recues.last?.surchargesEcrans["B"])
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, "Position retenue pour cet écran")
        XCTAssertTrue(mt.barres.ignorerJusquaSortie, "la souris sur la barre n'y prévisualise rien avant d'en sortir")
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertNil(mt.barres.geste.deplacement)
        XCTAssertFalse(echap.active, "plus rien à surveiller")

        // Redisposée d'après sa position, elle ne saute pas.
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(try cadre(mt).minX, avant.minX + 60)
    }

    func testUnSeulEcran_pourTous() throws {
        let mt = monter()
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir(force: true)
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 0)
        glisser([depart, vers(depart, dx: -40)])
        relacher(vers(depart, dx: -40))
        XCTAssertEqual(recues.last?.zones.position.cible, .manuelle)
        XCTAssertNil(recues.last?.surchargesEcrans["A"])
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, "Position retenue")
        XCTAssertEqual(try cadre(mt).minX, avant.minX - 40)
    }

    func testJamaisHorsDeSaPlace() throws {
        let mt = monter()
        retenir(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 5000)])
        relacher(vers(depart, dx: 5000))
        let place = try XCTUnwrap(mt.barres.etatZones.places["A"])
        let marge = mt.barres.parametresMiseEnPage(de: "A").margeReduite
        XCTAssertEqual(
            try cadre(mt).maxX - mt.ecranA.cadre.minX,
            place.bordDroit(marge: marge),
            "jusqu'à la marge réduite"
        )
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(try cadre(mt).maxX - mt.ecranA.cadre.minX, place.bordDroit(marge: marge), "et elle y reste")
    }

    /// Une position choisie garde son point et sa façon de compter : ici le milieu des bureaux, depuis la droite.
    func testPositionChoisie_gardeSonPointEtSonOrigine() throws {
        let mt = monter()
        mt.barres.reglages.zones.position = PositionBarre(
            cible: .centreEcran,
            reference: .bureaux,
            alignement: .centre,
            depuis: .droite
        )
        mt.barres.rafraichir(force: true)
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 2)
        glisser([depart, vers(depart, dx: 33)])
        relacher(vers(depart, dx: 33))
        let position = try XCTUnwrap(recues.last?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(position.cible, .manuelle)
        XCTAssertEqual(position.reference, .bureaux)
        XCTAssertEqual(position.depuis, .droite)
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(try cadre(mt).minX, avant.minX + 33, "au point près")
    }

    func testClicTremble_ouVif_resteUnClic() throws {
        let mt = monter()
        retenir(mt)
        let point = try pastille(mt, "A", 1)
        glisser([point, vers(point, dx: 9)])
        relacher(vers(point, dx: 9))
        XCTAssertEqual(mt.demandes, [2], "moins de 10 pt : un clic")
        // Moins de 0,3 s après l'appui : 15 pt restent un clic.
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.glisse, en: vers(point, dx: 15))
        relacher(vers(point, dx: 15))
        XCTAssertEqual(mt.demandes, [2, 2])
        XCTAssertTrue(recues.isEmpty, "rien de retenu")
    }

    func testEchap_laBarreRevient_rienDeRetenu() async throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 80)])
        await image()
        XCTAssertEqual(try cadre(mt).minX, avant.minX + 80)
        echap.appuyer()
        XCTAssertEqual(try cadre(mt).minX, avant.minX, "Échap la ramène")
        XCTAssertEqual(annonces, ["Glisser annulé"])
        relacher(vers(depart, dx: 80))
        XCTAssertTrue(recues.isEmpty)
        XCTAssertTrue(mt.demandes.isEmpty, "ni clic après Échap")
    }

    func testRevenueAuDepart_rienDeRetenu() throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 50), depart])
        relacher(depart)
        XCTAssertTrue(recues.isEmpty)
        XCTAssertFalse(mt.barres.outilsBureaux.bulle.visible)
        XCTAssertEqual(try cadre(mt).minX, avant.minX)
        XCTAssertTrue(mt.demandes.isEmpty, "ce n'est plus un clic")
    }

    func testBarresMasquees_pendantLeDeplacement_rienDeRetenu() throws {
        let mt = monter()
        retenir(mt)
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 50)])
        mt.barres.masquer()
        XCTAssertNil(mt.barres.geste.deplacement)
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertTrue(recues.isEmpty)
    }

    func testAvecCommande_laBarreNeBougePas() async throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let point = try pastille(mt, "A", 1)
        interception.modificateurs = .commande
        _ = interception.simuler(.appui(.gauche), en: point)
        horloge.date = horloge.date.addingTimeInterval(0.5)
        _ = interception.simuler(.glisse, en: vers(point, dx: 60))
        await image()
        XCTAssertEqual(try cadre(mt).minX, avant.minX)
        XCTAssertFalse(mt.barres.geste.decideur.deplaceBarre)
        relacher(vers(point, dx: 60))
        XCTAssertTrue(recues.isEmpty)
    }

    /// Un logo se glisse toujours dans sa pastille : il n'emmène pas la barre.
    func testUnLogo_seGlisseSansEmmenerLaBarre() async throws {
        let mt = monter()
        retenir(mt)
        let avant = try cadre(mt)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 60)])
        await image()
        XCTAssertNotNil(mt.barres.geste.fantome)
        XCTAssertEqual(try cadre(mt).minX, avant.minX)
        relacher(vers(depart, dx: 60))
        XCTAssertNil(recues.last?.surchargesEcrans["A"]?.position)
    }

    /// Pendant un survol, la barre affichée se déplace d'un bloc et le survol continue sur le bureau qu'il montre ;
    /// la souris restée sur la barre n'y prévisualise rien avant d'en sortir, puis le survol finit comme d'habitude.
    func testPendantUnSurvol_leSurvolContinue() async throws {
        let mt = monter()
        retenir(mt)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(mt.demandes, [3], "le survol montre le bureau 3")
        let avant = try cadre(mt)
        let depart = try pastille(mt, "A", 2)
        glisser([depart, vers(depart, dx: -70)])
        await image()
        XCTAssertEqual(try cadre(mt).minX, avant.minX - 70)
        try mt.sourisSurLaBarre("A")
        relacher(vers(depart, dx: -70))
        XCTAssertEqual(mt.demandes, [3], "toujours sur le bureau du survol")
        XCTAssertNotNil(mt.barres.survol)
        XCTAssertTrue(mt.barres.ignorerJusquaSortie)
        XCTAssertNotNil(recues.last?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(try cadre(mt).minX, avant.minX - 70, "le survol continue là où on l'a lâchée")

        // Reprise dans le même survol : elle part de là où on l'a lâchée.
        let reprise = try pastille(mt, "A", 2)
        glisser([reprise, vers(reprise, dx: -30)])
        await image()
        try mt.sourisSurLaBarre("A")
        relacher(vers(reprise, dx: -30))
        XCTAssertEqual(try cadre(mt).minX, avant.minX - 100)

        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertEqual(mt.demandes, [3, 1], "sortie : retour au bureau de départ")
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try cadre(mt).minX, avant.minX - 100, "au repos, là où on l'a lâchée")
    }
}
