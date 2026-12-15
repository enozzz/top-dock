import ImageIO
import XCTest
@testable import TopDock

/// Bureau en miniature : les fenêtres s'écartent comme dans Mission Control, plus aucune ne recouvre une
/// autre, dans le cadre du bureau ; un groupe d'un bloc, les fenêtres d'une app ensemble. Logique pure.
final class DeploiementApercusTests: XCTestCase {
    /// Cadre d'un bureau en miniature (un écran 1920 × 1080 réduit), et trois fenêtres qui se recouvrent.
    private let zone = CGRect(x: 10, y: 40, width: 480, height: 270)
    private let grande = CGRect(x: 60, y: 70, width: 300, height: 200)
    private let gauche = CGRect(x: 40, y: 100, width: 160, height: 120)
    private let droite = CGRect(x: 280, y: 90, width: 180, height: 140)

    private func sansRecouvrement(
        _ cadres: [CGRect],
        _ contexte: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (rang, cadre) in cadres.enumerated() {
            for autre in cadres[(rang + 1)...] {
                XCTAssertFalse(
                    DeploiementApercus.recouvre(cadre, autre),
                    "\(contexte) \(cadre) et \(autre)",
                    file: file,
                    line: line
                )
            }
        }
    }

    private func dansLaZone(_ cadres: [CGRect], file: StaticString = #filePath, line: UInt = #line) {
        for cadre in cadres {
            XCTAssertTrue(
                zone.insetBy(dx: -0.5, dy: -0.5).contains(cadre),
                "\(cadre) dans le bureau",
                file: file,
                line: line
            )
        }
    }

    func testEcart_plusAucunRecouvrement_dansLeBureau_proportionsGardees() {
        let origine = [gauche, droite, grande]
        let cadres = DeploiementApercus.ecarter(origine, dans: zone)
        sansRecouvrement(cadres)
        dansLaZone(cadres)
        for (avant, apres) in zip(origine, cadres) {
            XCTAssertEqual(apres.width / apres.height, avant.width / avant.height, accuracy: 0.03)
            XCTAssertLessThanOrEqual(apres.width, avant.width + 0.5, "jamais agrandie")
        }
    }

    func testDejaSeparees_restentEnPlace() {
        let cadres = [CGRect(x: 20, y: 50, width: 100, height: 80), CGRect(x: 200, y: 60, width: 120, height: 90)]
        XCTAssertEqual(DeploiementApercus.ecarter(cadres, dans: zone), cadres)
    }

