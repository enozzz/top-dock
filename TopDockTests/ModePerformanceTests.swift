import AppKit
import XCTest
@testable import TopDock

/// Mode performance : l'app suit des réglages allégés, sans jamais toucher à ceux qui sont enregistrés.
@MainActor
final class ModePerformanceTests: XCTestCase {
    private func reglagesComplets() -> Reglages {
        var reglages = Reglages.standard
        reglages.badgesApps = .toutes
        reglages.repereFocus = .point
        reglages.focusEntreEcrans = true
        reglages.modePerformance = true
        return reglages
    }

    // MARK: Réglages suivis

    func testCoupe_effectifsInchanges() {
        var reglages = reglagesComplets()
        reglages.modePerformance = false
        XCTAssertEqual(reglages.effectifs, reglages)
        XCTAssertEqual(reglages.rythme, .normal)
    }

    func testActif_coupeCeQuiConsomme() {
        let effectifs = reglagesComplets().effectifs
        XCTAssertEqual(effectifs.survol, .clicSeulement)
        XCTAssertFalse(effectifs.loupe)
        XCTAssertFalse(effectifs.apercus)
        XCTAssertFalse(effectifs.apercusPermis(courant: true))
        XCTAssertEqual(effectifs.fondFlou, .chevauchement)
        XCTAssertEqual(effectifs.badgesApps, .non)
        XCTAssertEqual(effectifs.repereFocus, .aucun)
        XCTAssertFalse(effectifs.focusEntreEcrans)
    }

    func testActif_gardeLaBarreEtSaDisposition() {
        let reglages = reglagesComplets()
        let effectifs = reglages.effectifs
        XCTAssertEqual(effectifs.parametres, reglages.parametres, "rien ne bouge dans la barre")
        XCTAssertEqual(effectifs.contenu, reglages.contenu)
        XCTAssertTrue(effectifs.glisserDeposer)
        XCTAssertTrue(effectifs.glisserFenetres)
        XCTAssertTrue(effectifs.extensionAuSurvol)
    }

    func testFondJamais_resteJamais() {
        var reglages = reglagesComplets()
        reglages.fondFlou = .jamais
        XCTAssertEqual(reglages.effectifs.fondFlou, .jamais)
    }

    func testRythme_troisFoisMoinsDeReveils() {
        let (normal, econome) = (RythmeObservation.normal, RythmeObservation.econome)
        XCTAssertEqual(econome.barres, normal.barres * 3)
        XCTAssertEqual(econome.mesures, normal.mesures * 3)
        XCTAssertEqual(econome.fenetres, normal.fenetres * 3)
        XCTAssertEqual(econome.barreMenus, normal.barreMenus * 3)
    }

    func testRythmeNormal_valeursHistoriques() {
        XCTAssertEqual(IndexFenetres(
            espaces: EspacesFactices(),
            systeme: FenetresFactices(),
            evenements: Evenements()
        ).periode, .seconds(3))
        XCTAssertEqual(RythmeObservation.normal.barreMenus, SuiviBarreMenus.attenteLente)
    }

    /// Un écran personnalisé ne garde pas la loupe que le mode coupe partout.
    func testEcranPersonnalise_leModeLEmporte() {
        var reglages = reglagesComplets()
        var surcharges = SurchargesEcran()
        surcharges.tailleLogo = 20
        surcharges.loupe = true
        surcharges.apercus = true
        surcharges.survol = .basculeInstantanee
        surcharges.fondFlou = .toujours
        reglages.surchargesEcrans["A"] = surcharges

        let ecran = reglages.effectifs.pour(ecran: "A")
        XCTAssertFalse(ecran.loupe)
        XCTAssertFalse(ecran.apercus)
        XCTAssertEqual(ecran.survol, .clicSeulement)
        XCTAssertEqual(ecran.fondFlou, .chevauchement)
        XCTAssertEqual(ecran.tailleLogo, 20, "ce que le mode ne coupe pas reste à l'écran")
        XCTAssertEqual(reglages.surchargesEcrans["A"], surcharges, "surcharges enregistrées intactes")
    }

    func testEnregistreEtRelu_ancienFichierCoupe() throws {
        let donnees = try JSONEncoder().encode(reglagesComplets())
        XCTAssertTrue(try JSONDecoder().decode(Reglages.self, from: donnees).modePerformance)
        let ancien = Data("{\"loupe\": false}".utf8)
        XCTAssertFalse(try JSONDecoder().decode(Reglages.self, from: ancien).modePerformance)
    }

    // MARK: Réglages

