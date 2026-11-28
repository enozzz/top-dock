import AppKit
import XCTest
@testable import TopDock

/// Sélection multiple, logique pure : ⌘, ⇧, genres, vidage, survie à un rafraîchissement, refuge des
/// bureaux à fermer ; et les modificateurs rendus par l'interception.
final class SelectionBarreTests: XCTestCase {
    private func ids(_ selection: SelectionBarre) -> [CGWindowID] {
        selection.fenetres.map(\.id)
    }

    // MARK: - ⌘

    func testCommande_ajoutePuisRetire() {
        var selection = SelectionBarre()
        selection.basculer(fenetre: 10, bureau: 1, ecran: "A")
        selection.basculer(fenetre: 20, bureau: 2, ecran: "A")
        XCTAssertEqual(ids(selection), [10, 20])
        XCTAssertEqual(selection.genre, .fenetres)
        selection.basculer(fenetre: 10, bureau: 1, ecran: "A")
        XCTAssertEqual(ids(selection), [20])
        XCTAssertEqual(selection.ancre, .fenetre(10), "l'élément retiré reste l'ancre, comme dans le Finder")
    }

    func testCommande_surDesPastilles() {
        var selection = SelectionBarre()
        selection.basculer(bureau: 1, ecran: "A")
        selection.basculer(bureau: 3, ecran: "A")
        XCTAssertEqual(selection.bureaux.map(\.id), [1, 3])
        XCTAssertEqual(selection.genre, .bureaux)
        XCTAssertTrue(selection.contient(bureau: 3))
        selection.basculer(bureau: 1, ecran: "A")
        XCTAssertEqual(selection.bureaux.map(\.id), [3])
    }

    func testUnSeulGenre_unBureauRemplaceLesFenetresEtInversement() {
        var selection = SelectionBarre()
        selection.basculer(fenetre: 10, bureau: 1, ecran: "A")
        selection.basculer(bureau: 2, ecran: "A")
        XCTAssertTrue(selection.fenetres.isEmpty)
        XCTAssertEqual(selection.bureaux.map(\.id), [2])
        selection.etendre(jusqua: 11, bureau: 1, ecran: "A", logos: [10, 11])
        XCTAssertTrue(selection.bureaux.isEmpty)
        XCTAssertEqual(ids(selection), [11])
    }

    // MARK: - ⇧

    func testMajuscule_etendEntreLAncreEtLeLogo_surLaMemePastille() {
        var selection = SelectionBarre()
        let logos: [CGWindowID] = [10, 11, 12, 13]
        selection.basculer(fenetre: 13, bureau: 1, ecran: "A")
        selection.etendre(jusqua: 11, bureau: 1, ecran: "A", logos: logos)
        XCTAssertEqual(Set(ids(selection)), [11, 12, 13])
        XCTAssertEqual(selection.ancre, .fenetre(13), "l'ancre ne bouge pas")
        selection.etendre(jusqua: 12, bureau: 1, ecran: "A", logos: logos)
        XCTAssertEqual(Set(ids(selection)), [11, 12, 13], "⇧ n'enlève rien")
    }

    func testMajuscule_ancreSurUneAutrePastille_ajouteLeLogoSeulEtEnFaitLAncre() {
        var selection = SelectionBarre()
        selection.basculer(fenetre: 20, bureau: 2, ecran: "A")
        selection.etendre(jusqua: 12, bureau: 1, ecran: "A", logos: [10, 11, 12])
        XCTAssertEqual(ids(selection), [20, 12])
        XCTAssertEqual(selection.ancre, .fenetre(12))
        selection.etendre(jusqua: 10, bureau: 1, ecran: "A", logos: [10, 11, 12])
        XCTAssertEqual(Set(ids(selection)), [20, 10, 11, 12])
    }

