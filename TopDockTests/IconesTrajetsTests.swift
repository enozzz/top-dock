import XCTest
@testable import TopDock

/// Trajets relatifs des copies de logos : le modèle est à l'arrivée, l'écart est porté par des animations
/// additives ; défilement, déplacement du panneau, loupe et aller-retour ne coupent rien.
@MainActor
final class IconesTrajetsTests: XCTestCase {
    private let zone = CGRect(x: 0, y: 0, width: 1000, height: 600)

    private func alignement(_ centres: [CGWindowID: CGPoint]) -> AlignementIcones {
        AlignementIcones(
            cibles: centres.sorted { $0.key < $1.key }
                .map { CibleIcone(fenetre: $0.key, logo: $0.key, centre: $0.value) },
            cote: 24,
            repos: 20
        )
    }

    private func barre(_ logos: [CGWindowID: CGRect]) -> LogosBarre {
        LogosBarre(
            pastille: CGRect(x: 0, y: 580, width: 300, height: 20),
            logos: logos.sorted { $0.key < $1.key }
                .map { LogoAligne(fenetre: $0.key, cadre: $0.value, image: CALayer()) }
        )
    }

    private func panneau() -> IconesAligneesPanel {
        let panneau = IconesAligneesPanel(ressorts: Ressorts())
        addTeardownBlock { @MainActor in panneau.orderOut(nil) }
        return panneau
    }

    private func animationsTrajet(_ panneau: IconesAligneesPanel, _ id: CGWindowID) throws -> [CAPropertyAnimation] {
        let calque = try XCTUnwrap(panneau.calqueIcone(id))
        return (calque.animationKeys() ?? []).filter { $0.hasPrefix(TrajetIcone.prefixe) }
            .compactMap { calque.animation(forKey: $0) as? CAPropertyAnimation }
    }

    func testAller_modeleALArrivee_trajetAdditif() throws {
        let panneau = panneau()
        panneau.montrer(
            alignement([1: CGPoint(x: 500, y: 300)]),
            barre: barre([1: CGRect(x: 50, y: 580, width: 20, height: 20)]),
            zone: zone
        )
        XCTAssertEqual(panneau.cadreModele(1)?.midX ?? 0, 500, accuracy: 0.01)
        let animations = try animationsTrajet(panneau, 1)
        XCTAssertEqual(Set(animations.compactMap(\.keyPath)), ["position", "bounds.size"])
        XCTAssertTrue(animations.allSatisfy(\.isAdditive), "un défilement doit s'ajouter au trajet")
    }

    /// Lu après validation de la transaction : `beginTime` y est renseigné.
    private func assertMemeDebut(_ animations: [CAPropertyAnimation]) throws {
        let debuts = Set(animations.map(\.beginTime))
        XCTAssertEqual(debuts.count, 1, "même début pour toutes les copies")
        XCTAssertGreaterThan(try XCTUnwrap(debuts.first), 0, "lu après validation")
    }

    func testAller_toutesLesCopiesPartentEtArriventEnsemble_enLigneDroite() throws {
        let panneau = panneau()
        panneau.montrer(
            alignement([1: CGPoint(x: 200, y: 300), 2: CGPoint(x: 500, y: 300), 3: CGPoint(x: 800, y: 300)]),
            barre: barre([
                1: CGRect(x: 50, y: 580, width: 20, height: 20),
                2: CGRect(x: 70, y: 580, width: 20, height: 20),
                3: CGRect(x: 90, y: 580, width: 20, height: 20),
            ]),
            zone: zone
        )
        CATransaction.flush()
        let animations = try [1, 2, 3].flatMap { try animationsTrajet(panneau, $0) }
        XCTAssertEqual(animations.count, 6)
        XCTAssertTrue(animations.allSatisfy { $0 is CABasicAnimation }, "ligne droite : ni courbe ni image clé")
        XCTAssertEqual(Set(animations.map(\.duration)), [TrajetIcone.duree])
        try assertMemeDebut(animations)
    }

