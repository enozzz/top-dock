import Carbon.HIToolbox
import XCTest
@testable import TopDock

/// Module Actions : table geste → action, clic du milieu, raccourcis.
@MainActor
final class ActionsTests: XCTestCase {
    func testTable_defautLeComportementDAvant_etRetablir() {
        var reglages = Reglages.standard
        XCTAssertEqual(reglages.actionLogo(.clic), .premierPlan)
        XCTAssertEqual(reglages.actionLogo(.optionClic), .premierPlan)
        XCTAssertEqual(reglages.actionLogo(.clicMilieu), .fermerFenetre, "comme un onglet")
        XCTAssertEqual(reglages.actionPastille(.clic), .allerAuBureau)
        XCTAssertEqual(reglages.actionPastille(.clicMilieu), .fermerSiVide)
        XCTAssertFalse(Reglages.ActionPastille.offertes(pour: .clic).contains(.fermerSiVide))
        XCTAssertFalse(Reglages.ActionPastille.offertes(pour: .optionClic).contains(.fermerSiVide))
        XCTAssertEqual(Reglages.ActionPastille.offertes(pour: .clicMilieu), Reglages.ActionPastille.allCases)
        XCTAssertTrue(reglages.raccourcis.isEmpty, "aucun raccourci par défaut")
        reglages.actionClicMilieuLogo = .masquerApp
        reglages.raccourcis["reglages"] = Reglages.Raccourci(
            code: UInt32(kVK_ANSI_Comma),
            modificateurs: UInt32(cmdKey)
        )
        XCTAssertEqual(
            Module.actions.reinitialiser(reglages),
            .standard,
            "rétablir remet la table et efface les raccourcis"
        )
    }

