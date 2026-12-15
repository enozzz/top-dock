import XCTest
@testable import TopDock

// MARK: - Mur dans le flux des événements

extension LanguettesPanneauTests {
    /// Au bout de la course, la languette disparue : le mur reste, plus faible, jusqu'au retour sur les aperçus.
    func testDerniereLanguetteDisparue_leMurFaiblitJusquAuRetourSurLesApercus() throws {
        let mur = DoublureMurSouris(tient: true)
        let (mt, apercus) = try monter(mur: mur)
        let vue = apercus.panel.vue
        let surLaLanguette = CGPoint(x: 5, y: 40)
        mt.ecrans.souris = CGPoint(x: apercus.panel.corps.minX + 5, y: apercus.panel.corps.midY)
        vue.entrer(point: surLaLanguette)
        while apercus.montrerSuivant(.gauche) {}
        vue.suivre(point: surLaLanguette)
        XCTAssertFalse(vue.languettes.gauche.montree)
        XCTAssertEqual(vue.languettes.retenue, .gauche)
        XCTAssertEqual(
            try XCTUnwrap(mur.poses.last.flatMap(\.self)).gauche,
            MurSouris.seuil(force: ReglagesApercus.standard.forceMur, fin: true),
            "toujours là, mais faible"
        )

        mt.ecrans.souris = CGPoint(x: apercus.panel.corps.minX + 200, y: apercus.panel.corps.midY)
        vue.suivre(point: CGPoint(x: 200, y: 40))
        XCTAssertNil(vue.languettes.retenue)
        let derniere = try XCTUnwrap(mur.poses.last)
        XCTAssertNil(derniere?.gauche, "revenue sur les aperçus : plus de mur à gauche")
    }

    /// Le mur posé dans le flux des événements arrête la souris avant l'autre écran : rien n'est ramené après coup.
    func testMurTenu_laSourisNestPasRameneeApresCoup() throws {
        let mur = DoublureMurSouris(tient: true)
        let (mt, apercus) = try monter(mur: mur)
        let corps = apercus.panel.corps
        let pose = try XCTUnwrap(mur.poses.compactMap(\.self).last, "mur posé dès l'ouverture, languette affichée")
        XCTAssertEqual(pose.gauche, MurSouris.seuil(force: ReglagesApercus.standard.forceMur), "force par défaut")
        XCTAssertNil(pose.droite)
        // L'écran A du montage : 1080 pt de haut, son haut à 0.
        let attendu = CGRect(x: corps.minX, y: 1080 - corps.maxY, width: corps.width, height: corps.height)
        XCTAssertEqual(pose.corps, attendu, "le panneau, en coordonnées du haut")

        let vue = apercus.panel.vue
        vue.entrer(point: CGPoint(x: 100, y: 40))
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        apercus.buterSouris()
        XCTAssertEqual(remises, [], "le tap la tient : pas de second retour")

        apercus.fermer()
        let derniere = try XCTUnwrap(mur.poses.last)
        XCTAssertNil(derniere, "panneau fermé, mur retiré")
    }

    func testMurRefuse_laSourisEstRameneeApresCoup() throws {
        let mur = DoublureMurSouris(tient: false)
        let (mt, apercus) = try monter(mur: mur)
        let corps = apercus.panel.corps
        apercus.panel.vue.entrer(point: CGPoint(x: 100, y: 40))
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        apercus.buterSouris()
        XCTAssertEqual(remises.map(\.x), [corps.minX + 1])
    }

    /// Aucun mur : la languette ne retient plus la souris, qui passe sur l'autre écran et ferme les aperçus.
    func testAucunMur_laSourisPasse_etLesApercusSeFerment() throws {
        let mur = DoublureMurSouris(tient: true)
        let (mt, apercus) = try monter(mur: mur) {
            $0.apercusCourant.forceMur = 0
            $0.apercusAutres.forceMur = 0
        }
        let vue = apercus.panel.vue
        let corps = apercus.panel.corps
        XCTAssertTrue(vue.languettes.gauche.montree, "la languette est là")
        XCTAssertFalse(apercus.buteeActive, "rien n'écoute la souris")
        XCTAssertEqual(vue.languettes.cotesRetenus(corps: corps), [])
        XCTAssertNil(mur.poses.compactMap(\.self).first, "aucun mur")
        apercus.delais.grace = .milliseconds(1)
        vue.entrer(point: CGPoint(x: 100, y: 40))
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        apercus.buterSouris()
        XCTAssertEqual(remises, [])
        vue.sortir()
        XCTAssertFalse(vue.sourisDedans, "elle a quitté les aperçus")
        let fermes = expectation(description: "aperçus fermés")
        attendre(fermes) { apercus.ouverts == nil }
        wait(for: [fermes], timeout: 5)
    }

