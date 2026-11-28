import AppKit
import XCTest
@testable import TopDock

/// Raccourci « bureau voisin » de l'utilisateur, un bureau à la fois, l'arrivée attendue avant le
/// suivant (seul moyen mesuré qui emporte une fenêtre tenue). L'attente est injectée : rien ne tourne
/// en temps réel, sauf pour `AttenteBureau`.
@MainActor
final class BasculeEmporteeTests: XCTestCase {
    @MainActor
    private final class Essai {
        let clavier = ClavierFactice()
        let espaces: EspacesFactices
        var peutContinuer = true
        /// Appels de `peutContinuer` (un avant chaque pas).
        var verifications = 0
        /// L'arrivée se produit : sinon le raccourci reste sans effet.
        var arrive = true
        var fins: [FinEmportee] = []
        lazy var bascule: BasculeEmportee = {
            let bascule = BasculeEmportee(
                clavier: clavier,
                espaces: espaces,
                peutContinuer: { [unowned self] _ in
                    verifications += 1
                    return peutContinuer
                },
                attendreArrivee: { [unowned self] ecran, actif in espaces.lire().pour(ecran)?.actif != actif }
            )
            bascule.fin = { [unowned self] fin in fins.append(fin) }
            return bascule
        }()

        init(tous: [Bureau], actif: UInt64) {
            espaces = EspacesFactices(ecrans: [
                BureauxEcran(identifiant: "A", tous: tous, actif: actif),
                Fabrique.bureaux("B", [7, 8], actif: 7),
            ])
            let ids = tous.map(\.id)
            clavier.apresEnvoi = { [unowned self] raccourci in
                guard arrive, let actuel = espaces.lire().pour("A")?.actif, let rang = ids.firstIndex(of: actuel) else {
                    return
                }
                let droite = raccourci == clavier.lus.droite
                espaces.afficher(ids[rang + (droite ? 1 : -1)], ecran: "A")
            }
        }

        var actif: UInt64? {
            espaces.lire().pour("A")?.actif
        }
    }

    private func essai(_ ids: [UInt64] = [1, 2, 3, 4], actif: UInt64 = 1) -> Essai {
        let essai = Essai(tous: ids.map { Bureau(id: $0, genre: .utilisateur) }, actif: actif)
        addTeardownBlock { @MainActor in essai.bascule.arreter() }
        return essai
    }

    private func finir(_ essai: Essai) async {
        for _ in 0 ..< 200 where essai.fins.isEmpty {
            await Task.yield()
        }
        XCTAssertFalse(essai.bascule.enCours)
    }

    func testUnPasALaFois_jusquALaCible() async {
        let essai = essai()
        essai.bascule.aller(vers: 4, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes, Array(repeating: .droiteParDefaut, count: 3))
        XCTAssertEqual(essai.verifications, 3, "souris et bouton vérifiés avant chaque pas")
        XCTAssertEqual(essai.actif, 4)
        XCTAssertEqual(essai.fins, [.arrivee(bureau: 4, ecran: "A")])
        XCTAssertEqual(essai.clavier.relectures, 1, "raccourcis relus sur disque une fois pour tout l'emport")
    }

    /// Le repli de la bascule (raccourcis de l'utilisateur) relit le disque une fois par changement de
    /// bureau, pas une fois par touche envoyée.
    func testRepli_uneRelectureParChangement() {
        let clavier = ClavierFactice()
        let commutateur = CommutateurISS(clavier: clavier)
        commutateur.fleches(de: 0, vers: 3)
        XCTAssertEqual(clavier.envoyes.count, 3)
        XCTAssertEqual(clavier.relectures, 1)
    }

    func testVersLaGauche() async {
        let essai = essai(actif: 3)
        essai.bascule.aller(vers: 1, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes, [.gaucheParDefaut, .gaucheParDefaut])
    }

    func testBureauPleinEcranAuMilieu_traverse() async {
        let tous = [
            Bureau(id: 1, genre: .utilisateur),
            Bureau(id: 9, genre: .pleinEcran),
            Bureau(id: 2, genre: .utilisateur),
        ]
        let essai = Essai(tous: tous, actif: 1)
        essai.bascule.aller(vers: 2, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes.count, 2, "Ctrl + flèche passe aussi par le bureau plein écran")
        XCTAssertEqual(essai.actif, 2)
    }

    func testRaccourcisReaffectes_ceuxDeLUtilisateur() async {
        let essai = essai()
        let droite = Raccourci(touche: 124, modificateurs: [.maskControl, .maskAlternate])
        essai.clavier.lus = RaccourcisEspaces(gauche: .gaucheParDefaut, droite: droite)
        essai.bascule.aller(vers: 2, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes, [droite])
    }

