import AppKit
import os
import XCTest
@testable import TopDock

// Doublures propres à ces tests (les doublures partagées sont dans Doublures.swift).

@MainActor
final class LancementFactice: LancementAuDemarrage {
    struct Refus: LocalizedError {
        var errorDescription: String? {
            "refusé par macOS"
        }
    }

    var etat: EtatLancement = .inactif
    var erreur: Error?
    private(set) var activations: [Bool] = []
    private(set) var ouvertures = 0

    func activer(_ actif: Bool) throws {
        activations.append(actif)
        if let erreur {
            throw erreur
        }
        etat = actif ? .actif : .inactif
    }

    func ouvrirReglagesSysteme() {
        ouvertures += 1
    }
}

final class MagasinMemoire: MagasinReglages {
    var reglages: Reglages
    private(set) var enregistrements = 0

    init(_ reglages: Reglages = .standard) {
        self.reglages = reglages
    }

    func charger() -> Reglages {
        reglages
    }

    func enregistrer(_ reglages: Reglages) {
        self.reglages = reglages
        enregistrements += 1
    }
}

struct AutorisationsAccordees: GestionAutorisations {
    func accordee(_: Autorisation) -> Bool {
        true
    }

    func demander(_: Autorisation) {}
}

@MainActor
final class CoordinateurTests: XCTestCase {
    private var lancement = LancementFactice()
    private var magasin = MagasinMemoire()
    private let notifications = NotificationCenter()
    private let interception = InterceptionFactice()
    private let observation = ObservationFactice()
    private let accessibilite = AccessibiliteFactice()

    private func monter(
        intention: Bool = false,
        etat: EtatLancement = .inactif,
        arguments: [String] = ["TopDock"],
        ecrans: EcransFactices = EcransFactices(ecrans: []),
        fenetres: FenetresFactices = FenetresFactices(),
        ecransNommes: @escaping @Sendable () -> [EcranNomme] = { [EcranNomme(id: "A", nom: "Écran A")] }
    ) -> Coordinateur {
        var reglages = Reglages.standard
        reglages.lancementALOuverture = intention
        magasin = MagasinMemoire(reglages)
        lancement = LancementFactice()
        lancement.etat = etat
        let espaces = EspacesFactices()
        let coordinateur = Coordinateur(adaptateurs: AdaptateursSysteme(
            espaces: espaces,
            fenetres: fenetres,
            ecrans: ecrans,
            accessibilite: accessibilite,
            actions: ActionsFactices(),
            commutateur: CommutateurFactice(),
            autorisations: AutorisationsAccordees(),
            magasin: magasin,
            lancement: lancement,
            ecransNommes: ecransNommes,
            notificationsEspace: notifications,
            interception: interception,
            observation: observation,
            arguments: arguments
        ))
        addTeardownBlock { @MainActor in
            coordinateur.preferences?.window?.close()
            coordinateur.arreter()
        }
        return coordinateur
    }

    private func modele(_ coordinateur: Coordinateur) throws -> ModelePreferences {
        coordinateur.ouvrirPreferences()
        return try XCTUnwrap(coordinateur.preferences?.modele)
    }

    // MARK: Lancement à l'ouverture de session

    func testCurseurSeul_SMAppServiceIntouche() throws {
        // Désactivé dans les Réglages Système alors que l'intention était de lancer Top Dock.
        let coordinateur = monter(intention: true, etat: .inactif)
        let modele = try modele(coordinateur)
        modele.reglages.tailleLogo = 16
        modele.reglages.largeurMaxPastille = 180
        XCTAssertEqual(lancement.activations, [], "un curseur ne réactive jamais le lancement")
        XCTAssertTrue(coordinateur.reglages.lancementALOuverture, "intention conservée")
        XCTAssertEqual(coordinateur.reglages.tailleLogo, 16)
        XCTAssertEqual(magasin.reglages, coordinateur.reglages)
        XCTAssertEqual(modele.etatLancement, .inactif)
        XCTAssertNotNil(modele.explicationLancement, "l'écart entre intention et état est expliqué")
    }

    func testMesurerPlus_activeeParLArgumentDeLancement() {
        let sans = monter()
        sans.lancer()
        XCTAssertFalse(sans.mesurePlusActive, "coupée par défaut")
        let avec = monter(arguments: ["TopDock", Diagnostic.optionMesurePlus])
        avec.lancer()
        XCTAssertTrue(avec.mesurePlusActive)
    }

