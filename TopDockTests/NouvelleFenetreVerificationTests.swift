import XCTest
@testable import TopDock

/// « Nouvelle fenêtre » et « Dupliquer » d'un logo : l'ordre donné, une nouvelle fenêtre doit apparaître,
/// sinon la bulle dit pourquoi (avant, l'échec était silencieux).
@MainActor
final class NouvelleFenetreVerificationTests: BancGroupes {
    func testCommandeNQuiNOuvrePasDeFenetre_laBulleDonneLeVraiTitre() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle note", touche: "N")]]
        let mt = try monterGroupes(menus: true)
        let moyen = try XCTUnwrap(ChoixNouvelleFenetre.choisir(dans: menusApps, pid: 4))
        mt.barres.ouvrirNouvelleFenetre(f10, moyen: moyen, identifiant: "A")
        await avancer(jusqua: "bulle") { !self.bulles.isEmpty }
        XCTAssertEqual(menusApps.commandesN, [4])
        XCTAssertEqual(bulles, ["« Nouvelle note » de App 4 n'ouvre pas de nouvelle fenêtre"])
    }

    func testMenuSansFenetreVue_laBulleLeDit() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterGroupes(menus: true)
        let moyen = try XCTUnwrap(ChoixNouvelleFenetre.choisir(dans: menusApps, pid: 4))
        mt.barres.ouvrirNouvelleFenetre(f10, moyen: moyen, identifiant: "A")
        await avancer(jusqua: "bulle") { !self.bulles.isEmpty }
        XCTAssertEqual(bulles, ["App 4 n'a montré aucune nouvelle fenêtre"])
    }

    func testNouvelleFenetreApparue_aucuneBulle() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterGroupes(menus: true)
        let moyen = try XCTUnwrap(ChoixNouvelleFenetre.choisir(dans: menusApps, pid: 4))
        mt.barres.ouvrirNouvelleFenetre(f10, moyen: moyen, identifiant: "A")
        await avancer(jusqua: "élément activé") { self.menusApps.actives.count == 1 }
        mt.fenetres.affichage.append(Fabrique.description(40, pid: 4))
        await attente.avancer(BarresController.echeanceNouvelleFenetre + .milliseconds(200))
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(bulles.isEmpty, "\(bulles)")
    }

    func testMenuChangeSansCorrespondance_laBulleLeDit() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterGroupes(menus: true)
        let moyen = try XCTUnwrap(ChoixNouvelleFenetre.choisir(dans: menusApps, pid: 4))
        menusApps.menus = [2: [ElementMenuApp("Enregistrer", touche: "S")]]
        mt.barres.ouvrirNouvelleFenetre(f10, moyen: moyen, identifiant: "A")
        await avancer(jusqua: "bulle") { !self.bulles.isEmpty }
        XCTAssertEqual(bulles, ["App 4 n'a pas accepté « Nouvelle fenêtre »"])
        XCTAssertTrue(menusApps.actives.isEmpty && menusApps.commandesN.isEmpty)
    }
}
