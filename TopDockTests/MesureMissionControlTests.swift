import XCTest
@testable import TopDock

/// Défaut constaté sur macOS 27.0.1 (deux écrans) : pendant Mission Control ou App Exposé, la barre
/// de menus est cachée et l'accessibilité lit en haut de l'écran la bande des bureaux. La mesure la
/// prenait pour des icônes : après la fermeture, la barre du second écran restait cachée (« icônes sur
/// 1920 à droite ») ou rétrécie (« icônes sur 1112 »). Une mesure faite pendant Mission Control ne doit
/// rien retenir ; la suivante, Mission Control refermé, est retenue.
@MainActor
final class MesureMissionControlTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)
    private let petit = Fabrique.ecran("PETIT", x: 2560, largeur: 1920)

    private struct Montage {
        let accessibilite: AccessibiliteFactice
        let fenetres: FenetresFactices
        let service: MiseEnPage
    }

    private func menus(x debut: CGFloat, largeur: CGFloat) -> [CGRect] {
        [CGRect(x: debut, y: 0, width: 30, height: 24), CGRect(x: debut + 30, y: 0, width: largeur - 30, height: 24)]
    }

    /// Safari au premier plan, ses menus sur le petit écran ; icônes de 720 pt sur le petit écran (relevé : « menus
    /// jusqu'à 758, icônes sur 720 à droite »), mesurées une première fois.
    private func monter() -> Montage {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 2560, largeur: 748)
        accessibilite.icones = 3770 ... 4480
        let fenetres = FenetresFactices()
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
        service.icones.sondesMax = 200
        service.mesurerTout()
        return Montage(accessibilite: accessibilite, fenetres: fenetres, service: service)
    }

    /// Mission Control ouvert : plus de barre de menus, rien de lisible en haut des écrans (ou la bande
    /// des bureaux), d'autres cadres de menus.
    private func ouvrirMissionControl(_ mt: Montage, bande: Bool = false) {
        mt.accessibilite.icones = nil
        if bande {
            mt.accessibilite.missionControl = 0 ... 4480
        } else {
            mt.accessibilite.rien = 0 ... 4480
        }
        mt.accessibilite.menus[1] = menus(x: 2560, largeur: 1500)
    }

    private func fermerMissionControl(_ mt: Montage) {
        mt.fenetres.missionControl = false
        mt.accessibilite.rien = nil
        mt.accessibilite.missionControl = nil
        mt.accessibilite.menus[1] = menus(x: 2560, largeur: 748)
    }

    func testMesurePendantMissionControl_rienNEstRetenu_puisLaSuivanteLEst() {
        let mt = monter()
        let finMenus = mt.service.finMenus
        let debutIcones = mt.service.debutIcones
        XCTAssertEqual(finMenus["PETIT"], 758)
        XCTAssertEqual(debutIcones["PETIT"] ?? 0, 720, accuracy: 4)
        let placeAvant = mt.service.place(pour: petit)

        ouvrirMissionControl(mt)
        mt.fenetres.missionControl = true
        for _ in 0 ..< 3 {
            XCTAssertFalse(mt.service.mesurerTout())
            XCTAssertFalse(mt.service.mesurerIcones())
            XCTAssertFalse(mt.service.mesurerMenus())
        }
        XCTAssertEqual(mt.service.finMenus, finMenus, "menus pendant Mission Control : rien de retenu")
        XCTAssertEqual(mt.service.debutIcones, debutIcones, "icônes pendant Mission Control : rien de retenu")
        XCTAssertTrue(mt.service.debutIconesEnAttente.isEmpty)
        XCTAssertEqual(mt.service.place(pour: petit), placeAvant, "la barre du petit écran garde sa place")
        XCTAssertEqual(
            mt.service.lignesSonde,
            [
                "Sonde des icônes GRAND : écartée (mission control affiché)",
                "Sonde des icônes PETIT : écartée (mission control affiché)",
            ]
        )

        // Refermé : la mesure suivante (filet de 5 s) est retenue, ici des icônes plus larges.
        fermerMissionControl(mt)
        mt.accessibilite.icones = 3570 ... 4480
        XCTAssertTrue(mt.service.mesurerIcones())
        XCTAssertEqual(mt.service.debutIcones["PETIT"] ?? 0, 920, accuracy: 4)
        let ligne = mt.service.lignesSonde.first { $0.hasPrefix("Sonde des icônes PETIT : ") } ?? ""
        XCTAssertTrue(ligne.contains("fin bord trouvé"), ligne)
    }

    func testMenusPendantMissionControl_puisRetenusApresLaFermeture() {
        let mt = monter()
        ouvrirMissionControl(mt)
        mt.fenetres.missionControl = true
        XCTAssertFalse(mt.service.mesurerMenus())
        XCTAssertEqual(mt.service.finMenus["PETIT"], 758)

        fermerMissionControl(mt)
        mt.accessibilite.icones = 3770 ... 4480
        mt.accessibilite.menus[1] = menus(x: 2560, largeur: 900)
        XCTAssertTrue(mt.service.mesurerMenus())
        XCTAssertEqual(mt.service.finMenus["PETIT"], 910)
    }

    /// Mission Control s'ouvre pendant la mesure, avant que CGWindowList le montre : la sonde tombe sur
    /// la bande des bureaux (éléments de WindowManager ou du Dock). Rien n'est retenu sur cet écran.
    func testBandeDesBureauxSondee_rienNEstRetenu() {
        let mt = monter()
        let debutIcones = mt.service.debutIcones
        ouvrirMissionControl(mt, bande: true)
        for _ in 0 ..< 3 {
            XCTAssertFalse(mt.service.mesurerIcones())
        }
        XCTAssertEqual(mt.service.debutIcones, debutIcones)
        XCTAssertTrue(mt.service.debutIconesEnAttente.isEmpty)
        let ligne = mt.service.lignesSonde.first { $0.hasPrefix("Sonde des icônes PETIT : ") } ?? ""
        XCTAssertTrue(ligne.contains("fin mission control"), ligne)
        XCTAssertTrue(ligne.contains("vu c"), ligne)

        fermerMissionControl(mt)
        mt.accessibilite.icones = 3570 ... 4480
        XCTAssertTrue(mt.service.mesurerIcones())
        XCTAssertEqual(mt.service.debutIcones["PETIT"] ?? 0, 920, accuracy: 4)
    }

    /// La bande lue au bord gauche de la barre (fond de la barre) suffit aussi.
    func testBandeAuBordGauche_rienNEstRetenu() {
        let mt = monter()
        let debutIcones = mt.service.debutIcones
        // Les icônes du petit écran répondent comme le fond d'une autre app ; le bord gauche est la bande.
        mt.accessibilite.icones = nil
        mt.accessibilite.iconesCommeFond = 2900 ... 4480
        mt.accessibilite.missionControl = 2560 ... 2600
        XCTAssertFalse(mt.service.mesurerIcones())
        XCTAssertEqual(mt.service.debutIcones["PETIT"], debutIcones["PETIT"])
    }

    func testBorneDeLIconeDeTopDockPendantMissionControl_pasPrise() {
        let mt = monter()
        let debutIcones = mt.service.debutIcones
        // L'icône de Top Dock lue loin à gauche : une borne plus large que les icônes connues.
        mt.service.cadreIconeTopDock = { CGRect(x: 3600, y: 1056, width: 24, height: 24) }
        mt.fenetres.missionControl = true
        XCTAssertFalse(mt.service.prendreBorneIcones())
        XCTAssertEqual(mt.service.debutIcones, debutIcones)

        mt.fenetres.missionControl = false
        XCTAssertTrue(mt.service.prendreBorneIcones())
        XCTAssertEqual(mt.service.debutIcones["PETIT"] ?? 0, 4480 - 3600 + MesureIcones.marge, accuracy: 1)
    }

    /// La borne qui ne change rien ne lit pas CGWindowList (l'icône bouge chaque seconde avec Stats).
    func testBorneSansChangement_pasDeLectureDesFenetres() {
        let mt = monter()
        mt.service.cadreIconeTopDock = { CGRect(x: 4400, y: 1056, width: 24, height: 24) }
        // La première prise élargit le grand écran (sans icône mesurée) ; les suivantes ne changent plus rien.
        _ = mt.service.prendreBorneIcones()
        let lectures = mt.fenetres.autresLectures.affichees
        XCTAssertFalse(mt.service.prendreBorneIcones())
        // Un point ou deux plus à gauche, avec ses voisines : toujours rien.
        for decalage in [CGFloat(0), 1, 2] {
            mt.service.cadreIconeTopDock = { CGRect(x: 4400 - decalage, y: 1056, width: 24, height: 24) }
            XCTAssertFalse(mt.service.prendreBorneIcones(), "\(decalage) pt")
        }
        XCTAssertEqual(mt.fenetres.autresLectures.affichees, lectures)
    }

    /// L'icône de Top Dock bouge d'un point ou deux avec ses voisines : rien à prendre, ni rien à lire. Au-delà de
    /// la tolérance des mesures, la borne est prise.
    func testBorneDeLIcone_memeToleranceQueLesMesures() {
        let icones = MesureIcones(accessibilite: AccessibiliteFactice(), horloge: { Date() })
        XCTAssertTrue(icones.borneChangerait(300, ecran: "A"), "largeur inconnue")
        XCTAssertTrue(icones.noterBorne(300, ecran: "A"))
        for (borne, change) in [(280, false), (300, false), (303, false), (305, true)] as [(CGFloat, Bool)] {
            XCTAssertEqual(icones.borneChangerait(borne, ecran: "A"), change, "\(borne)")
        }
        XCTAssertFalse(icones.borneChangerait(nil, ecran: "A"))
        XCTAssertFalse(icones.noterBorne(303, ecran: "A"))
        XCTAssertTrue(icones.noterBorne(305, ecran: "A"))
    }

    /// Seul un élément de WindowManager ou du Dock dans la hauteur de la barre de menus est la bande des
    /// bureaux ; plus haut (fond d'écran de WindowManager sous une barre de menus masquée), une fenêtre.
    func testBandeDeMissionControl_seulementDansLaHauteurDeLaBarre() {
        var lus = 0
        func processus(_ oui: Bool) -> Bool {
            lus += 1
            return oui
        }
        XCTAssertTrue(AccessibiliteAX.bandeDeMissionControl(hauteur: 24, processus: processus(true)))
        XCTAssertTrue(AccessibiliteAX.bandeDeMissionControl(hauteur: 0, processus: processus(true)), "taille illisible")
        XCTAssertFalse(AccessibiliteAX.bandeDeMissionControl(hauteur: 24, processus: processus(false)))
        XCTAssertEqual(lus, 3)
        XCTAssertFalse(AccessibiliteAX.bandeDeMissionControl(hauteur: 96, processus: processus(true)))
        XCTAssertFalse(AccessibiliteAX.bandeDeMissionControl(hauteur: 1440, processus: processus(true)))
        XCTAssertEqual(lus, 3, "processus non lus pour un élément trop haut")
    }

    func testSansAccessibilite_borneNonPrisePendantMissionControl() {
        let mt = monter()
        mt.accessibilite.autorise = false
        mt.service.cadreIconeTopDock = { CGRect(x: 3600, y: 1056, width: 24, height: 24) }
        mt.fenetres.missionControl = true
        XCTAssertFalse(mt.service.prendreBorneIcones())
        mt.fenetres.missionControl = false
        XCTAssertTrue(mt.service.prendreBorneIcones())
    }
}
