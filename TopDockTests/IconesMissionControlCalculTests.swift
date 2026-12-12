import XCTest
@testable import TopDock

/// Module « Mission Control » : calculs purs (icônes, cadres, parcours de l'arbre) et réglages.
@MainActor
final class IconesMissionControlCalculTests: XCTestCase {
    private let safari = VignetteMC(
        bundle: "com.apple.Safari",
        bureau: 3,
        cadre: CGRect(x: 100, y: 200, width: 400, height: 300)
    )
    private let notes = VignetteMC(
        bundle: "com.apple.Notes",
        bureau: 3,
        cadre: CGRect(x: 600, y: 200, width: 200, height: 100)
    )
    private let ailleurs = VignetteMC(
        bundle: "com.apple.Mail",
        bureau: 9,
        cadre: CGRect(x: 40, y: 20, width: 80, height: 50)
    )

    // MARK: - Calcul pur

    func testIdentifiant_bundleEtBureau() {
        XCTAssertEqual(IconesMissionControl.identifiant("com.apple.Safari.space.3")?.bundle, "com.apple.Safari")
        XCTAssertEqual(IconesMissionControl.identifiant("com.apple.Safari.space.3")?.bureau, 3)
        // Le dernier « .space. » suivi d'un nombre sépare le bureau, même si le bundle en contient un.
        XCTAssertEqual(IconesMissionControl.identifiant("io.space.app.space.12")?.bundle, "io.space.app")
        XCTAssertEqual(IconesMissionControl.identifiant("io.space.app.space.12")?.bureau, 12)
        XCTAssertNil(IconesMissionControl.identifiant("mc.spaces.add"))
        XCTAssertNil(IconesMissionControl.identifiant("com.apple.Safari.space.trois"))
        XCTAssertNil(IconesMissionControl.identifiant(".space.3"), "sans bundle")
        XCTAssertNil(IconesMissionControl.identifiant("com.apple.Safari"))
    }

    /// Une icône par vignette d'un bureau affiché : les fenêtres des autres bureaux, que Mission Control montre
    /// aussi (en petit, dans la barre des bureaux), n'en ont pas.
    func testIcones_seulementLesBureauxAffiches() {
        let icones = IconesMissionControl.icones([safari, ailleurs, notes], bureaux: [3], tailleMax: 128)
        XCTAssertEqual(icones.map(\.bundle), ["com.apple.Safari", "com.apple.Notes"])
    }

    /// Bureaux affichés inconnus (SkyLight absent) : toutes les vignettes ont leur icône.
    func testIcones_bureauxInconnus_toutes() {
        XCTAssertEqual(IconesMissionControl.icones([safari, ailleurs], bureaux: [], tailleMax: 128).count, 2)
    }

    /// Taille réglée, réduite à 45 % du petit côté d'une petite vignette, arrondie au point ; vignette minuscule
    /// ignorée.
    func testIcones_taille() {
        let minuscule = VignetteMC(bundle: "a", bureau: 3, cadre: CGRect(x: 0, y: 0, width: 7, height: 300))
        let icones = IconesMissionControl.icones([safari, notes, minuscule], bureaux: [3], tailleMax: 128)
        XCTAssertEqual(icones.map(\.cadre.width), [128, 45])
        XCTAssertEqual(icones.map(\.cadre.height), [128, 45])
        let grandes = IconesMissionControl.icones([safari], bureaux: [3], tailleMax: 256)
        XCTAssertEqual(grandes.first?.cadre.width, 135, "0,45 × 300")
    }

    /// L'icône est centrée sur la vignette, et son dessin (sans la marge transparente) finit 11 pt sous elle,
    /// comme la petite icône de macOS.
    func testCadre_centreEtBasDuDessin() {
        let cadre = IconesMissionControl.cadre(sur: safari.cadre, taille: 100)
        XCTAssertEqual(cadre.midX, safari.cadre.midX)
        XCTAssertEqual(cadre.maxY - IconesMissionControl.margeIcone * 100, safari.cadre.maxY + 11, accuracy: 0.001)
        XCTAssertEqual(cadre.size, CGSize(width: 100, height: 100))
    }

