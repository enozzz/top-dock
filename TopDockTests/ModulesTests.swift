import XCTest
@testable import TopDock

/// Modules des réglages : arbre, réglages propres à chacun, rétablissement d'un module ou de tout.
@MainActor
final class ModulesTests: XCTestCase {
    /// Réglages du module Actions changés de leur valeur par défaut.
    private func changerActions(_ reglages: inout Reglages) {
        reglages.actionClicLogo = .nouvelleFenetre
        reglages.actionOptionClicLogo = .masquerApp
        reglages.actionClicMilieuLogo = .rien
        reglages.actionClicPastille = .rien
        reglages.actionOptionClicPastille = .rien
        reglages.actionClicMilieuPastille = .allerAuBureau
        reglages.margeHautBureau = false
        reglages.margeHautSaufCourant = false
        reglages.raccourcis = ["bureau1": Reglages.Raccourci(code: 18, modificateurs: 2048)]
    }

    /// Chaque réglage changé de sa valeur par défaut (sauf le lancement à l'ouverture de session).
    private func toutChange() -> Reglages {
        var reglages = Reglages.standard
        reglages.survol = .clicSeulement
        reglages.extensionAuSurvol = false
        reglages.loupe = false
        reglages.agrandissementLoupe = 1.5
        reglages.largeurMaxPastille = 300
        reglages.bureauxMontres = .courantPuisTousAuSurvol
        reglages.boutonAjout = false
        reglages.regrouperParApp = true
        reglages.repereFocus = .anneau
        reglages.appsSansFenetre = .ouvertes
        reglages.apercusOu = .bureauxDeLEcran
        reglages.porteeBureaux = .unifie
        reglages.porteeIconesSeules = .unifie
        reglages.porteeEtagere = .unifie
        changerActions(&reglages)
        reglages.iconesDe = .bureauCourant
        reglages.margeNormale = 80
        reglages.margeReduite = 20
        reglages.tailleLogo = 24
        reglages.logosAffiches = false
        reglages.ordreLogos = .parApp
        reglages.opaciteLogoActif = 0.6
        reglages.opaciteLogoAutre = 0.3
        reglages.fondFlou = .jamais
        reglages.apercus = false
        reglages.delaiApercus = 0.5
        reglages.apercusDistincts = true
        reglages.apercusCourant.taille = 1.5
        reglages.apercusAutres.actifs = false
        reglages.logosAutresBureauxActifs = true
        reglages.delaiSurvolPastille = 0.2
        reglages.delaiApercusLoupe = 0.3
        reglages.delaiTailleReelle = 0.8
        reglages.delaiVoisineReelle = 0.3
        reglages.delaiFermetureApercus = 0.5
        reglages.modeSansClic = true
        reglages.dureeSansClic = 0.8
        reglages.sansClicMouvement = true
        reglages.glisserFenetres = false
        reglages.glisserDeposer = false
        reglages.ecransMasques = ["A"]
        reglages.autorisationsAuDemarrage = false
        changerLaSuite(&reglages)
        return reglages
    }

    /// Suite de `toutChange`.
    private func changerLaSuite(_ reglages: inout Reglages) {
        reglages.autresEcransAuSurvol = true
        reglages.fenetresSecondaires = .masquees
        reglages.importance = [.autresBureaux, .iconesBureauCourant]
        reglages.gardeesCourant = .auSurvol
        reglages.gardeesAutres = .auSurvol
        reglages.gardeesSansBureau = .auSurvol
        reglages.gardeesSansDoublon = true
        reglages.gardeesRestent = .partout
        reglages.pastillesConfort = false
        reglages.etagerePlusN = false
        reglages.etagereSeCache = false
        reglages.regrouperDansLesGroupes = true
        reglages.rouvrirReduite = .resterIci
        reglages.margeIcones = 4
        reglages.focusEntreEcrans = true
        reglages.delaiFocusEcrans = 0.2
        reglages.opaciteAutresEcrans = 0.4
        reglages.masquageAutomatique = true
        reglages.etagereAuSurvol = true
        reglages.opaciteEtagere = 0.8
        reglages.eteintesEnCouleur = true
        reglages.iconesMissionControl = true
        reglages.tailleIconesMissionControl = 96
    }