    func testFenetreVisee_gardeSonCentre() {
        for ancre in 0 ..< 3 {
            let origine = [gauche, droite, grande]
            let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: ContexteDeploiement(ancre: ancre))
            XCTAssertEqual(cadres[ancre].midX, origine[ancre].midX, accuracy: 1, "fenêtre \(ancre)")
            XCTAssertEqual(cadres[ancre].midY, origine[ancre].midY, accuracy: 1, "fenêtre \(ancre)")
            sansRecouvrement(cadres, "ancre \(ancre)")
        }
    }

    func testFenetreVisee_regleCoupee_ellePeutBouger() {
        var regles = ReglesEcart()
        regles.garderLaVisee = false
        let avec = DeploiementApercus.ecarter([gauche, droite, grande], dans: zone, contexte: .init(ancre: 2))
        let sans = DeploiementApercus.ecarter(
            [gauche, droite, grande],
            dans: zone,
            contexte: .init(ancre: 2),
            regles: regles
        )
        XCTAssertEqual(sans, DeploiementApercus.ecarter([gauche, droite, grande], dans: zone, regles: regles))
        XCTAssertNotEqual(avec, sans)
    }

    func testGroupe_unSeulBloc_saPlaceRelativeGardee() {
        let membreA = CGRect(x: 50, y: 60, width: 200, height: 150)
        let membreB = CGRect(x: 150, y: 120, width: 220, height: 160)
        let seule = CGRect(x: 100, y: 80, width: 250, height: 170)
        let contexte = ContexteDeploiement(apps: ["a", "b", "c"], groupes: [4, 4, nil])
        let cadres = DeploiementApercus.ecarter([membreA, membreB, seule], dans: zone, contexte: contexte)
        let echelle = cadres[0].width / membreA.width
        XCTAssertEqual(cadres[1].width / membreB.width, echelle, accuracy: 0.01, "même échelle")
        XCTAssertEqual(cadres[1].minX - cadres[0].minX, (membreB.minX - membreA.minX) * echelle, accuracy: 1)
        XCTAssertEqual(cadres[1].minY - cadres[0].minY, (membreB.minY - membreA.minY) * echelle, accuracy: 1)
        XCTAssertTrue(DeploiementApercus.recouvre(cadres[0], cadres[1]), "le groupe garde son recouvrement")
        XCTAssertFalse(DeploiementApercus.recouvre(cadres[0].union(cadres[1]), cadres[2]), "et s'écarte d'un bloc")
        dansLaZone(cadres)
    }

    func testMemeApp_coteACote_plusSerrees() {
        let origine = [
            CGRect(x: 40, y: 60, width: 200, height: 140),
            CGRect(x: 70, y: 90, width: 200, height: 140),
            CGRect(x: 180, y: 80, width: 220, height: 160),
        ]
        let contexte = ContexteDeploiement(apps: ["finder", "finder", "notes"])
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
        sansRecouvrement(cadres)
        let espace = DeploiementApercus.espace(pour: zone)
        let entreFinder = ecart(cadres[0], cadres[1])
        XCTAssertLessThanOrEqual(entreFinder, DeploiementApercus.espaceApp(espace) + 1, "serrées")
        XCTAssertGreaterThanOrEqual(min(ecart(cadres[0], cadres[2]), ecart(cadres[1], cadres[2])), espace - 1)
    }

    /// Plus petit écart entre deux cadres qui ne se recouvrent pas (horizontal ou vertical).
    private func ecart(_ un: CGRect, _ autre: CGRect) -> CGFloat {
        max(autre.minX - un.maxX, un.minX - autre.maxX, autre.minY - un.maxY, un.minY - autre.maxY)
    }

    func testResterPres_lesFenetresPlusPresDeLeurPlace() {
        var loin = ReglesEcart()
        loin.resterPres = false
        let origine = [gauche, droite, grande]
        let distance = { (cadres: [CGRect]) in
            zip(origine, cadres).map { hypot($0.midX - $1.midX, $0.midY - $1.midY) }.reduce(0, +)
        }
        let pres = DeploiementApercus.ecarter(origine, dans: zone)
        XCTAssertLessThan(pres[0].midX, pres[1].midX, "celle de gauche reste à gauche de celle de droite")
        XCTAssertLessThan(
            distance(pres),
            distance(DeploiementApercus.ecarter(origine, dans: zone, regles: loin)) * 0.8,
            "règle coupée, elles s'éloignent de leur place"
        )
    }

    func testOccuperLaPlace_desFenetresPlusGrandes() {
        var sansCroissance = ReglesEcart()
        sansCroissance.occuperLaPlace = false
        let origine = [gauche, droite, grande, CGRect(x: 300, y: 200, width: 120, height: 80)]
        let surface = { (cadres: [CGRect]) in cadres.map { $0.width * $0.height }.reduce(0, +) }
        let avec = DeploiementApercus.ecarter(origine, dans: zone)
        let sans = DeploiementApercus.ecarter(origine, dans: zone, regles: sansCroissance)
        XCTAssertGreaterThan(surface(avec), surface(sans) * 1.1, "elles grandissent dans la place libre")
        sansRecouvrement(avec)
        sansRecouvrement(sans)
    }

    func testToutesLesReglesCoupees_toujoursSansRecouvrement() {
        let regles = ReglesEcart(garderLaVisee: false, grouperParApp: false, resterPres: false, occuperLaPlace: false)
        let cadres = DeploiementApercus.ecarter([gauche, droite, grande], dans: zone, regles: regles)
        sansRecouvrement(cadres)
        dansLaZone(cadres)
    }

    func testFenetresPleinEcran_toutesMontrees() {
        let origine = (0 ..< 6).map { _ in zone }
        let contexte = ContexteDeploiement(apps: ["a", "b", "c", "d", "e", "f"], ancre: 5)
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
        sansRecouvrement(cadres)
        XCTAssertTrue(cadres.allSatisfy { $0.width > 40 }, "chacune reste lisible : \(cadres)")
    }

    func testRepereSansEtendue_neBougePas() {
        let repere = CGRect(x: 100, y: 100, width: 0, height: 0)
        let cadres = DeploiementApercus.ecarter([gauche, repere, grande], dans: zone)
        XCTAssertEqual(cadres[1], repere)
        sansRecouvrement([cadres[0], cadres[2]])
    }

    func testQuinzeFenetres_sansRecouvrement() {
        let origine = (0 ..< 15).map { (rang: Int) -> CGRect in
            let x = CGFloat((rang * 37) % 300)
            let y = CGFloat((rang * 23) % 150)
            let largeur = CGFloat(rang % 3) * 20
            let hauteur = CGFloat(rang % 4) * 10
            return CGRect(x: 10 + x, y: 40 + y, width: 150 + largeur, height: 100 + hauteur)
        }
        let contexte = ContexteDeploiement(apps: (0 ..< 15).map { "app\($0 % 6)" }, groupes: [], ancre: 7)
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
        sansRecouvrement(cadres)
        dansLaZone(cadres)
        XCTAssertEqual(cadres[7].midX, origine[7].midX, accuracy: 1)
        XCTAssertEqual(cadres[7].midY, origine[7].midY, accuracy: 1)
    }

    func testDecoupes_toutesPuisEquilibrees() {
        XCTAssertEqual(DecoupesRangees.essais(4).count, 8, "toutes les découpes de quatre éléments")
        XCTAssertEqual(DecoupesRangees.essais(4, nombre: 2).count, 3)
        let longues = DecoupesRangees.essais(12, longueurs: Array(repeating: 1, count: 12))
        XCTAssertTrue(longues.contains([[0, 1, 2, 3], [4, 5, 6, 7], [8, 9, 10, 11]]))
        XCTAssertEqual(
            DecoupesRangees.parLongueur([5, 1, 1, 1, 1, 1], en: 2),
            [[0], [1, 2, 3, 4, 5]],
            "la plus longue rangée la plus courte possible"
        )
    }
}

