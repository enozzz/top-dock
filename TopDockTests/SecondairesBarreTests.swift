import XCTest
@testable import TopDock

/// Fenêtres secondaires dans la barre : comptées sur le logo, dans son aperçu, son menu et VoiceOver.
@MainActor
final class SecondairesBarreTests: XCTestCase {
    private let notes = Fenetre(id: 10, pid: 42, bundle: "com.apple.Notes")
    private let autreNote = Fenetre(id: 11, pid: 42, bundle: "com.apple.Notes")
    private let dialogue = Fenetre(id: 20, pid: 42, bundle: "com.apple.Notes")
    private let palette = Fenetre(id: 21, pid: 42, bundle: "com.apple.Notes")

    func testSecondairesHorsDesFenetresDuLogo() {
        // Ni dans un groupe, ni dans une prise, ni comptées comme fenêtres de l'app.
        let contenu = ContenuPastille(
            bureau: 1,
            numero: 1,
            fenetres: [notes, autreNote],
            secondaires: [10: [dialogue, palette]]
        )
        XCTAssertEqual(contenu.representees(par: notes), [notes])
        XCTAssertEqual(contenu.toutesLesFenetres.map(\.id), [10, 11])
        XCTAssertEqual(contenu.secondairesDuLogo(notes), [dialogue, palette])
        XCTAssertEqual(contenu.secondairesDuLogo(autreNote), [])
        XCTAssertEqual(contenu.toutesLesSecondaires.map(\.id), [20, 21])
    }

    func testIconeReunieComptelesSecondairesDeToutesSesFenetres() {
        let contenu = ContenuPastille(
            bureau: 1,
            numero: 1,
            fenetres: [notes],
            reunies: [10: [notes, autreNote]],
            secondaires: [11: [dialogue]]
        )
        XCTAssertEqual(contenu.secondairesDuLogo(notes), [dialogue])
        XCTAssertEqual(contenu.toutesLesFenetres.map(\.id), [10, 11])
        XCTAssertEqual(MarquesLogos(contenu).marque(10, contraste: false)?.secondaires, 1)
    }

    func testMarqueDuLogo() {
        let contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: [notes, autreNote], secondaires: [10: [dialogue]])
        let marques = MarquesLogos(contenu)
        XCTAssertEqual(marques.marque(10, contraste: false)?.secondaires, 1)
        XCTAssertNil(marques.marque(11, contraste: false), "sans secondaire : l'icône seule")
        XCTAssertNotNil(MarqueSecondaires.compose(
            NSImage(size: NSSize(width: 64, height: 64)),
            nombre: 2,
            contraste: true
        ))
    }

    func testApercuDeLAppMontreSesSecondairesApresSesFenetres() {
        let contenu = ContenuPastille(
            bureau: 1,
            numero: 1,
            fenetres: [notes, autreNote],
            secondaires: [10: [dialogue]]
        )
        XCTAssertEqual(ChoixApercus.fenetres(de: notes, dans: contenu, quoi: .memeApp), [notes, autreNote, dialogue])
        XCTAssertEqual(ChoixApercus.fenetres(de: notes, dans: contenu, quoi: .fenetre), [notes, dialogue])
        XCTAssertEqual(ChoixApercus.fenetres(de: autreNote, dans: contenu, quoi: .fenetre), [autreNote])
    }

    func testCoupDOeilDansLApercuDuFinder() {
        let finder = Fenetre(id: 30, pid: 7, bundle: "com.apple.finder")
        let coupDOeil = Fenetre(id: 31, pid: 8, bundle: "com.apple.quicklook.qlmanage")
        let contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: [notes, finder], secondaires: [30: [coupDOeil]])
        XCTAssertEqual(ChoixApercus.fenetres(de: finder, dans: contenu, quoi: .memeApp), [finder, coupDOeil])
        XCTAssertEqual(ChoixApercus.fenetres(de: notes, dans: contenu, quoi: .memeApp), [notes])
    }

    func testMenuDuLogoListeSesSecondaires() throws {
        let fenetres = FenetresFactices()
        fenetres.titresConnus = [20: "Exporter"]
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: fenetres)
        var choisie: Fenetre?
        menus.afficherFenetre = { _, fenetre in choisie = fenetre }
        let menu = menus.menuLogo(index: 0, fenetre: notes, secondaires: [dialogue, palette], genres: [21: .flottante])
        let titres = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        XCTAssertEqual(
            Array(titres.prefix(5)),
            ["Afficher la fenêtre", "Fermer la fenêtre", "Fenêtres secondaires", "Exporter", "Palette"]
        )
        XCTAssertTrue(try XCTUnwrap(menu.items.first { $0.title == "Fenêtres secondaires" }).isSectionHeader)
        let element = try XCTUnwrap(menu.items.first { $0.title == "Palette" })
        menus.choisir(element)
        XCTAssertEqual(choisie, palette)
    }

    func testVoiceOverDitLesSecondaires() {
        XCTAssertEqual(
            TextesAccessibilite.logo(app: "Notes", titre: "Courses", rang: 1, total: 1, secondaires: 2),
            "Notes, Courses, 2 fenêtres secondaires"
        )
        XCTAssertEqual(TextesAccessibilite.fenetresSecondaires(1), "1 fenêtre secondaire")
    }
}