    func testArbre_enfantsSousLeurParentDansLaBarreLaterale() {
        let ordre = Module.ordreAffichage
        XCTAssertEqual(Set(ordre), Set(Module.allCases), "chaque module une fois")
        XCTAssertEqual(ordre.count, Module.allCases.count)
        for module in ordre {
            guard let parent = module.parent, let indexParent = ordre.firstIndex(of: parent),
                  let index = ordre.firstIndex(of: module)
            else { continue }
            XCTAssertLessThan(indexParent, index, "\(module) après \(parent)")
            XCTAssertEqual(module.profondeur, parent.profondeur + 1)
        }
        XCTAssertEqual(Module.icones.descendance, [.icones, .etagere, .organiser])
        XCTAssertEqual(Module.apercus.descendance, [.apercus, .sansClic])
        XCTAssertEqual(Module.ecrans.descendance, [.ecrans, .focusEcrans])
        XCTAssertEqual(
            Module.ordreAffichage,
            [
                .general, .bureaux, .icones, .etagere, .organiser, .apercus, .sansClic, .actions, .apparence,
                .position, .place, .ecrans, .focusEcrans, .missionControl, .performance,
            ]
        )
    }

    /// Chaque module qu'on peut couper a son libellé d'interrupteur et sa phrase, distincts de son titre.
    func testInterrupteurs_libelleEtResume() {
        for module in Module.allCases where module.interrupteur != nil {
            XCTAssertNotEqual(module.libelleInterrupteur, module.titre, "\(module)")
            XCTAssertFalse(module.resume.isEmpty, "\(module)")
        }
    }

    func testBlocsDUnEcran_seRetablissentAvecLaPagePosition() {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.nom = "LG"
        surcharges.loupe = false
        surcharges.position = PositionBarre(cible: .centreEcran)
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertEqual(Module.position.modifications(dans: reglages), 1)
        XCTAssertEqual(Module.ecrans.modifications(dans: reglages), 1)

        let sansPosition = Module.position.reinitialiser(reglages).surchargesEcrans["A"]
        XCTAssertNil(sansPosition?.position)
        XCTAssertEqual(sansPosition?.loupe, false, "la page Écrans garde le sien")
        XCTAssertEqual(sansPosition?.nom, "LG")

        let sansEcrans = Module.ecrans.reinitialiser(reglages).surchargesEcrans["A"]
        XCTAssertEqual(sansEcrans?.position?.cible, .centreEcran, "la page Position garde le sien")
        XCTAssertNil(sansEcrans?.loupe)
        XCTAssertEqual(sansEcrans?.nom, "LG")

        let plusRien = Module.ecrans.reinitialiser(Module.position.reinitialiser(reglages))
        XCTAssertNil(plusRien.surchargesEcrans["A"])
    }

    func testOrdreDUnEcran_seRetablitAvecSaPage() {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.nom = "LG"
        surcharges.loupe = false
        surcharges.position = PositionBarre(cible: .centreEcran)
        surcharges.importance = ElementImportance.ordreStandard.reversed()
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertEqual(Module.place.modifications(dans: reglages), 1)

        let sansOrdre = Module.place.reinitialiser(reglages).surchargesEcrans["A"]
        XCTAssertNil(sansOrdre?.importance)
        XCTAssertEqual(sansOrdre?.loupe, false)
        XCTAssertEqual(sansOrdre?.position?.cible, .centreEcran)

        let sansEcrans = Module.ecrans.reinitialiser(reglages).surchargesEcrans["A"]
        XCTAssertEqual(sansEcrans?.importance, surcharges.importance, "la page Écrans ne touche pas à l'ordre")
        XCTAssertEqual(sansEcrans?.nom, "LG")

        let sansPosition = Module.position.reinitialiser(reglages).surchargesEcrans["A"]
        XCTAssertEqual(sansPosition?.importance, surcharges.importance)
    }

    func testRecouvrementDUnSeulEcran_entreDansLOrdre() {
        var reglages = Reglages.standard
        XCTAssertFalse(reglages.importanceActive.contains(.menusVisibles))
        var surcharges = SurchargesEcran()
        surcharges.recouvrement = RecouvrementZones(recouvrirMenus: true)
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertTrue(reglages.importanceActive.contains(.menusVisibles))
        XCTAssertFalse(reglages.importanceActive.contains(.iconesVisibles))
    }

    /// Réglages rangés là où on les cherche : l'étagère à part des icônes, les marges avec l'ordre
    /// d'importance, l'opacité des icônes dans l'apparence.
    func testRangement_etagereMargesOpacite() {
        var reglages = Reglages.standard
        reglages.appsSansFenetre = .ouvertes
        reglages.gardeesSansDoublon = true
        reglages.margeNormale = 80
        reglages.opaciteLogoAutre = 0.3
        XCTAssertEqual(Module.etagere.modifications(dans: reglages), 2)
        XCTAssertEqual(Module.icones.champs.count(where: { $0.modifie(reglages) }), 0)
        XCTAssertEqual(Module.position.modifications(dans: reglages), 1)
        XCTAssertEqual(Module.apparence.modifications(dans: reglages), 1)
        XCTAssertEqual(Module.etagere.reinitialiser(reglages).appsSansFenetre, .non)
    }