/// Bureau en miniature (réglage) : au survol d'une pastille, l'écran en réduction avec toutes ses fenêtres,
/// la plus récente devant, sans bouton « Modifier le groupe » ; un logo survolé passe sa fenêtre devant.
@MainActor
final class ApercuBureauTests: XCTestCase {
    func testBureauReduit_toutesLesFenetresSurLEcranEntier() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.fenetres.descriptions = mt.fenetres.descriptions.map { description in
            description.id == 12
                ? Fabrique.description(12, pid: 2, cadre: CGRect(x: 51000, y: 300, width: 600, height: 400))
                : description
        }
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
        }
        // Sur le fond de la pastille, hors des logos.
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let apercus = try XCTUnwrap(mt.apercus)
        let groupe = try XCTUnwrap(apercus.ouverts?.groupe)
        XCTAssertTrue(groupe.bureauEntier)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11, 12], "toutes les fenêtres de la pastille")
        XCTAssertEqual(apercus.fenetres.last?.id, 10, "la plus récente devant")
        let vue = apercus.panel.vue
        let commun = try XCTUnwrap(vue.disposition?.cadreCommun)
        XCTAssertEqual(commun.width / commun.height, 1920 / 1080, accuracy: 0.02, "l'écran entier")
        XCTAssertTrue(vue.texteEntete.contains("2"), "le numéro du bureau en tête")
        XCTAssertNil(vue.groupe.zoneCrayon, "pas de bouton « Modifier le groupe »")
        XCTAssertEqual(vue.accessibilityChildren()?.count, 4, "les trois fenêtres, et le bureau")
        XCTAssertNil(vue.miniatureDevant, "sur le fond, aucune fenêtre ne passe devant")
        // Un logo de la même pastille : le même aperçu, sa fenêtre devant ; de retour sur le fond, plus rien.
        let id = apercus.ouverts?.groupe?.id
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 11)
        XCTAssertEqual(apercus.ouverts?.groupe?.id, id)
        XCTAssertEqual(vue.miniatureDevant, apercus.fenetres.firstIndex { $0.id == 11 })
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        XCTAssertNil(vue.miniatureDevant)
    }

    func testBureauEnMiniature_memeTailleQuellesQueSoientSesFenetres() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let petites = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.cadreCommun)
        mt.apercus?.fermer()
        mt.fenetres.descriptions = mt.fenetres.descriptions.map { description in
            Fabrique.description(
                description.id,
                pid: description.pid,
                cadre: CGRect(x: 50000, y: 0, width: 1920, height: 1080)
            )
        }
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let grandes = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.cadreCommun)
        XCTAssertEqual(grandes.size, petites.size, "une fenêtre en plein écran ne rapetisse pas le bureau")
    }

    func testBureauEnMiniature_tailleReglee() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.apercusDistincts = true
            $0.apercusAutres.mode = .bureau
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let standard = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.cadreCommun)
        mt.apercus?.fermer()
        mt.regler { $0.apercusAutres.taille = 1.5 }
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let grand = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.cadreCommun)
        XCTAssertEqual(grand.width, standard.width * 1.5, accuracy: 2)
        XCTAssertEqual(mt.captures.echelleMiniatures, 3, "captures à la taille des fenêtres du bureau agrandi")
    }

    func testBureauEnMiniature_groupeDansSonCadre_etMemeApp() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer(
            [Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 12, pid: 2, bundle: "autre")],
            nom: "Travail"
        )
        mt.regler {
            $0.apercusDistincts = true
            $0.apercusAutres.mode = .bureau
            $0.apercusAutres.memeApp = true
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let rang = { (id: CGWindowID) in apercus.fenetres.firstIndex { $0.id == id } ?? -1 }
        XCTAssertEqual(vue.miseEnValeur.associees(a: rang(10)), [rang(12), rang(11)], "son groupe, et 11 de son app")
        XCTAssertEqual(vue.miseEnValeur.associees(a: rang(12)), [rang(10)])
        vue.surligner(rang(12))
        XCTAssertGreaterThan(vue.surbrillance(rang(10)), 0, "le groupe est mis en valeur avec elle")
        XCTAssertEqual(vue.surbrillance(rang(11)), 0)
    }

    func testBureauEnMiniature_remplaceLesAperçusDUnGroupe() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouverts?.groupe?.bureauEntier, true, "le bureau, pas le groupe")
        XCTAssertEqual(mt.apercus?.fenetres.count, 3)
    }

    func testModeFenetres_miniaturesDeLApp_rienSurLeFondDUnePastille() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo(10)
        XCTAssertNil(mt.apercus?.ouverts?.groupe)
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id).sorted(), [10, 11])
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        XCTAssertNotNil(mt.apercus?.fermeture, "hors du logo : fermeture après la grâce")
    }

    func testFondDEcran_luEnVignette() throws {
        let image = try XCTUnwrap(CaptureurFactice.image(largeur: 3000, hauteur: 2000))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fond-\(UUID()).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let fond = try XCTUnwrap(Apercus.lireFond(url)?.image)
        XCTAssertEqual(max(fond.width, fond.height), Apercus.coteFond)
        XCTAssertNil(Apercus.lireFond(url.appendingPathExtension("absent")))
    }
}

