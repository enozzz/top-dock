import XCTest
@testable import TopDock

/// Confirmation par maintien (fonction pure) : poubelle, dupliquer et cisaille ne s'arment qu'après un
/// maintien ; un passage ne les arme jamais.
final class ChargementCibleTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    private func instant(_ secondes: TimeInterval) -> Date {
        t0.addingTimeInterval(secondes)
    }

    func testPassageRapide_jamaisArmee() {
        var chargement = ChargementCible()
        // 2 pt toutes les 10 ms (200 pt/s) au-dessus de la poubelle, pendant 1 s.
        for pas in 0 ... 100 {
            let etat = chargement.suivre(
                .poubelle,
                curseurDedans: true,
                dansLaPastille: true,
                point: CGPoint(x: CGFloat(pas) * 2, y: 10),
                a: instant(Double(pas) * 0.01)
            )
            XCTAssertNil(etat.genreArme, "passage à \(pas)")
        }
    }

    func testCurseurArreteSurLIcone_voieRapide() {
        var chargement = ChargementCible()
        chargement.suivre(
            .poubelle,
            curseurDedans: true,
            dansLaPastille: true,
            point: CGPoint(x: 0, y: 10),
            a: instant(0)
        )
        chargement.suivre(
            .poubelle,
            curseurDedans: true,
            dansLaPastille: true,
            point: CGPoint(x: 20, y: 10),
            a: instant(0.02)
        )
        XCTAssertNil(chargement.etat(a: instant(0.16)).genreArme, "0,14 s après l'arrêt : pas encore")
        XCTAssertEqual(chargement.etat(a: instant(0.18)), .armee(.poubelle), "0,15 s après l'arrêt")
    }

    func testLogoSeulSurLaCible_maintienDeBase() {
        var chargement = ChargementCible()
        chargement.suivre(
            .poubelle,
            curseurDedans: false,
            dansLaPastille: true,
            point: CGPoint(x: 0, y: 10),
            a: instant(0)
        )
        XCTAssertNil(chargement.etat(a: instant(0.5)).genreArme)
        XCTAssertEqual(chargement.etat(a: instant(0.4)).progression(a: instant(0.4)), 0.5, accuracy: 0.01)
        XCTAssertEqual(chargement.etat(a: instant(0.8)), .armee(.poubelle))
    }

    func testSourisHorsDeLaPastille_aucunChargement() {
        var chargement = ChargementCible()
        let etat = chargement.suivre(.poubelle, curseurDedans: true, dansLaPastille: false, point: .zero, a: instant(0))
        XCTAssertEqual(etat, .aucun)
        XCTAssertEqual(chargement.etat(a: instant(5)), .aucun, "même longtemps")
    }

    func testSortiePuisRetour_leChargementRepartDeZero() {
        var chargement = ChargementCible()
        chargement.suivre(.poubelle, curseurDedans: false, dansLaPastille: true, point: .zero, a: instant(0))
        chargement.suivre(nil, curseurDedans: false, dansLaPastille: true, point: CGPoint(x: 1, y: 0), a: instant(0.6))
        chargement.suivre(
            .poubelle,
            curseurDedans: false,
            dansLaPastille: true,
            point: CGPoint(x: 2, y: 0),
            a: instant(0.7)
        )
        XCTAssertNil(chargement.etat(a: instant(1.2)).genreArme, "0,5 s depuis le retour")
        XCTAssertEqual(chargement.etat(a: instant(1.5)), .armee(.poubelle))
    }

    func testRapideDansLaZone_leChargementRepartDeZero() {
        var chargement = ChargementCible()
        chargement.suivre(.dupliquer, curseurDedans: false, dansLaPastille: true, point: .zero, a: instant(0))
        // Un mouvement vif dans la zone à 0,6 s (30 pt en 10 ms) : tout repart.
        chargement.suivre(.dupliquer, curseurDedans: false, dansLaPastille: true, point: .zero, a: instant(0.59))
        chargement.suivre(
            .dupliquer,
            curseurDedans: false,
            dansLaPastille: true,
            point: CGPoint(x: 30, y: 0),
            a: instant(0.6)
        )
        XCTAssertNil(chargement.etat(a: instant(1)).genreArme)
        XCTAssertEqual(chargement.etat(a: instant(1.4)), .armee(.dupliquer))
    }

    /// Vers la pastille de gauche en longeant « dupliquer » : vite, puis hors de la pastille.
    func testVersLaPastilleDeGauche_enLongeantDupliquer_jamaisArmee() {
        var chargement = ChargementCible()
        for pas in 0 ... 20 {
            let x = 100 - CGFloat(pas) * 6
            let etat = chargement.suivre(
                x < 30 ? .dupliquer : nil,
                curseurDedans: x < 30 && x > 4,
                dansLaPastille: x > 0,
                point: CGPoint(x: x, y: 10),
                a: instant(Double(pas) * 0.016)
            )
            XCTAssertNil(etat.genreArme)
        }
        XCTAssertEqual(chargement.etat(a: instant(3)), .aucun, "sortie de la pastille : rien ne charge")
    }

    func testSortirDuGroupe_sansMaintien() {
        XCTAssertFalse(GenreCible.sortir.demandeMaintien)
        XCTAssertTrue([GenreCible.poubelle, .dupliquer, .cisaille].allSatisfy(\.demandeMaintien))
    }
}

/// Dans la barre : lâcher avant l'armement ne fait rien ; la cible armée agit au relâchement ; anneau et
/// diagnostic.
@MainActor
final class ConfirmationMaintienBarreTests: BancGeste {
    func testLacherAvantLArmement_rien_puisArmeeAuMaintien_fermee() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "en chargement")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2), .poubelle, "l'anneau se remplit")
        let fantome = try XCTUnwrap(mt.barres.ligneFantome())
        XCTAssertTrue(fantome.contains("; chargement poubelle "), fantome)
        tenirSurLaCible(poubelle)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle), "armée")
        XCTAssertTrue(try XCTUnwrap(mt.barres.ligneFantome()).hasSuffix("; poubelle armée"))
        XCTAssertEqual(annonces.last, "Relâcher pour fermer")
        relacher(poubelle)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: 1)])
    }

    func testPassageRapideSurLaPoubelle_puisLacheAilleurs_rien() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        // Traversée vive de la poubelle (20 pt toutes les 10 ms), puis retour hors des cibles.
        for dx in stride(from: CGFloat(-40), through: 40, by: 20) {
            horloge.date = horloge.date.addingTimeInterval(0.01)
            _ = interception.simuler(.glisse, en: vers(poubelle, dx: dx))
            XCTAssertNotEqual(mt.barres.geste.cible, .cible(.poubelle))
        }
        let neutre = vers(depart, dy: 80)
        _ = interception.simuler(.glisse, en: neutre)
        relacher(neutre)
        await attente.avancer(.seconds(1))
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    func testEchap_videLAnneau() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        echap.appuyer()
        XCTAssertEqual(mt.barres.geste.etatChargement, .aucun)
        XCTAssertNil(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2))
    }

    func testReduireLesAnimations_lAnneauSeRemplitQuandMeme() throws {
        let mt = monter()
        mt.apparence.animationsReduites = true
        mt.barres.rafraichir(force: true)
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2), .poubelle)
        tenirSurLaCible(poubelle)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle))
    }
}
