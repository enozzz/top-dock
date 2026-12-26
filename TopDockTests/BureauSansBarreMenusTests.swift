import XCTest
@testable import TopDock

/// Un bureau en miniature montre l'écran sans la bande de la barre de menus : une fenêtre agrandie y touche les
/// quatre bords, et le fond d'écran perd la même bande.
@MainActor
final class BureauSansBarreMenusTests: XCTestCase {
    private let ecran = Fabrique.ecran("A", x: 50000)

    /// Cadre visible de l'écran, la barre de menus réservant `bande` points en haut (coordonnées d'AppKit).
    private func visible(_ ecran: Ecran, bande: CGFloat) -> CGRect {
        CGRect(x: ecran.cadre.minX, y: ecran.cadre.minY, width: ecran.cadre.width, height: ecran.cadre.height - bande)
    }

    // MARK: - Cadre du bureau

    func testCadreEnMiniature_sansLaBandeDeLaBarreDeMenus() {
        let bande = Apercus.bandeBarreMenus(ecran, visible: visible(ecran, bande: 25))
        XCTAssertEqual(bande, 25)
        XCTAssertEqual(
            Apercus.cadreEnMiniature(ecran, bande: bande),
            CGRect(x: 50000, y: 25, width: 1920, height: 1055)
        )
    }

    func testBarreDeMenusMasquee_lEcranEntier() {
        XCTAssertEqual(Apercus.bandeBarreMenus(ecran, visible: ecran.cadre), 0)
        XCTAssertEqual(Apercus.cadreEnMiniature(ecran, bande: 0), ecran.cadreHaut)
    }

    func testDockEnBas_neComptePas() {
        // Le Dock réserve le bas du cadre visible : seule la barre de menus est retirée.
        let avecDock = CGRect(x: 50000, y: 70, width: 1920, height: 1080 - 70 - 25)
        XCTAssertEqual(Apercus.bandeBarreMenus(ecran, visible: avecDock), 25)
    }

    func testEcranSousLePrincipal_repereDuHautPourLeCadre_repereDAppKitPourLaBande() {
        // 1920 × 1080 aligné sur le bas d'un écran principal de 2560 × 1440, à sa droite.
        let second = Ecran(
            identifiant: "B",
            cadre: CGRect(x: 2560, y: 0, width: 1920, height: 1080),
            cadreHaut: CGRect(x: 2560, y: 360, width: 1920, height: 1080),
            hauteurBarreMenus: 25
        )
        let bande = Apercus.bandeBarreMenus(second, visible: CGRect(x: 2560, y: 0, width: 1920, height: 1055))
        XCTAssertEqual(bande, 25)
        XCTAssertEqual(
            Apercus.cadreEnMiniature(second, bande: bande),
            CGRect(x: 2560, y: 385, width: 1920, height: 1055)
        )
    }

    // MARK: - Bande lue par l'app

