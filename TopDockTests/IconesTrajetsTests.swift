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

    /// Panneau à l'horloge `horloge` (trajets en route jusqu'à leur arrivée).
    private func panneau(_ horloge: HorlogeFactice = HorlogeFactice()) -> IconesAligneesPanel {
        let panneau = IconesAligneesPanel(ressorts: Ressorts())
        panneau.horloge = { horloge.maintenant.timeIntervalSinceReferenceDate }
        addTeardownBlock { @MainActor in
            panneau.arreterRetour()
            panneau.orderOut(nil)
        }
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
        // La bande défile pendant son trajet : revenue dans le cadre, elle est encore en route.
        panneau.decaler(0, visibles: [1])
        XCTAssertTrue(panneau.iconeVisible(1))
        XCTAssertTrue(panneau.enRoute(1))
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
        let horloge = HorlogeFactice()
        let panneau = panneau(horloge)
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        let posee = alignement([1: CGPoint(x: 500, y: 300)])
        panneau.montrer(posee, barre: barre([1: repos]), zone: zone)
        XCTAssertTrue(panneau.enRoute(1))
        horloge.avancer(0.5)
        XCTAssertFalse(panneau.enRoute(1), "posée")
        let copie = try XCTUnwrap(panneau.calqueIcone(1))
        var fini = false
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) { fini = true }
        panneau.montrer(posee, barre: barre([1: repos]), zone: zone)
        XCTAssertTrue(panneau.calqueIcone(1) === copie, "aucune copie recréée : pas de saut vers la barre")
        XCTAssertEqual(panneau.cadreModele(1)?.midX ?? 0, 500, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(try animationsTrajet(panneau, 1).count, 4, "le nouveau trajet s'ajoute au retour")
        XCTAssertFalse(fini)
        XCTAssertTrue(panneau.enRoute(1), "repartie vers sa miniature")
        horloge.avancer(TrajetIcone.duree + 0.01)
        XCTAssertFalse(panneau.enRoute(1))
    }

    func testBascule_lesNouvellesCopiesSontEnRouteJusquALeurArrivee() {
        let horloge = HorlogeFactice()
        let panneau = panneau(horloge)
        let logos: [CGWindowID: CGRect] = [
            1: CGRect(x: 50, y: 580, width: 20, height: 20), 2: CGRect(x: 90, y: 580, width: 20, height: 20),
        ]
        panneau.montrer(alignement([1: CGPoint(x: 300, y: 300)]), barre: barre(logos), zone: zone)
        horloge.avancer(0.5)
        panneau.basculer(
            vers: alignement([2: CGPoint(x: 600, y: 300)]),
            barre: barre(logos),
            repos: [1: ArriveeLogo(cadre: logos[1] ?? .zero)],
            zone: zone
        ) {}
        XCTAssertFalse(panneau.iconeVisible(1), "l'ancienne copie repart vers sa pastille")
        XCTAssertTrue(panneau.enRoute(2))
        horloge.avancer(TrajetIcone.duree + 0.01)
        XCTAssertFalse(panneau.enRoute(2))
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
        XCTAssertFalse(panneau.enRoute(1), "sans trajet, posée aussitôt")
    }
}

// MARK: - Retour calé sur les logos affichés

