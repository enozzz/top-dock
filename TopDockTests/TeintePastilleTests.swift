import XCTest
@testable import TopDock

/// Teinte du fond d'une pastille, selon son état.
final class TeintePastilleTests: XCTestCase {
    private let couleurs = Couleurs.sombre

    func testOpaciteSelonLEtatDeLaPastille() {
        let etat = EtatCouleurs(retenu: 1, vu: 2, attenuation: 1, couleurs: couleurs)
        XCTAssertEqual(etat.opaciteFond(1), couleurs.retenu, "bureau retenu")
        XCTAssertEqual(etat.opaciteFond(2), couleurs.survol, "bureau vu au survol")
        XCTAssertEqual(etat.opaciteFond(3), couleurs.fond, "autre bureau")
        let sansSurvol = EtatCouleurs(retenu: 1, vu: nil, attenuation: 1, couleurs: couleurs)
        XCTAssertEqual(sansSurvol.opaciteFond(2), couleurs.fond)
    }

    func testTeinte_attenuationComprise() {
        let etat = EtatCouleurs(retenu: 1, vu: nil, attenuation: 0.5, couleurs: couleurs)
        XCTAssertEqual(etat.teinteFond(1), couleurs.couleur(couleurs.retenu, attenuation: 0.5))
        XCTAssertEqual(etat.teinteFond(1).alpha, couleurs.retenu * 0.5, accuracy: 0.001)
    }
}

/// La pastille tenue sous les aperçus garde sa teinte, et la suit quand elle change d'état.
@MainActor
final class TeintePastilleTenueTests: XCTestCase {
    func testPastilleTenue_teintee_etSuitSonEtat() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 2))
        XCTAssertNotNil(calques.etendue, "étendue au-dessus des aperçus")
        let teinte = try XCTUnwrap(calques.forme.backgroundColor)
        XCTAssertEqual(teinte, vue.dernierEtat?.teinteFond(2), "la teinte exacte de la pastille")
        // La pastille change d'état (la souris passe sur celle du bureau 3 : le 2 n'est plus « vu ») : sa forme
        // étendue suit, avant même que les aperçus se ferment.
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(apercus.ouvert)
        let nouvelle = try XCTUnwrap(calques.forme.backgroundColor)
        XCTAssertNotEqual(nouvelle, teinte, "la pastille a changé de teinte")
        XCTAssertEqual(nouvelle, vue.dernierEtat?.teinteFond(2))
    }
}
