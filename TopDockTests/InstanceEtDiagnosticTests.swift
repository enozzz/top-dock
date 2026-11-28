import XCTest
@testable import TopDock

/// Demandes rapprochées du diagnostic : regroupées, jamais perdues.
@MainActor
final class RegroupementDemandesTests: XCTestCase {
    private var maintenant = Date(timeIntervalSinceReferenceDate: 1000)
    private var reponses: [[String?]] = []

    private func regroupement(ecart: TimeInterval = 0.5) -> RegroupementDemandes {
        RegroupementDemandes(
            ecart: ecart,
            horloge: { [unowned self] in maintenant },
            repondre: { [unowned self] jetons in reponses.append(jetons) }
        )
    }

    func testDemandeIsolee_reponseImmediate() {
        let regroupement = regroupement()
        regroupement.demander("a")
        maintenant += 0.6
        regroupement.demander("b")
        XCTAssertEqual(reponses, [["a"], ["b"]])
        XCTAssertFalse(regroupement.reponsePrevue)
    }

    func testDemandesRapprochees_uneSeuleReponseALaFinDeLaFenetre() {
        let regroupement = regroupement()
        regroupement.demander("a")
        maintenant += 0.1
        regroupement.demander("b")
        maintenant += 0.1
        regroupement.demander("c")
        XCTAssertEqual(reponses, [["a"]], "pas plus d'une réponse par 0,5 s")
        XCTAssertTrue(regroupement.reponsePrevue, "les demandes ne sont pas ignorées")
        maintenant += 0.3
        regroupement.finDeFenetre()
        XCTAssertEqual(reponses, [["a"], ["b", "c"]])
        // La fenêtre repart de cette réponse.
        maintenant += 0.1
        regroupement.demander("d")
        XCTAssertEqual(reponses.count, 2)
    }

    func testRafale_fileBornee() {
        let regroupement = regroupement()
        regroupement.demander("premiere")
        for rang in 0 ..< 100 {
            regroupement.demander("\(rang)")
        }
        regroupement.finDeFenetre()
        XCTAssertEqual(reponses.last?.count, RegroupementDemandes.maxEnAttente)
    }

    func testFinDeFenetre_repondSeule() async {
        let regroupement = RegroupementDemandes(ecart: 0.05) { [unowned self] jetons in reponses.append(jetons) }
        regroupement.demander("a")
        regroupement.demander("b")
        await attendreQue("deux réponses") { reponses.count >= 2 }
        XCTAssertEqual(reponses, [["a"], ["b"]])
    }
}

final class InstanceUniqueTests: XCTestCase {
    private let date = Date(timeIntervalSinceReferenceDate: 1000)

    func testSeule_resteLancee() {
        let moi = InstanceUnique.Instance(pid: 10, lancement: date)
        XCTAssertFalse(InstanceUnique.autreInstanceAvant(moi, parmi: [moi]))
    }

    func testUneAutreLanceeAvant_jeQuitte() {
        let moi = InstanceUnique.Instance(pid: 10, lancement: date)
        let ancienne = InstanceUnique.Instance(pid: 50, lancement: date - 5)
        XCTAssertTrue(InstanceUnique.autreInstanceAvant(moi, parmi: [ancienne, moi]))
        // Et l'ancienne reste.
        XCTAssertFalse(InstanceUnique.autreInstanceAvant(ancienne, parmi: [ancienne, moi]))
    }

    func testLanceesEnsemble_uneSeuleQuitte() {
        let premiere = InstanceUnique.Instance(pid: 10, lancement: date)
        let seconde = InstanceUnique.Instance(pid: 11, lancement: date)
        let toutes = [premiere, seconde]
        XCTAssertFalse(InstanceUnique.autreInstanceAvant(premiere, parmi: toutes))
        XCTAssertTrue(InstanceUnique.autreInstanceAvant(seconde, parmi: toutes))
        let sansDate = [
            InstanceUnique.Instance(pid: 10, lancement: nil),
            InstanceUnique.Instance(pid: 11, lancement: nil),
        ]
        XCTAssertFalse(InstanceUnique.autreInstanceAvant(sansDate[0], parmi: sansDate))
        XCTAssertTrue(InstanceUnique.autreInstanceAvant(sansDate[1], parmi: sansDate))
    }

