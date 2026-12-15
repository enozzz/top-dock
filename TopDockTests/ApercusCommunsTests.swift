import XCTest
@testable import TopDock

/// Réglages d'aperçus communs à tous les bureaux par défaut ; à part pour le bureau courant et les autres
/// bureaux seulement sur demande.
final class ApercusCommunsTests: XCTestCase {
    func testParDefaut_lesMemesPourTousLesBureaux() {
        var reglages = Reglages.standard
        XCTAssertFalse(reglages.apercusDistincts)
        reglages.apercusCourant.taille = 1.5
        reglages.apercusAutres.taille = 0.8
        XCTAssertEqual(reglages.reglagesApercus(courant: false).taille, 1.5, "ceux du bureau courant valent partout")
        reglages.apercusDistincts = true
        XCTAssertEqual(reglages.reglagesApercus(courant: false).taille, 0.8)
        XCTAssertEqual(reglages.reglagesApercus(courant: true).taille, 1.5)
    }

    func testCommuns_lesAutresBureauxSuiventALEnregistrement() throws {
        var reglages = Reglages.standard
        reglages.apercusCourant.ou = .tousLesBureaux
        reglages.apercusAutres.ou = .bureau
        let bornes = reglages.bornes()
        XCTAssertEqual(bornes.apercusAutres, bornes.apercusCourant)
        let lu = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertFalse(lu.apercusDistincts)
        XCTAssertEqual(lu.apercusAutres.ou, .tousLesBureaux)
    }

    func testCommunsSansAperçu_restentSansAperçu_memeSurUnEcranQuiLesAllume() throws {
        let json = #"{"apercus":false,"apercusCourant":{"actifs":false},"apercusAutres":{"actifs":false},"#
            + #""surchargesEcrans":{"B":{"apercus":true}}}"#
        let lu = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertFalse(lu.apercusDistincts)
        XCTAssertFalse(lu.apercus, "l'interrupteur du module n'est pas touché")
        let ecranB = try XCTUnwrap(lu.surchargesEcrans["B"]).appliquer(sur: lu)
        XCTAssertFalse(ecranB.apercusPermis(courant: true), "toujours aucun aperçu sur l'écran B")
        XCTAssertFalse(ecranB.apercusPermis(courant: false))
    }

    func testAncienFormat_aucunAperçu_devientCommunSansAperçu() throws {
        let json = #"{"apercusBureauAffiche":false,"apercusAutresBureaux":false}"#
        let lu = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertFalse(lu.apercusDistincts)
        XCTAssertTrue(lu.apercus)
        XCTAssertFalse(lu.apercusPermis(courant: true))
        XCTAssertFalse(lu.apercusPermis(courant: false))
    }

    func testCleIllisible_comparaisonDesDeuxJeux() throws {
        let json = #"{"apercusDistincts":"oui","apercusAutres":{"mode":"bureau"}}"#
        let lu = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertTrue(lu.apercusDistincts, "jeux différents : à part")
        XCTAssertEqual(lu.apercusAutres.mode, .bureau)
    }

    func testAPartSansAperçu_bornesNeTouchentARien() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.actifs = false
        reglages.apercusAutres.actifs = false
        reglages.apercusAutres.taille = 1.5
        XCTAssertEqual(reglages.bornes(), reglages)
    }

    func testCommuns_unChangementNeCompteQuUneFois() {
        var reglages = Reglages.standard
        reglages.apercusCourant.taille = 1.5
        reglages.accorderApercus()
        XCTAssertEqual(Module.apercus.modifications(dans: reglages), 1)
        reglages.apercusDistincts = true
        XCTAssertEqual(Module.apercus.modifications(dans: reglages), 3, "à part : l'interrupteur et les deux jeux")
    }

    func testAnciensReglagesDifferents_restentAPart() throws {
        let json = #"{"apercusCourant":{"ou":"tousLesBureaux","bureauxVides":true},"#
            + #""apercusAutres":{"ou":"bureau"}}"#
        let lu = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertTrue(lu.apercusDistincts, "rien ne change pour qui les avait déjà distingués")
        XCTAssertEqual(lu.reglagesApercus(courant: true).ou, .tousLesBureaux)
        XCTAssertEqual(lu.reglagesApercus(courant: false).ou, .bureau)
        XCTAssertFalse(lu.reglagesApercus(courant: false).bureauxVides)
    }

    func testAnciensReglagesIdentiques_deviennentCommuns() throws {
        let json = #"{"apercusCourant":{"taille":1.6},"apercusAutres":{"taille":1.6}}"#
        let lu = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertFalse(lu.apercusDistincts)
        XCTAssertEqual(lu.reglagesApercus(courant: false).taille, 1.6)
    }

    func testAPart_gardeesALAllerRetour() throws {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusAutres.mode = .bureau
        let lu = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertEqual(lu, reglages)
    }

    func testRetablirLesAperçus_lesRendCommuns() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusAutres.mode = .bureau
        let retablis = Module.apercus.reinitialiser(reglages)
        XCTAssertFalse(retablis.apercusDistincts)
        XCTAssertEqual(retablis.apercusAutres, ReglagesApercus())
    }
}

/// La page Aperçus : un seul jeu de réglages, sauf si le bureau courant est réglé à part.
@MainActor
final class PageApercusCommunsTests: XCTestCase {
    private var envoyes: [Reglages] = []

