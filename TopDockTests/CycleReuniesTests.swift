import XCTest
@testable import TopDock

/// Clics répétés sur une icône réunie : cycle entre les fenêtres de l'app.
final class CycleReuniesTests: XCTestCase {
    private let cle = CycleReunies.Cle(ecran: "E", bureau: 1, pid: 10)

    func testAppPasDevant_laPlusRecente() {
        let choix = CycleReunies.suivante(
            [2, 1, 3],
            cle: cle,
            appDevant: false,
            ordreAffichees: [9, 1, 2],
            memoire: nil
        )
        XCTAssertEqual(choix?.fenetre, 2)
        XCTAssertEqual(choix?.memoire.ordre, [2, 1, 3])
    }

    func testAppDevant_laSuivanteDeCelleEnTete() {
        let choix = CycleReunies.suivante([2, 1, 3], cle: cle, appDevant: true, ordreAffichees: [2, 9, 1], memoire: nil)
        XCTAssertEqual(choix?.fenetre, 1)
    }

    func testClicsRepetes_fontLeTourPuisReviennent() {
        // L'usage récent suit la fenêtre amenée devant : l'ordre retenu évite l'aller-retour.
        var memoire: CycleReunies.Memoire?
        var membres: [CGWindowID] = [1, 2, 3]
        var devant = false
        var vues: [CGWindowID] = []
        for _ in 0 ..< 4 {
            guard let choix = CycleReunies.suivante(
                membres,
                cle: cle,
                appDevant: devant,
                ordreAffichees: membres,
                memoire: memoire
            ) else {
                return XCTFail("aucune fenêtre")
            }
            vues.append(choix.fenetre)
            memoire = choix.memoire
            devant = true
            membres = [choix.fenetre] + membres.filter { $0 != choix.fenetre }
        }
        XCTAssertEqual(vues, [1, 2, 3, 1])
    }

    func testFenetreFermee_sortDuCycle_nouvelleAjouteeALaFin() {
        let memoire = CycleReunies.Memoire(cle: cle, ordre: [1, 2, 3])
        let choix = CycleReunies.suivante(
            [3, 1, 4],
            cle: cle,
            appDevant: true,
            ordreAffichees: [3, 1],
            memoire: memoire
        )
        XCTAssertEqual(choix?.memoire.ordre, [1, 3, 4])
        XCTAssertEqual(choix?.fenetre, 4)
    }

    func testAutreIcone_memoireIgnoree() {
        let autre = CycleReunies.Memoire(cle: CycleReunies.Cle(ecran: "E", bureau: 2, pid: 10), ordre: [3, 2, 1])
        let choix = CycleReunies.suivante([1, 2, 3], cle: cle, appDevant: true, ordreAffichees: [1], memoire: autre)
        XCTAssertEqual(choix?.fenetre, 2)
        XCTAssertEqual(choix?.memoire.ordre, [1, 2, 3])
    }

    func testClicsRapproches_partentDeLaFenetreDemandee() {
        // CGWindowList et l'app au premier plan n'ont pas encore suivi le clic précédent.
        let depart = Date(timeIntervalSince1970: 1000)
        let premier = CycleReunies.suivante(
            [1, 2, 3],
            cle: cle,
            appDevant: false,
            ordreAffichees: [9, 1],
            memoire: nil,
            maintenant: depart
        )
        let deuxieme = CycleReunies.suivante(
            [1, 2, 3], cle: cle, appDevant: false, ordreAffichees: [9, 1], memoire: premier?.memoire,
            maintenant: depart.addingTimeInterval(0.2)
        )
        XCTAssertEqual(premier?.fenetre, 1)
        XCTAssertEqual(deuxieme?.fenetre, 2)
    }

    func testAppDevantSurUnAutreEcran_iconePasDevant() {
        XCTAssertFalse(CycleReunies.iconeDevant([1, 2], pid: 10, pidDevant: 10, premiereDeLApp: 9))
        XCTAssertTrue(CycleReunies.iconeDevant([1, 2], pid: 10, pidDevant: 10, premiereDeLApp: 2))
        XCTAssertFalse(CycleReunies.iconeDevant([1, 2], pid: 10, pidDevant: 11, premiereDeLApp: 2))
    }

    func testReduites_horsDuCycle() {
        let fenetres = (1 ... 3).map { Fenetre(id: $0, pid: 10, bundle: "app") }
        var contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: [fenetres[0]])
        contenu.reunies = [1: fenetres]
        contenu.reduites = [3]
        XCTAssertEqual(contenu.cycle(de: fenetres[0])?.map(\.id), [1, 2])
        contenu.reduites = [2, 3]
        XCTAssertNil(contenu.cycle(de: fenetres[0]))
    }

    func testDemandeAncienne_lEtatReelReprend() {
        let depart = Date(timeIntervalSince1970: 1000)
        let memoire = CycleReunies.Memoire(cle: cle, ordre: [1, 2, 3], demandee: 1, quand: depart)
        let choix = CycleReunies.suivante(
            [1, 2, 3], cle: cle, appDevant: true, ordreAffichees: [2], memoire: memoire,
            maintenant: depart.addingTimeInterval(CycleReunies.delaiDemande)
        )
        XCTAssertEqual(choix?.fenetre, 3)
    }

    func testAppDevantSansFenetreAffichee_laPlusRecente() {
        let choix = CycleReunies.suivante([2, 1], cle: cle, appDevant: true, ordreAffichees: [9], memoire: nil)
        XCTAssertEqual(choix?.fenetre, 2)
    }
}