    func testPanneaux_conversionEtEchelle() {
        let cadre = PanneauxIconesMC.cadreAppKit(CGRect(x: 10, y: 100, width: 50, height: 50), hautPrincipal: 1000)
        XCTAssertEqual(cadre, CGRect(x: 10, y: 850, width: 50, height: 50))
        XCTAssertEqual(PanneauxIconesMC.echellePetite(94), 0.5)
        XCTAssertEqual(PanneauxIconesMC.echellePetite(30), 1, "jamais plus grande que l'icône")
        XCTAssertEqual(PanneauxIconesMC.echellePetite(0), 1)
    }

    // MARK: - Réglages

    func testReglages_defautBornesEtPerformance() throws {
        XCTAssertFalse(Reglages.standard.iconesMissionControl)
        XCTAssertEqual(Reglages.standard.tailleIconesMissionControl, 128)
        var reglages = Reglages.standard
        reglages.iconesMissionControl = true
        reglages.tailleIconesMissionControl = 1000
        XCTAssertEqual(reglages.bornes().tailleIconesMissionControl, 256)
        var petites = reglages
        petites.tailleIconesMissionControl = 10
        XCTAssertEqual(petites.bornes().tailleIconesMissionControl, 48)
        petites.tailleIconesMissionControl = .nan
        XCTAssertEqual(petites.bornes().tailleIconesMissionControl, 128, "valeur illisible : défaut")
        let relus = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages.bornes()))
        XCTAssertTrue(relus.iconesMissionControl)
        XCTAssertEqual(relus.tailleIconesMissionControl, 256)
        reglages.modePerformance = true
        XCTAssertFalse(reglages.effectifs.iconesMissionControl, "coupé par le mode performance")
        XCTAssertTrue(reglages.iconesMissionControl, "réglage gardé")
        XCTAssertNotNil(Module.missionControl.raisonInactif(reglages))
        // Sur un macOS sans le module, c'est lui qui est dit, et couper le mode performance n'est pas proposé.
        XCTAssertEqual(Module.missionControl.coupeParPerformance(reglages), IconesMissionControl.disponible)
    }

    func testModule_interrupteurEtChamps() {
        var reglages = Reglages.standard
        reglages.iconesMissionControl = true
        reglages.tailleIconesMissionControl = 96
        XCTAssertEqual(Module.missionControl.modifications(dans: reglages), 2)
        let retablis = Module.missionControl.reinitialiser(reglages)
        XCTAssertFalse(retablis.iconesMissionControl)
        XCTAssertEqual(retablis.tailleIconesMissionControl, 128)
        XCTAssertEqual(Module.missionControl.indisponible, !IconesMissionControl.disponible)
        if IconesMissionControl.disponible {
            XCTAssertNil(Module.missionControl.raisonInactif(reglages), "macOS 27 : disponible")
        } else {
            XCTAssertEqual(Module.missionControl.raisonInactif(reglages), "Demande macOS 27 ou plus récent.")
        }
        XCTAssertFalse(Module.focusEcrans.indisponible)
    }

    // MARK: - Parcours de l'arbre

    private final class Noeud {
        let element: ElementLuMC<Noeud>?

        init(_ identifiant: String?, role: String? = nil, cadre: CGRect? = nil, enfants: [Noeud] = []) {
            element = ElementLuMC(identifiant: identifiant, role: role, cadre: cadre, enfants: enfants)
        }

        /// Un élément que macOS ne décrit pas.
        init() {
            element = nil
        }
    }

    private func bouton(_ identifiant: String, x: CGFloat = 0) -> Noeud {
        Noeud(identifiant, role: kAXButtonRole, cadre: CGRect(x: x, y: 0, width: 300, height: 200))
    }

    private func parcourir(_ enfants: [Noeud]) -> LectureMC {
        IconesMissionControl.parcourir(enfants, bureaux: { [3] }, decrire: { $0.element })
    }

    /// Les boutons des vignettes sous chaque `mc.display`, à toute profondeur ; ni la barre des bureaux, ni ce qui
    /// est sous un bouton, ni un bouton sans identifiant de vignette.
    func testParcours_vignettesDesEcrans() {
        let barre = Noeud("mc.spaces", enfants: [bouton("com.apple.Finder.space.3")])
        let groupe = Noeud(nil, role: "AXGroup", enfants: [
            Noeud(
                "com.apple.Safari.space.3",
                role: kAXButtonRole,
                cadre: CGRect(x: 0, y: 0, width: 300, height: 200),
                enfants: [bouton("com.apple.Mail.space.3")]
            ),
            bouton("mc.windows.close"),
        ])
        let lue = parcourir([
            Noeud("autre fenêtre", enfants: [bouton("com.apple.Notes.space.3")]),
            Noeud("mc.display", enfants: [barre, groupe]),
            Noeud("mc.display", enfants: [bouton("com.apple.Music.space.7", x: 2000)]),
        ])
        guard case let .ouverte(vignettes, bureaux) = lue else { return XCTFail("\(lue)") }
        XCTAssertEqual(vignettes.map(\.bundle), ["com.apple.Safari", "com.apple.Music"])
        XCTAssertEqual(bureaux, [3])
    }

    func testParcours_sansEcran_fermee() {
        XCTAssertEqual(parcourir([Noeud("autre fenêtre")]), .fermee)
        XCTAssertEqual(parcourir([]), .fermee)
    }

    /// Un élément non décrit rend la lecture muette, jamais partielle.
    func testParcours_elementMuet_muette() {
        XCTAssertEqual(
            parcourir([Noeud("mc.display", enfants: [bouton("com.apple.Safari.space.3"), Noeud()])]),
            .muette
        )
        XCTAssertEqual(parcourir([Noeud()]), .muette)
    }

    /// Rien n'est cherché au-delà de la profondeur maximale.
    func testParcours_profondeurBornee() {
        var noeud = bouton("com.apple.Safari.space.3")
        for _ in 0 ... IconesMissionControl.profondeurMax {
            noeud = Noeud(nil, role: "AXGroup", enfants: [noeud])
        }
        XCTAssertEqual(parcourir([Noeud("mc.display", enfants: [noeud])]), .ouverte([], bureauxAffiches: [3]))
    }

    /// Témoin : occulté, Mission Control s'ouvre ; visible de nouveau, il se ferme ; sa naissance visible ne dit
    /// rien, un état répété non plus.
    func testTemoin_occultationTraduite() {
        XCTAssertNil(TemoinMissionControl.signal(avant: nil, maintenant: true))
        XCTAssertEqual(TemoinMissionControl.signal(avant: nil, maintenant: false), .ouverture)
        XCTAssertEqual(TemoinMissionControl.signal(avant: true, maintenant: false), .ouverture)
        XCTAssertEqual(TemoinMissionControl.signal(avant: false, maintenant: true), .fermeture)
        XCTAssertNil(TemoinMissionControl.signal(avant: true, maintenant: true))
        XCTAssertNil(TemoinMissionControl.signal(avant: false, maintenant: false))
    }

    /// Deux écrans : les fenêtres du bureau affiché de chacun ont leur icône, pas celles des autres bureaux.
    func testDeuxEcrans_bureauxAffichesDeChacun() {
        let autre = VignetteMC(bundle: "com.apple.Music", bureau: 7, cadre: safari.cadre.offsetBy(dx: 2000, dy: 0))
        let icones = IconesMissionControl.icones([safari, autre, ailleurs], bureaux: [3, 7], tailleMax: 128)
        XCTAssertEqual(icones.map(\.bundle), ["com.apple.Safari", "com.apple.Music"])
    }
}
