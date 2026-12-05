import XCTest
@testable import TopDock

/// Fermeture par le pont, confirmée par la lecture des bureaux ; Mission Control en secours avec le rang relu ;
/// le pont de SkyLight de ce macOS, la file de ses appels, et le pont sous `OperationsBureaux`.
@MainActor
final class GestionParPontFermetureTests: BancGestionParPont {
    // MARK: - Fermer

    func testFermeture_parLePont() async {
        let gestion = monter(pont: pontQuiFerme())
        let erreur = await fermer(gestion, rang: 2)
        XCTAssertNil(erreur)
        XCTAssertEqual(pont.fermetures, [3])
        XCTAssertTrue(secours.fermetures.isEmpty)
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [1, 2])
        XCTAssertEqual(gestion.derniere, OperationBureauxNotee(genre: .fermeture, voie: .pont))
    }

    func testFermeture_pasDeChangement_secoursAvecLeMemeRang() async {
        let gestion = monter()
        let erreur = await fermer(gestion, rang: 1)
        XCTAssertNil(erreur)
        XCTAssertEqual(pont.fermetures, [2])
        XCTAssertEqual(secours.fermetures, [.init(rang: 1, nombre: 3, ecran: "A")])
        XCTAssertEqual(gestion.derniere?.voie, .missionControl("pont sans effet, bureau 2 encore là après 500 ms"))
    }

    /// Mission Control reçoit le rang et le nombre relus juste avant : les bureaux ont changé pendant l'attente.
    func testFermeture_secoursAvecLeRangRelu() async {
        let gestion = monter()
        let attentes = CompteurAppels()
        gestion.attendre = { [espaces] _ in
            if attentes.compter() == 50 {
                espaces.ecrans = [Fabrique.bureaux("A", [9, 1, 2, 3], actif: 1), Fabrique.bureaux("B", [7], actif: 7)]
            }
        }
        let erreur = await fermer(gestion, rang: 1)
        XCTAssertNil(erreur)
        XCTAssertEqual(secours.fermetures, [.init(rang: 2, nombre: 4, ecran: "A")])
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [9, 1, 3])
    }

    /// Le pont ferme le bureau pendant que Mission Control s'ouvre : Mission Control ne le trouve plus, le
    /// bureau est bien fermé, aucune erreur n'est montrée.
    func testFermeture_pontEnRetardPendantLeSecours_reussite() async {
        let gestion = monter()
        secours.erreur = .bureauIntrouvable
        secours.pendantFermeture = { [espaces] in espaces.retirerBureau(2, ecran: "A") }
        let erreur = await fermer(gestion, rang: 1)
        XCTAssertNil(erreur)
        XCTAssertEqual(gestion.derniere?.voie, .pont)
        XCTAssertTrue(journal.contains { $0.contains("bureau 2 fermé sur l'écran A en retard") }, "\(journal)")
    }

    /// Mission Control échoue et le bureau est toujours là : son erreur est rendue.
    func testFermeture_secoursEnEchec_erreurRendue() async {
        let gestion = monter()
        secours.erreur = .bureauIntrouvable
        let erreur = await fermer(gestion, rang: 1)
        XCTAssertEqual(erreur, .bureauIntrouvable)
    }

    /// Une app en plein écran affichée : Mission Control directement, sans compter d'échec du pont.
    /// La demande ne répond pas : Mission Control, avec la raison.
    func testFermeture_demandeSansReponse_secours() async {
        let gestion = monter()
        gestion.delaiAppel = .milliseconds(20)
        pont.fermeture = { _ in
            Thread.sleep(forTimeInterval: 0.06)
            return true
        }
        let erreur = await fermer(gestion, rang: 1)
        XCTAssertNil(erreur)
        XCTAssertEqual(secours.fermetures, [.init(rang: 1, nombre: 3, ecran: "A")])
        XCTAssertEqual(gestion.derniere?.voie, .missionControl("pont sans effet, demande sans réponse en 20 ms"))
    }

    /// App en plein écran affichée, Mission Control indisponible : le pont ferme quand même.
    func testFermeture_appEnPleinEcranAffichee_missionControlIndisponible_parLePont() async {
        let gestion = monter(pont: pontQuiFerme())
        secours.voie = .indisponible
        espaces.ecrans = [BureauxEcran(
            identifiant: "A",
            tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 2, genre: .utilisateur),
                Bureau(id: 3, genre: .utilisateur),
                Bureau(id: 9, genre: .pleinEcran),
            ],
            actif: 9
        )]
        let erreur = await fermer(gestion, rang: 1, nombre: 4)
        XCTAssertNil(erreur)
        XCTAssertEqual(pont.fermetures, [2])
        XCTAssertTrue(secours.fermetures.isEmpty)
    }

    func testFermeture_appEnPleinEcranAffichee_MissionControlSansEchec() async {
        let gestion = monter(pont: pontQuiFerme())
        let plein = BureauxEcran(
            identifiant: "A",
            tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 2, genre: .utilisateur),
                Bureau(id: 3, genre: .utilisateur),
                Bureau(id: 9, genre: .pleinEcran),
            ],
            actif: 9
        )
        espaces.ecrans = [plein]
        _ = await fermer(gestion, rang: 1, nombre: 4)
        espaces.ecrans = [plein]
        _ = await fermer(gestion, rang: 1, nombre: 4)
        XCTAssertTrue(pont.fermetures.isEmpty)
        XCTAssertEqual(secours.fermetures.count, 2)
        XCTAssertFalse(gestion.disjoncteur.coupe)
        XCTAssertEqual(gestion.derniere?.voie, .missionControl("app en plein écran affichée"))
    }

    func testFermeture_interrompue_niSecoursNiEchec() async {
        let gestion = monter()
        gestion.attendre = { _ in withUnsafeCurrentTask { $0?.cancel() } }
        let erreur = await Task { await fermer(gestion, rang: 1) }.value
        XCTAssertEqual(erreur, .annulee)
        XCTAssertEqual(pont.fermetures, [2])
        XCTAssertTrue(secours.fermetures.isEmpty)
        XCTAssertNil(gestion.derniere)
    }

    func testFermeture_demandeImpossible_secours() async {
        let gestion = monter()
        pont.fermeture = { _ in false }
        let erreur = await fermer(gestion, rang: 1)
        XCTAssertNil(erreur)
        XCTAssertEqual(secours.fermetures.count, 1)
        XCTAssertEqual(gestion.derniere?.voie, .missionControl("pont sans effet, demande impossible"))
    }

    func testFermeture_refus() async {
        let gestion = monter()
        var erreur = await fermer(gestion, rang: 0)
        XCTAssertEqual(erreur, .bureauAffiche)
        erreur = await fermer(gestion, rang: 1, nombre: 4)
        XCTAssertEqual(erreur, .bureauIntrouvable, "nombre différent : le rang ne désignerait peut-être pas le bon")
        erreur = await fermer(gestion, rang: 5)
        XCTAssertEqual(erreur, .bureauIntrouvable)
        espaces.ecrans = [BureauxEcran(
            identifiant: "A",
            tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
            actif: 1
        )]
        erreur = await fermer(gestion, rang: 1, nombre: 2)
        XCTAssertEqual(erreur, .pleinEcran)
        espaces.ecrans = [BureauxEcran(
            identifiant: "A",
            tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
            actif: 9
        )]
        erreur = await fermer(gestion, rang: 0, nombre: 2)
        XCTAssertEqual(erreur, .dernierBureau)
        XCTAssertTrue(pont.fermetures.isEmpty, "jamais demandé")
        XCTAssertTrue(secours.fermetures.isEmpty, "ni Mission Control")
    }

    // MARK: - Pont de SkyLight

    func testPontBureauxSkyLight_trouveSurCeMacOS() throws {
        let version = OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0)
        try XCTSkipUnless(ProcessInfo.processInfo.isOperatingSystemAtLeast(version), "pont apparu avec macOS 26.4")
        let pont = PontBureauxSkyLight()
        XCTAssertTrue(pont.disponible, pont.indisponibilite ?? "")
        XCTAssertNil(pont.indisponibilite)
    }

    /// Le repli de la création, la fonction interne synchrone de SkyLight, est trouvé lui aussi.
    func testFonctionInterneSynchrone_trouveeSurCeMacOS() throws {
        let version = OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0)
        try XCTSkipUnless(ProcessInfo.processInfo.isOperatingSystemAtLeast(version), "pont apparu avec macOS 26.4")
        let points = try RuntimePont.points(ResolutionPontBureaux.creation).get()
        XCTAssertNotNil(SymboleLocal.chercher(RuntimePont.symboleSynchrone, dansImageDe: points.adresseImage))
    }

    func testPontBureauxSkyLight_rangNegatif_rienDemande() throws {
        try XCTSkipUnless(PontBureauxSkyLight().disponible, "pont absent : rien ne serait demandé de toute façon")
        XCTAssertFalse(PontBureauxSkyLight().deplacer(1, ecran: "A", rang: -1))
    }

    /// La file des appels rend la réponse, ou `nil` au délai sans attendre la fin de l'appel.
    func testFilePont_reponseOuDelai() async {
        let rendu = await FilePont.executer(delai: .seconds(5)) { 42 }
        XCTAssertEqual(rendu, 42)
        let debut = ContinuousClock.now
        let lent = await FilePont.executer(delai: .milliseconds(20)) { () -> Int in
            Thread.sleep(forTimeInterval: 0.25)
            return 1
        }
        XCTAssertNil(lent)
        XCTAssertLessThan(ContinuousClock.now - debut, .milliseconds(200), "rendu au délai, sans attendre l'appel")
        // Resté derrière l'appel bloqué jusqu'à son délai : abandonné, jamais lancé plus tard.
        let lances = CompteurAppels()
        let derriere = await FilePont.executer(delai: .milliseconds(20)) { lances.compter() }
        XCTAssertNil(derriere)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(lances.nombre, 0)
    }

    // MARK: - Avec la barre

    /// `OperationsBureaux` sur le pont : le bureau créé est annoncé, Mission Control jamais ouvert ; sans
    /// Accessibilité, rien n'est demandé.
    func testOperationsBureaux_fermetureParLePont() async {
        let gestion = monter(pont: pontQuiFerme())
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        operations.attendre = { _ in await Task.yield() }
        operations.journal = { _ in }
        var annonces: [String] = []
        var messages: [Signalement] = []
        operations.annoncer = { annonces.append($0) }
        operations.signaler = { messages.append($0) }
        let ferme = await operations.fermer(3, ecran: "A")
        XCTAssertTrue(ferme)
        XCTAssertEqual(pont.fermetures, [3])
        XCTAssertTrue(secours.fermetures.isEmpty)
        XCTAssertEqual(annonces, ["Bureau 3 fermé"])
        XCTAssertTrue(messages.isEmpty)
    }

    func testOperationsBureaux_creationParLePont() async {
        let gestion = monter(pont: pontQuiCree())
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        operations.attendre = { _ in await Task.yield() }
        operations.journal = { _ in }
        var annonces: [String] = []
        var messages: [Signalement] = []
        operations.annoncer = { annonces.append($0) }
        operations.signaler = { messages.append($0) }
        let cree = await operations.creer(ecran: "A")
        XCTAssertEqual(cree, 50)
        XCTAssertEqual(annonces, ["Bureau 4 créé"])
        XCTAssertTrue(messages.isEmpty)
        XCTAssertTrue(secours.creations.isEmpty)
        secours.autorise = false
        let sans = await operations.creer(ecran: "A")
        XCTAssertNil(sans)
        XCTAssertEqual(pont.creations.count, 1, "sans Accessibilité, le pont n'est pas demandé")
        XCTAssertEqual(messages.map(\.texte), [ErreurBureaux.sansAccessibilite.message])
    }
}