    // MARK: - Hôtes de test

    func testHoteDeTest_reconnuParSesVariables() {
        XCTAssertTrue(InstanceUnique.estHoteDeTest(environnement: ["HOME=/", "XCTestConfigurationFilePath=/t"]))
        XCTAssertTrue(InstanceUnique.estHoteDeTest(environnement: ["XCTestSessionIdentifier=ABC"]))
        XCTAssertFalse(InstanceUnique.estHoteDeTest(environnement: ["HOME=/", "PATH=/usr/bin"]))
        XCTAssertFalse(
            InstanceUnique.estHoteDeTest(environnement: ["NOTE=XCTestSessionIdentifier=1", "XCTestSession=1"]),
            "seul le nom exact de la variable compte"
        )
    }

    func testArgumentsDuNoyau_environnementApresLesArguments() {
        var octets = withUnsafeBytes(of: Int32(2)) { Array($0) }
        octets += Array("/chemin/TopDock".utf8) + [0, 0, 0]
        octets += Array("TopDock".utf8) + [0] + Array("--diagnostic".utf8) + [0]
        octets += Array("A=1".utf8) + [0] + Array("B=deux".utf8) + [0, 0]
        octets += Array("apple=reste".utf8) + [0]
        XCTAssertEqual(InstanceUnique.analyserArguments(octets), ["A=1", "B=deux"])
        XCTAssertNil(InstanceUnique.analyserArguments([1, 0]), "trop court")
    }

    /// Vrai processus : l'environnement de l'hôte de test, lu par le noyau comme le lirait la copie
    /// installée (les binaires du système, eux, cachent le leur : ils ne servent pas d'essai).
    func testEnvironnementDeLHoteDeTest_luParLeNoyau() throws {
        let variables = try XCTUnwrap(InstanceUnique.environnement(de: getpid()))
        XCTAssertTrue(variables.contains { $0.hasPrefix("XCTestConfigurationFilePath=") })
        XCTAssertTrue(InstanceUnique.estHoteDeTest(pid: getpid()))
        XCTAssertFalse(InstanceUnique.estHoteDeTest(pid: -1), "illisible : compte comme une instance")
    }

    func testCompteCommeInstance_hoteDeTestIgnore_illisibleSeulementSIlVit() {
        let hote: (pid_t) -> [String]? = { _ in ["XCTestSessionIdentifier=1"] }
        let ordinaire: (pid_t) -> [String]? = { _ in ["HOME=/"] }
        let illisible: (pid_t) -> [String]? = { _ in nil }
        XCTAssertFalse(InstanceUnique.compteCommeInstance(pid: 5, environnement: hote, vivant: { _ in true }))
        XCTAssertTrue(InstanceUnique.compteCommeInstance(pid: 5, environnement: ordinaire, vivant: { _ in false }))
        XCTAssertTrue(InstanceUnique.compteCommeInstance(pid: 5, environnement: illisible, vivant: { _ in true }))
        XCTAssertFalse(
            InstanceUnique.compteCommeInstance(pid: 5, environnement: illisible, vivant: { _ in false }),
            "terminé entre-temps"
        )
        XCTAssertFalse(InstanceUnique.compteCommeInstance(pid: getpid()), "l'hôte de test, vrai processus")
    }

    @MainActor
    func testHoteDeTest_neQuitteJamais() {
        XCTAssertTrue(InstanceUnique.estHoteDeTest)
        // Ce test tourne dans l'hôte de test, même si une copie de Top Dock (installée) tourne aussi.
        XCTAssertFalse(InstanceUnique.autreInstanceEnMarche())
    }
}
