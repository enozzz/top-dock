import XCTest
@testable import TopDock

@MainActor
final class FenetresSecondairesTests: XCTestCase {
    // MARK: - Classement

    private func genre(
        _ sousRole: String?,
        titre: String? = "Titre",
        couche: Int = 0,
        nature: NatureApp = .reguliere
    ) -> GenreFenetre {
        ClasseurFenetres.genre(
            couche: couche,
            nature: nature,
            ax: LectureAX(sousRole: sousRole, titre: titre),
            appDevant: nil
        )
    }

    func testGenreLuParLeSousRole() {
        XCTAssertEqual(genre("AXStandardWindow"), .normale)
        XCTAssertEqual(genre("AXDialog"), .dialogue)
        XCTAssertEqual(genre("AXSystemDialog"), .dialogue)
        XCTAssertEqual(genre("AXFloatingWindow", couche: 3), .flottante)
        XCTAssertEqual(genre("AXSystemFloatingWindow", couche: 8), .flottante)
    }

    func testSousRoleInconnuCommeAvant() {
        XCTAssertEqual(genre("AXUnknown"), .normale, "couche 0 d'une app ordinaire : un logo, comme avant")
        XCTAssertEqual(genre(nil), .normale)
        XCTAssertEqual(genre("AXUnknown", couche: 3), .exclue, "flottante inconnue : jamais montrée")
    }

    func testSansAccessibiliteLaRegleDAvant() {
        XCTAssertEqual(ClasseurFenetres.genre(couche: 0, nature: .reguliere, ax: nil, appDevant: nil), .normale)
        XCTAssertEqual(ClasseurFenetres.genre(couche: 3, nature: .reguliere, ax: nil, appDevant: nil), .exclue)
        XCTAssertEqual(ClasseurFenetres.genre(couche: 8, nature: .barreDeMenus, ax: nil, appDevant: nil), .exclue)
    }

    func testAppDeLaBarreDeMenusSeulementSesFenetresTitrees() {
        XCTAssertEqual(genre("AXStandardWindow", nature: .barreDeMenus), .normale, "ses réglages")
        XCTAssertEqual(genre("AXStandardWindow", titre: "", nature: .barreDeMenus), .exclue, "menu déroulant")
        XCTAssertEqual(genre("AXStandardWindow", titre: nil, nature: .barreDeMenus), .exclue)
        XCTAssertEqual(genre("AXUnknown", nature: .barreDeMenus), .exclue, "panneau surgissant")
        XCTAssertEqual(genre("AXDialog", titre: "", nature: .barreDeMenus), .exclue)
        XCTAssertEqual(genre("AXFloatingWindow", titre: nil, couche: 3, nature: .barreDeMenus), .exclue)
        XCTAssertEqual(genre("AXDialog", nature: .barreDeMenus), .dialogue, "ses réglages dans un panneau titré")
        XCTAssertEqual(genre("AXFloatingWindow", couche: 3, nature: .barreDeMenus), .flottante)
    }

    func testCoupDOeilRattacheALAppDevant() {
        XCTAssertEqual(
            ClasseurFenetres.genre(couche: 0, nature: .coupDOeil, ax: nil, appDevant: 42),
            .coupDOeil(hote: 42)
        )
    }

    func testCandidatesSansLeBureauNiLesMenus() {
        let candidates = [
            Fabrique.description(1),
            Fabrique.description(2, couche: 3),
            Fabrique.description(3, couche: 8),
            Fabrique.description(4, couche: 101),
            Fabrique.description(5, couche: 25),
            Fabrique.description(6, couche: -2_147_483_601),
            Fabrique.description(7, couche: 3, cadre: CGRect(x: 0, y: 0, width: 79, height: 600)),
            Fabrique.description(8, couche: 3, opacite: 0),
            Fabrique.description(9, couche: 1000),
        ].filter(ClasseurFenetres.estCandidate)
        XCTAssertEqual(candidates.map(\.id), [1, 2, 3])
    }

    // MARK: - Rattachement

    private let notes = Fenetre(id: 1, pid: 10, bundle: "com.apple.Notes")
    private let dialogueNotes = Fenetre(id: 2, pid: 10, bundle: "com.apple.Notes")
    private let finder = Fenetre(id: 3, pid: 20, bundle: "com.apple.finder")
    private let paletteSeule = Fenetre(id: 4, pid: 30, bundle: "com.example.Dessin")
    private let coupDOeil = Fenetre(id: 5, pid: 40, bundle: "com.apple.quicklook.qlmanage")

    func testDansLeLogoDeSonApp() {
        let rattachement = RattachementSecondaires.rattacher(
            [(dialogueNotes, .dialogue), (notes, .normale), (finder, .normale), (paletteSeule, .flottante)],
            mode: .dansLeLogo
        )
        XCTAssertEqual(rattachement.logos.map(\.id), [1, 3, 4], "la palette sans fenêtre de son app : un logo")
        XCTAssertEqual(rattachement.secondaires, [1: [dialogueNotes]])
    }

    func testRattacheeALaPlusRecenteDeSonApp() {
        let autreNote = Fenetre(id: 6, pid: 10, bundle: "com.apple.Notes")
        let rattachement = RattachementSecondaires.rattacher(
            [(autreNote, .normale), (notes, .normale), (dialogueNotes, .dialogue)],
            mode: .dansLeLogo
        )
        XCTAssertEqual(rattachement.secondaires, [6: [dialogueNotes]])
    }

