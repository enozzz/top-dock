import XCTest
@testable import TopDock

/// Ranger des bureaux sans ⌘ : une pastille sélectionnée, glissée sans touche par son fond, se range comme avec ⌘
/// (seule ou avec les autres pastilles sélectionnées de son écran). Une pastille non sélectionnée sans touche
/// emmène la barre (et vide une sélection une fois la barre posée ailleurs), un logo sans touche glisse sa fenêtre.
@MainActor
final class RangementSansCommandeTests: BancRangementBureaux {
    private func monterCinq(possible: Bool = true) -> Montage {
        let mt = monterRangement(possible: possible)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4, 5], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        return mt
    }

    /// ⌘ + clic sur les pastilles `index` de la barre A.
    private func choisir(_ mt: Montage, _ index: Int...) throws {
        for rang in index {
            let point = try pastille(mt, "A", rang)
            interception.modificateurs = .commande
            XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
            interception.modificateurs = []
            relacher(point)
        }
    }

    private func choisis(_ mt: Montage) -> Set<UInt64> {
        Set(mt.barres.selection.contenu.bureaux.map(\.id))
    }

    /// Pastille `index` glissée sans touche de `dx` (le seuil franchi d'abord) ; rend le point d'arrivée.
    private func glisserSansTouche(_ mt: Montage, index: Int, dx: CGFloat) throws -> CGPoint {
        let depart = try pastille(mt, "A", index)
        let arrivee = vers(depart, dx: dx)
        glisser([depart, vers(depart, dx: dx > 0 ? 12 : -12), arrivee])
        return arrivee
    }

    private func auDebut(_ mt: Montage, depuis index: Int) throws -> CGFloat {
        try pastille(mt, "A", 0).x - 200 - pastille(mt, "A", index).x
    }

    /// Deux pastilles sélectionnées, l'une glissée sans touche : le bloc se range au début, la sélection reste, la
    /// barre ne bouge pas.
    func testSelectionGlisseeSansTouche_rangeLeBloc() async throws {
        let mt = monterCinq()
        try choisir(mt, 1, 3)
        let point = try glisserSansTouche(mt, index: 3, dx: auDebut(mt, depuis: 3))
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [2, 4])
        XCTAssertNil(mt.barres.geste.deplacement, "la barre ne suit pas")
        relacher(point)
        await attendreQue("rangés") { numeros(mt) == [2, 4, 1, 3, 5] && !mt.barres.operationExclusive }
        XCTAssertEqual(gestion.rangements.map(\.bureau), [2, 4])
        XCTAssertEqual(choisis(mt), [2, 4])
    }

    /// Une seule pastille sélectionnée, glissée sans touche : elle se range seule et reste sélectionnée.
    func testUnePastilleSelectionnee_glisseeSansTouche_seRangeSeule() async throws {
        let mt = monterCinq()
        try choisir(mt, 2)
        let point = try glisserSansTouche(mt, index: 2, dx: auDebut(mt, depuis: 2))
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [3])
        relacher(point)
        await attendreQue("rangé") { numeros(mt) == [3, 1, 2, 4, 5] && !mt.barres.operationExclusive }
        XCTAssertEqual(choisis(mt), [3])
    }

    /// Glissée sans touche puis ramenée près de son départ : rien ne change, la sélection reste.
    func testRameneePresDeSonDepart_rienNeChange() throws {
        let mt = monterCinq()
        try choisir(mt, 1, 3)
        let depart = try pastille(mt, "A", 3)
        glisser([depart, vers(depart, dx: -12), vers(depart, dx: -60), vers(depart, dx: 3)])
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [2, 4])
        relacher(vers(depart, dx: 3))
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertEqual(choisis(mt), [2, 4])
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertTrue(mt.demandes.isEmpty, "pas un clic : aucun changement de bureau")
    }

    /// Une pastille sélectionnée cliquée, même tremblée (sous 10 pt) ou vite à 12 pt (sous 16 pt dans les 0,3
    /// premières secondes), reste un clic simple : la sélection est vidée et l'écran va sur son bureau.
    func testPastilleSelectionnee_cliquee_resteUnClic() throws {
        let mt = monterCinq()
        for (index, tremblement) in [(3, 0), (1, 7), (4, 12)] as [(Int, CGFloat)] {
            // Au-delà de 10 pt, seulement dans les 0,3 premières secondes (seuil de 16 pt).
            let rapide = tremblement >= DecideurGeste.seuilBarre
            try choisir(mt, index, 0)
            let depart = try pastille(mt, "A", index)
            XCTAssertTrue(interception.simuler(.appui(.gauche), en: depart))
            if !rapide {
                horloge.date = horloge.date.addingTimeInterval(0.5)
            }
            if tremblement > 0 {
                _ = interception.simuler(.glisse, en: vers(depart, dx: tremblement))
            }
            XCTAssertNil(mt.barres.geste.rangement, "\(tremblement) pt")
            relacher(vers(depart, dx: tremblement))
            XCTAssertTrue(choisis(mt).isEmpty, "\(tremblement) pt")
            XCTAssertEqual(mt.demandes.last, UInt64(index + 1), "\(tremblement) pt")
        }
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    /// ⇧ ou ⌥ tenus : une pastille sélectionnée glissée ne se range pas, la barre ne suit pas, et rien n'est
    /// refusé (⇧ étend la sélection, ⌥ garde son action).
    func testAvecMajusculeOuOption_rienNeSeRange() throws {
        let mt = monterCinq()
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        try choisir(mt, 1, 3)
        for (modificateurs, option) in [(ModificateursClic.majuscule, false), ([], true)] {
            interception.modificateurs = modificateurs
            interception.option = option
            let point = try glisserSansTouche(mt, index: 3, dx: -60)
            XCTAssertNil(mt.barres.geste.rangement)
            XCTAssertNil(mt.barres.geste.deplacement)
            echap.appuyer()
            relacher(point)
        }
        interception.modificateurs = []
        interception.option = false
        XCTAssertEqual(bips, 0)
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    /// Le logo d'une pastille sélectionnée, glissé sans touche, glisse sa fenêtre : la pastille ne se range pas.
    func testLogoDUnePastilleSelectionnee_glisseSaFenetre() throws {
        let mt = monterCinq()
        try choisir(mt, 0)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 6), vers(depart, dx: 30)])
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertEqual(mt.barres.geste.prise?.fenetre, f10)
        echap.appuyer()
        relacher(vers(depart, dx: 30))
    }

    /// Les réglages retenus (position de la barre posée), appliqués aussitôt.
    private func retenir(_ mt: Montage) {
        mt.barres.retenirReglages = { [weak barres = mt.barres] changement in
            guard let barres else { return }
            var reglages = barres.reglages
            changement(&reglages)
            barres.reglages = reglages
        }
    }

    private func cadre(_ mt: Montage) throws -> CGRect {
        try XCTUnwrap(mt.barres.barres["A"]?.cadre)
    }

    /// Pendant une sélection, une pastille non sélectionnée glissée sans touche ne se range pas : elle emmène la
    /// barre, et la sélection reste jusqu'à ce que la barre soit posée ailleurs (vidée alors, comme par un clic).
    func testPastilleNonSelectionnee_sansTouche_emmeneLaBarre() throws {
        let mt = monterCinq()
        retenir(mt)
        try choisir(mt, 1)
        let point = try glisserSansTouche(mt, index: 3, dx: -60)
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertNotNil(mt.barres.geste.deplacement)
        XCTAssertEqual(choisis(mt), [2], "la sélection reste pendant le geste")
        relacher(point)
        XCTAssertNil(mt.barres.geste.deplacement)
        XCTAssertTrue(choisis(mt).isEmpty, "barre posée ailleurs : la sélection est vidée")
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    /// La barre emmenée puis ramenée (Échap, ou relâchée à sa place) : rien n'a changé, la sélection reste.
    func testBarreRamenee_laSelectionReste() throws {
        let mt = monterCinq()
        retenir(mt)
        try choisir(mt, 1)
        let point = try glisserSansTouche(mt, index: 3, dx: -60)
        echap.appuyer()
        relacher(point)
        XCTAssertNil(mt.barres.geste.deplacement)
        XCTAssertEqual(choisis(mt), [2], "Échap : la sélection reste")

        let depart = try pastille(mt, "A", 3)
        glisser([depart, vers(depart, dx: -12), vers(depart, dx: -60), vers(depart, dx: -2)])
        XCTAssertNotNil(mt.barres.geste.deplacement)
        relacher(vers(depart, dx: -2))
        XCTAssertNil(mt.barres.geste.deplacement)
        XCTAssertEqual(choisis(mt), [2], "relâchée à sa place : la sélection reste")
    }

    /// Barre étendue par la sélection, emmenée par une pastille non sélectionnée : elle suit d'un bloc, sans saut ;
    /// posée, elle revient à son repos, décalé d'autant.
    func testBarreEtendueParLaSelection_poseeAilleurs_reposDecale() async throws {
        let mt = monterCinq()
        retenir(mt)
        // Bureau 3 aux logos serrés au repos : la barre étendue les montre en entier.
        mt.index.fenetresParBureau[3] = (100 ..< 112).map { Fenetre(id: CGWindowID($0), pid: 9, bundle: "app.e") }
        mt.barres.rafraichir(force: true)
        let repos = try cadre(mt)
        try choisir(mt, 1)
        XCTAssertTrue(mt.barres.selection.etendues.contains("A"), "la barre du clic s'étend")
        let etendue = try cadre(mt)
        XCTAssertGreaterThan(etendue.width, repos.width, "les logos serrés s'affichent en entier")
        let point = try glisserSansTouche(mt, index: 3, dx: -60)
        await attente.avancer(TirageEndroit.dureeImage)
        XCTAssertEqual(try cadre(mt).minX, etendue.minX - 60, "elle suit d'un bloc")
        XCTAssertEqual(try cadre(mt).width, etendue.width)
        relacher(point)
        XCTAssertTrue(choisis(mt).isEmpty)
        XCTAssertEqual(try cadre(mt).minX, repos.minX - 60, "au repos, décalée d'autant")
        XCTAssertEqual(try cadre(mt).width, repos.width)
    }

    /// Seuls des logos sont sélectionnés : une pastille glissée sans touche emmène la barre, posée ailleurs elle
    /// vide la sélection.
    func testLogosSelectionnes_unePastilleEmmeneLaBarre() throws {
        let mt = monterCinq()
        retenir(mt)
        let logo = try logo(mt, "A", f10, bureau: 1)
        interception.modificateurs = .commande
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: logo))
        interception.modificateurs = []
        relacher(logo)
        XCTAssertFalse(mt.barres.selection.contenu.estVide)
        let point = try glisserSansTouche(mt, index: 2, dx: 60)
        XCTAssertNotNil(mt.barres.geste.deplacement)
        XCTAssertFalse(mt.barres.selection.contenu.estVide, "la sélection reste pendant le geste")
        relacher(point)
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
    }

    /// Sans le pont, une pastille sélectionnée glissée sans touche ne se range pas : le son d'alerte et la bulle
    /// le disent, une seule fois, et la sélection reste.
    func testSansLePont_rienNeSeRange_etLeGesteLeDit() throws {
        let mt = monterCinq(possible: false)
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        try choisir(mt, 1, 3)
        let depart = try pastille(mt, "A", 3)
        glisser([depart, vers(depart, dx: -12), vers(depart, dx: -60), vers(depart, dx: -120)])
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertNil(mt.barres.geste.deplacement, "la barre ne suit pas")
        XCTAssertEqual(bips, 1)
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, OperationsBureaux.texteRangementIndisponible)
        relacher(vers(depart, dx: -120))
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertEqual(choisis(mt), [2, 4])
    }

    /// Le pont coupé pour la session (macOS a refusé ses demandes) : la bulle dit que macOS refuse.
    func testPontCoupe_leGesteDitQueMacOSRefuse() throws {
        let mt = monterCinq(possible: false)
        gestion.rangementCoupe = true
        try choisir(mt, 1, 3)
        let point = try glisserSansTouche(mt, index: 3, dx: -60)
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, OperationsBureaux.texteRangementRefuse)
        relacher(point)
        XCTAssertTrue(gestion.rangements.isEmpty)
    }
}
