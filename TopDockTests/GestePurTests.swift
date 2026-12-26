import XCTest
@testable import TopDock

/// Décision du geste : un clic reste un clic, le glissement démarre après 4 pt, Échap annule.
final class DecideurGesteTests: XCTestCase {
    private let prise = PriseGeste.logo(ecran: "A", index: 1, bureau: 2, fenetre: Fenetre(id: 5, pid: 1, bundle: "a"))
    private let depart = CGPoint(x: 100, y: 10)

    func testClicSimple_resteUnClicAuPointDeLAppui() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 102, y: 12)), .rien, "moins de 4 pt")
        XCTAssertFalse(decideur.enGlissement)
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 103, y: 10)), .clic(depart))
        XCTAssertFalse(decideur.attendRelachement)
    }

    func testSeuilDe4Points_puisSuivi() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 103.9, y: 10)), .rien)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 104, y: 10)), .commencer(prise, depart: depart))
        XCTAssertTrue(decideur.enGlissement)
        XCTAssertEqual(
            decideur.bouger(en: CGPoint(x: 101, y: 10)),
            .suivre(CGPoint(x: 101, y: 10)),
            "revenir ne refait pas un clic"
        )
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 150, y: 80)), .deposer(prise, CGPoint(x: 150, y: 80)))
        XCTAssertFalse(decideur.attendRelachement)
    }

    func testSeuilEnDiagonale() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 102.5, y: 12.5)), .rien, "3,5 pt")
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 103, y: 13)), .commencer(prise, depart: depart), "4,2 pt")
    }

    func testEchapPendantLeGlissement_rienAuRelachement() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart)
        _ = decideur.bouger(en: CGPoint(x: 120, y: 10))
        XCTAssertTrue(decideur.annuler())
        XCTAssertFalse(decideur.enGlissement)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 140, y: 10)), .rien)
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 140, y: 10)), .rien)
    }

    func testEchapAvantLeSeuil_pasDeClic() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart)
        XCTAssertFalse(decideur.annuler(), "rien à défaire")
        XCTAssertEqual(decideur.relacher(en: depart), .rien)
    }

    func testSansAppui_rien() {
        var decideur = DecideurGeste()
        XCTAssertEqual(decideur.bouger(en: depart), .rien)
        XCTAssertEqual(decideur.relacher(en: depart), .rien)
        XCTAssertFalse(decideur.annuler())
    }

    func testNouvelAppuiSansRelachementVu_remplaceLAncien() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart)
        _ = decideur.bouger(en: CGPoint(x: 120, y: 10))
        let autre = PriseGeste.pastille(ecran: "A", index: 0, bureau: 1)
        decideur.appuyer(autre, en: CGPoint(x: 10, y: 10))
        XCTAssertFalse(decideur.enGlissement)
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 10, y: 10)), .clic(CGPoint(x: 10, y: 10)))
    }
}

/// Cible du dépôt : le fantôme borné à sa pastille, cibles aux bouts, logos voisins.
final class ChoixCibleTests: XCTestCase {
    /// Pastille de 800 à 960 : dupliquer à gauche, cisaille puis poubelle à droite (7 pt d'écart), deux
    /// logos voisins.
    private let geometrie = GeometrieGeste(
        pastille: CGRect(x: 800, y: 3, width: 160, height: 24),
        cibles: ChoixCible.zones([
            (.dupliquer, CGRect(x: 802, y: 5, width: 20, height: 20)),
            (.cisaille, CGRect(x: 911, y: 5, width: 20, height: 20)),
            (.poubelle, CGRect(x: 938, y: 5, width: 20, height: 20)),
        ], pastille: CGRect(x: 800, y: 3, width: 160, height: 24)),
        logos: [
            GeometrieGeste.ZoneLogo(id: 11, cadre: CGRect(x: 850, y: 5, width: 20, height: 20)),
            GeometrieGeste.ZoneLogo(id: 12, cadre: CGRect(x: 873, y: 5, width: 20, height: 20)),
        ]
    )

    private func cible(_ x: CGFloat, _ y: CGFloat = 15) -> CibleDepot {
        let borne = ChoixCible.borner(CGPoint(x: x, y: y), dans: geometrie.pastille)
        return ChoixCible.cible(en: borne, geometrie: geometrie)
    }

