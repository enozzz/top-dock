import XCTest
@testable import TopDock

/// Ressorts des calques : glissements additifs, « Réduire les animations ».
@MainActor
final class RessortsTests: XCTestCase {
    /// Gardé ici : le délégué d'un calque n'est pas retenu.
    private let ressorts = Ressorts()

    private func calque(_ ressorts: Ressorts) -> CALayer {
        let calque = CALayer.barre(ressorts)
        changerCalques(anime: false) { calque.position = .zero }
        return calque
    }

    private func glissements(_ calque: CALayer) -> [CASpringAnimation] {
        (calque.animationKeys() ?? []).compactMap { calque.animation(forKey: $0) as? CASpringAnimation }
    }

    func testGlissementAdditif_depuisLEcartVersZero() throws {
        let calque = calque(ressorts)
        changerCalques(anime: true) { calque.position = CGPoint(x: 100, y: 0) }
        let glissement = try XCTUnwrap(glissements(calque).first)
        XCTAssertTrue(glissement.isAdditive)
        XCTAssertEqual((glissement.fromValue as? NSValue)?.pointValue, NSPoint(x: -100, y: 0))
        XCTAssertEqual((glissement.toValue as? NSValue)?.pointValue, .zero)
    }

    func testAnimationInterrompue_lesGlissementsSAdditionnent() {
        let calque = calque(ressorts)
        changerCalques(anime: true) { calque.position = CGPoint(x: 100, y: 0) }
        changerCalques(anime: true) { calque.position = CGPoint(x: 40, y: 0) }
        let ecarts = glissements(calque).compactMap { ($0.fromValue as? NSValue)?.pointValue.x }.sorted()
        // Le premier continue depuis l'état affiché, le second part de là où le modèle était.
        XCTAssertEqual(ecarts, [-100, 60])
    }

    func testDecalageSansAnimation_neRelancePasLeGlissement() {
        let calque = calque(ressorts)
        changerCalques(anime: true) { calque.position = CGPoint(x: 100, y: 0) }
        // La fenêtre change de taille autour de la rangée : décalage du modèle, sans action.
        changerCalques(anime: false) { calque.position.x += 30 }
        let glissements = glissements(calque)
        XCTAssertEqual(glissements.count, 1)
        // Additif : l'écart restant s'ajoute à la nouvelle position, sans saut.
        XCTAssertEqual((glissements.first?.fromValue as? NSValue)?.pointValue, NSPoint(x: -100, y: 0))
        XCTAssertEqual(calque.position.x, 130)
    }

    /// Calque élargi (la rangée quand le « + » apparaît) : jamais d'écart de rectangle, dont la largeur
    /// négative serait normalisée par le rendu ; la taille glisse seule, l'origine ne bouge pas.
    func testElargissement_glisseLaTailleSansRectangleNiOrigine() throws {
        let calque = calque(ressorts)
        calque.anchorPoint = .zero
        changerCalques(anime: false) { calque.frame = CGRect(x: 50, y: 0, width: 100, height: 30) }
        changerCalques(anime: true) { calque.frame = CGRect(x: 50, y: 0, width: 130, height: 30) }
        let glissements = glissements(calque)
        XCTAssertEqual(glissements.map(\.keyPath), ["bounds.size"])
        let ecart = try XCTUnwrap((glissements.first?.fromValue as? NSValue)?.sizeValue)
        XCTAssertEqual(ecart, NSSize(width: -30, height: 0))
    }

    /// Ce que Core Animation dessine vraiment (rendu hors écran par `CARenderer`, sans fenêtre) : la
    /// rangée qui s'élargit garde ses sous-calques en place. Avec l'ancien écart de `bounds` en un seul
    /// rectangle, ils étaient dessinés 30 pt plus à droite à la première image alors que `presentation()`
    /// les disait immobiles (la saccade filmée à l'apparition du « + »).
    func testElargissement_rendu_sousCalquesImmobiles() throws {
        let hauteur: CGFloat = 20
        let racine = CALayer()
        let rangee = calque(ressorts)
        let repere = CALayer()
        changerCalques(anime: false) {
            racine.frame = CGRect(x: 0, y: 0, width: 300, height: hauteur)
            racine.backgroundColor = .black
            rangee.anchorPoint = .zero
            rangee.frame = CGRect(x: 50, y: 0, width: 100, height: hauteur)
            repere.frame = CGRect(x: 0, y: 0, width: 10, height: hauteur)
            repere.backgroundColor = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
            rangee.addSublayer(repere)
            racine.addSublayer(rangee)
        }
        // Temps figé : rendu au début du glissement, pas après le temps réel écoulé.
        let rendu = try RenduHorsEcran(racine)
        changerCalques(anime: true) { rangee.frame = CGRect(x: 50, y: 0, width: 130, height: hauteur) }
        XCTAssertFalse(glissements(rangee).isEmpty)

        // Première image du glissement : l'écart y est presque entier.
        let rouges = try rendu.rendre().colonnesRouges()
        XCTAssertEqual(rouges.first, 50, "repère dessiné à \(rouges.first ?? -1) au lieu de 50")
        XCTAssertEqual(rouges.last, 59)
    }