    func testPages_disentCeQuiEstCoupe() {
        var reglages = Reglages.standard
        XCTAssertNil(Module.apercus.raisonInactif(reglages))
        XCTAssertNil(Module.icones.effetPerformance(reglages))
        reglages.modePerformance = true
        XCTAssertNotNil(Module.apercus.raisonInactif(reglages))
        XCTAssertNotNil(Module.sansClic.raisonInactif(reglages), "enfant des aperçus")
        XCTAssertNotNil(Module.focusEcrans.raisonInactif(reglages))
        XCTAssertTrue(Module.sansClic.coupeParPerformance(reglages))
        XCTAssertFalse(Module.icones.coupeParPerformance(reglages))
        var sansApercus = reglages
        sansApercus.apercus = false
        XCTAssertFalse(Module.sansClic.coupeParPerformance(sansApercus), "c'est Aperçus qui manque, pas le mode")
        for module in [Module.bureaux, .icones, .apparence, .ecrans] {
            XCTAssertNotNil(module.effetPerformance(reglages), "\(module)")
        }
        XCTAssertNil(Module.etagere.raisonInactif(reglages))
        XCTAssertNil(Module.etagere.effetPerformance(reglages))
    }

    /// Fond flou déjà économe : la page Apparence, où rien n'est grisé, n'a rien à dire. Bureaux et Icônes
    /// expliquent toujours leurs options grisées, même déjà coupées.
    func testPages_expliquentLesOptionsGrisees() {
        var reglages = Reglages.standard
        reglages.modePerformance = true
        reglages.survol = .clicSeulement
        reglages.loupe = false
        reglages.badgesApps = .non
        reglages.repereFocus = .aucun
        reglages.fondFlou = .jamais
        XCTAssertNil(Module.apparence.effetPerformance(reglages))
        for module in [Module.bureaux, .icones, .ecrans] {
            XCTAssertNotNil(module.effetPerformance(reglages), "\(module)")
        }
    }

    /// Une page dont le contenu est éteint n'accuse pas le mode.
    func testPages_silencieusesSiContenuEteint() {
        var reglages = Reglages.standard
        reglages.modePerformance = true
        reglages.logosAffiches = false
        XCTAssertNil(Module.icones.effetPerformance(reglages))
        XCTAssertNotNil(Module.bureaux.effetPerformance(reglages))
    }

    func testRetablir_coupeLeMode() {
        let reglages = reglagesComplets()
        XCTAssertEqual(Module.performance.modifications(dans: reglages), 1)
        XCTAssertFalse(Module.performance.reinitialiser(reglages).modePerformance)
    }

    // MARK: Animations et ombres

    func testRessorts_aucuneAnimation() {
        let ressorts = Ressorts()
        ressorts.modePerformance = true
        for cle in ["position", "bounds", "opacity", "backgroundColor"] {
            let calque = CALayer.barre(ressorts)
            changerCalques(anime: true) { calque.setValue(calque.value(forKey: cle), forKey: cle) }
            XCTAssertNil(calque.animationKeys(), cle)
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.35)
            XCTAssertTrue(ressorts.action(for: calque, forKey: cle) is NSNull, cle)
            CATransaction.commit()
        }
    }

    func testLogosQuiSeChevauchent_sansOmbre() {
        let ressorts = Ressorts()
        ressorts.modePerformance = true
        let calques = CalquesPastille(echelle: 2, ressorts: ressorts)
        let parametres = ParametresMiseEnPage.standard
        let fenetres = (0 ..< 3).map { Fenetre(id: CGWindowID(10 + $0), pid: 1, bundle: "app\($0)") }
        let icone = NSImage(size: NSSize(width: 64, height: 64))
        let taille = parametres.tailleLogo
        calques.placerLogos(
            fenetres,
            disposition: DispositionLogos(positions: [0, taille / 2, taille], reste: 0, positionReste: nil),
            parametres: parametres,
            icone: { _ in icone },
            anime: false
        )
        XCTAssertTrue(fenetres.allSatisfy { calques.logos[$0.id]?.contents as? NSImage === icone })
    }

    /// Disposition inchangée : l'ombre suit quand même le mode.
    func testBasculeDuMode_ombreSuitSansRedisposer() {
        let ressorts = Ressorts()
        let calques = CalquesPastille(echelle: 2, ressorts: ressorts)
        let parametres = ParametresMiseEnPage.standard
        let fenetres = (0 ..< 3).map { Fenetre(id: CGWindowID(10 + $0), pid: 1, bundle: "app\($0)") }
        let icone = NSImage(size: NSSize(width: 64, height: 64))
        let taille = parametres.tailleLogo
        calques.placerLogos(
            fenetres,
            disposition: DispositionLogos(positions: [0, taille / 2, taille], reste: 0, positionReste: nil),
            parametres: parametres,
            icone: { _ in icone },
            anime: false
        )
        XCTAssertTrue(fenetres.allSatisfy { calques.logos[$0.id]?.contents as? NSImage !== icone })
        ressorts.modePerformance = true
        calques.actualiserOmbre()
        XCTAssertTrue(fenetres.allSatisfy { calques.logos[$0.id]?.contents as? NSImage === icone })
        ressorts.modePerformance = false
        calques.actualiserOmbre()
        XCTAssertTrue(fenetres.allSatisfy { calques.logos[$0.id]?.contents as? NSImage !== icone })
    }

    // MARK: Rythme des services

    func testBarreMenusLoin_rythmeDesReglages() {
        let ecrans = EcransFactices(ecrans: [Fabrique.ecran("A", x: 0, largeur: 2560)])
        ecrans.souris = CGPoint(x: 500, y: 500)
        let suivi = SuiviBarreMenus(
            systeme: nil,
            ecrans: ecrans,
            suivi: { _ in true },
            changement: { _, _ in }
        )
        suivi.attenteLoin = RythmeObservation.econome.barreMenus
        XCTAssertEqual(suivi.tour(), .milliseconds(300))
    }
}

