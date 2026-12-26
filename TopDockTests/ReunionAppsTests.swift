import XCTest
@testable import TopDock

/// « Regrouper les fenêtres d'une même app » : réunion pure, arbitrage avec les groupes.
final class ReunionAppsTests: XCTestCase {
    private let a1 = Fenetre(id: 1, pid: 10, bundle: "app.a")
    private let a2 = Fenetre(id: 2, pid: 10, bundle: "app.a")
    private let a3 = Fenetre(id: 3, pid: 10, bundle: "app.a")
    private let b1 = Fenetre(id: 4, pid: 20, bundle: "app.b")
    private let c1 = Fenetre(id: 5, pid: 30, bundle: "app.c")
    private let groupe = UUID()

    private func recence(_ fenetres: [Fenetre]) -> [CGWindowID: Int] {
        Dictionary(uniqueKeysWithValues: fenetres.enumerated().map { ($0.element.id, $0.offset) })
    }

    func testSansGroupe_uneIconeParApp_laPlusRecenteLaRepresente() {
        // Ordre des logos par app ; la plus récente de app.a est a2.
        let logos = [a1, a2, a3, b1]
        let resultat = ReunionApps.reunir(logos, recence: recence([a2, b1, a1, a3]), groupeDe: [:], groupesDabord: true)
        XCTAssertEqual(resultat.fenetres, [a2, b1], "à la place de sa fenêtre la plus récente")
        XCTAssertEqual(resultat.reunies[a2.id], [a2, a1, a3], "la plus récente d'abord")
        XCTAssertNil(resultat.reunies[b1.id], "une seule fenêtre : pas de réunion")
        XCTAssertTrue(resultat.horsGroupes.isEmpty)
    }

    func testGroupesDabord_laFenetreGroupeeResteDansSonGroupe() {
        let groupeDe = [a1.id: groupe, b1.id: groupe]
        let resultat = ReunionApps.reunir(
            [a1, b1, a2, a3],
            recence: recence([a1, b1, a2, a3]),
            groupeDe: groupeDe,
            groupesDabord: true
        )
        XCTAssertEqual(resultat.fenetres, [a1, b1, a2])
        XCTAssertEqual(resultat.reunies[a2.id], [a2, a3], "les autres fenêtres de l'app réunies dehors")
        XCTAssertEqual(resultat.groupeDe, groupeDe, "le groupe garde ses deux fenêtres")
    }

    func testRegrouperDabord_toutesLesFenetresDeLAppHorsDesGroupes() {
        let groupeDe = [a1.id: groupe, b1.id: groupe, c1.id: groupe]
        let resultat = ReunionApps.reunir(
            [a1, b1, c1, a2],
            recence: recence([a1, b1, c1, a2]),
            groupeDe: groupeDe,
            groupesDabord: false
        )
        XCTAssertEqual(resultat.fenetres, [a1, b1, c1])
        XCTAssertEqual(resultat.reunies[a1.id], [a1, a2])
        XCTAssertEqual(resultat.groupeDe, [b1.id: groupe, c1.id: groupe], "le groupe ne garde que les autres apps")
        XCTAssertEqual(resultat.horsGroupes, [a1.id])
    }

    func testRegrouperDabord_groupeReduitAUneFenetre_plusMontreCommeGroupe() {
        let groupeDe = [a1.id: groupe, b1.id: groupe]
        let resultat = ReunionApps.reunir(
            [a1, b1, a2],
            recence: recence([a1, b1, a2]),
            groupeDe: groupeDe,
            groupesDabord: false
        )
        XCTAssertTrue(resultat.groupeDe.isEmpty)
        XCTAssertEqual(resultat.horsGroupes, [a1.id, b1.id])
        // L'état montré par la barre n'a plus ce groupe ; l'état enregistré le garde.
        let membres = [a1, b1].map { MembreGroupe(id: $0.id, pid: $0.pid, bundle: $0.bundle) }
        let etat = EtatGroupes(groupes: [GroupeFenetres(id: groupe, nom: "Travail", membres: membres)])
        XCTAssertTrue(etat.sans(resultat.horsGroupes).groupes.isEmpty)
        XCTAssertEqual(etat.groupes.count, 1)
        XCTAssertEqual(etat.sans([]), etat)
    }

    func testBadge_texte() throws {
        XCTAssertEqual(BadgeNombre.texte(3), "3")
        XCTAssertEqual(BadgeNombre.texte(120), "99+")
        XCTAssertNil(BadgeNombre.compose(nil, nombre: 3, contraste: false))
        XCTAssertEqual([1, 2, 3, 9].map(BadgeNombre.copies), [0, 1, 2, 2], "une copie pour deux, deux au-delà")
        // Une icône pleine : la copie dépasse en haut à droite, opaque et assombrie.
        let carre = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { cadre in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            cadre.fill()
            return true
        }
        let pile = try XCTUnwrap(BadgeNombre.compose(carre, nombre: 2, contraste: false))
        let image = try XCTUnwrap(pile.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = NSBitmapImageRep(cgImage: image)
        let coin = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide - 2, y: 1))
        XCTAssertEqual(coin.alphaComponent, 1, accuracy: 0.01, "copie opaque")
        XCTAssertLessThan(coin.redComponent, 0.9, "copie assombrie")
        let devant = try XCTUnwrap(bitmap.colorAt(x: 2, y: bitmap.pixelsHigh - 2))
        XCTAssertEqual(devant.redComponent, 1, accuracy: 0.02, "l'icône devant, intacte")
    }
}