    func testMajuscule_sansAncre_ajouteSeul() {
        var selection = SelectionBarre()
        selection.etendre(jusqua: 11, bureau: 1, ecran: "A", logos: [10, 11, 12])
        XCTAssertEqual(ids(selection), [11])
    }

    func testMajuscule_surLesPastillesDUneBarre() {
        var selection = SelectionBarre()
        selection.basculer(bureau: 1, ecran: "A")
        selection.etendre(jusquaBureau: 3, ecran: "A", ordre: [1, 2, 3])
        XCTAssertEqual(selection.bureaux.map(\.id), [1, 2, 3])
        // Autre barre : l'ancre n'y est pas.
        selection.etendre(jusquaBureau: 8, ecran: "B", ordre: [7, 8])
        XCTAssertEqual(selection.bureaux.map(\.id), [1, 2, 3, 8])
        XCTAssertEqual(selection.ecrans, ["A", "B"])
    }

    // MARK: - Vidage et rafraîchissement

    func testVider() {
        var selection = SelectionBarre()
        selection.basculer(fenetre: 10, bureau: 1, ecran: "A")
        selection.vider()
        XCTAssertTrue(selection.estVide)
        XCTAssertNil(selection.ancre)
        XCTAssertNil(selection.genre)
    }

    func testActualiser_fenetreDeplaceeSuivie_fenetreFermeeRetiree() {
        var selection = SelectionBarre()
        selection.basculer(fenetre: 10, bureau: 1, ecran: "A")
        selection.basculer(fenetre: 20, bureau: 2, ecran: "A")
        let change = selection.actualiser(fenetres: [10: 3], bureaux: [1: ["A"], 2: ["A"], 3: ["A"]])
        XCTAssertTrue(change)
        XCTAssertEqual(selection.fenetres, [.init(id: 10, bureau: 3, ecran: "A")])
        XCTAssertFalse(
            selection.actualiser(fenetres: [10: 3], bureaux: [3: ["A"]]),
            "rien n'a changé : rien à signaler"
        )
    }

    func testActualiser_bureauSupprimeRetire_ecranPartageGarde() {
        var selection = SelectionBarre()
        selection.basculer(bureau: 1, ecran: "B")
        selection.basculer(bureau: 2, ecran: "B")
        selection.actualiser(fenetres: [:], bureaux: [1: ["A", "B"]])
        XCTAssertEqual(selection.bureaux, [.init(id: 1, ecran: "B")], "l'écran déjà connu est gardé")
        XCTAssertNil(selection.ancre, "l'ancre (bureau 2) a disparu")
    }

    func testActualiser_fenetrePasseeSurUnAutreEcran() {
        var selection = SelectionBarre()
        selection.basculer(fenetre: 10, bureau: 1, ecran: "A")
        selection.actualiser(fenetres: [10: 7], bureaux: [7: ["B"]])
        XCTAssertEqual(selection.fenetres, [.init(id: 10, bureau: 7, ecran: "B")])
    }

    // MARK: - Textes et refuge

    func testAnnonces() {
        var selection = SelectionBarre()
        XCTAssertEqual(selection.annonce, "Sélection vidée")
        selection.basculer(fenetre: 10, bureau: 1, ecran: "A")
        XCTAssertEqual(selection.annonce, "1 fenêtre sélectionnée")
        selection.basculer(fenetre: 11, bureau: 1, ecran: "A")
        selection.basculer(fenetre: 12, bureau: 1, ecran: "A")
        XCTAssertEqual(selection.annonce, "3 fenêtres sélectionnées")
        selection.basculer(bureau: 1, ecran: "A")
        XCTAssertEqual(selection.annonce, "1 bureau sélectionné")
        selection.basculer(bureau: 2, ecran: "A")
        XCTAssertEqual(selection.annonce, "2 bureaux sélectionnés")
        XCTAssertEqual(SelectionBarre.bureaux(2), "2 bureaux")
    }