    /// Lancée pendant Mission Control : la première mesure est écartée, et refaite sans attendre le filet.
    func testLancementPendantMissionControl_laMesureEstRefaite() {
        let fenetres = FenetresFactices()
        fenetres.missionControl = true
        let ecran = Fabrique.ecran("A", x: 50000, largeur: 2560)
        let coordinateur = monter(ecrans: EcransFactices(ecrans: [ecran]), fenetres: fenetres)
        coordinateur.lancer()
        XCTAssertTrue(coordinateur.declencheurs.enAttente)
    }

    /// Écran branché pendant la pause : les Préférences ouvertes le montrent à la reprise.
    func testReprise_lesPreferencesSuiventLesEcrans() throws {
        let noms = OSAllocatedUnfairLock(initialState: [EcranNomme(id: "A", nom: "Écran A")])
        let coordinateur = monter(ecransNommes: { noms.withLock { $0 } })
        coordinateur.lancer()
        let modele = try modele(coordinateur)
        coordinateur.basculerPause()
        noms.withLock { $0.append(EcranNomme(id: "B", nom: "Écran B")) }
        coordinateur.basculerPause()
        XCTAssertEqual(modele.ecrans.map(\.id), ["A", "B"])
    }

    /// Un seul champ de raccourci attend une combinaison : en armer un désarme l'autre.
    func testRaccourcis_unSeulChampArme() throws {
        let modele = try modele(monter())
        modele.armer(.montrerCacher, true)
        modele.armer(.rapport, true)
        XCTAssertEqual(modele.raccourciArme, .rapport)
        modele.armer(.montrerCacher, false)
        XCTAssertEqual(modele.raccourciArme, .rapport, "l'autre champ, déjà désarmé, n'y touche pas")
        modele.armer(.rapport, false)
        XCTAssertNil(modele.raccourciArme)
    }

    func testDemarrage_neReappliquePasLIntention() {
        let coordinateur = monter(intention: true, etat: .inactif)
        coordinateur.lancer()
        XCTAssertEqual(lancement.activations, [])
        XCTAssertTrue(coordinateur.reglages.lancementALOuverture)
    }

    func testIntentionChangee_activeUneSeuleFois() throws {
        let coordinateur = monter()
        let modele = try modele(coordinateur)
        modele.reglages.lancementALOuverture = true
        modele.reglages.tailleLogo = 18
        XCTAssertEqual(lancement.activations, [true])
        XCTAssertEqual(modele.etatLancement, .actif)
        XCTAssertNil(modele.explicationLancement)
        modele.reglages.lancementALOuverture = false
        XCTAssertEqual(lancement.activations, [true, false])
        XCTAssertEqual(modele.etatLancement, .inactif)
    }

    func testAApprouver_pasDeNouvelleDemande() throws {
        let coordinateur = monter(etat: .aApprouver)
        let modele = try modele(coordinateur)
        modele.reglages.lancementALOuverture = true
        XCTAssertEqual(lancement.activations, [], "déjà inscrit, en attente de l'accord de l'utilisateur")
        XCTAssertNotNil(modele.explicationLancement)
        modele.ouvrirReglagesLancement()
        XCTAssertEqual(lancement.ouvertures, 1)
        modele.reglages.lancementALOuverture = false
        XCTAssertEqual(lancement.activations, [false])
    }

    func testErreurRemontee() throws {
        let coordinateur = monter()
        lancement.erreur = LancementFactice.Refus()
        let modele = try modele(coordinateur)
        modele.reglages.lancementALOuverture = true
        XCTAssertEqual(lancement.activations, [true])
        XCTAssertEqual(modele.etatLancement, .inactif)
        let erreur = try XCTUnwrap(modele.erreurLancement)
        XCTAssertTrue(erreur.contains("refusé par macOS"), erreur)
        XCTAssertEqual(coordinateur.erreurLancement, erreur)
        // Un curseur ne retente pas l'inscription.
        modele.reglages.tailleLogo = 15
        XCTAssertEqual(lancement.activations, [true])
    }

    // MARK: Fenêtre Préférences