/// Fond de chaque bureau lu dans les réglages de macOS (`Index.plist`, `com.apple.spaces`). Décodage pur.
final class FondsBureauxTests: XCTestCase {
    private func entree(_ relative: String) throws -> [String: Any] {
        let configuration = try PropertyListSerialization.data(
            fromPropertyList: ["type": "systemDesktopPicture", "url": ["relative": relative]],
            format: .binary,
            options: 0
        )
        return [
            "Type": "linked",
            "Linked": ["Content": ["Choices": [["Provider": "dynamic", "Configuration": configuration, "Files": []]]]],
        ]
    }

    func testUuidsDesBureaux() {
        let configuration: [String: Any] = ["Management Data": ["Monitors": [
            [
                "Display Identifier": "Main",
                "Spaces": [["uuid": "", "ManagedSpaceID": 1], ["uuid": "B4", "ManagedSpaceID": 4]],
            ],
            ["Display Identifier": "F07", "Spaces": [["uuid": "C19", "id64": 19]]],
        ]]]
        XCTAssertEqual(FondsBureaux.uuids(configuration: configuration), [1: "", 4: "B4", 19: "C19"])
    }

    func testDuPlusPrecisAuPlusGeneral() throws {
        let index: [String: Any] = try [
            "SystemDefault": entree("file:///defaut.heic"),
            "Displays": ["E1": entree("file:///ecran.heic")],
            "Spaces": [
                "": ["Default": entree("file:///origine.heic")],
                "B4": ["Default": entree("file:///b4.heic"), "Displays": ["E1": entree("file:///b4-e1.heic")]],
            ],
        ]
        XCTAssertEqual(FondsBureaux.url(index: index, bureau: "B4", ecran: "E1")?.path, "/b4-e1.heic")
        XCTAssertEqual(FondsBureaux.url(index: index, bureau: "B4", ecran: "F07")?.path, "/b4.heic")
        XCTAssertEqual(FondsBureaux.url(index: index, bureau: "", ecran: "E1")?.path, "/origine.heic")
        XCTAssertEqual(FondsBureaux.url(index: index, bureau: "inconnu", ecran: "E1")?.path, "/ecran.heic")
        XCTAssertEqual(FondsBureaux.url(index: index, bureau: "inconnu", ecran: "F07")?.path, "/defaut.heic")
    }

