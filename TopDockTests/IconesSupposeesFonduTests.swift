import XCTest
@testable import TopDock

@MainActor
private final class SourisZonesFactice: SourisMouvements {
    var rappel: (@MainActor (CGPoint) -> Void)?
    var boutonsEnfonces = false
    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void) {
        rappel = deplacee
    }

    func arreter() {
        rappel = nil
    }
}

/// Mode fondu, Top Dock devant les icônes jusqu'à la limite. Constaté : l'accessibilité ne lisait rien entre les
/// menus et les icônes, la sonde les a supposées sur toute la largeur de l'écran, et le survol du côté des icônes ne
/// faisait plus s'effacer Top Dock (plus de place entre les menus et des icônes supposées partout), jusqu'à la
/// relance. Vraie mesure et vraies barres, reliées comme par le coordinateur.
@MainActor
final class IconesSupposeesFonduTests: XCTestCase {
    /// Écran placé loin de l'écran réel (rien ne s'affiche), à la taille d'un écran de 2560 × 1440.
    private let grand = Fabrique.ecran("GRAND", x: 50000, largeur: 2560)
    /// Vraies icônes : de 1760 à 2560 depuis le bord gauche de l'écran.
    private let debutVraiesIcones: CGFloat = 1760
    private let attente = AttenteFactice()
    private let souris = SourisZonesFactice()

    /// Assez de logos pour que la barre, centrée, aille jusque sur les vraies icônes.
    private static let fenetres = Dictionary(uniqueKeysWithValues: (UInt64(1) ... 4).map { bureau in
        (bureau, (0 ..< 16).map { Fenetre(id: CGWindowID(bureau * 100) + $0, pid: 1, bundle: "app\($0)") })
    })

    private struct Montage {
        let accessibilite: AccessibiliteFactice
        let miseEnPage: MiseEnPage
        let barres: BarresController
    }

    private func x(_ local: CGFloat) -> CGFloat {
        grand.cadreHaut.minX + local
    }