    /// Force changée panneau ouvert : sans mur, il est retiré aussitôt ; remis, il revient, à sa nouvelle force.
    func testReglageChangePanneauOuvert_leMurSuit() throws {
        let mur = DoublureMurSouris(tient: true)
        let (_, apercus) = try monter(mur: mur)
        XCTAssertNotNil(mur.poses.last.flatMap(\.self), "posé à l'ouverture")
        apercus.forceMur = 0
        XCTAssertNil(try XCTUnwrap(mur.poses.last), "retiré")
        XCTAssertFalse(apercus.panel.vue.languettes.retient)
        XCTAssertFalse(apercus.buteeActive)
        apercus.forceMur = 1
        XCTAssertEqual(try XCTUnwrap(mur.poses.last.flatMap(\.self)).gauche, .infinity, "reposé à gauche, complet")
        XCTAssertTrue(apercus.buteeActive)
        apercus.forceMur = 0.3
        XCTAssertEqual(try XCTUnwrap(mur.poses.last.flatMap(\.self)).gauche, MurSouris.seuil(force: 0.3))
    }

    /// Passée en force (le mur tenu l'a laissée passer) : elle a quitté les aperçus, qui se ferment ; rien n'est
    /// ramené. Tap perdu, la même position compte encore comme sur les aperçus : elle va être ramenée.
    func testPasseeEnForce_lesApercusSeFerment() throws {
        let mur = DoublureMurSouris(tient: true)
        let (mt, apercus) = try monter(mur: mur)
        let vue = apercus.panel.vue
        let corps = apercus.panel.corps
        vue.entrer(point: CGPoint(x: 100, y: 40))
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        mur.perdu = true
        vue.sortir()
        XCTAssertTrue(vue.sourisDedans, "tap perdu : encore sur les aperçus")
        mur.perdu = false
        apercus.buterSouris()
        XCTAssertEqual(remises, [])
        apercus.delais.grace = .milliseconds(1)
        vue.sortir()
        XCTAssertFalse(vue.sourisDedans, "passée en force : elle a quitté les aperçus")
        let fermes = expectation(description: "aperçus fermés")
        attendre(fermes) { apercus.ouverts == nil }
        wait(for: [fermes], timeout: 5)
    }

    /// Tap perdu (port invalidé par macOS) : la souris vue au-delà est ramenée d'ici, et le mur redemandé.
    func testMurPerdu_laSourisEstRamenee_etLeMurRedemande() throws {
        let mur = DoublureMurSouris(tient: true)
        let (mt, apercus) = try monter(mur: mur)
        var lignes: [String] = []
        apercus.journal = { lignes.append($0) }
        let corps = apercus.panel.corps
        apercus.panel.vue.entrer(point: CGPoint(x: 100, y: 40))
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        apercus.buterSouris()
        XCTAssertEqual(remises, [], "tenu : vue entre son passage et son retour, rien à faire")
        let poses = mur.poses.count
        mur.perdu = true
        apercus.buterSouris()
        XCTAssertEqual(remises.map(\.x), [corps.minX + 1])
        XCTAssertNotNil(mur.poses.last.flatMap(\.self), "redemandé")
        XCTAssertGreaterThan(mur.poses.count, poses)
        XCTAssertTrue(mur.tient)
        XCTAssertTrue(lignes.contains("aperçus : mur perdu, tap redemandé"))
        // Reposé d'où elle revient : posé d'au-delà, il laisserait passer la poussée en cours.
        XCTAssertEqual(mur.depart?.x, corps.minX + 1)
    }

    /// Entre un mouvement retenu et le retour de son curseur, la souris peut être lue au-delà du bord : elle est
    /// encore sur les aperçus, que rien ne ferme. Passée en force, elle n'y est plus.
    func testPousseeContreLeMur_lueAuDela_toujoursSurLesApercus() throws {
        let mur = DoublureMurSouris(tient: true)
        let (_, apercus) = try monter(mur: mur)
        let corps = apercus.panel.corps
        apercus.panel.vue.entrer(point: CGPoint(x: 100, y: 40))
        let auDela = CGPoint(x: corps.minX - 12, y: corps.midY)
        XCTAssertFalse(apercus.contient(auDela))
        mur.pousse = true
        XCTAssertTrue(apercus.contient(auDela))
        XCTAssertTrue(apercus.rameneeApresCoup, "une sortie signalée à cet instant ne compte pas")
        XCTAssertFalse(apercus.contient(CGPoint(x: corps.minX - 12, y: corps.minY - 40)), "sous le panneau")
    }

    func testReglage_seRelit() throws {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.forceMur = 0.25
        let lus = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertEqual(lus, reglages)
        XCTAssertEqual(lus.apercusCourant.forceMur, 0.25)
        XCTAssertEqual(lus.apercusAutres.forceMur, ReglagesApercus.standard.forceMur)
    }
}