    /// Fond de pastille (point d'ancrage au centre) élargi des deux côtés, surtout à gauche (la place de la
    /// loupe façon Dock) : à la première image, il est dessiné à son cadre de départ. Avec l'ancien écart
    /// en un rectangle, il était dessiné 30 pt plus large de chaque côté (20…179 au lieu de 50…149).
    func testElargissementAGauche_rendu_fondASaPlaceDeDepart() throws {
        let hauteur: CGFloat = 20
        let racine = CALayer()
        let fond = calque(ressorts)
        changerCalques(anime: false) {
            racine.frame = CGRect(x: 0, y: 0, width: 300, height: hauteur)
            racine.backgroundColor = .black
            fond.frame = CGRect(x: 50, y: 0, width: 100, height: hauteur)
            fond.backgroundColor = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
            racine.addSublayer(fond)
        }
        // Temps figé : rendu au début du glissement, pas après le temps réel écoulé.
        let rendu = try RenduHorsEcran(racine)
        changerCalques(anime: true) { fond.frame = CGRect(x: 30, y: 0, width: 130, height: hauteur) }

        let rouges = try rendu.rendre().colonnesRouges()
        XCTAssertEqual(rouges.first, 50, "fond dessiné depuis \(rouges.first ?? -1) au lieu de 50")
        XCTAssertEqual(rouges.last, 149, "fond dessiné jusqu'à \(rouges.last ?? -1) au lieu de 149")
    }

    /// Un rayon marqué glisse avec le cadre (même ressort additif) ; les autres restent un ressort de couleur.
    func testRayonGlissant_glisseCommeLeCadre() throws {
        let marque = calque(ressorts)
        marque.marquerRayonGlissant()
        let autre = calque(ressorts)
        changerCalques(anime: true) {
            marque.cornerRadius = 12
            autre.cornerRadius = 12
        }
        let glissement = try XCTUnwrap(glissements(marque).first)
        XCTAssertTrue(glissement.isAdditive)
        XCTAssertEqual(glissement.keyPath, "cornerRadius")
        XCTAssertEqual((glissement.fromValue as? NSNumber)?.doubleValue, -12)
        XCTAssertEqual(glissement.duration, 0.3, "la durée des cadres")
        let couleur = try XCTUnwrap(autre.animation(forKey: "cornerRadius") as? CASpringAnimation)
        XCTAssertFalse(couleur.isAdditive)
    }

    /// « Réduire les animations » : un rayon marqué saute avec le cadre, sans fondu.
    func testRayonGlissant_animationsReduites_saute() {
        ressorts.animationsReduites = true
        let marque = calque(ressorts)
        marque.marquerRayonGlissant()
        changerCalques(anime: true) { marque.cornerRadius = 12 }
        XCTAssertEqual(marque.animationKeys() ?? [], [])
    }

    func testAnimationsReduites_pasDeGlissementMaisUnFonduCourt() throws {
        ressorts.animationsReduites = true
        let calque = calque(ressorts)
        changerCalques(anime: true) {
            calque.position = CGPoint(x: 100, y: 0)
            calque.opacity = 0.5
        }
        XCTAssertNil(calque.animation(forKey: "position"))
        XCTAssertTrue(glissements(calque).isEmpty)
        let fondu = try XCTUnwrap(calque.animation(forKey: "opacity"))
        XCTAssertEqual(fondu.duration, 0.15)
    }

    func testBarres_recopientLeReglageDeLApparence() {
        let montage = Montage()
        defer { montage.barres.masquer() }
        XCTAssertFalse(montage.barres.ressorts.animationsReduites)
        montage.apparence.animationsReduites = true
        montage.barres.rafraichir()
        XCTAssertTrue(montage.barres.ressorts.animationsReduites)
    }
}
