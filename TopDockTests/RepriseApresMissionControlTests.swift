import XCTest
@testable import TopDock

/// Mesure écartée refaite bientôt : une mesure lancée pendant l'animation de fermeture de Mission
/// Control (fenêtre « ExposeShieldWindow » encore dans CGWindowList) n'attend pas le filet de 5 s.
@MainActor
final class RepriseApresMissionControlTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)
    private let petit = Fabrique.ecran("PETIT", x: 2560, largeur: 1920)
    private let accessibilite = AccessibiliteFactice()
    private let fenetres = FenetresFactices()
    private let attentes = AttentesFactices()

    private func menus(largeur: CGFloat) -> [CGRect] {
        [CGRect(x: 2560, y: 0, width: 30, height: 24), CGRect(x: 2590, y: 0, width: largeur - 30, height: 24)]
    }

    /// Mise en page réelle reliée à ses déclencheurs, comme dans le coordinateur. `fermerApres` : nombre
    /// de reprises après lequel Mission Control disparaît de CGWindowList (`nil` : jamais).
    private func monter(fermerApres: Int?) -> (MiseEnPage, DeclencheursMesures) {
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(largeur: 748)
        accessibilite.icones = 3770 ... 4480
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
        service.icones.sondesMax = 200
        service.mesurerTout()
        let attentes = attentes
        let fenetres = fenetres
        let declencheurs = DeclencheursMesures(
            miseEnPage: service,
            observation: nil,
            accessibilite: accessibilite,
            espace: NotificationCenter(),
            enSurvol: { false },
            remettre: {},
            attendre: { delai in
                await attentes.attendre(delai)
                let reprises = attentes.delais.count { $0 == DeclencheursMesures.repriseEcartee }
                if let fermerApres, reprises >= fermerApres {
                    fenetres.missionControl = false
                }
            }
        )
        declencheurs.demarrer(fenetreIcone: { nil })
        addTeardownBlock { @MainActor in declencheurs.arreter() }
        return (service, declencheurs)
    }

    private func laisserFiler() async {
        for _ in 0 ..< 200 {
            await Task.yield()
        }
    }

    private var reprises: Int {
        attentes.delais.count { $0 == DeclencheursMesures.repriseEcartee }
    }

    /// Mission Control se ferme et une app aux menus plus larges passe devant : la mesure de son
    /// activation tombe encore sur le bouclier de Mission Control. Sans filet, la place est prise moins
    /// d'une seconde plus tard.
    func testFermeture_menusPlusLarges_prisSansLeFilet() async {
        let (service, declencheurs) = monter(fermerApres: 1)
        XCTAssertEqual(service.finMenus["PETIT"], 758)
        fenetres.missionControl = true
        accessibilite.menus[1] = menus(largeur: 900)
        declencheurs.menusChanges()
        await laisserFiler()
        XCTAssertEqual(service.finMenus["PETIT"], 910, "menus de la nouvelle app pris")
        XCTAssertEqual(reprises, 1)
        XCTAssertLessThan(attentes.delais.reduce(Duration.zero, +), .seconds(1))
        XCTAssertFalse(declencheurs.enAttente)
    }

    /// Mission Control reste ouvert : six reprises au plus (3 s), puis plus rien jusqu'au filet, qui
    /// ouvre une nouvelle série.
    func testMissionControlOuvert_sixReprisesAuPlus() async {
        let (service, declencheurs) = monter(fermerApres: nil)
        fenetres.missionControl = true
        accessibilite.menus[1] = menus(largeur: 900)
        declencheurs.menusChanges()
        await laisserFiler()
        XCTAssertEqual(reprises, DeclencheursMesures.reprisesEcarteesMax)
        XCTAssertFalse(declencheurs.enAttente, "série finie : plus rien n'attend")
        XCTAssertEqual(service.finMenus["PETIT"], 758)

        declencheurs.filet()
        await laisserFiler()
        XCTAssertEqual(reprises, 2 * DeclencheursMesures.reprisesEcarteesMax)
        fenetres.missionControl = false
        declencheurs.filet()
        XCTAssertEqual(service.finMenus["PETIT"], 910)
        await laisserFiler()
        XCTAssertEqual(reprises, 2 * DeclencheursMesures.reprisesEcarteesMax, "mesure retenue : aucune reprise")
    }

    /// La bande des bureaux sondée (Mission Control pas encore dans CGWindowList) fait aussi refaire la
    /// mesure des icônes.
    func testBandeSondee_iconesRefaites() async {
        let (service, declencheurs) = monter(fermerApres: nil)
        accessibilite.icones = nil
        accessibilite.missionControl = 0 ... 4480
        declencheurs.iconesChangees(apres: .zero)
        await laisserFiler()
        XCTAssertEqual(reprises, DeclencheursMesures.reprisesEcarteesMax)
        XCTAssertEqual(service.debutIcones["PETIT"] ?? 0, 720, accuracy: 4)
    }
}
