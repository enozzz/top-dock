import XCTest
@testable import TopDock

/// Bureau en miniature dont les fenêtres 10, 11 et 12 se recouvrent (12 posée sur l'écran) : la souris sur
/// l'aperçu les écarte (réglage), ou elles le sont toujours ; un groupe montré seul garde ses fenêtres en
/// place.
@MainActor
final class SuperpositionApercuTests: XCTestCase {
    private func monter(
        groupes: Groupes = Groupes(memoire: nil),
        _ reglage: (inout Reglages) -> Void = { _ in }
    ) throws -> (MontageApercus, ApercusVue) {
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let cadre12 = CGRect(x: 50300, y: 250, width: 900, height: 600)
        mt.fenetres.descriptions = mt.fenetres.descriptions.map { description in
            description.id == 12 ? Fabrique.description(12, pid: 2, cadre: cadre12) : description
        }
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            reglage(&$0)
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 11)
        return try (mt, XCTUnwrap(mt.apercus?.panel.vue))
    }

    private func rang(_ mt: MontageApercus, _ id: CGWindowID) throws -> Int {
        try XCTUnwrap(mt.apercus?.fenetres.firstIndex { $0.id == id })
    }

    private func seRecouvrent(_ images: [CGRect]) -> Bool {
        DeploiementApercus.seRecouvrent(images.filter { $0.width >= 1 && $0.height >= 1 })
    }

    func testSourisSurLeBureau_lesFenetresSEcartent_puisReviennent() throws {
        let (mt, vue) = try monter()
        let avant = try XCTUnwrap(vue.disposition)
        XCTAssertTrue(seRecouvrent(avant.images), "10 et 11 se recouvrent")
        let commun = try XCTUnwrap(avant.cadreCommun)
        vue.entrer(point: CGPoint(x: commun.midX, y: commun.minY + 2))
        let apres = try XCTUnwrap(vue.disposition)
        XCTAssertFalse(seRecouvrent(apres.images), "plus aucun recouvrement")
        for (rang, image) in apres.images.enumerated() where image.width >= 1 {
            XCTAssertTrue(commun.insetBy(dx: -0.5, dy: -0.5).contains(image), "dans le bureau")
            XCTAssertEqual(vue.calquesMiniatures[rang].cadre.frame, image, "le calque suit")
        }
        let rang11 = try rang(mt, 11)
        XCTAssertEqual(apres.images[rang11].midX, avant.images[rang11].midX, accuracy: 1, "11, visée, garde sa place")
        XCTAssertEqual(apres.images[rang11].midY, avant.images[rang11].midY, accuracy: 1)
        vue.sortir()
        XCTAssertEqual(vue.disposition?.images, avant.images, "souris partie : chacune à sa place")
    }

    func testDesLaPastille_ecarteesDesLOuverture_rienNeBougeEnEntrant() throws {
        // Un bureau seul : « tous » vaut « le sien ».
        for choix in [ReglagesApercus.EcartPastilles.sonBureau, .tous] {
            let (_, vue) = try monter {
                $0.apercusDistincts = true
                $0.apercusAutres.ecartPastilles = choix
            }
            let ouverture = try XCTUnwrap(vue.disposition)
            XCTAssertFalse(seRecouvrent(ouverture.images), "écartées sans la souris (\(choix))")
            let commun = try XCTUnwrap(ouverture.cadreCommun)
            vue.entrer(point: CGPoint(x: commun.midX, y: commun.minY + 2))
            XCTAssertEqual(vue.disposition?.images, ouverture.images, "la souris arrive : rien ne bouge")
            vue.sortir()
            XCTAssertEqual(vue.disposition?.images, ouverture.images)
        }
    }

    func testEcartCoupe_rienNeBouge() throws {
        let (_, vue) = try monter {
            $0.apercusDistincts = true
            $0.apercusAutres.ecarter = false
        }
        let avant = vue.disposition
        vue.entrer(point: CGPoint(x: vue.bounds.midX, y: 4))
        XCTAssertEqual(vue.disposition, avant)
    }

    func testGroupeDuBureau_unBloc_cadreExact() throws {
        let groupes = Groupes(memoire: nil)
        groupes.creer(
            [Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")],
            nom: "Travail"
        )
        let (mt, vue) = try monter(groupes: groupes)
        let (rang10, rang11, rang12) = try (rang(mt, 10), rang(mt, 11), rang(mt, 12))
        let avant = try XCTUnwrap(vue.disposition?.images)
        XCTAssertTrue(DeploiementApercus.recouvre(avant[rang10].union(avant[rang11]), avant[rang12]))
        vue.entrer(point: CGPoint(x: vue.bounds.midX, y: 4))
        let images = try XCTUnwrap(vue.disposition?.images)
        XCTAssertNotEqual(images, avant, "le bureau s'écarte")
        XCTAssertFalse(DeploiementApercus.recouvre(images[rang10].union(images[rang11]), images[rang12]), "d'un bloc")
        let echelle = images[rang10].width / avant[rang10].width
        XCTAssertEqual(images[rang11].width / avant[rang11].width, echelle, accuracy: 0.02, "même échelle")
        XCTAssertEqual(
            images[rang11].minX - images[rang10].minX,
            (avant[rang11].minX - avant[rang10].minX) * echelle,
            accuracy: 1.5,
            "place relative gardée"
        )
        XCTAssertEqual(
            images[rang11].minY - images[rang10].minY,
            (avant[rang11].minY - avant[rang10].minY) * echelle,
            accuracy: 1.5
        )
        let (groupe, cadre) = try XCTUnwrap(vue.miseEnValeur.cadres.first)
        XCTAssertEqual(cadre, images[rang10].union(images[rang11]), "contour exact du groupe")
        XCTAssertTrue(
            vue.miseEnValeur.contourDevant(groupe, miniatures: vue.calquesMiniatures.map(\.cadre)),
            "son contour par-dessus ses fenêtres"
        )
    }

    func testIconeDUnGroupe_toutLeGroupeDevant_saFenetreEnTete() throws {
        let groupes = Groupes(memoire: nil)
        groupes.creer(
            [Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")],
            nom: "Travail"
        )
        let (mt, vue) = try monter(groupes: groupes)
        let (rang10, rang11, rang12) = try (rang(mt, 10), rang(mt, 11), rang(mt, 12))
        XCTAssertEqual(vue.miniatureDevant, rang11, "la fenêtre de l'icône devant toutes")
        let plan = { (rang: Int) in vue.calquesMiniatures[rang].cadre.zPosition }
        XCTAssertGreaterThan(plan(rang11), plan(rang10), "son groupe juste dessous")
        XCTAssertGreaterThan(plan(rang10), plan(rang12), "les autres derrière")
        mt.quitterLogo()
        XCTAssertNil(vue.miniatureDevant, "icône quittée : chacune reprend sa place")
    }

    func testAperçuDUnGroupe_sesFenetresRestentEnPlace() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        try mt.survolerLogo(10)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let avant = vue.disposition
        XCTAssertNotNil(avant?.cadreCommun, "un cadre, ses fenêtres à leur place")
        vue.entrer(point: CGPoint(x: vue.bounds.midX, y: 4))
        XCTAssertEqual(vue.disposition, avant, "un groupe garde ses fenêtres à leur place relative")
    }

    func testFenetreDuLogo_resteChoisiePendantLeMaintien() throws {
        let attente = AttenteFactice()
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(attente: attente, groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        try mt.survolerLogo(11)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let rang11 = try rang(mt, 11)
        XCTAssertEqual(vue.marquee, rang11)
        // En entrant, la souris passe sur 10 : 11 reste choisie.
        let rang10 = try rang(mt, 10)
        let cadre10 = try XCTUnwrap(vue.disposition?.cellules[rang10])
        let point = CGPoint(x: cadre10.midX, y: cadre10.midY)
        vue.entrer(point: point)
        XCTAssertEqual(vue.survolee, rang11, "la fenêtre du logo reste choisie")
        XCTAssertEqual(vue.etatEcart.maintenue, rang11)
        vue.relacher()
        XCTAssertNil(vue.etatEcart.maintenue)
        XCTAssertEqual(vue.survolee, vue.rang(a: point), "après le maintien, celle sous la souris")
    }

    func testEntreeRepetee_rienNeBouge() throws {
        let (_, vue) = try monter()
        vue.entrer(point: CGPoint(x: vue.bounds.midX, y: 4))
        let (ancre, images) = (vue.etatEcart.ancre, vue.disposition?.images)
        vue.entrer(point: CGPoint(x: vue.bounds.minX + 2, y: 4))
        XCTAssertEqual(vue.etatEcart.ancre, ancre, "la fenêtre gardée ne change pas")
        XCTAssertEqual(vue.disposition?.images, images, "rien ne se réécarte")
    }
}
