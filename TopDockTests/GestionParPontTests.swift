import XCTest
@testable import TopDock

/// Création par le pont, confirmée par la lecture des bureaux ; Mission Control en secours, seul après deux
/// échecs de suite jusqu'au prochain lancement ; mêmes refus que Mission Control ; jamais deux bureaux pour
/// une création.
@MainActor
final class GestionParPontTests: BancGestionParPont {
    // MARK: - Créer

    func testCreation_parLePont_sansMissionControl() async {
        let gestion = monter(pont: pontQuiCree())
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertEqual(pont.creations, ["A"])
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [1, 2, 3, 50])
        XCTAssertTrue(secours.creations.isEmpty, "Mission Control jamais ouvert")
        XCTAssertEqual(gestion.derniere, OperationBureauxNotee(genre: .creation, voie: .pont))
        XCTAssertTrue(journal.contains { $0.hasPrefix("pont : bureau 50 créé sur l'écran A en ") }, "\(journal)")
        XCTAssertEqual(
            gestion.ligneVoie,
            "Bureaux par le pont : disponible ; dernière opération : création par le pont"
        )
    }

    func testCreation_resultatNil_secoursMissionControl() async {
        let gestion = monter()
        let erreur = await creer(gestion)
        XCTAssertNil(erreur, "Mission Control a créé le bureau")
        XCTAssertEqual(pont.creations, ["A"])
        XCTAssertEqual(secours.creations, ["A"])
        XCTAssertEqual(espaces.lire().pour("A")?.numerotes.count, 4, "un seul bureau de plus")
        XCTAssertEqual(
            gestion.ligneVoie,
            "Bureaux par le pont : disponible ; dernière opération : création par Mission Control "
                + "(pont sans effet, aucun bureau rendu ni vu en 300 ms)"
        )
    }

    /// Un bureau arrivé sans résultat lisible est bien créé : Mission Control n'en crée pas un second.
    func testCreation_resultatNilMaisBureauVu_pasDeSecours() async {
        let gestion = monter(pont: pontQuiCree(rendu: false))
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertEqual(espaces.lire().pour("A")?.numerotes.count, 4)
        XCTAssertTrue(
            journal.contains { $0.contains("bureau 50 créé sur l'écran A (sans bureau rendu)") },
            "\(journal)"
        )
    }

    /// Un bureau rendu mais jamais vu, même après une seconde : Mission Control en crée un.
    func testCreation_rendueMaisJamaisVue_secoursApresUneSeconde() async {
        let pont = PontBureauxFactice()
        pont.creation = { _ in 50 }
        let gestion = monter(pont: pont)
        espaces.lectures = 0
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertEqual(secours.creations, ["A"])
        XCTAssertEqual(
            gestion.derniere?.voie,
            .missionControl("pont sans effet, bureau 50 rendu mais pas vu en 1000 ms")
        )
        XCTAssertGreaterThan(espaces.lectures, 100, "attendu une seconde, pas 300 ms")
    }

    /// Le bureau rendu arrive après 300 ms : il existe, Mission Control n'en crée pas un second.
    func testCreation_bureauRenduEnRetard_pasDeSecondBureau() async {
        let gestion = monter()
        pont.creation = { _ in 50 }
        let attentes = CompteurAppels()
        gestion.attendre = { [espaces] _ in
            if attentes.compter() == 40 {
                espaces.ajouterBureau(50, ecran: "A")
            }
        }
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertTrue(secours.creations.isEmpty, "Mission Control jamais ouvert")
        XCTAssertEqual(espaces.lire().pour("A")?.numerotes.count, 4, "un seul bureau de plus")
    }

    /// Le bureau rendu apparaît sur un autre écran : ni réussite ni second bureau.
    /// Le bureau rendu apparaît sur un autre écran : pas de second bureau, mais un échec du pont (un macOS qui
    /// créerait toujours sur le même écran l'écarte au deuxième).
    func testCreation_bureauRenduSurUnAutreEcran_echecSansSecours() async {
        let gestion = monter()
        let numeros = CompteurAppels()
        pont.creation = { [espaces] _ in
            let id = UInt64(49 + numeros.compter())
            espaces.ajouterBureau(id, ecran: "B")
            return id
        }
        let erreur = await creer(gestion)
        XCTAssertEqual(erreur, .pontSansEffet, "bulle neutre : macOS, pas Mission Control")
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertEqual(espaces.lire().pour("A")?.numerotes.count, 3)
        XCTAssertEqual(
            gestion.derniere?.voie,
            .echec("pont sans effet, bureau 50 créé sur l'écran B au lieu de A")
        )
        XCTAssertFalse(gestion.disjoncteur.coupe)
        _ = await creer(gestion)
        XCTAssertTrue(gestion.disjoncteur.coupe, "deux de suite : Mission Control seul")
        XCTAssertTrue(secours.creations.isEmpty)
    }

    /// Le repli du pont ne lit pas sa réponse : un bureau peut exister sans être rendu, attendu une seconde.
    func testCreation_sansReponseLisible_attenteLongue() async {
        let gestion = monter()
        pont.creationRendLeBureau = false
        let attentes = CompteurAppels()
        gestion.attendre = { [espaces] _ in
            if attentes.compter() == 40 {
                espaces.ajouterBureau(50, ecran: "A")
            }
        }
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertTrue(secours.creations.isEmpty, "pas de second bureau")
        XCTAssertEqual(espaces.lire().pour("A")?.numerotes.count, 4)
    }

    /// Sans bureau rendu, seul un bureau numéroté nouveau compte : une app passée en plein écran au même moment
    /// n'est pas une création.
    func testCreation_appEnPleinEcranEntreTemps_pasUneCreation() async {
        let gestion = monter()
        pont.creation = { [espaces] _ in
            espaces.ecrans = espaces.ecrans.map { bureaux in
                guard bureaux.identifiant == "A" else { return bureaux }
                let tous = bureaux.tous + [Bureau(id: 60, genre: .pleinEcran)]
                return BureauxEcran(identifiant: "A", tous: tous, actif: bureaux.actif)
            }
            return nil
        }
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertEqual(secours.creations, ["A"], "pas vu : Mission Control")
    }

    /// L'appel ne revient pas : il peut encore créer le bureau, Mission Control n'en crée pas d'autre.
    func testCreation_appelSansReponse_niSecoursNiSecondBureau() async {
        let gestion = monter()
        gestion.delaiAppel = .milliseconds(20)
        pont.creation = { _ in
            // Juste au-delà du délai : la file des appels, commune aux tests, est vite libre.
            Thread.sleep(forTimeInterval: 0.06)
            return nil
        }
        let erreur = await creer(gestion)
        XCTAssertEqual(erreur, .pontSansEffet)
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertEqual(gestion.derniere?.voie, .echec("pont sans effet, création sans réponse en 20 ms"))
        XCTAssertEqual(
            gestion.ligneVoie,
            "Bureaux par le pont : disponible ; dernière opération : création en échec "
                + "(pont sans effet, création sans réponse en 20 ms)"
        )
    }

    /// Bureaux partagés par les écrans : macOS les nomme « Main », le pont aussi.
    func testCreation_bureauxPartages_Main() async {
        let gestion = monter(pont: pontQuiCree())
        espaces.ecrans = [Fabrique.bureaux("Main", [1, 2, 3], actif: 1)]
        let erreur = await creer(gestion, ecran: "Main")
        XCTAssertNil(erreur)
        XCTAssertEqual(pont.creations, ["Main"])
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertEqual(espaces.lire().pour("Main")?.tous.map(\.id), [1, 2, 3, 50])
    }

    /// Bureau vu au bout de quelques lectures : réussite, dans le délai.
    func testCreation_vueEnRetard_dansLeDelai() async {
        let gestion = monter()
        pont.creation = { _ in 50 }
        gestion.attendre = { [espaces] _ in
            if espaces.lectures == 5 {
                espaces.ajouterBureau(50, ecran: "A")
            }
        }
        espaces.lectures = 0
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertEqual(espaces.lectures, 6, "lu à chaque pas, jusqu'au bureau")
    }

    func testCreation_refusAuDelaDeSeizeBureaux() async {
        let gestion = monter()
        espaces.ecrans = [Fabrique.bureaux("A", Array(1 ... 16), actif: 1)]
        let erreur = await creer(gestion)
        XCTAssertEqual(erreur, .limiteAtteinte)
        XCTAssertTrue(pont.creations.isEmpty)
        XCTAssertTrue(secours.creations.isEmpty)
    }

    func testCreation_ecranInconnu() async {
        let gestion = monter()
        let erreur = await creer(gestion, ecran: "Z")
        XCTAssertEqual(erreur, .ecranIntrouvable)
        XCTAssertTrue(pont.creations.isEmpty)
        XCTAssertTrue(secours.creations.isEmpty)
    }

    /// Interrompue avant l'appel (barres masquées) : le pont n'est pas demandé, comme Mission Control qui
    /// renonce avant de s'ouvrir.
    func testCreation_interrompueAvantLePont_rienDemande() async {
        let gestion = monter(pont: pontQuiCree())
        let tache = Task { await creer(gestion) }
        tache.cancel()
        let erreur = await tache.value
        XCTAssertEqual(erreur, .annulee)
        XCTAssertTrue(pont.creations.isEmpty)
        XCTAssertTrue(secours.creations.isEmpty)
    }

    /// Interrompue pendant la dernière attente : ni échec compté, ni secours.
    func testCreation_interrompueAuDernierPas_niSecoursNiEchec() async {
        let gestion = monter()
        let attentes = CompteurAppels()
        gestion.attendre = { _ in
            if attentes.compter() == 30 {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        let erreur = await Task { await creer(gestion) }.value
        XCTAssertEqual(erreur, .annulee)
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertNil(gestion.derniere)
        _ = await Task { await creer(gestion) }.value
        XCTAssertFalse(gestion.disjoncteur.coupe, "une interruption ne compte pas comme un échec")
    }

    func testCreation_interrompue_niSecoursNiEchec() async {
        let gestion = monter()
        gestion.attendre = { _ in withUnsafeCurrentTask { $0?.cancel() } }
        let erreur = await Task { await creer(gestion) }.value
        XCTAssertEqual(erreur, .annulee)
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertFalse(gestion.disjoncteur.coupe)
        gestion.attendre = { _ in }
        _ = await creer(gestion)
        XCTAssertFalse(gestion.disjoncteur.coupe, "une interruption ne compte pas comme un échec")
    }

    // MARK: - Disjoncteur

    func testDeuxEchecsDeSuite_MissionControlSeulPourLaSession() async {
        let gestion = monter()
        _ = await creer(gestion)
        XCTAssertFalse(gestion.disjoncteur.coupe)
        _ = await fermer(gestion, rang: 2, nombre: 4)
        XCTAssertTrue(gestion.disjoncteur.coupe)
        XCTAssertTrue(journal.contains("pont des bureaux : 2 échecs de suite, Mission Control seul pour la session"))
        _ = await creer(gestion)
        XCTAssertEqual(pont.creations.count, 1, "pont plus demandé")
        XCTAssertEqual(pont.fermetures.count, 1)
        XCTAssertEqual(secours.creations.count, 2)
        XCTAssertEqual(
            gestion.ligneVoie,
            "Bureaux par le pont : écarté pour la session (2 échecs de suite, Mission Control seul jusqu'au "
                + "prochain lancement) ; dernière opération : création par Mission Control (pont écarté pour la "
                + "session)"
        )
    }

    func testUneReussite_remetLeCompteAZero() async {
        let gestion = monter()
        _ = await creer(gestion)
        pont.creation = { [espaces] ecran in
            espaces.ajouterBureau(60, ecran: ecran)
            return 60
        }
        _ = await creer(gestion)
        pont.creation = { _ in nil }
        _ = await creer(gestion)
        XCTAssertFalse(gestion.disjoncteur.coupe)
        XCTAssertEqual(pont.creations.count, 3)
    }

    func testReessayer_remetLePontEnJeu() async {
        let gestion = monter()
        _ = await creer(gestion)
        _ = await creer(gestion)
        XCTAssertTrue(gestion.disjoncteur.coupe)
        gestion.reessayer()
        XCTAssertEqual(secours.reessais, 1, "le constat de Mission Control est oublié aussi")
        XCTAssertFalse(gestion.disjoncteur.coupe)
        XCTAssertTrue(journal.contains("pont des bureaux remis en jeu"))
        _ = await creer(gestion)
        XCTAssertEqual(pont.creations.count, 3, "le pont est de nouveau demandé")
    }

    // MARK: - Voie et autorisation

    func testPontIndisponible_MissionControlDirectement() async {
        let gestion = monter(pont: PontBureauxFactice(disponible: false))
        let erreur = await creer(gestion)
        XCTAssertNil(erreur)
        XCTAssertTrue(pont.creations.isEmpty)
        XCTAssertEqual(secours.creations, ["A"])
        XCTAssertEqual(
            gestion.ligneVoie,
            "Bureaux par le pont : INDISPONIBLE (classe de l'opération introuvable) ; dernière opération : "
                + "création par Mission Control (pont indisponible : classe de l'opération introuvable)"
        )
        secours.autorise = false
        XCTAssertFalse(gestion.autorise, "Mission Control seul : l'Accessibilité est nécessaire")
    }

    /// L'Accessibilité reste demandée, pont en jeu compris : changer de bureau en a besoin (fermer le bureau
    /// affiché, aller sur un bureau créé caché).
    func testAutorise_commeMissionControl() {
        let gestion = monter()
        XCTAssertTrue(gestion.autorise)
        secours.autorise = false
        XCTAssertFalse(gestion.autorise)
    }

    /// Mission Control indisponible sur ce macOS, pont en jeu : un échec du pont reste passager (pas de bulle
    /// « impossible sur cette version de macOS »).
    func testSecoursIndisponible_pontEnJeu_echecPassager() async {
        let gestion = monter()
        secours.voie = .indisponible
        let erreur = await creer(gestion)
        XCTAssertEqual(erreur, .pontSansEffet)
        XCTAssertTrue(secours.creations.isEmpty)
        XCTAssertEqual(
            gestion.derniere?.voie,
            .echec("pont sans effet, aucun bureau rendu ni vu en 300 ms ; Mission Control indisponible sur cette "
                + "version de macOS")
        )
    }

    func testVoie_rienDeGriseTantQueLePontEstEnJeu() async {
        let gestion = monter()
        secours.voie = .indisponible
        XCTAssertEqual(gestion.voie, .inconnue)
        XCTAssertEqual(
            gestion.ligneVoie,
            "Bureaux par le pont : disponible ; dernière opération : aucune ; "
                + "Mission Control indisponible sur cette version de macOS"
        )
        _ = await creer(gestion)
        _ = await creer(gestion)
        XCTAssertEqual(gestion.voie, .indisponible, "pont écarté : grisé, avec « Réessayer »")
        secours.voie = .disponible
        XCTAssertEqual(gestion.voie, .disponible)
    }
}