    /// Le clic du milieu ne faisait rien par défaut : un « Rien » enregistré avant prend les nouveaux défauts,
    /// un autre choix est gardé, et ce qui est enregistré ensuite est relu tel quel.
    func testClicDuMilieu_anciensReglagesRepris() throws {
        let decoder = JSONDecoder()
        let rien = try decoder.decode(Reglages.self, from: Data(#"""
        {"actionClicMilieuLogo":"rien","actionClicMilieuPastille":"rien"}
        """#.utf8))
        XCTAssertEqual(rien.actionClicMilieuLogo, .fermerFenetre)
        XCTAssertEqual(rien.actionClicMilieuPastille, .fermerSiVide)
        let choisis = try decoder.decode(Reglages.self, from: Data(#"""
        {"actionClicMilieuLogo":"masquerApp","actionClicMilieuPastille":"allerAuBureau"}
        """#.utf8))
        XCTAssertEqual(choisis.actionClicMilieuLogo, .masquerApp)
        XCTAssertEqual(choisis.actionClicMilieuPastille, .allerAuBureau)
        var coupe = Reglages.standard
        coupe.actionClicMilieuLogo = .rien
        coupe.actionClicMilieuPastille = .rien
        let relu = try decoder.decode(Reglages.self, from: JSONEncoder().encode(coupe))
        XCTAssertEqual(relu.actionClicMilieuLogo, .rien, "« Rien » choisi depuis : gardé")
        XCTAssertEqual(relu.actionClicMilieuPastille, .rien)
    }

    func testTouches_nomLisiblePourToutesLesTouches() {
        typealias Raccourci = Reglages.Raccourci
        XCTAssertEqual(Raccourci.touche(UInt32(kVK_ANSI_K)) { _ in "k" }, "K", "lettre : celle de la disposition")
        XCTAssertEqual(Raccourci.touche(UInt32(kVK_ANSI_A)) { _ in "q" }, "Q", "pas celle du clavier américain")
        XCTAssertEqual(Raccourci.touche(UInt32(kVK_F1)) { _ in nil }, "F1")
        XCTAssertEqual(Raccourci.touche(UInt32(kVK_Return)) { _ in nil }, "↩")
        XCTAssertEqual(Raccourci.touche(UInt32(kVK_Space)) { _ in nil }, "Espace")
        XCTAssertEqual(Raccourci.touche(UInt32(kVK_ANSI_1)) { _ in "&" }, "1", "chiffre : gravé sur le clavier")
        XCTAssertEqual(Raccourci.touche(9999) { _ in nil }, "#9999", "touche inconnue : son numéro")
        XCTAssertEqual(Raccourci.touche(110) { _ in "\u{10}" }, "#110", "caractère de contrôle : invisible")
        XCTAssertEqual(Raccourci.touche(27) { _ in "ß" }, "ß", "pas de « SS »")
    }

    func testDispositionClavier_lettreLue() throws {
        let lettre = try XCTUnwrap(DispositionClavier.caractere(UInt32(kVK_ANSI_K)))
        XCTAssertFalse(lettre.isEmpty)
        XCTAssertNil(DispositionClavier.caractere(UInt32.max))
    }

    func testRaccourcis_texteValideEtConflits() {
        let un = Reglages.Raccourci(code: UInt32(kVK_ANSI_1), modificateurs: UInt32(controlKey | optionKey))
        XCTAssertEqual(un.texte, "⌃⌥1")
        XCTAssertTrue(un.valide)
        XCTAssertFalse(Reglages.Raccourci(code: UInt32(kVK_ANSI_1), modificateurs: UInt32(shiftKey)).valide)
        var reglages = Reglages.standard
        reglages.raccourcis = [
            "bureau1": un,
            "bureau2": un,
            "reglages": Reglages.Raccourci(code: 1, modificateurs: UInt32(cmdKey)),
        ]
        XCTAssertEqual(reglages.raccourcisEnConflit, ["bureau1", "bureau2"])
        XCTAssertEqual(Reglages.ActionRaccourci.bureau3.numeroBureau, 3)
        XCTAssertNil(Reglages.ActionRaccourci.reglages.numeroBureau)
    }

    func testClicDuMilieu_intercepteEtRendu() {
        XCTAssertEqual(EvenementClic(.otherMouseDown), .appui(.milieu))
        XCTAssertEqual(EvenementClic(.otherMouseUp), .relache(.milieu))
        XCTAssertNil(EvenementClic(.otherMouseDown, numeroBouton: 3), "« Précédent » ne ferme rien")
        XCTAssertNil(EvenementClic(.otherMouseUp, numeroBouton: 4))
    }

    private func monter(_ modifier: (inout Reglages) -> Void) -> Montage {
        let mt = Montage()
        mt.index.fenetresParBureau = [1: [Fenetre(id: 10, pid: 4, bundle: "a")]]
        var reglages = mt.barres.reglages
        modifier(&reglages)
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func centreLogo(_ mt: Montage) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let cadre = try XCTUnwrap(barre.panel.vue.cadreLogo(10, bureau: 1))
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + cadre.midX, y: origine.y + cadre.midY)
    }

    func testClicDuMilieuSurUnLogo_actionReglee() throws {
        let mt = monter { $0.actionClicMilieuLogo = .masquerApp }
        try mt.barres.cliquerMilieu(en: centreLogo(mt))
        XCTAssertEqual(mt.actions.masquees, [4])
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    func testOptionClic_masquerLApp_etRienNeFaitRien() {
        let mt = monter {
            $0.actionOptionClicLogo = .masquerApp
            $0.actionClicPastille = .rien
        }
        mt.barres.geste.optionEvenement = true
        mt.barres.cliquerLogoGeste(identifiant: "A", index: 0, fenetre: 10)
        XCTAssertEqual(mt.actions.masquees, [4])
        mt.barres.geste.optionEvenement = false
        let demandes = mt.demandes
        mt.barres.cliquerPastilleGeste(identifiant: "A", index: 1)
        XCTAssertEqual(mt.demandes, demandes, "« Rien » : pas de changement de bureau")
    }

    func testRaccourciAllerAuBureau_ecranSousLaSouris() throws {
        let mt = monter { _ in }
        try mt.sourisSurLaBarre("A")
        mt.barres.allerAuBureau(numero: 2)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "A")
    }

    /// Raccourci pendant un survol : on reste sur le bureau demandé, la sortie n'y revient pas.
    func testRaccourciAllerAuBureau_pendantUnSurvol_onYReste() throws {
        let mt = monter { $0.survol = .basculeInstantanee }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [3])
        mt.barres.allerAuBureau(numero: 2)
        XCTAssertEqual(mt.demandes, [3, 2])
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.demandes.last, 2)
        XCTAssertFalse(mt.demandes.contains(1), "pas de retour au bureau d'avant le survol : \(mt.demandes)")
    }

    /// Raccourci « Aller au bureau 3 » pendant un aperçu montré sur son bureau : la fin de l'aperçu n'en ramène pas.
    func testRaccourciPendantUneVisite_onResteSurLeBureauDemande() {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.apercus?.visiterBureau?(2, "A")
        XCTAssertEqual(mt.barres.visiteApercu?.origine, 1)
        mt.barres.allerAuBureau(numero: 3)
        mt.apercus?.finirVisite?(nil)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 3)
        XCTAssertNil(mt.barres.visiteApercu)
    }

    /// Écrans de hauteurs différentes : la souris d'AppKit se compte du bas, pas du haut.
    func testRaccourciAllerAuBureau_petitEcranAlignEnBas() {
        let grand = Ecran(
            identifiant: "A",
            cadre: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            cadreHaut: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            hauteurBarreMenus: 24
        )
        let petit = Ecran(
            identifiant: "B",
            cadre: CGRect(x: 2560, y: 0, width: 1920, height: 1080),
            cadreHaut: CGRect(x: 2560, y: 360, width: 1920, height: 1080),
            hauteurBarreMenus: 24
        )
        let mt = Montage(autresEcrans: [grand, petit])
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.ecrans.souris = CGPoint(x: 3000, y: 200)
        mt.barres.allerAuBureau(numero: 2)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 8)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B")
    }
}
