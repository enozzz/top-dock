import XCTest
@testable import TopDock

/// Constaté : après un clic sur un logo
/// (ou « dupliquer », qui passe par le même `cliquer`), le survol est fini mais la barre garde sa
/// disposition étendue jusqu'au `rafraichir(force:)` de 220 ms plus tard, qui suit `mesurerTout`. La
/// sonde des icônes, partie du bord connu, tombait sur la barre étendue : `cadresHorsSurvol` la donnait
/// comme une barre au repos, et les icônes étaient supposées jusqu'à son bord gauche (« icônes sur 2322 »
/// sur l'écran de 2560 pt, barre cachée, logos introuvables pendant plus de 10 s).
@MainActor
final class MesureIconesBarreEtendueTests: XCTestCase {
    /// Écran placé loin de l'écran réel (rien ne s'affiche), à la taille d'un écran de 2560 × 1440.
    private let grand = Fabrique.ecran("GRAND", x: 50000, largeur: 2560)
    /// Vraies icônes : 748 pt à droite.
    private let icones: CGFloat = 738

    private struct Montage {
        let accessibilite: AccessibiliteFactice
        let index: IndexFactice
        let ecrans: EcransFactices
        let miseEnPage: MiseEnPage
        let barres: BarresController
    }

    /// Barre de menus de l'écran : les menus de l'app au premier plan, puis les icônes à droite.
    private func barreDeMenus() -> AccessibiliteFactice {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "App")
        accessibilite.menus = [1: [
            CGRect(x: grand.cadreHaut.minX + 10, y: 0, width: 34, height: 24),
            CGRect(x: grand.cadreHaut.minX + 44, y: 0, width: 180, height: 24),
        ]]
        accessibilite.icones = grand.cadreHaut.maxX - icones ... grand.cadreHaut.maxX
        return accessibilite
    }

    /// Des logos coupés dans chaque pastille : le survol étend la barre loin vers la droite.
    private static let fenetresCoupees = Dictionary(uniqueKeysWithValues: (UInt64(1) ... 4).map { bureau in
        (bureau, (0 ..< 16).map { Fenetre(id: CGWindowID(bureau * 100) + $0, pid: 1, bundle: "app\($0)") })
    })

    private func monter() -> Montage {
        let accessibilite = barreDeMenus()
        let fenetres = FenetresFactices()
        let ecrans = EcransFactices(ecrans: [grand])
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("GRAND", [1, 2, 3, 4], actif: 1)])
        let index = IndexFactice()
        index.fenetresParBureau = Self.fenetresCoupees
        let miseEnPage = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: ecrans,
            evenements: Evenements(),
            horloge: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let actions = ActionsFactices()
        let barres = BarresController(dependances: DependancesBarres(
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
        ))
        // Comme le coordinateur.
        miseEnPage.cadresBarres = { [weak barres] in barres?.cadresHorsSurvol() }
        // La sonde voit les fenêtres réellement affichées des barres.
        accessibilite.nosFenetres = { [weak barres] in
            barres?.barres.values.filter(\.visible).map { $0.panel.frame.minX ... $0.panel.frame.maxX } ?? []
        }
        addTeardownBlock { @MainActor in barres.masquer() }
        // Mesure complète (reprise tant qu'elle s'arrête au plafond), puis les barres.
        miseEnPage.mesurerTout()
        for _ in 0 ..< 5 where miseEnPage.icones.incomplete {
            miseEnPage.mesurerIcones()
        }
        barres.afficher()
        return Montage(
            accessibilite: accessibilite,
            index: index,
            ecrans: ecrans,
            miseEnPage: miseEnPage,
            barres: barres
        )
    }

    /// Survol de la première pastille : la barre s'étend jusque par-dessus le bord connu des icônes.
    private func survolerEtendu(_ mt: Montage) throws -> NSRect {
        let repos = try XCTUnwrap(mt.barres.barres["GRAND"]?.cadre)
        XCTAssertLessThanOrEqual(
            repos.maxX,
            grand.cadreHaut.maxX - icones,
            "au repos, la barre ne couvre pas les icônes"
        )
        mt.ecrans.souris = CGPoint(x: repos.minX + 10, y: repos.midY)
        mt.barres.entrer(identifiant: "GRAND", index: 0)
        let etendue = try XCTUnwrap(mt.barres.barres["GRAND"]?.cadre)
        let bordConnu = grand.cadreHaut.maxX - (mt.miseEnPage.debutIcones["GRAND"] ?? 0) + MesureIcones.marge
        XCTAssertGreaterThan(etendue.maxX, bordConnu, "la barre étendue couvre le point où la sonde repart")
        return repos
    }

    func testClicSurLaBarreEtendue_lesIconesNeSontPasSupposeesSousElle() throws {
        let mt = monter()
        XCTAssertEqual(mt.miseEnPage.debutIcones["GRAND"] ?? 0, icones + MesureIcones.marge, accuracy: 4)
        _ = try survolerEtendu(mt)
        // Clic (ou « dupliquer ») : fin du survol, la barre reste étendue jusqu'au rafraîchissement ;
        // la mesure de 220 ms plus tard arrive avant lui.
        mt.barres.cliquer(identifiant: "GRAND", index: 0, focus: false)
        XCTAssertFalse(mt.barres.enSurvol)
        mt.miseEnPage.mesurerTout()
        XCTAssertEqual(
            mt.miseEnPage.debutIcones["GRAND"] ?? 0,
            icones + MesureIcones.marge,
            accuracy: 4,
            "icônes inchangées : la barre étendue n'est pas une barre au repos que des icônes touchent"
        )
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["GRAND"]?.visible, true, "la barre reste affichée")
    }

    /// Une icône qui touche vraiment la barre au repos est toujours supposée dessous (garantie de
    /// `MesureIcones`) : seule la partie étendue, ou ouverte par un geste, ne compte plus.
    func testIconeQuiToucheLaBarreAuRepos_toujoursSupposeeDessous() throws {
        let mt = monter()
        let repos = try XCTUnwrap(mt.barres.barres["GRAND"]?.cadre)
        // Les icônes grandissent jusqu'à toucher la barre au repos.
        mt.accessibilite.icones = repos.maxX + 1 ... grand.cadreHaut.maxX
        mt.miseEnPage.mesurerIcones()
        let supposee = mt.miseEnPage.debutIcones["GRAND"] ?? 0
        XCTAssertEqual(
            supposee,
            grand.cadreHaut.maxX - repos.minX + MesureIcones.marge,
            accuracy: 4,
            "supposées sous toute la barre au repos, jusqu'à son bord gauche"
        )
    }
}