    func testBandeRetenueParLesBarres_rienSiMacOSMasqueLaBarreDeMenus() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        // Les aperçus de l'app, sans dépendances choisies.
        mt.barres.brancherApercus()
        let apercus = try XCTUnwrap(mt.apercus)
        // Le cadre visible de l'écran factice ne réserve rien : la hauteur retenue l'emporte.
        XCTAssertEqual(apercus.bandeBarreMenus(mt.ecranA), 24)
        mt.barres.barreMenusMasqueeParMacOS = { true }
        XCTAssertEqual(apercus.bandeBarreMenus(mt.ecranA), 0)
    }

    func testBandeAberrante_borneeAuQuartDeLEcran() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus())
        dependances.bandeBarreMenus = { _ in 900 }
        mt.barres.brancherApercus(dependances)
        XCTAssertEqual(mt.apercus?.bandeBarreMenus(mt.ecranA), 270)
    }

    // MARK: - Fond d'écran

    private enum Couleurs {
        static let fond: [UInt8] = [0, 0, 255, 255]
        static let barre: [UInt8] = [255, 0, 0, 255]
        static let cote: [UInt8] = [0, 255, 0, 255]
    }

    private func contexte(_ largeur: Int, _ hauteur: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(
            data: nil,
            width: largeur,
            height: hauteur,
            bitsPerComponent: 8,
            bytesPerRow: largeur * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
    }

    /// Image bleue, ses `barre` premières lignes rouges (en haut) et ses `cotes` premières et dernières colonnes
    /// vertes.
    private func image(_ largeur: Int, _ hauteur: Int, barre: Int, cotes: Int = 0) throws -> CGImage {
        let contexte = try contexte(largeur, hauteur)
        let remplir = { (couleur: [UInt8], cadre: CGRect) in
            contexte.setFillColor(
                red: CGFloat(couleur[0]) / 255,
                green: CGFloat(couleur[1]) / 255,
                blue: CGFloat(couleur[2]) / 255,
                alpha: 1
            )
            contexte.fill(cadre)
        }
        let (larg, haut) = (CGFloat(largeur), CGFloat(hauteur))
        remplir(Couleurs.fond, CGRect(x: 0, y: 0, width: larg, height: haut))
        // Repère d'un contexte : le bas en y = 0.
        remplir(Couleurs.barre, CGRect(x: 0, y: haut - CGFloat(barre), width: larg, height: CGFloat(barre)))
        remplir(Couleurs.cote, CGRect(x: 0, y: 0, width: CGFloat(cotes), height: haut))
        remplir(Couleurs.cote, CGRect(x: larg - CGFloat(cotes), y: 0, width: CGFloat(cotes), height: haut))
        return try XCTUnwrap(contexte.makeImage())
    }

    /// Couleur du pixel (`x`, `ligne`), les lignes comptées depuis le haut.
    private func pixel(_ image: CGImage, x: Int, ligne: Int) throws -> [UInt8] {
        let contexte = try contexte(image.width, image.height)
        contexte.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let octets = try XCTUnwrap(contexte.data).assumingMemoryBound(to: UInt8.self)
        let debut = ligne * image.width * 4 + x * 4
        return Array(UnsafeBufferPointer(start: octets + debut, count: 4))
    }

    func testFond_memeProportionQueLEcran_perdLaBandeDuHaut() throws {
        // 1600 × 1000 pixels sur un écran de 1440 × 900 points : 25 points font 27,8 pixels, dont 27 entiers.
        let fond = try image(1600, 1000, barre: 27)
        let rogne = Apercus.fondSansBarre(fond, ecran: CGSize(width: 1440, height: 900), bande: 25)
        XCTAssertEqual(rogne.width, 1600)
        XCTAssertEqual(rogne.height, 973, "la bande retirée en haut, au pixel près")
        XCTAssertEqual(try pixel(rogne, x: 800, ligne: 0), Couleurs.fond, "plus rien de la barre de menus en haut")
        XCTAssertEqual(try pixel(rogne, x: 800, ligne: rogne.height - 1), Couleurs.fond, "le bas gardé")
        // La proportion du bureau en miniature : le calque la remplit sans rien couper de plus.
        XCTAssertEqual(CGFloat(rogne.width) / CGFloat(rogne.height), 1440 / 875, accuracy: 0.003)
    }

    func testFond_plusLargeQueLEcran_seulementLaPartieMontree() throws {
        // macOS remplit l'écran sans déformer : les côtés de l'image (200 pixels de chaque côté) ne sont pas à
        // l'écran. 24 points font 26,7 pixels, dont 26 entiers.
        let fond = try image(2000, 1000, barre: 26, cotes: 200)
        let rogne = Apercus.fondSansBarre(fond, ecran: CGSize(width: 1440, height: 900), bande: 24)
        XCTAssertEqual(rogne.width, 1600)
        XCTAssertEqual(rogne.height, 974)
        XCTAssertEqual(try pixel(rogne, x: 0, ligne: 500), Couleurs.fond, "côté gauche retiré")
        XCTAssertEqual(try pixel(rogne, x: rogne.width - 1, ligne: 500), Couleurs.fond, "côté droit retiré")
        XCTAssertEqual(try pixel(rogne, x: 800, ligne: 0), Couleurs.fond, "bande du haut retirée")
    }

    func testFond_sansBande_lImageTelleQuelle() throws {
        let fond = try image(1600, 1000, barre: 0)
        XCTAssertTrue(Apercus.fondSansBarre(fond, ecran: CGSize(width: 1440, height: 900), bande: 0) === fond)
    }

    func testFond_memeRecadrageDUneFoisALAutre() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus())
        final class Bande {
            var hauteur: CGFloat = 25
        }
        let bande = Bande()
        dependances.bandeBarreMenus = { _ in bande.hauteur }
        mt.barres.brancherApercus(dependances)
        let apercus = try XCTUnwrap(mt.apercus)
        let fond = try image(1600, 900, barre: 0)
        let url = URL(fileURLWithPath: "/fond.png")
        let premier = apercus.fondSansBarre(fond, url: url, ecran: mt.ecranA)
        XCTAssertTrue(apercus.fondSansBarre(fond, url: url, ecran: mt.ecranB) === premier, "même écran, même bande")
        bande.hauteur = 40
        XCTAssertFalse(apercus.fondSansBarre(fond, url: url, ecran: mt.ecranA) === premier, "autre bande")
    }

    // MARK: - Aperçus

    /// Aperçus de bureau sur la barre de A, la barre de menus réservant `bandes` points (25 sur A, 40 sur B par
    /// défaut) ; la fenêtre 10 agrandie (tout l'écran sous la bande). `cases` : tous les bureaux côte à côte.
    private func monter(
        cases: Bool,
        bandes: [String: CGFloat] = ["A": 25, "B": 40],
        urlFond: URL? = nil
    ) throws -> (MontageApercus, ApercusVue) {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus(), "aperçus branchés")
        dependances.bandeBarreMenus = { bandes[$0.identifiant] ?? 0 }
        dependances.urlFond = { _, _ in urlFond }
        dependances.urlFondEcran = { _ in nil }
        mt.barres.brancherApercus(dependances)
        let bande = bandes["A"] ?? 0
        let agrandie = CGRect(x: 50000, y: bande, width: 1920, height: 1080 - bande)
        mt.fenetres.descriptions = mt.fenetres.descriptions.map { description in
            description.id == 10 ? Fabrique.description(10, pid: 1, cadre: agrandie) : description
        }
        mt.regler {
            $0.survol = .clicSeulement
            if cases {
                $0.bureauxMontres = .tous
                $0.iconesDe = .tousLesBureaux
                $0.porteeBureaux = .unifie
            }
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].mode = .bureau
                $0[keyPath: chemin].tailleReelle = false
                $0[keyPath: chemin].ecarter = false
                if cases {
                    $0[keyPath: chemin].ou = .tousLesBureaux
                }
            }
        }
        try mt.survolerLogo(10)
        return try (mt, XCTUnwrap(mt.apercus?.panel.vue))
    }

    private func assertTouche(_ image: CGRect, _ cadre: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(image.minX, cadre.minX, accuracy: 1, "bord gauche", file: file, line: line)
        XCTAssertEqual(image.maxX, cadre.maxX, accuracy: 1, "bord droit", file: file, line: line)
        XCTAssertEqual(image.minY, cadre.minY, accuracy: 1, "bord haut, sans jour", file: file, line: line)
        XCTAssertEqual(image.maxY, cadre.maxY, accuracy: 1, "bord bas", file: file, line: line)
    }

    func testBureauSeul_fenetreAgrandie_toucheLesQuatreBords() throws {
        let (_, vue) = try monter(cases: false)
        let disposition = try XCTUnwrap(vue.disposition)
        let commun = try XCTUnwrap(disposition.cadreCommun)
        let rang = try XCTUnwrap(vue.fenetresMontrees.firstIndex(of: 10))
        assertTouche(disposition.images[rang], commun)
        XCTAssertEqual(commun.width / commun.height, 1920 / 1055, accuracy: 0.01, "l'écran sans sa barre de menus")
    }

    func testBureauxCoteACote_fenetreAgrandie_toucheLesQuatreBordsDeSaCase() throws {
        let (_, vue) = try monter(cases: true)
        let disposition = try XCTUnwrap(vue.disposition)
        let caseDeux = try XCTUnwrap(disposition.groupesInclus.first { $0.bureau == 2 })
        let rang = try XCTUnwrap(vue.fenetresMontrees.firstIndex(of: 10))
        assertTouche(disposition.images[rang], caseDeux.cadre)
        // Chaque écran perd sa propre bande.
        let caseB = try XCTUnwrap(disposition.groupesInclus.first { $0.bureau == 8 }, "le bureau 8 de l'écran B")
        XCTAssertEqual(caseB.cadre.width / caseB.cadre.height, 1920 / 1040, accuracy: 0.01)
        XCTAssertEqual(caseDeux.cadre.width / caseDeux.cadre.height, 1920 / 1055, accuracy: 0.01)
    }

    // MARK: - Fond posé

    /// PNG de 1600 × 900, le format des écrans factices.
    private func fichierFond() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fond-\(UUID()).png")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        try CGImageDestinationAddImage(destination, image(1600, 900, barre: 0), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func proportion(_ contenu: Any?) throws -> CGFloat {
        let objet = try XCTUnwrap(contenu, "fond posé") as CFTypeRef
        XCTAssertEqual(CFGetTypeID(objet), CGImage.typeID)
        let image = unsafeDowncast(objet, to: CGImage.self)
        return CGFloat(image.width) / CGFloat(image.height)
    }

    func testBureauxCoteACote_chaqueFondPerdLaBandeDeSonEcran() throws {
        let (mt, vue) = try monter(cases: true, urlFond: fichierFond())
        let disposition = try XCTUnwrap(vue.disposition)
        let cases = disposition.groupesInclus.compactMap { groupe in groupe.bureau.map { ($0, groupe.cadre) } }
        XCTAssertTrue(Set(cases.map(\.0)).isSuperset(of: [2, 8]), "des cases sur les deux écrans")
        // Un même fond pour tous : les cases suivantes attendent la première lecture.
        mt.attendre(self, "fonds posés") { Set(vue.blocs.bureauxAvecFond) == Set(cases.map(\.0)) }
        for (bureau, cadre) in cases {
            XCTAssertEqual(
                try proportion(vue.blocs.fond(de: bureau)),
                cadre.width / cadre.height,
                accuracy: 0.01,
                "bureau \(bureau) : le fond a la proportion de sa case"
            )
        }
    }

    func testBureauSeul_leFondPerdLaBande() throws {
        let (mt, vue) = try monter(cases: false, urlFond: fichierFond())
        let commun = try XCTUnwrap(vue.disposition?.cadreCommun)
        mt.attendre(self, "fond posé") { vue.groupe.fondCommun.contents != nil }
        XCTAssertEqual(try proportion(vue.groupe.fondCommun.contents), commun.width / commun.height, accuracy: 0.01)
    }

    func testBureauSeul_ouvertPendantLaLectureDUnAutre_recoitSonFond() throws {
        // Le bureau 2, puis aussitôt le 3 (même fond) : celui qui attend la lecture de l'autre le reçoit aussi.
        let (mt, _) = try monter(cases: false, urlFond: fichierFond())
        mt.apercus?.fermer()
        mt.barres.entrer(identifiant: "A", index: 2)
        mt.barres.survolerLogo(identifiant: "A", index: 2, fenetre: 30)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 3)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        mt.attendre(self, "fond posé") { vue.groupe.fondCommun.contents != nil }
    }
}
