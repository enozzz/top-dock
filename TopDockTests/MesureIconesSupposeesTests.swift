import XCTest
@testable import TopDock

/// Icônes supposées sur toute la largeur (une mesure trouve des « icônes » jusqu'à la limite : leur bord est
/// inconnu). En mode fondu, la barre reste à sa place, posée sur les vraies icônes : la mesure suivante touche la
/// barre, et la largeur supposée doit céder à la nouvelle supposition, même plus étroite. Constaté : « icônes sur
/// 2560 » sur un écran de 2560 pt pendant des heures, gardées d'un lancement à l'autre ; le survol du côté des icônes
/// ne dégageait plus rien (il n'y avait plus de place entre les menus et des icônes supposées partout).
@MainActor
final class MesureIconesSupposeesTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)
    /// Barre fondue posée sur les vraies icônes (de 1760 à 2560), et le bout droit de sa zone, seul montré à la
    /// sonde (`cadreSonde`).
    private let barre: ClosedRange<CGFloat> = 809 ... 1891
    private let bout = CGRect(x: 1867, y: 0, width: 24, height: 24)
    /// Place au repos de la barre quand elle recouvre les icônes exprès (pas donnée à la sonde).
    private var repos: CGRect {
        CGRect(x: barre.lowerBound, y: 0, width: barre.upperBound - barre.lowerBound, height: 24)
    }

    private func service(_ accessibilite: AccessibiliteFactice, memoire: MemoireIcones = .aucune) -> MiseEnPage {
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand]),
            evenements: Evenements(),
            // Temps arrêté : une marche longue ne s'arrête pas au plafond de durée sur une machine chargée.
            horloge: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        service.memoireIcones = memoire
        service.icones.sondesMax = 400
        return service
    }

    /// L'accessibilité ne lit rien entre les menus et les icônes : ces points comptent comme des icônes (mieux vaut
    /// une de trop qu'une recouverte), jusqu'à la limite. Toute la largeur est réservée, sans être retenue.
    private func supposerToute(_ service: MiseEnPage, _ accessibilite: AccessibiliteFactice) {
        accessibilite.icones = 1760 ... 2560
        accessibilite.rien = 0 ... 1759
        service.mesurerIcones()
        XCTAssertEqual(service.debutIcones["GRAND"], 2560, "toute la largeur, bord inconnu")
        XCTAssertTrue(service.icones.supposees.contains("GRAND"))
        XCTAssertTrue(service.lignesSonde.contains("Icônes supposées GRAND : 2560 pt, bord inconnu"))
        accessibilite.rien = nil
    }

    func testToutesSupposees_barreFondueSurLesIcones_laSuppositionCede() {
        let accessibilite = AccessibiliteFactice()
        let service = service(accessibilite)
        supposerToute(service, accessibilite)
        // La barre, fondue, reste posée sur les icônes : la sonde touche son bout droit.
        accessibilite.notrePanneau = barre
        service.cadresBarres = { [self.bout] }
        for _ in 0 ..< 3 {
            service.mesurerIcones()
        }
        XCTAssertEqual(
            service.debutIcones["GRAND"] ?? 0,
            2560 - bout.minX + MesureIcones.marge,
            accuracy: 1,
            "icônes supposées jusqu'au bout de la barre, plus sur toute la largeur"
        )
        XCTAssertTrue(service.icones.supposees.contains("GRAND"))
    }

    /// Accessibilité lente : quelques sondes par mesure, chacune reprise là où la précédente s'est arrêtée. La
    /// marche finit par toucher le bout de la barre : même conclusion.
    func testToutesSupposees_peuDeSondesParMesure_laSuppositionCede() {
        let accessibilite = AccessibiliteFactice()
        let service = service(accessibilite)
        supposerToute(service, accessibilite)
        accessibilite.notrePanneau = barre
        service.cadresBarres = { [self.bout] }
        service.icones.sondesMax = 4
        for _ in 0 ..< 200 where service.debutIcones["GRAND"] == 2560 {
            service.mesurerIcones()
        }
        XCTAssertLessThan(service.debutIcones["GRAND"] ?? 2560, 800, "plus de largeur entière")
    }

    /// Une largeur supposée n'est pas gardée pour le lancement suivant : seule une vraie mesure l'est.
    func testLargeurSupposee_pasGardee() {
        let accessibilite = AccessibiliteFactice()
        var gardees: [String: CGFloat] = [:]
        let service = service(accessibilite, memoire: MemoireIcones(lire: { gardees }, ecrire: { gardees = $0 }))
        supposerToute(service, accessibilite)
        XCTAssertNil(gardees["GRAND"], "toute la largeur supposée : rien de gardé")
        // Vraie mesure, barre partie : gardée.
        service.mesurerIcones()
        XCTAssertFalse(service.icones.supposees.contains("GRAND"))
        XCTAssertEqual(gardees["GRAND"] ?? 0, 2560 - 1760 + MesureIcones.marge, accuracy: 4)
    }

    /// Réglage « Top Dock peut recouvrir les icônes » : la barre qui les recouvre exprès n'est pas donnée à la sonde
    /// (`cadresHorsSurvol`), qui tombe sur sa fenêtre juste après des icônes. Supposées sur toute la largeur, elles
    /// le sont désormais jusqu'à la fenêtre, et ne bougent plus ensuite.
    func testToutesSupposees_barreQuiRecouvreExpres_supposeesJusquALaFenetre() {
        let accessibilite = AccessibiliteFactice()
        let service = service(accessibilite)
        supposerToute(service, accessibilite)
        accessibilite.notrePanneau = barre
        service.cadresBarres = { [] }
        service.cadresRecouvrants = { ["GRAND": self.repos] }
        service.mesurerIcones()
        let attendue = 2560 - barre.upperBound + MesureIcones.marge
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, attendue, accuracy: 16, "jusqu'à la fenêtre")
        XCTAssertTrue(service.icones.supposees.contains("GRAND"), "toujours supposées")
        let apres = service.debutIcones["GRAND"]
        for _ in 0 ..< 3 {
            service.mesurerIcones()
        }
        XCTAssertEqual(service.debutIcones["GRAND"], apres, "plus rien ne bouge tant que la fenêtre les cache")
    }

    /// Pendant un survol, la barre étendue n'est pas une barre au repos : rien n'est supposé sous elle.
    func testToutesSupposees_pendantUnSurvol_rienNeChange() {
        let accessibilite = AccessibiliteFactice()
        let service = service(accessibilite)
        supposerToute(service, accessibilite)
        accessibilite.notrePanneau = barre
        service.cadresBarres = { nil }
        service.mesurerIcones()
        XCTAssertEqual(service.debutIcones["GRAND"], 2560)
    }

    /// Une mesure faite pendant un survol ne conclut rien ; les suivantes, peu de sondes chacune, repartent quand même
    /// de la droite et finissent par toucher la fenêtre juste après des icônes. Constaté : reparties depuis la largeur
    /// entière (le bord gauche de l'écran), elles cherchaient la première icône vers la droite à travers les menus et
    /// la fenêtre de la barre, s'arrêtaient au plafond dans la fenêtre, et la reprise, tombée d'abord sur la fenêtre,
    /// ne concluait rien et renvoyait la suivante au bord gauche : des heures sans que la largeur cède.
    func testToutesSupposees_survolPuisPeuDeSondes_laSuppositionCede() {
        let accessibilite = AccessibiliteFactice()
        let service = service(accessibilite)
        supposerToute(service, accessibilite)
        accessibilite.notrePanneau = barre
        service.cadresBarres = { nil }
        service.mesurerIcones()
        XCTAssertEqual(service.debutIcones["GRAND"], 2560, "pendant le survol, rien ne change")
        // Au repos, la barre recouvre les icônes exprès (pas donnée à la sonde), et l'accessibilité répond lentement.
        service.cadresBarres = { [] }
        service.cadresRecouvrants = { ["GRAND": self.repos] }
        service.icones.sondesMax = 18
        // Mission Control affiché le temps d'une mesure : elle n'est pas comptée.
        accessibilite.missionControl = 0 ... 2560
        service.mesurerIcones()
        accessibilite.missionControl = nil
        service.mesurerIcones()
        XCTAssertTrue(
            service.lignesSonde.contains { $0.hasPrefix("Sonde des icônes GRAND : de 2552 à") },
            "repartie de la droite : \(service.lignesSonde)"
        )
        for _ in 0 ..< 200 where service.debutIcones["GRAND"] == 2560 {
            service.mesurerIcones()
        }
        let attendue = 2560 - barre.upperBound + MesureIcones.marge
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, attendue, accuracy: 16, "jusqu'à la fenêtre")
        XCTAssertTrue(service.icones.supposees.contains("GRAND"))
    }

    /// Juste après un clic, la barre garde un temps sa disposition étendue, survol fini : la fenêtre trouvée après des
    /// icônes est au-delà de sa place au repos, et rien n'en est déduit (supposées jusque-là, les icônes ne seraient
    /// plus recouvertes une fois la barre revenue : le survol ne dégagerait plus rien, et la largeur ne céderait plus).
    func testToutesSupposees_fenetreEncoreEtendueApresUnClic_rienDeSuppose() {
        let accessibilite = AccessibiliteFactice()
        let service = service(accessibilite)
        supposerToute(service, accessibilite)
        service.cadresBarres = { [] }
        service.cadresRecouvrants = { ["GRAND": self.repos] }
        accessibilite.notrePanneau = barre.lowerBound ... 2100
        service.mesurerIcones()
        XCTAssertEqual(service.debutIcones["GRAND"], 2560, "fenêtre étendue : rien de supposé")
        // La barre revient à sa place : supposées jusqu'à elle.
        accessibilite.notrePanneau = barre
        service.mesurerIcones()
        let attendue = 2560 - barre.upperBound + MesureIcones.marge
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, attendue, accuracy: 16, "jusqu'à la place au repos")
    }

    /// Seules des icônes supposées sur toute la largeur cèdent : une vraie mesure ne baisse pas parce qu'une barre
    /// touche des icônes plus à droite (elles peuvent continuer dessous).
    func testVraieMesure_pasBaisseeParUneBarreTouchee() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1760 ... 2560
        let service = service(accessibilite)
        service.mesurerIcones()
        let vraie = service.debutIcones["GRAND"] ?? 0
        XCTAssertEqual(vraie, 2560 - 1760 + MesureIcones.marge, accuracy: 4)
        // Icônes réelles plus étroites, une barre posée sur leur début.
        accessibilite.icones = 2000 ... 2560
        accessibilite.notrePanneau = 1950 ... 2100
        service.cadresBarres = { [CGRect(x: 1950, y: 0, width: 150, height: 24)] }
        for _ in 0 ..< 3 {
            service.mesurerIcones()
        }
        XCTAssertEqual(service.debutIcones["GRAND"], vraie, "jamais moins que la vraie, sans la voir")
    }
}