    /// Le centre du fantôme suit la souris dans la pastille, collé à ses bords dehors, sur les deux axes.
    func testBorne_auCadreDeLaPastille() {
        let cadre = geometrie.pastille
        XCTAssertEqual(ChoixCible.borner(CGPoint(x: 870, y: 10), dans: cadre), CGPoint(x: 870, y: 10))
        XCTAssertEqual(ChoixCible.borner(CGPoint(x: 2000, y: 300), dans: cadre), CGPoint(x: 960, y: 27))
        XCTAssertEqual(ChoixCible.borner(CGPoint(x: -50, y: -10), dans: cadre), CGPoint(x: 800, y: 3))
    }

    func testCibles_auxBoutsJusquAuxBords() {
        XCTAssertEqual(cible(812), .cible(.dupliquer))
        XCTAssertEqual(cible(-500), .cible(.dupliquer), "souris loin à gauche : collé au bord, sur dupliquer")
        XCTAssertEqual(cible(925), .cible(.cisaille))
        XCTAssertEqual(cible(934), .cible(.cisaille), "jusqu'à la moitié de l'écart")
        XCTAssertEqual(cible(935), .cible(.poubelle))
        XCTAssertEqual(cible(5000, 400), .cible(.poubelle), "souris loin en bas à droite : la poubelle")
    }

    func testLogos_puisNullePart() {
        XCTAssertEqual(cible(860), .logo(11))
        XCTAssertEqual(cible(880, 200), .logo(12), "seule l'abscisse compte, le fantôme reste dans la pastille")
        XCTAssertEqual(cible(871.5), .aucune, "entre deux logos")
        XCTAssertEqual(cible(840), .aucune, "sa propre place")
    }

    func testLogosChevauches_lePlusProche() {
        let chevauches = GeometrieGeste(
            pastille: geometrie.pastille,
            cibles: [],
            logos: [
                GeometrieGeste.ZoneLogo(id: 1, cadre: CGRect(x: 850, y: 5, width: 20, height: 20)),
                GeometrieGeste.ZoneLogo(id: 2, cadre: CGRect(x: 860, y: 5, width: 20, height: 20)),
            ]
        )
        XCTAssertEqual(ChoixCible.cible(en: CGPoint(x: 862, y: 10), geometrie: chevauches), .logo(1))
        XCTAssertEqual(ChoixCible.cible(en: CGPoint(x: 867, y: 10), geometrie: chevauches), .logo(2))
    }
}

/// Une pastille ne se glisse pas : relâchée après avoir bougé, le contrôleur décide du clic.
final class DecideurPastilleTests: XCTestCase {
    func testPastilleBougee_neCommencePasDeGeste() {
        var decideur = DecideurGeste()
        let prise = PriseGeste.pastille(ecran: "A", index: 1, bureau: 2)
        decideur.appuyer(prise, en: CGPoint(x: 100, y: 10))
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 120, y: 10)), .rien)
        XCTAssertFalse(decideur.enGlissement)
        XCTAssertTrue(decideur.attendRelachement)
        XCTAssertEqual(
            decideur.relacher(en: CGPoint(x: 130, y: 10)),
            .clicSiSurPlace(prise, depart: CGPoint(x: 100, y: 10), point: CGPoint(x: 130, y: 10))
        )
    }

    func testLogo_commenceAuSeuil() {
        var decideur = DecideurGeste()
        let prise = PriseGeste.logo(ecran: "A", index: 0, bureau: 1, fenetre: Fenetre(id: 1, pid: 1, bundle: "a"))
        decideur.appuyer(prise, en: .zero)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 5, y: 0)), .commencer(prise, depart: .zero))
    }
}

/// Une pastille emmenée de côté emmène toute la barre : au-delà d'un clic tremblé
/// seulement, et jamais par un logo.
final class DecideurBarreTests: XCTestCase {
    private let prise = PriseGeste.pastille(ecran: "A", index: 1, bureau: 2)
    private let depart = CGPoint(x: 100, y: 10)

