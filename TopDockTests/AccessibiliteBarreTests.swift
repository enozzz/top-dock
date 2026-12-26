import XCTest
@testable import TopDock

/// Barres reliées à des doublures, avec trois fenêtres sur le bureau 2 de l'écran A : deux de
/// l'app 1, une de l'app 2 (la plus récente d'abord).
@MainActor
func montageAccessible(
    _ test: XCTestCase,
    attente: AttenteFactice? = nil,
    gestion: GestionBureauxFactice? = nil
) -> Montage {
    let montage = Montage(attente: attente, gestionBureaux: gestion)
    gestion?.espaces = montage.espaces
    montage.index.fenetresParBureau[2] = [
        Fenetre(id: 10, pid: 1, bundle: "un"),
        Fenetre(id: 11, pid: 1, bundle: "un"),
        Fenetre(id: 12, pid: 2, bundle: "deux"),
    ]
    montage.barres.rafraichir(force: true)
    test.addTeardownBlock { @MainActor in montage.barres.masquer() }
    return montage
}

@MainActor
extension BarreVue {
    var enfantsAccessibles: [NSAccessibilityElement] {
        (accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
    }

    func pastilleAccessible(_ bureau: UInt64) throws -> ElementPastille {
        try XCTUnwrap(enfantsAccessibles.compactMap { $0 as? ElementPastille }.first { $0.bureau == bureau })
    }

    func logoAccessible(_ fenetre: CGWindowID) throws -> ElementLogo {
        try XCTUnwrap(enfantsAccessibles.compactMap { $0 as? ElementLogo }.first { $0.fenetre == fenetre })
    }
}

/// VoiceOver sur les barres : libellés, sélection, cadres et actions (mêmes chemins que le clic et
/// le clic droit).
@MainActor
final class AccessibiliteBarreTests: XCTestCase {
    private func vue(_ mt: Montage, _ ecran: String = "A") throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres[ecran]?.panel.vue)
    }

    // MARK: - Libellés

    func testLaBarreEstUnGroupeNommeParSonEcran() throws {
        let vue = try vue(montageAccessible(self))
        XCTAssertTrue(vue.isAccessibilityElement())
        XCTAssertEqual(vue.accessibilityRole(), .group)
        vue.accessibilite.nomEcran = "DELL U2720Q"
        XCTAssertEqual(vue.accessibilityLabel(), "Top Dock, écran DELL U2720Q")
        XCTAssertEqual(TextesAccessibilite.barre(ecran: nil), "Top Dock")
    }

    func testEnfants_chaquePastilleSuivieDeSesLogos_leContenuDansLeLibelle() throws {
        let vue = try vue(montageAccessible(self))
        XCTAssertEqual(vue.enfantsAccessibles.map { $0.accessibilityLabel() ?? "" }, [
            "Bureau 1, affiché, aucune fenêtre",
            "Bureau 2, 3 fenêtres : App 1, App 2",
            "App 1, fenêtre 1 sur 2",
            "App 1, fenêtre 2 sur 2",
            "App 2",
            "Bureau 3, aucune fenêtre",
        ])
        XCTAssertTrue(vue.enfantsAccessibles.allSatisfy { $0.accessibilityRole() == .button })
        XCTAssertEqual(vue.enfantsAccessibles.map { $0.accessibilityIndex() }, Array(0 ..< 6))
        XCTAssertTrue(vue.enfantsAccessibles.allSatisfy { $0.accessibilityParent() as? BarreVue === vue })
        XCTAssertEqual(try vue.logoAccessible(10).accessibilityHelp(), "2 fenêtres", "celles de l'app sur ce bureau")
        XCTAssertEqual(try vue.logoAccessible(12).accessibilityHelp(), "1 fenêtre")
    }

    /// « Icônes seules » : une pastille pour tous les bureaux, elle n'est pas le « Bureau 0 ».
    func testIconesSeules_pasDeNumeroDeBureau() throws {
        let mt = montageAccessible(self)
        mt.barres.reglages.contenu = .iconesSeules
        mt.barres.rafraichir(force: true)
        let libelles = try vue(mt).enfantsAccessibles.map { $0.accessibilityLabel() ?? "" }
        XCTAssertFalse(libelles.contains { $0.contains("Bureau 0") }, "\(libelles)")
        XCTAssertTrue(libelles.first?.hasSuffix("3 fenêtres : App 1, App 2") == true, "\(libelles)")
    }

    /// Bureaux de tous les écrans : deux « Bureau 1 » ne se distingueraient pas.
    func testBureauDUnAutreEcran_ditSonEcran() throws {
        let mt = montageAccessible(self)
        mt.barres.reglages.porteeBureaux = .unifie
        mt.barres.rafraichir(force: true)
        let ailleurs = try XCTUnwrap(vue(mt).pastilleAccessible(7).accessibilityLabel())
        XCTAssertTrue(ailleurs.hasPrefix("Écran 2 · Bureau 1, "), ailleurs)
        XCTAssertTrue(try vue(mt).pastilleAccessible(2).accessibilityLabel()?.hasPrefix("Bureau 2, ") == true)
    }

    /// Une icône par app : le nombre reste celui des fenêtres.
    func testIconesReunies_toutesLesFenetresComptees() throws {
        let mt = montageAccessible(self)
        mt.barres.reglages.regrouperParApp = true
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(
            try vue(mt).pastilleAccessible(2).accessibilityLabel(),
            "Bureau 2, 3 fenêtres : App 1, App 2"
        )
    }

    /// « Affiché » est dans le libellé ; la sélection (`isAccessibilitySelected`) est celle du ⌘ + clic.
    func testBureauAffiche_ditDansLeLibelle_sansEtreSelectionne() throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        XCTAssertFalse(try vue.pastilleAccessible(1).isAccessibilitySelected())
        mt.espaces.afficher(2, ecran: "A")
        mt.barres.rafraichir(force: true)
        XCTAssertFalse(try vue.pastilleAccessible(2).isAccessibilitySelected())
        XCTAssertFalse(try vue.pastilleAccessible(1).isAccessibilitySelected())
        XCTAssertEqual(
            try vue.pastilleAccessible(2).accessibilityLabel(),
            "Bureau 2, affiché, 3 fenêtres : App 1, App 2"
        )
        XCTAssertEqual(try vue.pastilleAccessible(1).accessibilityLabel(), "Bureau 1, aucune fenêtre")
        XCTAssertNil(try vue.pastilleAccessible(2).accessibilityValue(), "pas de valeur qui répète le libellé")
    }

    func testLogos_titreConnuSinonRangParmiLesFenetresDeLApp() async throws {
        let vue = try vue(montageAccessible(self))
        var lectures = 0
        vue.accessibilite.titres = { _ in
            lectures += 1
            return [10: "Rapport.pdf", 11: "App 1", 12: ""]
        }
        XCTAssertEqual(try vue.logoAccessible(10).accessibilityLabel(), "App 1, Rapport.pdf")
        XCTAssertEqual(
            try vue.logoAccessible(11).accessibilityLabel(),
            "App 1, fenêtre 2 sur 2",
            "titre = nom de l'app"
        )
        XCTAssertEqual(try vue.logoAccessible(12).accessibilityLabel(), "App 2", "sans titre, seule de son app")
        XCTAssertEqual(lectures, 1, "une seule lecture des titres pendant le tour")
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        _ = try vue.logoAccessible(10).accessibilityLabel()
        XCTAssertEqual(lectures, 2, "relus au tour suivant")
    }

    func testTextes() {
        XCTAssertEqual(
            TextesAccessibilite.pastille(numero: 3, affiche: false, fenetres: 1, apps: ["Notes"]),
            "Bureau 3, 1 fenêtre : Notes"
        )
        XCTAssertEqual(TextesAccessibilite.logo(app: "Safari", titre: nil, rang: 1, total: 1), "Safari")
        let fenetres = [
            Fenetre(id: 1, pid: 1, bundle: "a"),
            Fenetre(id: 2, pid: 2, bundle: "b"),
            Fenetre(id: 3, pid: 1, bundle: "a"),
        ]
        XCTAssertEqual(TextesAccessibilite.apps(fenetres, nom: \.bundle), ["a", "b"], "sans doublon, dans l'ordre")
    }

    // MARK: - Cadres

    /// Les pastilles couvrent la barre de menus de leur écran, côte à côte, sans trou ni chevauchement.
    private func verifierCadres(_ mt: Montage, ecran: Ecran, bureaux: [UInt64]) throws {
        let vue = try vue(mt, ecran.identifiant)
        let cadres = try bureaux.map { try vue.pastilleAccessible($0).accessibilityFrame() }
        for (rang, cadre) in cadres.enumerated() {
            XCTAssertEqual(cadre.maxY, ecran.cadre.maxY, accuracy: 0.5, "en haut de l'écran \(ecran.identifiant)")
            XCTAssertEqual(cadre.height, ecran.hauteurBarreMenus, accuracy: 0.5, "toute la barre de menus")
            XCTAssertGreaterThanOrEqual(cadre.minX, ecran.cadre.minX)
            XCTAssertLessThanOrEqual(cadre.maxX, ecran.cadre.maxX)
            if rang > 0 {
                XCTAssertEqual(cadre.minX, cadres[rang - 1].maxX, accuracy: 0.01, "contiguës")
            }
        }
    }

    func testCadres_surLaBarreDeMenusDeChaqueEcran() throws {
        let mt = montageAccessible(self)
        try verifierCadres(mt, ecran: mt.ecranA, bureaux: [1, 2, 3])
        try verifierCadres(mt, ecran: mt.ecranB, bureaux: [7, 8])
        let vue = try vue(mt)
        let cadrePastille = try vue.pastilleAccessible(2).accessibilityFrame()
        for id in [CGWindowID(10), 11, 12] {
            let cadre = try vue.logoAccessible(id).accessibilityFrame()
            XCTAssertGreaterThan(cadre.width, 0)
            XCTAssertTrue(cadrePastille.insetBy(dx: -2, dy: -2).contains(cadre), "logo \(id) dans sa pastille")
        }
    }

    func testCadreDuLogo_lePointDeClicDonneLaMemeFenetre() throws {
        let vue = try vue(montageAccessible(self))
        let cadre = try vue.logoAccessible(12).accessibilityFrame()
        let dansLaFenetre = try XCTUnwrap(vue.window).convertPoint(fromScreen: NSPoint(x: cadre.midX, y: cadre.midY))
        let point = vue.convert(dansLaFenetre, from: nil)
        XCTAssertEqual(vue.pastille(a: point), 1)
        XCTAssertEqual(vue.fenetre(a: point, pastille: 1), 12, "même logo que sous un clic")
    }

    func testTestDeCible_logoAvantSaPastille_sansReconstruireLesEnfants() throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let avant = vue.enfantsAccessibles
        let generation = vue.accessibilite.enfants?.generation
        let cadreLogo = try vue.logoAccessible(11).accessibilityFrame()
        XCTAssertTrue(vue
            .accessibilityHitTest(NSPoint(x: cadreLogo.midX, y: cadreLogo.midY)) as? ElementLogo === avant[3])
        let cadre = try vue.pastilleAccessible(3).accessibilityFrame()
        XCTAssertTrue(vue
            .accessibilityHitTest(NSPoint(x: cadre.minX + 2, y: cadre.midY)) as? ElementPastille === avant[5])
        XCTAssertTrue(vue.accessibilityHitTest(NSPoint(x: -1, y: -1)) as? BarreVue === vue)
        XCTAssertEqual(vue.accessibilite.enfants?.generation, generation, "enfants gardés")
        // Écran B, décalé : son test de cible ne voit que ses pastilles.
        let vueB = try XCTUnwrap(mt.barres.barres["B"]?.panel.vue)
        let cadreB = try vueB.pastilleAccessible(8).accessibilityFrame()
        XCTAssertEqual(
            (vueB.accessibilityHitTest(NSPoint(x: cadreB.midX, y: cadreB.midY)) as? ElementPastille)?.bureau,
            8
        )

        mt.index.fenetresParBureau[3] = [Fenetre(id: 30, pid: 3, bundle: "trois")]
        mt.barres.rafraichir(force: true)
        XCTAssertNotEqual(vue.accessibilite.generation, generation, "nouvelle disposition")
        XCTAssertEqual(vue.enfantsAccessibles.count, 7)
    }

    // MARK: - Actions

    func testAppuyerSurUnePastille_commeUnClic() throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        XCTAssertTrue(try vue.pastilleAccessible(3).accessibilityPerformPress())
        XCTAssertEqual(mt.demandes, [3])
        vue.cliquer(a: NSPoint(x: vue.zonesPastilles[1].minX + 2, y: 2))
        XCTAssertEqual(mt.demandes, [3, 2], "même chemin que le clic sur la pastille")
    }

    func testAppuyerSurUnLogo_metLaFenetreAuPremierPlanSurSonBureau() async throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        XCTAssertTrue(try vue.logoAccessible(12).accessibilityPerformPress())
        XCTAssertEqual(mt.demandes, [2], "son bureau d'abord")
        await attendreQue("fenêtre au premier plan") { mt.actions.premierPlan.map(\.id) == [12] }
    }

    func testAfficherLeMenu_celuiDuClicDroit() async throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        var ouverts: [(menu: NSMenu, evenement: NSEvent)] = []
        mt.barres.ouvrirMenuContextuel = { menu, evenement, _ in ouverts.append((menu, evenement)) }

        XCTAssertTrue(try vue.pastilleAccessible(2).accessibilityPerformShowMenu())
        XCTAssertTrue(ouverts.isEmpty, "ouvert après la réponse à VoiceOver")
        await attendreQue("menu de la pastille") { ouverts.count == 1 }
        XCTAssertEqual(ouverts.first?.menu.items.first?.title, "Aller au bureau 2")
        let evenement = try XCTUnwrap(ouverts.first?.evenement)
        XCTAssertEqual(evenement.type, .rightMouseDown)
        XCTAssertEqual(evenement.windowNumber, mt.barres.barres["A"]?.panel.windowNumber)

        XCTAssertTrue(try vue.logoAccessible(11).accessibilityPerformShowMenu())
        await attendreQue("menu du logo") { ouverts.count == 2 }
        XCTAssertEqual(ouverts.last?.menu.items.first?.title, "Fermer la fenêtre")
    }

    /// Le menu tient la boucle d'événements (comme `popUpContextMenu`) : ouvert par la boucle et non
    /// par une tâche, il laisse tourner les tâches du fil principal (lecture de « Nouvelle fenêtre »,
    /// filets, notifications).
    func testMenuOuvert_lesTachesDuFilPrincipalTournentPendantLOuverture() async throws {
        let tourne = try await tacheTournePendantLeMenu(differer: nil, limite: 2)
        XCTAssertEqual(tourne, true)
    }

    /// Contre-épreuve : ouvert depuis une tâche, le menu bloque les autres tâches du fil principal.
    func testMenuOuvertDepuisUneTache_bloqueraitLeFilPrincipal() async throws {
        let tourne = try await tacheTournePendantLeMenu(
            differer: { action in Task { @MainActor in action() } },
            limite: 0.3
        )
        XCTAssertEqual(tourne, false)
    }

    private func tacheTournePendantLeMenu(
        differer: ((@escaping @MainActor @Sendable () -> Void) -> Void)?,
        limite: TimeInterval
    ) async throws -> Bool? {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        if let differer {
            vue.accessibilite.differer = differer
        }
        var tacheFaite = false
        var tachePendantLeMenu: Bool?
        mt.barres.ouvrirMenuContextuel = { _, _, _ in
            let fin = Date().addingTimeInterval(limite)
            while !tacheFaite, Date() < fin {
                RunLoop.current.run(mode: .eventTracking, before: Date().addingTimeInterval(0.01))
            }
            tachePendantLeMenu = tacheFaite
        }
        XCTAssertTrue(try vue.pastilleAccessible(2).accessibilityPerformShowMenu())
        Task { @MainActor in tacheFaite = true }
        await attendreQue("menu ouvert puis fermé") { tachePendantLeMenu != nil }
        return tachePendantLeMenu
    }

    func testMenuDejaOuvertOuDemande_deuxiemeDemandeRefusee() throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        var differes: [@MainActor @Sendable () -> Void] = []
        vue.accessibilite.differer = { differes.append($0) }
        var ouverts = 0
        mt.barres.ouvrirMenuContextuel = { _, _, _ in ouverts += 1 }

        XCTAssertTrue(try vue.pastilleAccessible(2).accessibilityPerformShowMenu())
        XCTAssertFalse(try vue.logoAccessible(10).accessibilityPerformShowMenu(), "un menu déjà demandé")
        XCTAssertEqual(differes.count, 1)
        mt.barres.menuOuvert = true
        differes[0]()
        XCTAssertEqual(ouverts, 0, "revérifié à l'ouverture : un menu est ouvert")
        XCTAssertFalse(try vue.pastilleAccessible(1).accessibilityPerformShowMenu(), "menu ouvert")
        mt.barres.menuOuvert = false
        XCTAssertTrue(try vue.pastilleAccessible(1).accessibilityPerformShowMenu())
        differes[1]()
        XCTAssertEqual(ouverts, 1)
    }

    func testBoutonAjout_seulementVisible_commeUnClic_desactiveSiGrise() async throws {
        let attente = AttenteFactice()
        let mt = montageAccessible(self, attente: attente, gestion: GestionBureauxFactice())
        let vue = try vue(mt)
        XCTAssertFalse(vue.enfantsAccessibles.contains { $0 is ElementAjout }, "pas de « + » hors survol")

        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        await attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")
        let ajout = try XCTUnwrap(vue.enfantsAccessibles.last as? ElementAjout)
        XCTAssertEqual(ajout.accessibilityLabel(), "Nouveau bureau")
        XCTAssertEqual(ajout.accessibilityRole(), .button)
        XCTAssertTrue(ajout.isAccessibilityEnabled())
        let cadre = ajout.accessibilityFrame()
        let derniere = try vue.pastilleAccessible(3).accessibilityFrame()
        XCTAssertEqual(cadre.minX, derniere.maxX, accuracy: 0.01, "juste après la dernière pastille")
        XCTAssertEqual(cadre.height, mt.ecranA.hauteurBarreMenus, accuracy: 0.5)
        var clics = 0
        vue.boutonAjout.clic = { clics += 1 }
        XCTAssertTrue(ajout.accessibilityPerformPress())
        XCTAssertEqual(clics, 1)

        vue.boutonAjout.grise = true
        XCTAssertFalse(ajout.isAccessibilityEnabled(), "16 bureaux : désactivé")
        XCTAssertEqual(ajout.accessibilityHelp(), ErreurBureaux.limiteAtteinte.message)
    }
}
