import XCTest
@testable import TopDock

/// Ligne « Dépôt » de `--diagnostic` : l'objet lâché, la cible ou la fin de la fermeture.
@MainActor
final class DiagnosticDepotTests: BancGeste {
    private func ligneDepot(_ mt: Montage) -> String? {
        mt.barres.lignesDiagnostic().first { $0.hasPrefix("Dépôt (barre) : ") }
    }

    func testAvantToutDepot() {
        let mt = monter()
        XCTAssertEqual(ligneDepot(mt), "Dépôt (barre) : aucun dépôt depuis le lancement")
    }

    /// Hors des cibles : le logo revient, rien n'est lancé.
    func testLogoHorsDesCibles_nullePart() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 5), arrivee])
        relacher(arrivee)
        let ligne = try XCTUnwrap(ligneDepot(mt))
        XCTAssertTrue(
            ligne
                .hasPrefix("Dépôt (barre) : logo de la fenêtre 10 (bureau 1) lâché nulle part (l'objet revient) en x "),
            ligne
        )
        XCTAssertFalse(ligne.contains("rangement lancé"), ligne)
    }

    func testLogoNullePart_lObjetRevient() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let ailleurs = vers(depart, dy: 50)
        glisser([depart, vers(depart, dy: 6), ailleurs])
        relacher(ailleurs)
        let ligne = try XCTUnwrap(ligneDepot(mt))
        XCTAssertTrue(ligne.contains("lâché nulle part (l'objet revient)"), ligne)
    }

    /// Lâché sur un autre logo (groupes branchés) : « sur le logo N ».
    func testLogoSurUnAutreLogo_noteDansLeJournal() async throws {
        let mt = monter(groupes: Groupes(memoire: nil))
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await relacher(glisserSur(mt, depart, logo: f12, bureau: 1))
        let ligne = try XCTUnwrap(ligneDepot(mt))
        XCTAssertTrue(ligne.contains("logo de la fenêtre 10 (bureau 1) lâché sur le logo 12 en x "), ligne)
    }

    func testLogoSurLaPoubelle_noteDansLeJournal() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        try relacher(glisserSur(mt, depart, .poubelle))
        await finRangement(mt)
        let ligne = try XCTUnwrap(ligneDepot(mt))
        XCTAssertTrue(ligne.contains("logo de la fenêtre 20 (bureau 2) lâché sur la poubelle"), ligne)
        XCTAssertTrue(ligne.hasSuffix(" → fin : Fenêtre de App 6 fermée"), ligne)
    }

    /// Les autres cibles ont leur texte : « sur dupliquer », « sur la cisaille », « sur le logo N ».
    func testTextesDesCibles() {
        XCTAssertEqual(BarresController.texte(CibleDepot.cible(.dupliquer)), "sur dupliquer")
        XCTAssertEqual(BarresController.texte(CibleDepot.cible(.cisaille)), "sur la cisaille")
        XCTAssertEqual(BarresController.texte(CibleDepot.logo(12)), "sur le logo 12")
        XCTAssertEqual(BarresController.texte(CibleDepot.aucune), "nulle part (l'objet revient)")
    }

    func testJournalBorne_sansRepetition() {
        var journal = JournalDepot()
        XCTAssertEqual(journal.texte(vide: "rien"), "rien")
        journal.commencer("début")
        journal.noter("a")
        journal.noter("a")
        XCTAssertEqual(journal.etapes, ["début", "a"])
        journal.commencer("suivant")
        XCTAssertEqual(journal.texte(vide: ""), "suivant")
    }

    func testJournalBorne_vingtEtapes_enTeteGarde() {
        var journal = JournalDepot()
        journal.commencer("en-tête")
        for rang in 0 ..< 20 {
            journal.noter("étape \(rang)")
        }
        XCTAssertEqual(journal.etapes.count, JournalDepot.taille)
        XCTAssertEqual(journal.etapes.first, "en-tête", "l'opération reste en tête")
        XCTAssertEqual(journal.etapes[1], "étape \(20 - JournalDepot.taille + 1)", "les plus anciennes partent")
        XCTAssertEqual(journal.etapes.last, "étape 19")
    }

    func testFin_seulementPourUnRangementLance() {
        var journal = JournalDepot()
        journal.finir("Bureau 2 fermé")
        XCTAssertTrue(journal.etapes.isEmpty, "journal vide : rien n'est écrit")
        journal.commencer("logo lâché sur dupliquer")
        journal.fermer()
        journal.finir("Bureau 2 fermé")
        XCTAssertEqual(journal.etapes.count, 1, "rien de lancé par `lancer`")
        journal.commencer("logo")
        journal.lancer()
        journal.fermer()
        journal.finir("Fenêtre de App 6 fermée")
        journal.finir("Fenêtre de App 6 fermée")
        XCTAssertEqual(journal.etapes, ["logo", "rangement lancé", "fin : Fenêtre de App 6 fermée"])
    }

    func testRangementHorsDUnDepot_journalNeuf() {
        var journal = JournalDepot()
        journal.commencer("logo lâché nulle part (l'objet revient)")
        journal.fermer()
        journal.lancer()
        journal.finir("2 fenêtres fermées")
        XCTAssertEqual(journal.etapes, [
            "rangement lancé hors d'un dépôt (menu de la sélection)",
            "fin : 2 fenêtres fermées",
        ])
    }
}