extension IconesTrajetsTests {
    func testRetour_chaqueImage_lesCopiesSontSurLesLogosAffiches_trajetCompris() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        var affiche = repos
        panneau.logosAffiches = { [1: ArriveeLogo(cadre: affiche)] }
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {}
        XCTAssertNotNil(panneau.horlogeRetour, "une horloge d'images le temps du retour")
        panneau.horlogeRetour?.arreter()
        // La loupe de la barre grossit et pousse le logo : la copie y est à l'image suivante, sans couper son
        // trajet.
        affiche = CGRect(x: 80, y: 570, width: 30, height: 30)
        panneau.imageRetour()
        let modele = try XCTUnwrap(panneau.cadreModele(1))
        XCTAssertEqual(modele.midX, affiche.midX, accuracy: 0.01)
        XCTAssertEqual(modele.width, affiche.width, accuracy: 0.01)
        XCTAssertFalse(try animationsTrajet(panneau, 1).isEmpty, "le trajet en cours continue")
        // Les cadres d'arrivée de la loupe, en avance sur l'affiché, ne la déplacent pas entre deux images.
        panneau.suivreRepos([1: ArriveeLogo(cadre: repos.offsetBy(dx: 100, dy: 0))])
        XCTAssertEqual(try XCTUnwrap(panneau.cadreModele(1)).midX, affiche.midX, accuracy: 0.01)
    }

    func testRetour_pendantLeFondu_lesCopiesSuiventEncore_puisLHorlogeSArrete() throws {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 100, y: 500)]), barre: barre([1: repos]), zone: zone)
        var affiche = repos
        panneau.logosAffiches = { [1: ArriveeLogo(cadre: affiche)] }
        let arrivee = expectation(description: "logos remontrés")
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) { arrivee.fulfill() }
        // Images avancées à la main : une attente chargée n'arrête pas l'horloge par son délai.
        panneau.horlogeRetour?.arreter()
        wait(for: [arrivee], timeout: 3)
        // Le vrai logo est remontré, la copie se dissout dessus : elle le suit toujours.
        XCTAssertNotNil(panneau.horlogeRetour)
        affiche = repos.offsetBy(dx: 12, dy: 0)
        panneau.imageRetour()
        XCTAssertEqual(try XCTUnwrap(panneau.cadreModele(1)).midX, affiche.midX, accuracy: 0.01)
        // Un nouvel alignement : plus de retour à suivre, aussitôt.
        panneau.montrer(alignement([1: CGPoint(x: 100, y: 500)]), barre: barre([1: repos]), zone: zone)
        XCTAssertNil(panneau.horlogeRetour)
        XCTAssertNil(panneau.logosAffiches)
    }

    func testRetour_aussitotRepris_leDelaiRepartDeCeRetour() {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        let logos: @MainActor @Sendable () -> [CGWindowID: ArriveeLogo] = { [1: ArriveeLogo(cadre: repos)] }
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        panneau.logosAffiches = logos
        panneau.ramener(vers: logos(), anime: true) {}
        panneau.horlogeRetour?.arreter()
        panneau.imageRetour(0.5)
        // La souris revient sur les aperçus et en repart dans la même image.
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        panneau.logosAffiches = logos
        panneau.ramener(vers: logos(), anime: true) {}
        panneau.horlogeRetour?.arreter()
        panneau.imageRetour(0.6)
        XCTAssertNotNil(panneau.horlogeRetour, "0,6 s depuis ce retour : le fondu est encore suivi")
    }

    func testRetour_sansGlissement_aucuneHorloge() {
        let ressorts = Ressorts()
        ressorts.animationsReduites = true
        let panneau = IconesAligneesPanel(ressorts: ressorts)
        addTeardownBlock { @MainActor in
            panneau.arreterRetour()
            panneau.orderOut(nil)
        }
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        panneau.logosAffiches = { [1: ArriveeLogo(cadre: repos)] }
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {}
        XCTAssertNil(panneau.horlogeRetour, "les copies s'effacent sur place : rien à suivre")
    }

    func testRetour_auDelaDuDelai_lHorlogeSArreteMemeSansFin() {
        let panneau = panneau()
        let repos = CGRect(x: 50, y: 580, width: 20, height: 20)
        panneau.montrer(alignement([1: CGPoint(x: 500, y: 300)]), barre: barre([1: repos]), zone: zone)
        panneau.logosAffiches = { [1: ArriveeLogo(cadre: repos)] }
        panneau.ramener(vers: [1: ArriveeLogo(cadre: repos)], anime: true) {}
        panneau.horlogeRetour?.arreter()
        panneau.imageRetour(0.6)
        XCTAssertNotNil(panneau.horlogeRetour, "trajet et fondu")
        panneau.imageRetour(0.5)
        XCTAssertNil(panneau.horlogeRetour, "plus rien ne tourne après le délai")
    }
}