    func testCoupDOeilChezLAppQuiLAOuvertSinonLeFinder() {
        let chezNotes = RattachementSecondaires.rattacher(
            [(notes, .normale), (finder, .normale), (coupDOeil, .coupDOeil(hote: 10))],
            mode: .dansLeLogo
        )
        XCTAssertEqual(chezNotes.secondaires, [1: [coupDOeil]])
        let chezLeFinder = RattachementSecondaires.rattacher(
            [(notes, .normale), (finder, .normale), (coupDOeil, .coupDOeil(hote: 99))],
            mode: .dansLeLogo
        )
        XCTAssertEqual(chezLeFinder.secondaires, [3: [coupDOeil]])
        let seul = RattachementSecondaires.rattacher([(coupDOeil, .coupDOeil(hote: nil))], mode: .dansLeLogo)
        XCTAssertEqual(seul.logos, [coupDOeil])
    }

    func testHoteGardeTantQuIlEstLa() {
        let autreNote = Fenetre(id: 6, pid: 10, bundle: "com.apple.Notes")
        let fenetres: [(fenetre: Fenetre, genre: GenreFenetre)] = [
            (autreNote, .normale), (notes, .normale), (dialogueNotes, .dialogue),
        ]
        let garde = RattachementSecondaires.rattacher(fenetres, mode: .dansLeLogo, hotes: [2: 1])
        XCTAssertEqual(garde.secondaires, [1: [dialogueNotes]], "le nombre ne saute pas sur la plus récente")
        let parti = RattachementSecondaires.rattacher(fenetres, mode: .dansLeLogo, hotes: [2: 99])
        XCTAssertEqual(parti.secondaires, [6: [dialogueNotes]])
    }

    func testLogoAPartEtMasquees() {
        let fenetres: [(fenetre: Fenetre, genre: GenreFenetre)] = [
            (dialogueNotes, .dialogue), (notes, .normale), (paletteSeule, .flottante),
        ]
        let aPart = RattachementSecondaires.rattacher(fenetres, mode: .logoAPart)
        XCTAssertEqual(aPart.logos.map(\.id), [2, 1, 4])
        XCTAssertTrue(aPart.secondaires.isEmpty)
        let masquees = RattachementSecondaires.rattacher(fenetres, mode: .masquees)
        XCTAssertEqual(masquees.logos.map(\.id), [1])
        XCTAssertTrue(masquees.secondaires.isEmpty)
    }

    func testExclueJamaisMontree() {
        let rattachement = RattachementSecondaires.rattacher(
            [(notes, .normale), (paletteSeule, .exclue)],
            mode: .logoAPart
        )
        XCTAssertEqual(rattachement.logos, [notes])
    }

    // MARK: - Index

    private func index(_ fenetres: FenetresFactices, _ ids: [CGWindowID]) -> IndexFenetres {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1], actif: 1)], fenetres: [1: ids])
        let service = IndexFenetres(
            espaces: espaces,
            systeme: fenetres,
            evenements: Evenements(),
            monBundle: "io.github.enozzz.topdock"
        )
        service.mesFenetres = { [] }
        return service
    }

    func testIndexRattacheUnDialogueAuLogoDeSonApp() async {
        let fenetres = FenetresFactices()
        fenetres.descriptions = [
            Fabrique.description(10, pid: 100),
            Fabrique.description(11, pid: 100),
            Fabrique.description(12, pid: 100, couche: 3),
            Fabrique.description(13, pid: 101, couche: 101),
        ]
        fenetres.affichage = fenetres.descriptions
        fenetres.bundles = [100: "com.apple.finder", 101: "com.example.Menus"]
        fenetres.ax.fenetres = [100: [
            10: LectureAX(sousRole: "AXStandardWindow", titre: "Documents"),
            11: LectureAX(sousRole: "AXDialog", titre: "Copie"),
            12: LectureAX(sousRole: "AXFloatingWindow", titre: "Infos"),
        ]]
        let service = index(fenetres, [10, 11, 12, 13])

        service.rafraichir()
        await service.attendreLecture()

        XCTAssertEqual(service.fenetresParBureau[1]?.map(\.id), [10])
        XCTAssertEqual(service.secondaires[10]?.map(\.id).sorted(), [11, 12])
        XCTAssertEqual(service.genresSecondaires, [11: .dialogue, 12: .flottante])

        service.modeSecondaires = .logoAPart
        await service.attendreLecture()
        XCTAssertEqual(service.fenetresParBureau[1]?.map(\.id).sorted(), [10, 11, 12])
        XCTAssertTrue(service.secondaires.isEmpty)
    }

    func testTousLesBureauxSecondaireCompteeUneFois() async {
        // Une app sur « Tous les bureaux » : ses fenêtres sont dans la liste de chaque bureau.
        let fenetres = FenetresFactices()
        fenetres.descriptions = [Fabrique.description(10, pid: 100), Fabrique.description(11, pid: 100)]
        fenetres.affichage = fenetres.descriptions
        fenetres.bundles = [100: "com.apple.MobileSMS"]
        fenetres.ax.fenetres = [100: [
            10: LectureAX(sousRole: "AXStandardWindow", titre: "Messages"),
            11: LectureAX(sousRole: "AXFloatingWindow", titre: "Infos"),
        ]]
        let espaces = EspacesFactices(
            ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)],
            fenetres: [1: [10, 11], 2: [10, 11]]
        )
        let service = IndexFenetres(espaces: espaces, systeme: fenetres, evenements: Evenements())
        service.mesFenetres = { [] }

        service.rafraichir()
        await service.attendreLecture()

        XCTAssertEqual(service.secondaires[10]?.map(\.id), [11])
    }

    func testReglageLuEtEcrit() throws {
        var reglages = Reglages.standard
        XCTAssertEqual(reglages.fenetresSecondaires, .dansLeLogo)
        reglages.fenetresSecondaires = .masquees
        let relus = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertEqual(relus.fenetresSecondaires, .masquees)
    }
}