    /// Tous les modules rétablis un par un : on retombe exactement sur les réglages par défaut, donc
    /// chaque réglage appartient à un module.
    func testChaqueReglageAppartientAUnModule() {
        var reglages = toutChange()
        XCTAssertEqual(Module.modificationsTotales(dans: reglages), 72)
        for module in Module.allCases {
            reglages = module.reinitialiser(reglages)
        }
        XCTAssertEqual(reglages, .standard)
    }

    /// Aucun réglage dans deux modules : la somme des modifications par module (sans les enfants)
    /// est le total.
    func testAucunReglageDansDeuxModules() {
        let reglages = toutChange()
        let somme = Module.allCases.reduce(0) { $0 + $1.champs.count(where: { $0.modifie(reglages) }) }
        XCTAssertEqual(somme, Module.modificationsTotales(dans: reglages))
        let parModule = Module.allCases.filter { $0.parent == nil }.reduce(0) { $0 + $1.modifications(dans: reglages) }
        XCTAssertEqual(parModule, somme, "les enfants comptés avec leur parent")
    }

    func testRetablirUnModule_neToucheQueLuiEtSesEnfants() {
        let avant = toutChange()
        let apres = Module.icones.reinitialiser(avant)
        XCTAssertFalse(apres.logosAffiches, "l'interrupteur appartient au contenu de la barre (Général)")
        XCTAssertEqual(apres.tailleLogo, Reglages.standard.tailleLogo)
        XCTAssertTrue(apres.glisserDeposer, "Organiser est un enfant des Icônes")
        XCTAssertFalse(apres.apercus, "les aperçus ne bougent pas")
        XCTAssertEqual(apres.margeNormale, 80)
        XCTAssertEqual(apres.appsSansFenetre, .non, "l'Étagère est un enfant des Icônes")
        XCTAssertEqual(apres.opaciteLogoActif, 0.6, "l'opacité des icônes appartient à l'Apparence")
        XCTAssertEqual(Module.icones.modifications(dans: apres), 0)
    }

    func testToutRetablir_gardeLeLancementALOuverture() {
        var reglages = toutChange()
        reglages.lancementALOuverture = true
        let apres = Module.toutReinitialiser(reglages)
        XCTAssertTrue(apres.lancementALOuverture)
        XCTAssertEqual(Module.modificationsTotales(dans: apres), 0)
    }

    func testRaisonInactif_parentCoupe() {
        var reglages = Reglages.standard
        XCTAssertNil(Module.organiser.raisonInactif(reglages))
        reglages.logosAffiches = false
        XCTAssertEqual(Module.organiser.raisonInactif(reglages), "Demande : Icônes")
        XCTAssertEqual(Module.apercus.raisonInactif(reglages), "Demande : Icônes", "aperçus par fenêtre")
        reglages.apercusDistincts = true
        reglages.apercusAutres.mode = .bureau
        XCTAssertNil(Module.apercus.raisonInactif(reglages), "le bureau en miniature se passe des icônes")
        reglages.apercus = false
        XCTAssertEqual(Module.sansClic.raisonInactif(reglages), "Demande : Aperçus")
        XCTAssertNil(Module.etagere.raisonInactif(Reglages.standard))
        XCTAssertNil(Module.focusEcrans.raisonInactif(reglages), "Écrans n'a pas d'interrupteur")
    }

    func testModele_retablirPuisAnnuler() {
        var envoyes: [Reglages] = []
        let modele = ModelePreferences(
            reglages: toutChange(),
            ecrans: [],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { envoyes.append($0) }
        )
        modele.reinitialiser(.apercus)
        XCTAssertTrue(modele.reglages.apercus)
        XCTAssertEqual(envoyes.last?.apercus, true, "transmis aussitôt")
        XCTAssertNotNil(modele.avantRetablissement)
        modele.annulerRetablissement()
        XCTAssertEqual(modele.reglages, toutChange())
        XCTAssertEqual(envoyes.last, toutChange())
        XCTAssertNil(modele.avantRetablissement)

        modele.toutReinitialiser()
        XCTAssertEqual(Module.modificationsTotales(dans: modele.reglages), 0)
        modele.reglages.tailleLogo = 18
        XCTAssertNil(modele.avantRetablissement, "un autre changement : plus d'annulation")
    }
}