    func testRaccourcisDesactives_rienNePart() async {
        let essai = essai()
        essai.clavier.lus = RaccourcisEspaces(gauche: .gaucheParDefaut, droite: nil)
        XCTAssertFalse(essai.bascule.disponible)
        essai.bascule.aller(vers: 3, ecran: "A")
        await finir(essai)
        XCTAssertTrue(essai.clavier.envoyes.isEmpty, "aucune touche vers l'app tenue")
        XCTAssertEqual(essai.fins, [.abandon])
    }

    func testSansEffet_unSeulEssaiParGlissement() async {
        let essai = essai()
        essai.arrive = false
        essai.bascule.aller(vers: 3, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes.count, 1)
        // Autre cible, même glissement : plus rien.
        essai.bascule.aller(vers: 2, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes.count, 1)
        XCTAssertEqual(essai.fins, [.abandon, .abandon])
        // Glissement suivant : on réessaie.
        essai.bascule.arreter()
        essai.arrive = true
        essai.fins.removeAll()
        essai.bascule.aller(vers: 2, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes.count, 2)
    }

    func testSourisPartieSurLAutreEcranApresLePremierPas_arret() async {
        let essai = essai()
        essai.clavier.apresEnvoi = { [unowned essai] _ in
            essai.espaces.afficher(2, ecran: "A")
            essai.peutContinuer = false // souris sur l'écran B
        }
        essai.bascule.aller(vers: 4, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes.count, 1)
        XCTAssertEqual(essai.fins, [.abandon])
    }

    func testBoutonRelacheApresLePremierPas_unSeulAppui() async {
        let essai = essai()
        var bouton = true
        let bascule = BasculeEmportee(
            clavier: essai.clavier,
            espaces: essai.espaces,
            peutContinuer: { _ in bouton },
            attendreArrivee: { ecran, actif in
                bouton = false
                return essai.espaces.lire().pour(ecran)?.actif != actif
            }
        )
        var fins: [FinEmportee] = []
        bascule.fin = { fins.append($0) }
        bascule.aller(vers: 4, ecran: "A")
        for _ in 0 ..< 200 where fins.isEmpty {
            await Task.yield()
        }
        XCTAssertEqual(essai.clavier.envoyes.count, 1)
        XCTAssertEqual(fins, [.abandon])
    }

    func testDejaLa_arriveeSansAppui() async {
        let essai = essai()
        essai.bascule.aller(vers: 1, ecran: "A")
        await finir(essai)
        XCTAssertTrue(essai.clavier.envoyes.isEmpty)
        XCTAssertEqual(essai.fins, [.arrivee(bureau: 1, ecran: "A")])
    }

    func testDerniereDemandeLEmporte() async {
        let essai = essai()
        essai.bascule.aller(vers: 4, ecran: "A")
        essai.bascule.aller(vers: 2, ecran: "A")
        await finir(essai)
        XCTAssertEqual(essai.clavier.envoyes.count, 1)
        XCTAssertEqual(essai.actif, 2)
    }

    func testArreter_plusRienNiAucuneFin() async {
        let essai = essai()
        essai.bascule.aller(vers: 3, ecran: "A")
        essai.bascule.arreter()
        for _ in 0 ..< 50 {
            await Task.yield()
        }
        XCTAssertTrue(essai.clavier.envoyes.isEmpty)
        XCTAssertTrue(essai.fins.isEmpty)
        XCTAssertFalse(essai.bascule.enCours)
    }

    // MARK: - Attente réveillée par macOS

    func testAttente_reveilleeParLeChangementDeBureau() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let attente = AttenteBureau(espaces: espaces, attenteMax: .seconds(60), secours: .seconds(30))
        let debut = ContinuousClock.now
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            espaces.afficher(2, ecran: "A")
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        }
        let arrive = await attente.attendre(ecran: "A", depuis: 1)
        XCTAssertTrue(arrive)
        XCTAssertLessThan(ContinuousClock.now - debut, .seconds(10), "sans attendre la lecture de secours")
    }

    func testAttente_annulee_reveilleeToutDeSuite() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let attente = AttenteBureau(espaces: espaces, attenteMax: .seconds(60), secours: .seconds(30))
        let debut = ContinuousClock.now
        let tache = Task { @MainActor in await attente.attendre(ecran: "A", depuis: 1) }
        try? await Task.sleep(for: .milliseconds(20))
        tache.cancel()
        let arrive = await tache.value
        XCTAssertFalse(arrive)
        XCTAssertLessThan(ContinuousClock.now - debut, .seconds(10), "sans attendre la lecture de secours")
    }

    func testReveil_avantLAttente_neDortPas() async {
        let reveil = Reveil()
        reveil.reveiller()
        reveil.reveiller()
        await reveil.attendre()
    }

    func testAttente_secoursPuisDelaiDepasse() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let attente = AttenteBureau(espaces: espaces, attenteMax: .milliseconds(60), secours: .milliseconds(10))
        let arrive = await attente.attendre(ecran: "A", depuis: 1)
        XCTAssertFalse(arrive)
    }
}