    func testDeuxiemeOuverture_aJour() throws {
        let coordinateur = monter()
        let premier = try modele(coordinateur)
        premier.reglages.tailleLogo = 16
        coordinateur.preferences?.window?.close()
        // Changé dans les Réglages Système pendant que la fenêtre était fermée.
        lancement.etat = .actif
        let second = try modele(coordinateur)
        XCTAssertFalse(premier === second, "la vue est recréée")
        XCTAssertEqual(second.reglages.tailleLogo, 16)
        XCTAssertEqual(second.etatLancement, .actif)
        second.reglages.largeurMaxPastille = 200
        XCTAssertEqual(lancement.activations, [])
    }

    func testCurseurTire_unSeulEnregistrement() throws {
        let coordinateur = monter()
        let modele = try modele(coordinateur)
        let avant = magasin.enregistrements
        modele.enEdition = true
        for taille in stride(from: 14.0, through: 22.0, by: 1) {
            modele.reglages.tailleLogo = taille
        }
        XCTAssertEqual(magasin.enregistrements, avant, "rien pendant qu'on tire")
        modele.enEdition = false
        XCTAssertEqual(magasin.enregistrements, avant + 1)
        XCTAssertEqual(coordinateur.reglages.tailleLogo, 22)
    }

    func testValeursHorsBornes_rameneesALApplication() throws {
        let coordinateur = monter()
        let modele = try modele(coordinateur)
        modele.reglages.margeReduite = 500
        XCTAssertEqual(coordinateur.reglages.margeReduite, coordinateur.reglages.margeNormale)
    }

    // MARK: Pause, reprise et veille

    func testPauseRepriseSansDoublons() {
        let coordinateur = monter()
        coordinateur.lancer()
        let filets = coordinateur.nombreFilets
        let observateurs = coordinateur.nombreObservateurs
        XCTAssertGreaterThan(filets, 0)
        for _ in 0 ..< 3 {
            coordinateur.basculerPause()
            XCTAssertTrue(coordinateur.enPause)
            XCTAssertEqual(coordinateur.nombreFilets, 0)
            XCTAssertEqual(coordinateur.nombreObservateurs, 2, "seuls les observateurs de veille restent")
            coordinateur.basculerPause()
            XCTAssertEqual(coordinateur.nombreFilets, filets)
            XCTAssertEqual(coordinateur.nombreObservateurs, observateurs)
        }
        coordinateur.arreter()
        XCTAssertEqual(coordinateur.nombreFilets, 0)
        XCTAssertEqual(coordinateur.nombreObservateurs, 0)
    }

    func testVeilleDesEcrans_suspendPuisReprend() {
        let coordinateur = monter()
        coordinateur.lancer()
        let filets = coordinateur.nombreFilets
        let observateurs = coordinateur.nombreObservateurs
        notifications.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        notifications.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        XCTAssertTrue(coordinateur.ecransEndormis)
        XCTAssertFalse(coordinateur.actif)
        XCTAssertEqual(coordinateur.nombreFilets, 0)
        notifications.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        notifications.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        XCTAssertTrue(coordinateur.actif)
        XCTAssertEqual(coordinateur.nombreFilets, filets)
        XCTAssertEqual(coordinateur.nombreObservateurs, observateurs)
    }

    func testPauseEtVeille_arretentEtRelancentLInterception() {
        let coordinateur = monter()
        coordinateur.lancer()
        XCTAssertEqual(interception.demarrages, 1)
        coordinateur.basculerPause()
        XCTAssertEqual(interception.arrets, 1, "pas d'interception ni de filet en pause")
        coordinateur.basculerPause()
        XCTAssertEqual(interception.demarrages, 2)
        notifications.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        XCTAssertEqual(interception.arrets, 2, "pas d'interception ni de filet pendant la veille")
        notifications.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        XCTAssertEqual(interception.demarrages, 3)
    }

    func testAppDevantSuivieParLAccessibilite_jusquALaPause() {
        accessibilite.appDevant = AppInfo(pid: 42, nom: "Safari")
        let coordinateur = monter()
        coordinateur.lancer()
        XCTAssertEqual(observation.suivies.last, 42)

        accessibilite.appDevant = AppInfo(pid: 43, nom: "Xcode")
        notifications.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        XCTAssertEqual(observation.suivies.last, 43, "l'app activée est suivie à son tour")

        coordinateur.basculerPause()
        XCTAssertEqual(observation.suivies.last, .some(nil), "plus rien de suivi en pause")
        coordinateur.basculerPause()
        XCTAssertEqual(observation.suivies.last, 43)
        coordinateur.arreter()
        XCTAssertEqual(observation.suivies.last, .some(nil))
    }