    func testRefuge_leBureauDeDepartSinonLePlusProcheAGaucheDAbord() {
        let numerotes: [UInt64] = [1, 2, 3, 4, 5]
        XCTAssertEqual(SelectionBarre.refuge(depuis: 1, parmi: numerotes, eviter: [3]), 1)
        XCTAssertEqual(SelectionBarre.refuge(depuis: 3, parmi: numerotes, eviter: [3]), 2)
        XCTAssertEqual(SelectionBarre.refuge(depuis: 1, parmi: numerotes, eviter: [1]), 2, "le premier : à droite")
        XCTAssertEqual(SelectionBarre.refuge(depuis: 3, parmi: numerotes, eviter: [2, 3, 4]), 1)
        XCTAssertEqual(SelectionBarre.refuge(depuis: 2, parmi: numerotes, eviter: [1, 2, 3]), 4)
        XCTAssertNil(SelectionBarre.refuge(depuis: 1, parmi: [1, 2], eviter: [1, 2]))
    }

    // MARK: - Modificateurs et interception

    func testModificateurs_luSurLesEvenementsDeMacOSEtDAppKit() {
        XCTAssertEqual(ModificateursClic(CGEventFlags.maskCommand), .commande)
        XCTAssertEqual(ModificateursClic(CGEventFlags([.maskShift, .maskAlternate])), .majuscule)
        XCTAssertEqual(ModificateursClic(NSEvent.ModifierFlags([.command, .shift])), [.commande, .majuscule])
        XCTAssertEqual(ModificateursClic(NSEvent.ModifierFlags.option), [])
    }

    /// Un ⌘ + clic sur une pastille est avalé comme les autres (il ne part jamais vers l'app au premier
    /// plan) et arrive à la barre avec ses modificateurs ; Ctrl + clic reste un clic droit, sans eux.
    func testInterception_commandeClicAvale_modificateursRendus() {
        let recus = Recus()
        let etat = EtatInterception { recus.ajouter($0) }
        etat.zones = ZonesClic(cadres: [CGRect(x: 0, y: 0, width: 100, height: 24)], fenetres: [42])
        let point = CGPoint(x: 10, y: 5)
        XCTAssertTrue(etat.traiter(.leftMouseDown, en: point, fenetre: 42, modificateurs: [.commande]))
        XCTAssertTrue(etat.traiter(.leftMouseUp, en: point, fenetre: 42), "son relâchement aussi")
        XCTAssertTrue(etat.traiter(.leftMouseDown, en: point, fenetre: 42, modificateurs: .majuscule))
        XCTAssertTrue(etat.traiter(
            .leftMouseDown,
            en: point,
            fenetre: 42,
            controle: true,
            modificateurs: .commande
        ))
        XCTAssertEqual(recus.clics.map(\.modificateurs), [.commande, [], .majuscule, []])
        XCTAssertEqual(recus.clics.map(\.bouton), [.gauche, .gauche, .gauche, .droit])
        XCTAssertFalse(
            etat.traiter(.leftMouseDown, en: CGPoint(x: 300, y: 5), fenetre: 42, modificateurs: .commande),
            "hors des zones : laissé à l'app"
        )
    }
}

/// Clics rendus par l'interception (sur son fil, d'où le verrou).
private final class Recus: @unchecked Sendable {
    private let verrou = NSLock()
    private var _clics: [ClicIntercepte] = []

    var clics: [ClicIntercepte] {
        verrou.withLock { _clics }
    }

    func ajouter(_ clic: ClicIntercepte) {
        verrou.withLock { _clics.append(clic) }
    }

    // MARK: - Groupes

    /// Fenêtres 1, 2, 3 groupées ; 4 et 5 seules.
    private func groupe(_ choisie: SelectionBarre.FenetreChoisie) -> [CGWindowID] {
        [1, 2, 3].contains(choisie.id) ? [1, 2, 3] : []
    }