    func testDeCote_auDelaDe10pt_laBarreSuit_puisPosee() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, barreMobile: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 108, y: 10)), .rien, "un clic tremblé")
        XCTAssertTrue(decideur.pastilleBougee)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 90, y: 14)), .deplacerBarre(prise, depart: depart), "10 pt")
        XCTAssertTrue(decideur.deplaceBarre)
        XCTAssertFalse(decideur.enGlissement, "pas un glisser-déposer")
        XCTAssertEqual(decideur.prise, prise)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 160, y: 40)), .suivreBarre(CGPoint(x: 160, y: 40)))
        XCTAssertEqual(
            decideur.relacher(en: CGPoint(x: 160, y: 40)),
            .poserBarre(prise, depart: depart, point: CGPoint(x: 160, y: 40))
        )
        XCTAssertFalse(decideur.attendRelachement)
    }

    func testAuDebut_ilFautAllerPlusLoin() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, barreMobile: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 115, y: 10), rapide: true), .rien, "un clic vif")
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 115, y: 10)), .clicSiSurPlace(
            prise,
            depart: depart,
            point: CGPoint(x: 115, y: 10)
        ))
        decideur.appuyer(prise, en: depart, barreMobile: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 116, y: 10), rapide: true), .deplacerBarre(prise, depart: depart))
    }

    func testVersLeBas_laBarreNeSuitPas_deCoteEnsuite() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, barreMobile: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 103, y: 80)), .rien)
        XCTAssertTrue(decideur.pastilleBougee)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 130, y: 80)), .deplacerBarre(prise, depart: depart))
    }

    func testEchap_rienAuRelachement() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, barreMobile: true)
        _ = decideur.bouger(en: CGPoint(x: 140, y: 10))
        XCTAssertFalse(decideur.annuler(), "pas un glissement à défaire")
        XCTAssertFalse(decideur.deplaceBarre)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 160, y: 10)), .rien)
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 160, y: 10)), .rien)
    }

    /// Une pastille qui devait se ranger, mais ne le peut pas : emmenée de côté, le refus est rendu une seule fois ;
    /// elle reste en place, et relâchée sur elle-même c'est encore un clic.
    func testRangementRefuse_ditUneFois_puisResteUnClic() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, refuse: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 106, y: 10)), .rien, "un clic tremblé")
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 112, y: 10)), .refuserRangement(prise))
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 160, y: 10)), .rien, "une seule fois")
        XCTAssertFalse(decideur.rangePastille)
        XCTAssertEqual(decideur.relacher(en: depart), .clicSiSurPlace(prise, depart: depart, point: depart))
        decideur.appuyer(prise, en: depart, barreMobile: true, refuse: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 112, y: 10)), .deplacerBarre(prise, depart: depart))
        decideur.appuyer(prise, en: depart, rangeable: true, refuse: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 112, y: 10)), .rangerPastille(prise, depart: depart))
    }

    func testSansPermission_niUnLogo_laBarreNeBougeJamais() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 200, y: 10)), .rien)
        XCTAssertTrue(decideur.pastilleBougee)
        let logo = PriseGeste.logo(ecran: "A", index: 0, bureau: 1, fenetre: Fenetre(id: 1, pid: 1, bundle: "a"))
        decideur.appuyer(logo, en: depart, barreMobile: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 200, y: 10)), .commencer(logo, depart: depart))
    }
}