    func testVeilleEnPause_resteEnPause() {
        let coordinateur = monter()
        coordinateur.lancer()
        coordinateur.basculerPause()
        notifications.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        notifications.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        XCTAssertTrue(coordinateur.enPause)
        XCTAssertFalse(coordinateur.actif)
        XCTAssertEqual(coordinateur.nombreFilets, 0)
    }

    // MARK: Sparkle

    private func paquet(_ infos: [String: String]) throws -> Bundle {
        let dossier = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopDockTests-\(UUID().uuidString).app")
        let contenu = dossier.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contenu, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dossier) }
        var plist = infos
        plist["CFBundleIdentifier"] = "io.github.enozzz.topdock.tests.\(UUID().uuidString)"
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contenu.appendingPathComponent("Info.plist"))
        return try XCTUnwrap(Bundle(url: dossier))
    }

    func testSparkleInactifTantQueLesClesSontVides() throws {
        XCTAssertFalse(try MisesAJourSparkle.configure(paquet([:])))
        XCTAssertFalse(try MisesAJourSparkle.configure(paquet(["SUFeedURL": "", "SUPublicEDKey": ""])))
        XCTAssertFalse(try MisesAJourSparkle.configure(paquet([
            "SUFeedURL": "https://exemple.invalid/appcast.xml",
            "SUPublicEDKey": "",
        ])))
        XCTAssertTrue(try MisesAJourSparkle.configure(paquet([
            "SUFeedURL": "https://exemple.invalid/appcast.xml",
            "SUPublicEDKey": "clé",
        ])))
    }
}

// MARK: Journal d'activité et rapport

extension CoordinateurTests {
    func testJournalActivite_pauseReglagesEtRapportFige() throws {
        let coordinateur = monter()
        coordinateur.lancer()
        coordinateur.basculerPause()
        coordinateur.basculerPause()
        let modele = try modele(coordinateur)
        modele.reglages.tailleLogo = 16
        let textes = coordinateur.activite.entrees().map(\.texte)
        XCTAssertTrue(textes.contains("lancement"))
        XCTAssertTrue(textes.contains("pause"))
        XCTAssertTrue(textes.contains("reprise"))
        XCTAssertTrue(textes.contains("changés : tailleLogo"), "\(textes)")

        let rapport = coordinateur.figerRapport()
        XCTAssertTrue(rapport.texteJoint.contains("[app] pause"))
        XCTAssertTrue(rapport.reglagesModifies.contains("tailleLogo = 16"), "\(rapport.reglagesModifies)")
        XCTAssertTrue(rapport.systeme.contains { $0.hasPrefix("Autorisations : accessibilite accordée") })
    }

    func testEnregistrerRapport_ecritLeFichierSansFenetre() throws {
        let coordinateur = monter()
        coordinateur.lancer()
        let dossier = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dossier) }
        let fichier = try XCTUnwrap(coordinateur.enregistrerRapport(archive: ArchiveRapports(dossier: dossier)))
        XCTAssertEqual(fichier.deletingLastPathComponent().lastPathComponent, dossier.lastPathComponent)
        XCTAssertTrue(fichier.lastPathComponent.hasPrefix("rapport-"))
        let texte = try String(contentsOf: fichier, encoding: .utf8)
        XCTAssertTrue(texte.hasPrefix("# Rapport Top Dock du "))
        XCTAssertTrue(texte.contains("[rapport] rapport demandé"), texte)
        XCTAssertTrue(texte.contains("## État des barres"))
    }

    func testMenuDeLIcone_enregistreLeRapport() throws {
        let controleur = MenuBarreController(ouvrirPreferences: {}, basculerPause: {})
        var enregistrements = 0
        controleur.enregistrerRapport = { enregistrements += 1 }
        let element = try XCTUnwrap(controleur.menu.items.first { $0.title == "Enregistrer un rapport" })
        let action = try XCTUnwrap(element.action)
        _ = NSApplication.shared.sendAction(action, to: element.target, from: element)
        XCTAssertEqual(enregistrements, 1)
    }
}