    private func basculer(_ selection: inout SelectionBarre, _ id: CGWindowID) {
        let membres = groupe(SelectionBarre.FenetreChoisie(id: id, bureau: 1, ecran: "A"))
        selection.basculer(fenetre: id, bureau: 1, ecran: "A", groupe: membres)
        selection.prendreGroupesEntiers(groupe: groupe)
    }

    private func ids(_ selection: SelectionBarre) -> Set<CGWindowID> {
        Set(selection.fenetres.map(\.id))
    }

    func testGroupe_dansLeGroupe_lesLogosSeChoisissentUnAUn() {
        var selection = SelectionBarre()
        basculer(&selection, 1)
        basculer(&selection, 3)
        XCTAssertEqual(ids(selection), [1, 3])
        basculer(&selection, 1)
        XCTAssertEqual(ids(selection), [3], "retiré seul : la sélection reste dans le groupe")
    }

    func testGroupe_uneFenetreDehors_prendLeGroupeEntier() {
        var selection = SelectionBarre()
        basculer(&selection, 2)
        basculer(&selection, 4)
        XCTAssertEqual(ids(selection), [1, 2, 3, 4])
    }

    func testGroupe_rejointDepuisLExterieur_estPrisEntier() {
        var selection = SelectionBarre()
        basculer(&selection, 4)
        basculer(&selection, 2)
        XCTAssertEqual(ids(selection), [1, 2, 3, 4])
    }

    func testGroupe_avecAutreChose_sortEntier() {
        var selection = SelectionBarre()
        basculer(&selection, 4)
        basculer(&selection, 2)
        basculer(&selection, 3)
        XCTAssertEqual(ids(selection), [4], "⌘ + clic sur un de ses logos retire tout le groupe")
    }

    func testGroupe_seulDansLaSelection_seRechoisitEnDetail() {
        var selection = SelectionBarre()
        basculer(&selection, 4)
        basculer(&selection, 2)
        basculer(&selection, 4)
        XCTAssertEqual(ids(selection), [1, 2, 3], "le groupe reste entier")
        basculer(&selection, 2)
        XCTAssertEqual(ids(selection), [1, 3])
    }

    func testGroupe_plageQuiDebordeDuGroupe_lePrendEntier() {
        var selection = SelectionBarre()
        basculer(&selection, 3)
        selection.etendre(jusqua: 4, bureau: 1, ecran: "A", logos: [1, 2, 3, 4, 5])
        selection.prendreGroupesEntiers(groupe: groupe)
        XCTAssertEqual(ids(selection), [1, 2, 3, 4])
    }

    func testGroupe_plageDansLeGroupe_resteEnDetail() {
        var selection = SelectionBarre()
        basculer(&selection, 1)
        selection.etendre(jusqua: 2, bureau: 1, ecran: "A", logos: [1, 2, 3, 4, 5])
        selection.prendreGroupesEntiers(groupe: groupe)
        XCTAssertEqual(ids(selection), [1, 2])
    }

    // MARK: - Cadres

    func testSuites_uneParSerieContigue() {
        XCTAssertEqual(StyleCadreSelection.suites([1, 2, 3, 4, 5, 6], choisis: [1, 2, 4, 6]), [[1, 2], [4], [6]])
        XCTAssertEqual(StyleCadreSelection.suites([1, 2, 3], choisis: [1, 2, 3]), [[1, 2, 3]])
        XCTAssertEqual(StyleCadreSelection.suites([1, 2], choisis: []), [])
    }

    func testTremblement_pastilleLargePlusFaibleQuUnLogo() {
        XCTAssertEqual(Tremblement.anglePastille(largeur: 160), 0.01, accuracy: 0.0001)
        XCTAssertEqual(Tremblement.anglePastille(largeur: 4), Tremblement.angleLogo)
        XCTAssertEqual(Tremblement.anglePastille(largeur: 0), Tremblement.angleLogo)
    }
}
