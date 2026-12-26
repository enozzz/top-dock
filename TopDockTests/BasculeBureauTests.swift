import XCTest
@testable import TopDock

@MainActor
final class BasculeBureauTests: XCTestCase {
    private let reglagesRapides = BasculeBureau.Reglages(
        intervalleMin: .milliseconds(40),
        delaiVerification: .milliseconds(40),
        delaiStabilite: .milliseconds(5),
        essaisMax: 3,
        dureePrevisionFleches: .seconds(1)
    )

    private let ecrans = EcransFactices(ecrans: [Fabrique.ecran("A"), Fabrique.ecran("B", x: 1920)])

    /// `attente` : les délais (report, vérification, stabilité) et l'horloge ne passent qu'avec `avancer`.
    private func bascule(
        _ commutateur: CommutateurFactice,
        _ espaces: EspacesFactices,
        attente: AttenteFactice = AttenteFactice()
    ) -> BasculeBureau {
        let debut = ContinuousClock.now
        let bascule = BasculeBureau(
            commutateur: commutateur,
            espaces: espaces,
            ecrans: ecrans,
            reglages: reglagesRapides,
            dormir: { try await attente.attendre($0) },
            maintenant: { debut + attente.ecoule }
        )
        bascule.demarrer()
        addTeardownBlock { @MainActor in bascule.arreter() }
        return bascule
    }

    /// Le bureau affiché suit chaque envoi.
    private func suivre(_ commutateur: CommutateurFactice, _ espaces: EspacesFactices, ecran: String = "A") {
        commutateur.apresEnvoi = { index in
            if let bureau = espaces.lire().pour(ecran)?.tous[index].id {
                espaces.afficher(bureau, ecran: ecran)
            }
        }
    }