    private func modele(_ reglages: Reglages = .standard) -> ModelePreferences {
        ModelePreferences(
            reglages: reglages,
            ecrans: [EcranNomme(id: "A", nom: "Intégré")],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { [unowned self] in envoyes.append($0) }
        )
    }

    func testCommuns_unChangementVautPourTousLesBureaux() {
        let modele = modele()
        modele.apercusAutresMontres = true
        XCTAssertFalse(modele.apercusParGenre, "pas de choix du genre de bureau")
        XCTAssertEqual(modele.cheminApercus, \Reglages.apercusCourant)
        modele.modifierApercus { $0.taille = 1.5 }
        XCTAssertEqual(modele.reglages.apercusCourant.taille, 1.5)
        XCTAssertEqual(modele.reglages.apercusAutres.taille, 1.5)
        XCTAssertEqual(envoyes.count, 1, "un seul changement transmis")
    }

    func testAPart_lesAutresBureauxPartentDesReglagesCommuns() {
        let modele = modele()
        modele.modifierApercus { $0.taille = 1.5 }
        modele.apercusDistincts = true
        XCTAssertTrue(modele.apercusParGenre)
        XCTAssertEqual(modele.reglages.apercusAutres.taille, 1.5)
        modele.apercusAutresMontres = true
        modele.modifierApercus { $0.mode = .bureau }
        XCTAssertEqual(modele.reglages.apercusAutres.mode, .bureau)
        XCTAssertEqual(modele.reglages.apercusCourant.mode, .fenetres, "le bureau courant garde les siens")
    }

    func testCommunsDeNouveau_lesReglagesMontresValentPourTous() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.taille = 0.8
        reglages.apercusAutres.taille = 1.5
        let modele = modele(reglages)
        modele.apercusAutresMontres = true
        modele.apercusDistincts = false
        XCTAssertFalse(modele.apercusAutresMontres)
        XCTAssertEqual(modele.reglages.apercusCourant.taille, 1.5, "ce qu'on voyait reste")
        XCTAssertEqual(modele.reglages.apercusAutres.taille, 1.5)
        XCTAssertEqual(envoyes.count, 1)
    }

    func testRallumerAussitot_rendLesReglagesAPart() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.taille = 0.8
        reglages.apercusAutres.mode = .bureau
        let modele = modele(reglages)
        modele.apercusDistincts = false
        XCTAssertEqual(modele.reglages.apercusAutres.mode, .fenetres, "communs : ceux du bureau courant")
        modele.apercusDistincts = true
        XCTAssertEqual(modele.reglages.apercusCourant.taille, 0.8)
        XCTAssertEqual(modele.reglages.apercusAutres.mode, .bureau, "rien n'est perdu à l'essai")
    }

    func testRallumerApresUnChangement_lesAutresBureauxPartentDesReglagesCommuns() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusAutres.mode = .bureau
        let modele = modele(reglages)
        modele.apercusDistincts = false
        modele.modifierApercus { $0.taille = 1.5 }
        modele.apercusDistincts = true
        XCTAssertEqual(modele.reglages.apercusAutres.mode, .fenetres)
        XCTAssertEqual(modele.reglages.apercusAutres.taille, 1.5)
    }

    func testCommunsDeNouveau_unGenreSansAperçuLaisseLaPlaceALAutre() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.actifs = false
        reglages.apercusAutres.taille = 1.5
        let modele = modele(reglages)
        modele.apercusDistincts = false
        XCTAssertTrue(modele.reglages.apercus)
        XCTAssertTrue(modele.reglages.apercusCourant.actifs)
        XCTAssertEqual(modele.reglages.apercusCourant.taille, 1.5)
    }

    func testCommunsDeNouveau_aucunAperçu_resteSansAperçu() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.actifs = false
        reglages.apercusAutres.actifs = false
        let modele = modele(reglages)
        modele.apercusDistincts = false
        XCTAssertTrue(modele.reglages.apercus, "l'interrupteur du module n'est pas touché")
        XCTAssertFalse(modele.reglages.apercusCourant.actifs, "toujours aucun aperçu")
        XCTAssertFalse(modele.reglages.apercusAutres.actifs)
        XCTAssertNil(modele.incoherenceApercus, "l'interrupteur « Aperçus sur tous les bureaux » le dit déjà")
    }

    func testAPartSansAperçu_leMessageLeDit() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.actifs = false
        reglages.apercusAutres.actifs = false
        XCTAssertNotNil(modele(reglages).incoherenceApercus)
    }

    func testIconesSeules_pasDeChoixDuGenreDeBureau() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.contenu = .iconesSeules
        let modele = modele(reglages)
        modele.apercusAutresMontres = true
        XCTAssertFalse(modele.apercusParGenre)
        XCTAssertEqual(modele.cheminApercus, \Reglages.apercusCourant)
    }
}

/// Les barres suivent les réglages communs sur tous les bureaux.
@MainActor
final class BarresApercusCommunsTests: XCTestCase {
    func testCommuns_memesAperçusSurLesAutresBureaux() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.survol = .clicSeulement
            $0.apercusCourant.taille = 1.5
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouvert, true, "bureau 2, non affiché")
        XCTAssertEqual(mt.apercus?.taille, 1.5, "les réglages du bureau courant valent aussi ici")
    }
}
