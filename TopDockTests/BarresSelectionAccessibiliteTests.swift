import XCTest
@testable import TopDock

/// Sélection multiple et VoiceOver : état, libellés, actions, annonces, notifications ; repère.
@MainActor
final class BarresSelectionAccessibiliteTests: BancSelection {
    // MARK: - VoiceOver

    func testVoiceOver_selectionneDansLEtatEtLeLibelle_distinctDAffiche() throws {
        let mt = try monterSelection()
        let vue = try vue(mt)
        XCTAssertFalse(try vue.pastilleAccessible(1).isAccessibilitySelected(), "affiché n'est pas sélectionné")
        try cliquer(pastille(mt, "A", 0), .commande)
        XCTAssertTrue(try vue.pastilleAccessible(1).isAccessibilitySelected())
        XCTAssertEqual(
            try vue.pastilleAccessible(1).accessibilityLabel(),
            "Bureau 1, affiché, sélectionné, 3 fenêtres : App 4, App 5"
        )
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        XCTAssertFalse(try vue.pastilleAccessible(1).isAccessibilitySelected(), "un seul genre à la fois")
        XCTAssertTrue(try vue.logoAccessible(20).isAccessibilitySelected())
        XCTAssertEqual(try vue.logoAccessible(20).accessibilityLabel()?.hasSuffix(", sélectionné"), true)
        XCTAssertFalse(try vue.logoAccessible(10).isAccessibilitySelected())
    }

    func testVoiceOver_actionsSelectionnerEtDeselectionner() throws {
        let mt = try monterSelection()
        let vue = try vue(mt)
        let logo = try vue.logoAccessible(10)
        let choisir = try XCTUnwrap(logo.accessibilityCustomActions()?.first)
        XCTAssertEqual(choisir.name, "Sélectionner")
        XCTAssertEqual(choisir.handler?(), true)
        XCTAssertEqual(choisies(mt), [10])
        XCTAssertEqual(annonces.last, "1 fenêtre sélectionnée")
        XCTAssertEqual(try vue.pastilleAccessible(2).accessibilityCustomActions()?.map(\.name), ["Sélectionner"])
        let retirer = try XCTUnwrap(logo.accessibilityCustomActions()?.first)
        XCTAssertEqual(retirer.name, "Désélectionner")
        XCTAssertEqual(retirer.handler?(), true)
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
    }

    func testVoiceOver_laSelectionNeSeVidePasALaSortieDeLaSouris() async throws {
        let mt = try monterSelection()
        mt.sourisAilleurs()
        XCTAssertEqual(try vue(mt).logoAccessible(10).accessibilityCustomActions()?.first?.handler?(), true)
        await attente.avancer(.seconds(3))
        XCTAssertEqual(choisies(mt), [10], "VoiceOver ne déplace pas la souris")
        XCTAssertFalse(echap.active, "ni Échap avalé")
        XCTAssertNil(mt.barres.filetSurvol, "ni filet")
        await attente.avancer(.seconds(57))
        XCTAssertTrue(mt.barres.selection.contenu.estVide, "vidée au bout de 60 s")
    }

    func testVoiceOver_notifications() throws {
        let mt = try monterSelection()
        let vue = try vue(mt)
        var postees: [(Any, NSAccessibility.Notification)] = []
        vue.accessibilite.voiceOverActif = { true }
        vue.accessibilite.poster = { postees.append(($0, $1)) }
        _ = vue.accessibilityChildren()
        let logo = try vue.logoAccessible(10)
        try cliquer(self.logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertTrue(postees.contains { ($0.0 as? ElementLogo) === logo && $0.1 == .titleChanged })
        XCTAssertTrue(postees.contains { ($0.0 as? BarreVue) === vue && $0.1 == .selectedChildrenChanged })
    }

    // MARK: - Repère

    func testRepere_plusEpaisAvecAugmenterLeContraste() throws {
        let mt = try monterSelection()
        try cliquer(pastille(mt, "A", 1), .commande)
        let standard = try XCTUnwrap(try vue(mt).contour(bureau: 2)?.style?.epaisseur)
        mt.apparence.couleurs = Couleurs.palette(
            sombre: true,
            accessibilite: AccessibiliteAffichage(transparenceReduite: true, contrasteAugmente: true)
        )
        mt.barres.colorer()
        let contraste = try XCTUnwrap(try vue(mt).contour(bureau: 2)?.style?.epaisseur)
        XCTAssertGreaterThan(contraste, standard)
        XCTAssertNotNil(try vue(mt).contour(bureau: 2)?.style?.remplissage, "fond teinté")
    }

    func testRepereDUnLogo_suitSonCadre_sansAllerDansLeFantome() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let vue = try vue(mt)
        let calque = try XCTUnwrap(vue.calques(du: 1)?.logos[10])
        let repere = try XCTUnwrap(vue.repere(logo: 10, bureau: 1))
        XCTAssertEqual(repere.frame, calque.frame.insetBy(dx: -2, dy: -2), "le cadre est autour de l'icône")
        // Agrandi par la loupe : le cadre est recalé sur le logo (sans autoresizing, qui cumulait l'erreur).
        try XCTUnwrap(vue.calques(du: 1)).loupe(Loupe(), pointeur: calque.frame.midX)
        XCTAssertGreaterThan(calque.bounds.width, 20)
        XCTAssertEqual(repere.frame, calque.frame.insetBy(dx: -2, dy: -2), "le cadre suit : \(repere.frame)")
        XCTAssertEqual(vue.copieLogo(10, bureau: 1)?.sublayers ?? [], [], "pas de repère dans le fantôme")
    }

    func testVoiceOver_enfantsSelectionnesDeLaBarre() throws {
        let mt = try monterSelection()
        let vue = try vue(mt)
        XCTAssertEqual(vue.accessibilitySelectedChildren()?.count, 0)
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let choisis = try XCTUnwrap(vue.accessibilitySelectedChildren()).compactMap { ($0 as? ElementLogo)?.fenetre }
        XCTAssertEqual(choisis, [10, 20], "dans l'ordre de lecture")
        XCTAssertEqual(vue.accessibilityHelp()?.contains("⌘ + clic"), true, "découvrable")
    }

    func testRepere_contourPlusEpaisEnContrasteEleve_etRessortsDuCalque() throws {
        let mt = try monterSelection()
        mt.apparence.couleurs = Couleurs.palette(
            sombre: true,
            accessibilite: AccessibiliteAffichage(transparenceReduite: true, contrasteAugmente: true)
        )
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let vue = try vue(mt)
        let calque = try XCTUnwrap(vue.calques(du: 1)?.logos[10])
        let repere = try XCTUnwrap(vue.repere(logo: 10, bureau: 1))
        XCTAssertEqual(repere.frame, calque.frame.insetBy(dx: -2, dy: -2))
        XCTAssertEqual(repere.borderWidth, 1.5)
        XCTAssertTrue(repere.delegate === calque.delegate, "il suit le cadre animé avec les mêmes ressorts")
        XCTAssertNil(repere.actions, "aucune animation coupée")
    }
}