    func testEnvoieLIndexParmiTousLesBureauxDeLEcranVise() {
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [BureauxEcran(
            identifiant: "A",
            tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 9, genre: .pleinEcran),
                Bureau(id: 5, genre: .utilisateur),
            ],
            actif: 1
        )])
        bascule(commutateur, espaces).aller(vers: 5, ecran: "A")
        XCTAssertEqual(commutateur.envois, [2])
        XCTAssertEqual(commutateur.ecransVises, ["A"], "l'écran visé, pas celui sous la souris")
    }

    func testBureauInconnuIgnore() {
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        bascule(commutateur, espaces).aller(vers: 42, ecran: "A")
        XCTAssertTrue(commutateur.envois.isEmpty)
    }

    func testSurvolRapide_auPlusUnChangementParIntervalle_etLesBureauxTraversesSontSautes() async {
        let attente = AttenteFactice()
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1)])
        suivre(commutateur, espaces)
        let service = bascule(commutateur, espaces, attente: attente)

        service.aller(vers: 2, ecran: "A")
        service.aller(vers: 3, ecran: "A")
        service.aller(vers: 4, ecran: "A")
        XCTAssertEqual(commutateur.envois, [1])

        await attente.avancer(.milliseconds(30))
        XCTAssertEqual(commutateur.envois, [1], "pas avant l'intervalle")
        await attente.avancer(.milliseconds(90))
        XCTAssertEqual(commutateur.envois, [1, 3], "le bureau 3, seulement traversé, est sauté")
    }

    func testDemandeInvalidePendantUnReport_lEnvoiDiffereNePartPasVersLAncienneCible() async {
        let attente = AttenteFactice()
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 1)])
        suivre(commutateur, espaces)
        let service = bascule(commutateur, espaces, attente: attente)
        service.aller(vers: 2, ecran: "A")
        service.aller(vers: 3, ecran: "A")
        service.aller(vers: 42, ecran: "A")
        await attente.avancer(.milliseconds(120))
        XCTAssertEqual(commutateur.envois, [1])
        // Contrôle : le report a bien été attendu, et plus rien n'attend.
        XCTAssertTrue(attente.demandees.contains(.milliseconds(40)))
        XCTAssertEqual(attente.enCours, 0)
    }

    func testDejaLa_neRetardePasLaDemandeSuivante() {
        let commutateur = CommutateurFactice()
        commutateur.resultat = .dejaLa
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let service = bascule(commutateur, espaces)
        service.aller(vers: 1, ecran: "A")
        commutateur.resultat = .envoye
        service.aller(vers: 2, ecran: "A")
        XCTAssertEqual(commutateur.envois, [0, 1], "pas d'attente : rien n'était parti")
    }

    /// Un changement envoyé est annoncé aussitôt avec les bureaux de son écran ; rien quand rien ne part.
    func testEnvoi_annonceAvecLesBureauxDeLEcran() {
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [
            Fabrique.bureaux("A", [1, 2], actif: 1),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ])
        let service = bascule(commutateur, espaces)
        var annonces: [(UInt64, Set<UInt64>)] = []
        service.envoye = { annonces.append(($0, $1)) }
        service.aller(vers: 2, ecran: "A")
        XCTAssertEqual(annonces.map(\.0), [2])
        XCTAssertEqual(annonces.first?.1, [1, 2])
        commutateur.resultat = .dejaLa
        service.aller(vers: 8, ecran: "B")
        XCTAssertEqual(annonces.count, 1, "déjà là : rien d'annoncé")
    }

    func testHorsBornes_pasDeRepliCtrlFleche() {
        let commutateur = CommutateurFactice()
        commutateur.resultat = .horsBornes
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        bascule(commutateur, espaces).aller(vers: 2, ecran: "A")
        XCTAssertTrue(commutateur.fleches.isEmpty)
    }

    func testChangementIgnoreParMacOS_renvoyePuisRepliApresLeDernierEssai() async {
        let attente = AttenteFactice()
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let service = bascule(commutateur, espaces, attente: attente)
        var annonces: [UInt64] = []
        service.envoye = { cible, _ in annonces.append(cible) }
        service.aller(vers: 2, ecran: "A")

        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(commutateur.envois, [1, 1, 1])
        XCTAssertEqual(annonces, [2, 2, 2, 2], "envoi, deux renvois et repli, chacun annoncé")
        XCTAssertEqual(commutateur.oublis, 2)
        XCTAssertEqual(commutateur.fleches.map(\.0), [0])
        XCTAssertEqual(commutateur.fleches.map(\.1), [1])
    }

    func testPasDeRenvoiQuandLeBureauEstArrive() async {
        let attente = AttenteFactice()
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        suivre(commutateur, espaces)
        bascule(commutateur, espaces, attente: attente).aller(vers: 2, ecran: "A")

        await attente.avancer(.milliseconds(150))
        XCTAssertEqual(commutateur.envois, [1])
        XCTAssertEqual(commutateur.oublis, 0)
        // Contrôle : la vérification a eu lieu (délai, puis lectures de stabilité), et plus rien n'attend.
        XCTAssertEqual(attente.demandees, [.milliseconds(40), .milliseconds(5)])
        XCTAssertEqual(attente.enCours, 0)
    }

    func testUneNouvelleDemandeArreteLesRenvoisDeLAncienne() async {
        let attente = AttenteFactice()
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 1)])
        let service = bascule(commutateur, espaces, attente: attente)
        service.aller(vers: 2, ecran: "A")
        await attente.avancer(.milliseconds(50))
        espaces.afficher(3, ecran: "A")
        service.aller(vers: 3, ecran: "A")
        XCTAssertEqual(commutateur.envois.last, 2, "contrôle : la nouvelle demande part")
        let avant = commutateur.envois.count
        await attente.avancer(.milliseconds(200))
        XCTAssertFalse(commutateur.envois.dropFirst(avant).contains(1), "plus de renvoi vers le bureau 2")
        XCTAssertEqual(attente.enCours, 0, "contrôle : vérifications finies")
    }

    func testArreterPendantUnReportOuUneVerification_plusAucunEnvoi() async {
        let attente = AttenteFactice()
        let commutateur = CommutateurFactice()
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 1)])
        let service = bascule(commutateur, espaces, attente: attente)
        service.aller(vers: 2, ecran: "A")
        service.aller(vers: 3, ecran: "A")
        // Report et vérification en cours d'attente quand le service s'arrête.
        await attente.laisserTourner()
        XCTAssertEqual(attente.enCours, 2)
        service.arreter()
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(commutateur.envois, [1])
        XCTAssertTrue(commutateur.fleches.isEmpty)
        XCTAssertEqual(attente.enCours, 0, "contrôle : les deux attentes sont annulées")
    }

    func testSansChangementInstantane_repliCtrlFleche() {
        let commutateur = CommutateurFactice()
        commutateur.disponible = false
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 3)])
        bascule(commutateur, espaces).aller(vers: 1, ecran: "A")
        XCTAssertTrue(commutateur.envois.isEmpty)
        XCTAssertEqual(commutateur.fleches.map(\.0), [2])
        XCTAssertEqual(commutateur.fleches.map(\.1), [0])
    }

    func testAccessibiliteAccordeeEnCoursDeRoute_lInstantaneEstReprisSansRedemarrer() {
        let commutateur = CommutateurFactice()
        commutateur.disponible = false
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 1)])
        let service = bascule(commutateur, espaces)
        XCTAssertFalse(service.instantane)
        commutateur.disponible = true
        service.aller(vers: 3, ecran: "A")
        XCTAssertTrue(service.instantane)
        XCTAssertEqual(commutateur.envois, [2], "ISS, pas Ctrl + flèche")
        XCTAssertTrue(commutateur.fleches.isEmpty)
    }

    func testRepliSurUnSurvolRapide_laSommeDesPasEstLaBonne() async {
        let attente = AttenteFactice()
        let commutateur = CommutateurFactice()
        commutateur.disponible = false
        // macOS anime : le bureau affiché ne change pas pendant le test.
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1)])
        let service = bascule(commutateur, espaces, attente: attente)
        service.aller(vers: 3, ecran: "A")
        await attente.avancer(.milliseconds(60))
        service.aller(vers: 4, ecran: "A")
        let pas = commutateur.fleches.map { $0.1 - $0.0 }.reduce(0, +)
        XCTAssertEqual(pas, 3, "du bureau 1 au bureau 4, sans dépasser")
    }

    func testEchecDEnvoi_repliCtrlFleche() {
        let commutateur = CommutateurFactice()
        commutateur.resultat = .echec
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)])
        let service = bascule(commutateur, espaces)
        var annonces: [UInt64] = []
        service.envoye = { cible, _ in annonces.append(cible) }
        service.aller(vers: 2, ecran: "A")
        XCTAssertEqual(commutateur.fleches.count, 1)
        XCTAssertEqual(annonces, [2], "repli annoncé")
    }

    /// macOS applique Ctrl + flèche à l'écran sous la souris : partie sur un autre, rien n'est envoyé.
    func testRepli_sourisSurUnAutreEcran_rienNEstEnvoye() {
        let commutateur = CommutateurFactice()
        commutateur.resultat = .echec
        let espaces = EspacesFactices(ecrans: [
            Fabrique.bureaux("A", [1, 2], actif: 1),
            Fabrique.bureaux("B", [3, 4], actif: 3),
        ])
        let service = bascule(commutateur, espaces)
        var annonces: [UInt64] = []
        var notes: [String] = []
        service.envoye = { cible, _ in annonces.append(cible) }
        service.journal = { notes.append($0) }
        ecrans.souris = CGPoint(x: 2000, y: 500)
        service.aller(vers: 2, ecran: "A")
        XCTAssertTrue(commutateur.fleches.isEmpty)
        XCTAssertTrue(annonces.isEmpty)
        XCTAssertEqual(notes, ["repli Ctrl + flèche abandonné : souris sur l'écran B, pas sur A"])
        ecrans.souris = CGPoint(x: 500, y: 500)
        service.aller(vers: 2, ecran: "A")
        XCTAssertEqual(commutateur.fleches.count, 1)
        XCTAssertEqual(annonces, [2])
    }

    /// Écrans empilés : la souris collée en haut de celui du bas est à l'ordonnée où commence celui du dessus.
    func testRepli_ecransEmpiles_sourisEnHautDuBas_envoye() {
        let commutateur = CommutateurFactice()
        commutateur.resultat = .echec
        let bas = ecrans.ecrans[0]
        let dessus = Ecran(
            identifiant: "H",
            cadre: bas.cadre.offsetBy(dx: 0, dy: bas.cadre.height),
            cadreHaut: bas.cadreHaut.offsetBy(dx: 0, dy: -bas.cadre.height),
            hauteurBarreMenus: 24
        )
        ecrans.ecrans = [dessus, bas]
        let service = bascule(commutateur, EspacesFactices(ecrans: [
            Fabrique.bureaux(bas.identifiant, [1, 2], actif: 1),
            Fabrique.bureaux("H", [3, 4], actif: 3),
        ]))
        ecrans.souris = CGPoint(x: bas.cadre.midX, y: bas.cadre.maxY)
        service.aller(vers: 2, ecran: bas.identifiant)
        XCTAssertEqual(commutateur.fleches.count, 1)
    }
}