/// Icônes réunies dans la barre : contenu, titre, gestes, sélection et groupes.
@MainActor
final class BarresReunionTests: BancGroupes {
    private func regrouper(_ mt: Montage, regrouperDabord: Bool = false) {
        var reglages = mt.barres.reglages
        reglages.regrouperParApp = true
        if regrouperDabord {
            reglages.deplacerImportance(.regrouperParApp, vers: -1)
        }
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
    }

    private func premiere(_ mt: Montage) throws -> ContenuPastille {
        try XCTUnwrap(mt.barres.barres["A"]?.contenus.first)
    }

    func testUneIconeParApp_titreEtFenetresPrises() throws {
        let mt = try monterGroupes()
        XCTAssertEqual(try premiere(mt).fenetres.map(\.id), [10, 11, 12])
        regrouper(mt)
        let contenu = try premiere(mt)
        XCTAssertEqual(contenu.fenetres.map(\.id), [10, 12])
        XCTAssertEqual(contenu.reunies[10]?.map(\.id), [10, 11])
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertTrue(vue.titre?(f10).hasSuffix("2 fenêtres") == true, "« app, 2 fenêtres »")
        XCTAssertEqual(mt.barres.fenetresPrises(f10, ecran: "A", bureau: 1).map(\.id), [10, 11], "toutes ses fenêtres")
        mt.barres.groupesBarres.optionAuDebut = true
        XCTAssertEqual(
            mt.barres.fenetresPrises(f10, ecran: "A", bureau: 1).map(\.id),
            [10],
            "⌥ : la plus récente seule"
        )
    }

    func testSelection_iconeReunieDepliee() throws {
        let mt = try monterGroupes()
        regrouper(mt)
        mt.barres.selection.contenu.basculer(fenetre: 10, bureau: 1, ecran: "A")
        XCTAssertEqual(mt.barres.fenetresSelectionnees.map(\.id), [10, 11])
    }

    func testGroupesDabord_fenetreGroupeeDansSonGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f11, f12])
        regrouper(mt)
        let contenu = try premiere(mt)
        XCTAssertTrue(contenu.reunies.isEmpty, "f10 seule hors du groupe : rien à réunir")
        XCTAssertEqual(Set(contenu.fenetres.map(\.id)), [10, 11, 12])
        XCTAssertEqual(mt.barres.etatGroupes.groupes.count, 1)
    }

    func testRegrouperDabord_groupeReduit_neSAfficheplusSansEtreDissous() throws {
        let mt = try monterGroupes()
        try grouper([f11, f12])
        regrouper(mt, regrouperDabord: true)
        let contenu = try premiere(mt)
        XCTAssertEqual(contenu.reunies[10]?.map(\.id), [10, 11])
        XCTAssertEqual(contenu.horsGroupes, [11, 12])
        XCTAssertTrue(mt.barres.etatGroupes.groupes.isEmpty, "la barre ne le montre plus")
        XCTAssertEqual(groupes.etat.groupes.count, 1, "le groupe n'est pas dissous")
    }
}

/// Réunir aussi à l'intérieur des groupes (groupes d'abord).
final class ReunionDansLesGroupesTests: XCTestCase {
    func testDansLesGroupes_uneIconeParAppDansLeGroupe_dehorsAPart() {
        let a1 = Fenetre(id: 1, pid: 10, bundle: "app.a")
        let a2 = Fenetre(id: 2, pid: 10, bundle: "app.a")
        let a3 = Fenetre(id: 3, pid: 10, bundle: "app.a")
        let b1 = Fenetre(id: 4, pid: 20, bundle: "app.b")
        let groupe = UUID()
        let groupeDe = [a1.id: groupe, a2.id: groupe, b1.id: groupe]
        let resultat = ReunionApps.reunir(
            [a1, a2, b1, a3],
            recence: [a1.id: 1, a2.id: 0, b1.id: 2, a3.id: 3],
            groupeDe: groupeDe,
            groupesDabord: true,
            dansLesGroupes: true
        )
        XCTAssertEqual(resultat.fenetres, [a2, b1, a3], "a1 et a2 réunies dans le groupe ; a3, seule dehors")
        XCTAssertEqual(resultat.reunies[a2.id], [a2, a1])
        XCTAssertNil(resultat.reunies[a3.id])
    }
}