    func testRetour_toutesLesCopiesPartentEnsemble() throws {
        let panneau = panneau()
        let repos: [CGWindowID: CGRect] = [
            1: CGRect(x: 50, y: 580, width: 20, height: 20),
            2: CGRect(x: 70, y: 580, width: 20, height: 20),
        ]
        panneau.montrer(
            alignement([1: CGPoint(x: 200, y: 300), 2: CGPoint(x: 800, y: 300)]),
            barre: barre(repos),
            zone: zone
        )
        CATransaction.flush()
        let allers = try [1, 2].flatMap { try animationsTrajet(panneau, $0) }
        panneau.ramener(vers: repos.mapValues { ArriveeLogo(cadre: $0) }, anime: true) {}
        CATransaction.flush()
        let debutAller = try XCTUnwrap(allers.map(\.beginTime).max())
        let retours = try [1, 2].flatMap { try animationsTrajet(panneau, $0) }.filter { $0.beginTime > debutAller }
        XCTAssertEqual(retours.count, 4)
        try assertMemeDebut(retours)
    }

    func testAller_partDuCadreAffiche_loupeComprise() throws {
        let panneau = panneau()
        var logo = barre([1: CGRect(x: 50, y: 580, width: 20, height: 20)])
        logo.logos[0].affiche = CGRect(x: 40, y: 560, width: 40, height: 40)
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: logo, zone: zone)
        let animations = try animationsTrajet(panneau, 1)
        let taille = try XCTUnwrap(animations.first { $0.keyPath == "bounds.size" } as? CABasicAnimation)
        XCTAssertEqual((taille.fromValue as? NSValue)?.sizeValue.width ?? 0, 40 - 24, accuracy: 0.01)
    }

    func testDefilementPendantLAller_lesCopiesVontSurLaNouvellePlace_sansCouperLeTrajet() throws {
        let panneau = panneau()
        panneau.montrer(
            alignement([1: CGPoint(x: 500, y: 300)]),
            barre: barre([1: CGRect(x: 50, y: 580, width: 20, height: 20)]),
            zone: zone
        )
        let avant = try animationsTrajet(panneau, 1).count
        panneau.decaler(-120, visibles: [1])
        XCTAssertEqual(panneau.cadreModele(1)?.midX ?? 0, 380, accuracy: 0.01)
        XCTAssertEqual(try animationsTrajet(panneau, 1).count, avant)
        XCTAssertEqual(panneau.alignement?.centres[1]?.x ?? 0, 380, accuracy: 0.01)
    }

    func testPanneauDeplacePendantLAller_lesCopiesLeSuivent() throws {
        let panneau = panneau()
        panneau.montrer(
            alignement([1: CGPoint(x: 500, y: 300)]),
            barre: barre([1: CGRect(x: 50, y: 580, width: 20, height: 20)]),
            zone: zone
        )
        panneau.recaler(alignement([1: CGPoint(x: 500, y: 270)]))
        let modele = try XCTUnwrap(panneau.cadreModele(1))
        XCTAssertEqual(modele.midY, 270, accuracy: 0.01)
        XCTAssertFalse(try animationsTrajet(panneau, 1).isEmpty, "le trajet continue")
    }

    func testLoupePendantLeRetour_laCopieViseLeLogoLaOuIlEst_aSaTaille() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {}
        XCTAssertTrue(panneau.enRetour)
        let agrandi = CGRect(x: 40, y: 560, width: 40, height: 40)
        panneau.suivreRepos([1: ArriveeLogo(cadre: agrandi)])
        let modele = try XCTUnwrap(panneau.cadreModele(1))
        XCTAssertEqual(modele.midX, agrandi.midX, accuracy: 0.01)
        XCTAssertEqual(modele.width, 40, accuracy: 0.01)
    }

    func testRetour_laCopieRejointLeLogo_ombreOpaciteEtPlan() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        let calque = try XCTUnwrap(panneau.calqueIcone(1))
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos, opacite: 0.8, plan: 3)], anime: true) {}
        XCTAssertEqual(calque.shadowOpacity, 0, "l'ombre s'efface pendant le trajet")
        XCTAssertNotNil(calque.animation(forKey: "ombre"))
        XCTAssertEqual(calque.opacity, 0.8, accuracy: 0.001)
        XCTAssertNotNil(calque.animation(forKey: "fondu"))
        XCTAssertEqual(calque.zPosition, 4)
    }

    func testFinDuRetour_leLogoReparaitAvantQueLaCopieDisparaisse() {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 100, y: 500)]), barre: barre([1: repos]), zone: zone)
        var copieAuRetour: CALayer?
        let fini = expectation(description: "logos remontrés")
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {
            copieAuRetour = panneau.calqueIcone(1)
            fini.fulfill()
        }
        wait(for: [fini], timeout: 3)
        XCTAssertNotNil(copieAuRetour, "la copie se dissout sur le logo, elle n'est pas retirée avant lui")
        XCTAssertEqual(copieAuRetour?.opacity, 0)
    }

    func testLaBarreBondit_pendantLeRetour_laCopieRepartAvecLeRessort() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {}
        let calque = try XCTUnwrap(panneau.calqueIcone(1))
        let glissements = { (calque.animationKeys() ?? []).count(where: { $0.hasPrefix("glissement.") }) }
        panneau.suivreRepos([1: ArriveeLogo(cadre: repos.offsetBy(dx: 4, dy: 0))])
        XCTAssertEqual(glissements(), 0, "petit écart : calée sur son logo")
        panneau.suivreRepos([1: ArriveeLogo(cadre: repos.offsetBy(dx: 200, dy: 0))])
        XCTAssertGreaterThan(glissements(), 0, "un bond ne téléporte pas la copie")
    }

    func testRepriseDUneCopieHorsDuCadre_elleSEffaceSansSauter() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        let posee = alignement([1: CGPoint(x: 500, y: 300)])
        panneau.montrer(posee, barre: barre([1: repos]), zone: zone)
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {}
        let avant = try animationsTrajet(panneau, 1).count
        panneau.montrer(posee, barre: barre([1: repos]), zone: zone, visibles: [])
        XCTAssertGreaterThan(try animationsTrajet(panneau, 1).count, avant)
    }

    func testCopieHorsDuCadre_revientAussi_visible() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(
            alignement([1: CGPoint(x: 5000, y: 300)]),
            barre: barre([1: repos]),
            zone: zone,
            visibles: []
        )
        XCTAssertFalse(panneau.iconeVisible(1))
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {}
        XCTAssertTrue(panneau.iconeVisible(1), "elle revient en glissant, pas en surgissant à l'arrivée")
        XCTAssertFalse(try animationsTrajet(panneau, 1).isEmpty)
        let animations = try animationsTrajet(panneau, 1)
        let ecart = try XCTUnwrap(animations.first { $0.keyPath == "position" } as? CABasicAnimation)
        let depart = try XCTUnwrap((ecart.fromValue as? NSValue)?.pointValue)
        XCTAssertLessThanOrEqual(abs(depart.x), panneau.frame.width + 100, "pas depuis l'autre bout du monde")
    }

    func testRetourPuisRetourSurLePanneau_laMemeCopieRepart() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        let posee = alignement([1: CGPoint(x: 500, y: 300)])
        panneau.montrer(posee, barre: barre([1: repos]), zone: zone)
        let copie = try XCTUnwrap(panneau.calqueIcone(1))
        var fini = false
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) { fini = true }
        panneau.montrer(posee, barre: barre([1: repos]), zone: zone)
        XCTAssertTrue(panneau.calqueIcone(1) === copie, "aucune copie recréée : pas de saut vers la barre")
        XCTAssertEqual(panneau.cadreModele(1)?.midX ?? 0, 500, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(try animationsTrajet(panneau, 1).count, 4, "le nouveau trajet s'ajoute au retour")
        XCTAssertFalse(fini)
    }

    func testReduireLesAnimations_aucunTrajet() throws {
        let ressorts = Ressorts()
        ressorts.animationsReduites = true
        let panneau = IconesAligneesPanel(ressorts: ressorts)
        addTeardownBlock { @MainActor in panneau.orderOut(nil) }
        panneau.montrer(
            alignement([1: CGPoint(x: 500, y: 300)]),
            barre: barre([1: CGRect(x: 50, y: 580, width: 20, height: 20)]),
            zone: zone
        )
        XCTAssertTrue(try animationsTrajet(panneau, 1).isEmpty)
        XCTAssertNotNil(panneau.calqueIcone(1)?.animation(forKey: "fondu"))
    }
}