/// Le mode vu de bout en bout : réglages enregistrés, barres, services et menu.
@MainActor
final class ModePerformanceCoordinateurTests: XCTestCase {
    private let magasin = MagasinMemoire()

    private func monter() -> Coordinateur {
        let coordinateur = Coordinateur(adaptateurs: AdaptateursSysteme(
            espaces: EspacesFactices(),
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: []),
            accessibilite: AccessibiliteFactice(),
            actions: ActionsFactices(),
            commutateur: CommutateurFactice(),
            autorisations: AutorisationsAccordees(),
            magasin: magasin,
            lancement: LancementFactice(),
            ecransNommes: { [EcranNomme(id: "A", nom: "Écran A")] },
            notificationsEspace: NotificationCenter(),
            interception: InterceptionFactice(),
            observation: ObservationFactice(),
            arguments: ["TopDock"]
        ))
        addTeardownBlock { @MainActor in
            coordinateur.preferences?.window?.close()
            coordinateur.arreter()
        }
        return coordinateur
    }

    func testAllumerPuisCouper_rendTout() {
        let coordinateur = monter()
        coordinateur.lancer()
        XCTAssertEqual(coordinateur.nombreFilets, 2)
        var reglages = coordinateur.reglages
        reglages.modePerformance = true
        coordinateur.appliquer(reglages)

        XCTAssertFalse(coordinateur.barres.reglages.loupe)
        XCTAssertEqual(coordinateur.barres.reglages.survol, .clicSeulement)
        XCTAssertTrue(coordinateur.reglages.loupe, "réglage gardé")
        XCTAssertTrue(magasin.reglages.loupe, "réglage enregistré gardé")
        XCTAssertTrue(magasin.reglages.apercus)
        XCTAssertEqual(coordinateur.indexFenetres.periode, .seconds(9))
        XCTAssertEqual(coordinateur.nombreFilets, 2, "filets remplacés, pas ajoutés")

        reglages.modePerformance = false
        coordinateur.appliquer(reglages)
        XCTAssertEqual(coordinateur.barres.reglages, coordinateur.reglages)
        XCTAssertEqual(coordinateur.indexFenetres.periode, .seconds(3))
        XCTAssertEqual(coordinateur.nombreFilets, 2)
    }

    func testRelance_modeDejaActif() {
        var reglages = Reglages.standard
        reglages.modePerformance = true
        magasin.enregistrer(reglages)
        let coordinateur = monter()
        coordinateur.lancer()
        XCTAssertFalse(coordinateur.barres.reglages.loupe)
        XCTAssertEqual(coordinateur.indexFenetres.periode, .seconds(9))
        XCTAssertEqual(coordinateur.suiviBarreMenus.attenteLoin, .milliseconds(300))
    }

    func testPause_nInstallePasLesFiletsAuChangement() {
        let coordinateur = monter()
        coordinateur.lancer()
        coordinateur.basculerPause()
        coordinateur.basculerModePerformance()
        XCTAssertEqual(coordinateur.nombreFilets, 0, "en pause, rien ne repart")
        coordinateur.basculerPause()
        XCTAssertEqual(coordinateur.nombreFilets, 2)
        XCTAssertEqual(coordinateur.indexFenetres.periode, .seconds(9))
    }

    func testMenu_reprisParLesPreferencesOuvertes() throws {
        let coordinateur = monter()
        coordinateur.lancer()
        coordinateur.ouvrirPreferences()
        let modele = try XCTUnwrap(coordinateur.preferences?.modele)
        coordinateur.basculerModePerformance()
        XCTAssertTrue(modele.reglages.modePerformance)
        modele.reglages.tailleLogo = 20
        XCTAssertTrue(coordinateur.reglages.modePerformance, "un changement suivant ne l'écrase pas")
    }
}