    /// Au lancement, l'accessibilité ne lit rien entre les menus et les icônes : celles-ci sont supposées sur toute la
    /// largeur avant que les barres paraissent.
    private func barreDeMenusMuette() -> AccessibiliteFactice {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "App")
        accessibilite.menus = [1: [
            CGRect(x: x(10), y: 0, width: 34, height: 24),
            CGRect(x: x(44), y: 0, width: 180, height: 24),
        ]]
        accessibilite.icones = x(debutVraiesIcones) ... x(2560)
        accessibilite.rien = x(230) ... x(debutVraiesIcones - 1)
        return accessibilite
    }

    private func monter() throws -> Montage {
        let accessibilite = barreDeMenusMuette()
        let fenetres = FenetresFactices()
        let ecrans = EcransFactices(ecrans: [grand])
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("GRAND", [1, 2, 3, 4], actif: 1)])
        let index = IndexFactice()
        index.fenetresParBureau = Self.fenetres
        let miseEnPage = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: ecrans,
            evenements: Evenements(),
            horloge: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        miseEnPage.icones.sondesMax = 400
        let actions = ActionsFactices()
        var dependances = DependancesBarres(
            miseEnPage: miseEnPage,
            bascule: BasculeFactice(),
            index: index,
            apparence: ApparenceFactice(),
            espaces: espaces,
            ecrans: ecrans,
            fenetres: fenetres,
            actions: actions,
            focaliseur: Focaliseur(
                espaces: espaces,
                fenetres: fenetres,
                actions: actions,
                accessibilite: accessibilite,
                monPid: 99
            ),
            rattachement: RattachementFactice()
        )
        let attente = attente
        dependances.attendre = { try await attente.attendre($0) }
        dependances.sourisZones = souris
        dependances.sourisLoupe = nil
        let barres = BarresController(dependances: dependances)
        barres.reglages.zones.chevauchement = .fondu
        barres.reglages.zones.recouvrirIcones = true
        barres.reglages.zones.limiteIcones = 160
        // Comme le coordinateur.
        miseEnPage.cadresBarres = { [weak barres] in barres?.cadresHorsSurvol() }
        miseEnPage.cadresRecouvrants = { [weak barres] in barres?.cadresRecouvrants() ?? [:] }
        accessibilite.nosFenetres = { [weak barres] in
            barres?.barres.values.filter(\.visible).map { $0.panel.frame.minX ... $0.panel.frame.maxX } ?? []
        }
        addTeardownBlock { @MainActor in barres.masquer() }
        let mt = Montage(accessibilite: accessibilite, miseEnPage: miseEnPage, barres: barres)
        try lancer(mt)
        return mt
    }

    /// Mesure avant que les barres paraissent, puis les barres.
    private func lancer(_ mt: Montage) throws {
        mt.miseEnPage.mesurerTout()
        for _ in 0 ..< 5 where mt.miseEnPage.icones.incomplete {
            mt.miseEnPage.mesurerIcones()
        }
        XCTAssertEqual(mt.miseEnPage.debutIcones["GRAND"], 2560, "toute la largeur, bord inconnu")
        mt.barres.afficher()
        let barre = try XCTUnwrap(mt.barres.barres["GRAND"])
        mt.barres.finirGlissement("GRAND")
        XCTAssertGreaterThan(barre.cadre.maxX, x(debutVraiesIcones), "Top Dock devant les vraies icônes")
        XCTAssertTrue(mt.barres.recouvreIcones("GRAND"), "la barre n'est pas donnée à la sonde")
    }

    /// Comme le coordinateur : une mesure qui change la place redispose les barres.
    private func mesurer(_ mt: Montage) {
        if mt.miseEnPage.mesurerIcones() {
            mt.barres.rafraichir()
        }
    }

    /// Survol des icônes visibles, à droite de la barre.
    private func survolerLesIcones(_ mt: Montage) async throws {
        let barre = try XCTUnwrap(mt.barres.barres["GRAND"])
        souris.rappel?(CGPoint(x: barre.cadre.maxX + 60, y: 10))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.barres.etatZones.degagees["GRAND"], .droite)
        await attente.avancer(.milliseconds(300))
        XCTAssertLessThan(barre.panel.frame.maxX, barre.cadre.maxX, "Top Dock s'efface sur les icônes")
    }

    func testAccessibiliteRevenue_leSurvolDegage_puisLaMesureTrouveLeVraiBord() async throws {
        let mt = try monter()
        mt.accessibilite.rien = nil
        mesurer(mt)
        let barre = try XCTUnwrap(mt.barres.barres["GRAND"])
        let bordBarre = barre.cadre.maxX - grand.cadreHaut.minX
        XCTAssertEqual(
            mt.miseEnPage.debutIcones["GRAND"] ?? 0,
            2560 - bordBarre + MesureIcones.marge,
            accuracy: 16,
            "supposées jusqu'à la fenêtre"
        )
        try await survolerLesIcones(mt)
        for _ in 0 ..< 6 {
            mesurer(mt)
        }
        XCTAssertEqual(
            mt.miseEnPage.debutIcones["GRAND"] ?? 0,
            2560 - debutVraiesIcones + MesureIcones.marge,
            accuracy: 4,
            "vrai bord trouvé"
        )
        XCTAssertFalse(mt.miseEnPage.icones.supposees.contains("GRAND"))
    }

    /// L'accessibilité reste muette : le bord n'est jamais connu, mais le survol fait toujours s'effacer Top Dock.
    func testAccessibiliteToujoursMuette_leSurvolDegageQuandMeme() async throws {
        let mt = try monter()
        mesurer(mt)
        XCTAssertLessThan(mt.miseEnPage.debutIcones["GRAND"] ?? 2560, 2560 - 1000)
        try await survolerLesIcones(mt)
    }
}