    /// Entrée de fond d'écran désignant `relative`.
    private func choix(_ relative: String) throws -> [String: Any] {
        let configuration = try PropertyListSerialization.data(
            fromPropertyList: ["type": "imageFile", "url": ["relative": relative]],
            format: .binary,
            options: 0
        )
        return ["Content": ["Choices": [[
            "Provider": "com.apple.wallpaper.choice.image",
            "Configuration": configuration,
            "Files": [],
        ]]]]
    }

    /// Économiseur d'écran réglé à part (ou fond posé par un script) : macOS range le fond sous `Desktop`, à côté
    /// d'`Idle`, et plus sous `Linked`. Lu dans une session où aucun autre bureau n'avait son fond.
    func testFondSeul_economiseurAPart() throws {
        let violet = "file:///System/Library/Desktop%20Pictures/iMac%20Purple.heic"
        let idle = try choix("file:///economiseur.heic")
        let entree: [String: Any] = try ["Type": "individual", "Desktop": choix(violet), "Idle": idle]
        XCTAssertEqual(FondsBureaux.url(entree: entree)?.path, "/System/Library/Desktop Pictures/iMac Purple.heic")
        let index: [String: Any] = ["Spaces": ["B5": ["Displays": ["E1": entree]]]]
        XCTAssertEqual(
            FondsBureaux.url(index: index, bureau: "B5", ecran: "E1")?.lastPathComponent,
            "iMac Purple.heic"
        )
        // L'économiseur seul, même lisible, ne donne pas de fond.
        XCTAssertNil(FondsBureaux.url(entree: ["Type": "idle", "Idle": idle]))
        XCTAssertNil(FondsBureaux.url(entree: ["Idle": idle]))
    }

    func testTypeDeLEntree_choisitSaPartie() throws {
        let lie = try choix("file:///lie.heic")
        let seul = try choix("file:///seul.heic")
        XCTAssertEqual(FondsBureaux.url(entree: ["Type": "linked", "Linked": lie, "Desktop": seul])?.path, "/lie.heic")
        XCTAssertEqual(
            FondsBureaux.url(entree: ["Type": "individual", "Linked": lie, "Desktop": seul])?.path,
            "/seul.heic"
        )
        XCTAssertEqual(FondsBureaux.url(entree: ["Linked": lie, "Desktop": seul])?.path, "/lie.heic")
        XCTAssertEqual(FondsBureaux.url(entree: ["Desktop": seul])?.path, "/seul.heic")
    }

    /// Une entrée d'économiseur seul (`Type` « idle ») ne masque pas le fond d'une entrée plus générale.
    func testEntreeSansFond_passee() throws {
        let index: [String: Any] = try [
            "Spaces": ["B5": [
                "Displays": ["E1": ["Type": "idle", "Idle": choix("file:///economiseur.heic")]],
                "Default": ["Type": "individual", "Desktop": choix("file:///b5.heic")],
            ]],
        ]
        XCTAssertEqual(FondsBureaux.url(index: index, bureau: "B5", ecran: "E1")?.path, "/b5.heic")
    }

    func testFondAnime_vignetteDesAerials() throws {
        let configuration = try PropertyListSerialization.data(
            fromPropertyList: ["assetID": "CF63"],
            format: .binary,
            options: 0
        )
        let entree: [String: Any] = ["Linked": ["Content": ["Choices": [["Configuration": configuration]]]]]
        XCTAssertEqual(FondsBureaux.url(entree: entree)?.lastPathComponent, "CF63.png")
        XCTAssertNil(FondsBureaux.url(entree: ["Linked": ["Content": ["Choices": [["Configuration": Data()]]]]]))
    }

    func testMadesktop_imageTelechargeeSinonVignette() {
        let description: [String: Any] = [
            "mobileAssetID": "Dome",
            "thumbnailPath": "/System/Library/Desktop Pictures/.thumbnails/Dome.heic",
        ]
        XCTAssertEqual(
            FondsBureaux.image(madesktop: description) { _ in true }?.lastPathComponent,
            "Dome.heic"
        )
        XCTAssertEqual(
            FondsBureaux.image(madesktop: description) { $0.path.contains(".thumbnails") }?.path,
            "/System/Library/Desktop Pictures/.thumbnails/Dome.heic"
        )
        XCTAssertNil(FondsBureaux.image(madesktop: description) { _ in false })
    }
}