/// Cibles ouvertes dans la disposition : la pastille s'élargit, ses logos restent en place.
final class DispositionCiblesTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    private func disposition() throws -> DispositionBarre {
        try XCTUnwrap(parametres.disposer(
            logos: [3, 1, 0],
            place: PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 300)
        ))
    }

    func testOuvrir_elargitEtGardeLesLogosALeurPlace() throws {
        let avant = try disposition()
        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            avant,
            pastille: 0,
            gauche: 1,
            droite: 2,
            largeurEcran: 1920
        ))
        let gauche = parametres.placeGauche(1)
        let droite = parametres.placeDroite(2)
        XCTAssertEqual(ouverte.pastilles[0].largeur, avant.pastilles[0].largeur + gauche + droite)
        XCTAssertEqual(ouverte.largeur, avant.largeur + gauche + droite)
        for (logo, ancien) in zip(ouverte.pastilles[0].logos.positions, avant.pastilles[0].logos.positions) {
            XCTAssertEqual(ouverte.x + ouverte.pastilles[0].x + logo, avant.x + avant.pastilles[0].x + ancien)
        }
        XCTAssertEqual(ouverte.pastilles[0].logos.decalage, gauche, "le numéro se décale aussi")
        XCTAssertEqual(
            ouverte.x + ouverte.pastilles[1].x,
            avant.x + avant.pastilles[1].x + droite,
            "la voisine de droite s'écarte"
        )
        XCTAssertNil(parametres.ouvrirCibles(ouverte, pastille: 1, gauche: 0, droite: 1, largeurEcran: 1920))
        let abscisses = try parametres.abscissesCibles(
            XCTUnwrap(ouverte.pastilles[0].cibles),
            largeur: ouverte.pastilles[0].largeur
        )
        XCTAssertEqual(abscisses.gauche, [ParametresMiseEnPage.bordCibles])
        XCTAssertEqual(
            abscisses.droite.first,
            ouverte.pastilles[0].largeur - ParametresMiseEnPage.bordCibles - parametres.largeurCible,
            "la poubelle au bord droit"
        )
        let finLogos = try XCTUnwrap(ouverte.pastilles[0].logos.positions.last) + parametres.tailleLogo
        XCTAssertLessThan(finLogos, try XCTUnwrap(abscisses.droite.last), "les logos avant la cisaille")
    }

    func testFermer_rendLaDispositionDOrigine() throws {
        let avant = try disposition()
        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            avant,
            pastille: 1,
            gauche: 1,
            droite: 1,
            largeurEcran: 1920
        ))
        XCTAssertEqual(parametres.fermerCibles(ouverte), avant)
        XCTAssertNil(parametres.fermerCibles(avant), "rien d'ouvert")
    }

    /// Barre qui remplit sa place : les voisines cèdent la place des cibles, et la reprennent à la fermeture.
    func testFermer_barrePleine_lesVoisinesReprennentLeurLargeur() throws {
        let avant = try disposition()
        let debut = avant.x
        let largeurEcran = avant.x + avant.largeur
        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            avant,
            pastille: 1,
            gauche: 1,
            droite: 1,
            largeurEcran: largeurEcran,
            debut: debut
        ))
        XCTAssertLessThan(ouverte.pastilles[0].largeur, avant.pastilles[0].largeur, "elle a cédé")
        XCTAssertEqual(parametres.fermerCibles(ouverte), avant)
    }

    func testOuvrir_auBordDeLEcran_laBarreResteDedans() throws {
        var avant = try disposition()
        avant.x = 0
        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            avant,
            pastille: 0,
            gauche: 1,
            droite: 1,
            largeurEcran: 1920
        ))
        XCTAssertEqual(ouverte.x, 0)
        XCTAssertEqual(parametres.fermerCibles(ouverte)?.x, 0)
    }

    /// Un logo fermé pendant le geste : les autres restent entre les cibles.
    func testLogosRedisposes_entreLesCibles() throws {
        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            disposition(),
            pastille: 0,
            gauche: 1,
            droite: 1,
            largeurEcran: 1920
        ))
        let logos = parametres.disposerLogos(2, dans: ouverte.pastilles[0])
        XCTAssertEqual(logos.decalage, parametres.placeGauche(1))
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(logos.positions.first), parametres.placeGauche(1))
    }
}

/// Accords et messages des rangements.
@MainActor
final class MessagesGesteTests: XCTestCase {
    func testPluriel_zeroEtUnAuSingulier() {
        XCTAssertEqual(EtatGeste.fenetres(0), "0 fenêtre")
        XCTAssertEqual(EtatGeste.fenetres(1), "1 fenêtre")
        XCTAssertEqual(EtatGeste.fenetres(2), "2 fenêtres")
    }

    func testMessagesDeFermeture() {
        XCTAssertEqual(
            BarresController.messageFermeture(BilanRangement(reussis: 0, total: 1), nom: "Notes").texte,
            "La fenêtre n'a pas pu être fermée"
        )
        XCTAssertEqual(
            BarresController.messageFermeture(BilanRangement(reussis: 0, total: 1, annule: true), nom: "Notes").texte,
            "Fermeture annulée"
        )
        XCTAssertEqual(
            BarresController.messageFermeture(BilanRangement(reussis: 2, total: 2), nom: "Notes").texte,
            "2 fenêtres de Notes fermées"
        )
    }
}
