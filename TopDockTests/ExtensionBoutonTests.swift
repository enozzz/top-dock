import XCTest
@testable import TopDock

/// Place du bouton « + » dans l'extension au survol (`ParametresMiseEnPage.etendre`).
final class BoutonAjoutDispositionTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let grandEcran = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)

    func testHorsSurvol_aucunePlaceReservee() throws {
        let disposition = try XCTUnwrap(parametres.disposer(logos: [1, 2, 0], place: grandEcran))
        XCTAssertNil(disposition.boutonAjout)
        XCTAssertEqual(disposition.finZonesPastilles, disposition.largeur)
    }

    func testRienACouper_leBoutonSeulSAjouteADroite() throws {
        let disposition = try XCTUnwrap(parametres.disposer(logos: [1, 2], place: grandEcran))
        for ancre in 0 ..< 2 {
            let etendue = try XCTUnwrap(parametres.etendre(
                disposition,
                logos: [1, 2],
                ancre: ancre,
                largeurEcran: 2560,
                boutonAjout: 1
            ))
            XCTAssertEqual(etendue.pastilles, disposition.pastilles, "les pastilles ne changent pas")
            XCTAssertEqual(etendue.x, disposition.x, "rien ne bouge à gauche")
            let bouton = try XCTUnwrap(etendue.boutonAjout)
            let derniere = try XCTUnwrap(disposition.pastilles.last)
            XCTAssertEqual(bouton.x, derniere.x + derniere.largeur + parametres.ecartPastilles)
            XCTAssertEqual(bouton.largeur, parametres.largeurMinPastille)
            XCTAssertEqual(etendue.largeur, disposition.largeur + bouton.largeur + parametres.ecartPastilles)
            XCTAssertEqual(bouton.debutZone, bouton.x - parametres.ecartPastilles / 2)
            XCTAssertEqual(etendue.finZonesPastilles, bouton.debutZone)
        }
    }

    func testLogosCoupes_laPastilleSousLaSourisNeBougePasEtLeBoutonTient() throws {
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 700, debutIcones: 700)
        let logos = [9, 1, 12, 4]
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: place))
        for ancre in logos.indices {
            let etendue = try XCTUnwrap(parametres.etendre(
                disposition,
                logos: logos,
                ancre: ancre,
                largeurEcran: 1920,
                boutonAjout: logos.count - 1
            ))
            XCTAssertEqual(
                etendue.x + etendue.pastilles[ancre].x,
                disposition.x + disposition.pastilles[ancre].x,
                "pastille \(ancre) immobile"
            )
            let bouton = try XCTUnwrap(etendue.boutonAjout)
            let derniere = try XCTUnwrap(etendue.pastilles.last)
            XCTAssertGreaterThanOrEqual(bouton.x, derniere.x + derniere.largeur)
            XCTAssertLessThanOrEqual(etendue.x + etendue.largeur, 1920, "le bouton reste dans l'écran")
            XCTAssertGreaterThanOrEqual(etendue.x, 0)
        }
    }

    func testPasDePlaceADroite_pasDeBouton() {
        let pastille = DispositionPastille(
            x: 3,
            largeur: 50,
            logos: parametres.disposerLogos(1, largeurPastille: 50)
        )
        // Barre collée au bord droit : 10 pt restent, il en faut 30.
        let disposition = DispositionBarre(x: 1920 - 56 - 10, largeur: 56, pastilles: [pastille], marge: 60)
        XCTAssertNil(parametres.etendre(disposition, logos: [1], ancre: 0, largeurEcran: 1920, boutonAjout: 0))
    }

    func testSansExtensionDesLogos_seulLeBoutonSAjoute() throws {
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 700, debutIcones: 700)
        let logos = [9, 1, 12, 4]
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: place))
        let etendue = try XCTUnwrap(parametres.etendre(
            disposition,
            logos: logos,
            ancre: 2,
            largeurEcran: 1920,
            boutonAjout: logos.count - 1,
            logosEntiers: false
        ))
        XCTAssertEqual(etendue.pastilles, disposition.pastilles)
        XCTAssertNotNil(etendue.boutonAjout)
        XCTAssertNil(parametres.etendre(
            disposition,
            logos: logos,
            ancre: 2,
            largeurEcran: 1920,
            logosEntiers: false
        ))
    }

    /// Le « + » qui va et vient entre deux groupes de bureaux (ceux d'un autre écran,
    /// puis ceux de l'écran) poussait à l'aller ce qui le suivait et, au retour, tirait vers la souris ce qui le
    /// précédait : la barre avançait de sa largeur à chaque aller-retour. Chaque groupe quitté garde son « + », que
    /// celui de la barre reprend en revenant : après son premier passage, plus aucune pastille ne bouge, et la barre
    /// garde sa largeur (le « + » au bout de la rangée aussi).
    func testPlusQuiVaEtVient_chaqueGroupeGardeLeSien_laBarreNeDerivePas() throws {
        let logos = [1, 2, 1, 2, 1, 1]
        let zone: ClosedRange<CGFloat> = 0 ... 2560
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: grandEcran))
        // Survol de la pastille 3, la première du second groupe (0 à 2, puis 3 à 5) : le « + » suit ce groupe.
        let depart = try XCTUnwrap(parametres.etendre(
            disposition,
            logos: logos,
            ancre: 3,
            largeurEcran: 2560,
            boutonAjout: 5
        ))
        // Sur la pastille 2, la dernière du premier groupe : le « + » la suit, et ce qui est à droite glisse une fois.
        var barre = try XCTUnwrap(parametres.deplacerBouton(depart, apres: 2, ancre: 2, zone: zone))
        XCTAssertEqual(barre.placesAjoutGardees, [5], "le « + » du second groupe reste, au bout de la rangée")
        let bords = { (barre: DispositionBarre) in barre.pastilles.map { barre.x + $0.x } }
        let immobiles = bords(barre)
        let fin = barre.x + barre.largeur
        for aller in 1 ... 5 {
            barre = try XCTUnwrap(parametres.deplacerBouton(barre, apres: 5, ancre: 3, zone: zone))
            XCTAssertEqual(barre.boutonAjout?.apres, 5)
            XCTAssertEqual(barre.placesAjoutGardees, [2], "aller \(aller) : le « + » du premier groupe reste")
            XCTAssertEqual(bords(barre), immobiles, "aller \(aller) : aucune pastille ne bouge")
            XCTAssertEqual(barre.x + barre.largeur, fin, "aller \(aller) : la barre garde sa largeur")
            let place = barre.pastilles[3].x - barre.pastilles[2].x - barre.pastilles[2].largeur
            XCTAssertEqual(place, parametres.largeurBoutonAjout + 2 * parametres.ecartPastilles, "la place du « + »")
            let deux = barre.pastilles[2]
            XCTAssertEqual(
                parametres.boutonsGardes(barre).map(\.x),
                [deux.x + deux.largeur + parametres.ecartPastilles]
            )
            barre = try XCTUnwrap(parametres.deplacerBouton(barre, apres: 2, ancre: 2, zone: zone))
            XCTAssertEqual(barre.boutonAjout?.apres, 2)
            XCTAssertEqual(barre.placesAjoutGardees, [5], "retour \(aller) : celui du second groupe reste")
            XCTAssertEqual(bords(barre), immobiles, "retour \(aller) : aucune pastille ne bouge")
            XCTAssertEqual(barre.x + barre.largeur, fin, "retour \(aller) : la barre garde sa largeur")
        }
        // Le « + » gardé au bout : la zone de la dernière pastille s'arrête avant lui.
        let dernier = try XCTUnwrap(parametres.boutonsGardes(barre).last)
        XCTAssertTrue(dernier.dernier(barre.pastilles.count))
        let cinq = barre.pastilles[5]
        XCTAssertEqual(dernier.x, cinq.x + cinq.largeur + parametres.ecartPastilles)
        XCTAssertEqual(parametres.finZonesPastilles(barre), dernier.debutZone)
        XCTAssertEqual(dernier.debutZone, cinq.x + cinq.largeur + parametres.ecartPastilles / 2)
    }

    /// Des pastilles entrent par le défilement : la place gardée suit la pastille qu'elle suivait.
    func testPlaceGardee_suitSaPastilleQuandDesPastillesEntrent() throws {
        let logos = [1, 1, 1, 1]
        let zone: ClosedRange<CGFloat> = 0 ... 2560
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: grandEcran))
        var barre = try XCTUnwrap(parametres.etendre(
            disposition,
            logos: logos,
            ancre: 1,
            largeurEcran: 2560,
            boutonAjout: 1
        ))
        barre = try XCTUnwrap(parametres.deplacerBouton(barre, apres: 3, ancre: 2, zone: zone))
        XCTAssertEqual(barre.placesAjoutGardees, [1])
        let entrees = PastillesEntrantes(
            presentes: [nil, 0, 1, 2, 3],
            logos: [0, 1, 1, 1, 1],
            sansNumero: Array(repeating: false, count: 5)
        )
        let avec = try XCTUnwrap(parametres.avecPastilles(barre, entrees, boutonAjout: 4, zone: zone))
        XCTAssertEqual(avec.placesAjoutGardees, [2], "après la même pastille")
        let vide = avec.pastilles[3].x - avec.pastilles[2].x - avec.pastilles[2].largeur
        XCTAssertEqual(vide, parametres.largeurBoutonAjout + 2 * parametres.ecartPastilles)
        // Une pastille qui entre juste après elle (de son groupe) : la place se referme, rien au milieu du groupe.
        let collees = PastillesEntrantes(
            presentes: [0, 1, nil, 2, 3],
            logos: [1, 1, 0, 1, 1],
            sansNumero: Array(repeating: false, count: 5)
        )
        let groupe = try XCTUnwrap(parametres.avecPastilles(barre, collees, boutonAjout: 4, zone: zone))
        XCTAssertEqual(groupe.placesAjoutGardees, [])
    }

    /// L'autre écran à droite, l'étagère au bout : sur l'étagère, le « + » suit les bureaux de l'écran.
    /// Une seule place gardée ne suffisait pas : entre B et l'étagère, celle de B se refermait vers la souris, et la
    /// barre avançait encore de 30 pt à chaque aller-retour. Chaque place quittée à gauche reste vide.
    func testAutreEcranADroite_allersRetoursAvecLEtagere_laBarreNeDerivePas() throws {
        // A : 0 à 2, B : 3 et 4, étagère : 5.
        let logos = [1, 2, 1, 1, 2, 3]
        let zone: ClosedRange<CGFloat> = 0 ... 2560
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: grandEcran))
        var barre = try XCTUnwrap(parametres.etendre(
            disposition,
            logos: logos,
            ancre: 0,
            largeurEcran: 2560,
            boutonAjout: 2
        ))
        let bords = { (barre: DispositionBarre) in barre.pastilles.map { barre.x + $0.x } }
        var immobiles: [CGFloat]?
        for aller in 1 ... 5 {
            barre = try XCTUnwrap(parametres.deplacerBouton(barre, apres: 4, ancre: 3, zone: zone))
            XCTAssertEqual(barre.placesAjoutGardees, [2], "aller \(aller) : sur B, la place après A reste vide")
            XCTAssertEqual(bords(barre), immobiles ?? bords(barre), "aller \(aller) : aucune pastille ne bouge")
            immobiles = bords(barre)
            barre = try XCTUnwrap(parametres.deplacerBouton(barre, apres: 2, ancre: 5, zone: zone))
            XCTAssertEqual(barre.placesAjoutGardees, [4], "aller \(aller) : sur l'étagère, celle après B reste vide")
            XCTAssertEqual(bords(barre), immobiles, "retour \(aller) : aucune pastille ne bouge")
        }
    }

    /// Plus de place à gauche pour le « + » : sa place quittée se referme, comme avant, pour qu'il y tienne.
    func testSansPlaceAGauche_saPlaceQuitteeSeReferme() throws {
        let logos = [1, 1, 1, 1, 1]
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: grandEcran))
        // La barre collée au bord gauche de sa zone, le « + » après la pastille 3.
        var collee = try XCTUnwrap(parametres.etendre(
            disposition,
            logos: logos,
            ancre: 4,
            largeurEcran: 2560,
            boutonAjout: 3
        ))
        collee.x = 0
        let zone: ClosedRange<CGFloat> = 0 ... 2560
        // Souris sur la pastille 4 : le « + » part après la pastille 1, à gauche de la souris, sans place à gauche.
        let barre = try XCTUnwrap(parametres.deplacerBouton(collee, apres: 1, ancre: 4, zone: zone))
        XCTAssertEqual(barre.boutonAjout?.apres, 1, "il y tient")
        XCTAssertEqual(barre.placesAjoutGardees, [], "en reprenant la place qu'il quittait")
        XCTAssertEqual(barre.x + barre.pastilles[4].x, collee.x + collee.pastilles[4].x, "la pastille sous la souris")
    }
}
