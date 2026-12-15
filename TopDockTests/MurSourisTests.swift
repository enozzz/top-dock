import XCTest
@testable import TopDock

/// Mur au bord des languettes des aperçus : la souris partie du panneau ne le franchit pas, à sa hauteur seulement,
/// sauf lancée assez vite.
final class MurSourisTests: XCTestCase {
    /// Panneau de 0 à 900 en largeur, de 40 à 260 en hauteur (coordonnées du haut), mur complet à gauche.
    private let mur = MurSouris(corps: CGRect(x: 0, y: 40, width: 900, height: 220), gauche: .infinity, droite: nil)
    /// Le même, franchi à 1000 pt/s.
    private var murDeMille: MurSouris {
        MurSouris(corps: mur.corps, gauche: 1000, droite: nil)
    }

    /// Le mur sans tap, le curseur rendu noté au lieu d'être posté.
    private func systeme() -> (MurSourisSysteme, Rendus) {
        let rendus = Rendus()
        return (MurSourisSysteme { rendus.noter($0) }, rendus)
    }

    func testPartieDuPanneau_resteContreLeBord() {
        let retenu = mur.retenir(CGPoint(x: -35, y: 120), depuis: CGPoint(x: 12, y: 118))
        XCTAssertEqual(retenu, CGPoint(x: 1, y: 120), "à sa hauteur, contre le bord")
    }

    func testSurLePanneau_ellePasse() {
        XCTAssertNil(mur.retenir(CGPoint(x: 5, y: 120), depuis: CGPoint(x: 30, y: 120)))
    }

    func testAuDessusOuEnDessous_ellePasse() {
        XCTAssertNil(mur.retenir(CGPoint(x: -35, y: 30), depuis: CGPoint(x: 12, y: 45)), "vers la barre")
        XCTAssertNil(mur.retenir(CGPoint(x: -35, y: 300), depuis: CGPoint(x: 12, y: 250)), "sous le panneau")
    }

    func testArriveeDAilleurs_pasAttiree() {
        XCTAssertNil(mur.retenir(CGPoint(x: -35, y: 120), depuis: CGPoint(x: -60, y: 120)), "sur l'autre écran")
        XCTAssertNil(mur.retenir(CGPoint(x: -35, y: 120), depuis: CGPoint(x: 12, y: 20)), "depuis la barre")
    }

    func testMurDesDeuxCotes() {
        let deux = MurSouris(corps: mur.corps, gauche: .infinity, droite: .infinity)
        XCTAssertEqual(deux.retenir(CGPoint(x: -35, y: 120), depuis: CGPoint(x: 12, y: 120)), CGPoint(x: 1, y: 120))
        XCTAssertEqual(
            deux.retenir(CGPoint(x: 940, y: 120), depuis: CGPoint(x: 890, y: 120)),
            CGPoint(x: 898, y: 120)
        )
    }

    /// Contre le mur, seule l'horizontale est arrêtée : en biais, la souris monte et descend le long du bord.
    func testEnBiais_glisseLeLongDuBord() {
        let (systeme, rendus) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 10, y: 120))
        let ys = (1 ... 5).compactMap { systeme.recevoir(.mouseMoved, CGPoint(x: -8, y: 120 + CGFloat($0) * 6))?.y }
        XCTAssertEqual(ys, [126, 132, 138, 144, 150])
        XCTAssertEqual(rendus.points.map(\.y), ys, "le curseur rendu à chaque fois, à sa nouvelle hauteur")
        XCTAssertEqual(Set(rendus.points.map(\.x)), [1])
    }

    /// Souris posée sur l'autre écran par une autre app (sans mouvement entre les deux) : pas ramenée.
    func testSautDUneAutreApp_pasRamenee() {
        let (systeme, _) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 12, y: 120))
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: 10, y: 120)))
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: -900, y: 120)), "posée là-bas")
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: -905, y: 120)), "elle y reste")
        XCTAssertNil(systeme.recevoir(.leftMouseDown, CGPoint(x: -905, y: 120)))
        XCTAssertEqual(systeme.bilan.passees, 0, "posée, pas passée en force")
    }

    /// Un très grand mouvement que l'événement annonce vient de la souris : un mur complet le retient aussi.
    func testGrandMouvementAnnonce_retenu() {
        let (systeme, _) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 300, y: 120))
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: 290, y: 120), instant: 10))
        let retenu = systeme.recevoir(
            .mouseMoved,
            CGPoint(x: -500, y: 130),
            instant: 10.016,
            annonce: CGVector(dx: -790, dy: 10)
        )
        XCTAssertEqual(retenu, CGPoint(x: 1, y: 130))
    }

    /// Le curseur rendu tarde, la souris continue : loin derrière le mur pour macOS, elle reste retenue.
    func testCurseurRenduEnRetard_toujoursRetenue() {
        let (systeme, _) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 100, y: 120))
        for pas in 1 ... 40 {
            let x = 100 - CGFloat(pas) * 30
            let retenu = systeme.recevoir(.mouseMoved, CGPoint(x: x, y: 120), instant: 10 + Double(pas) * 0.001)
            XCTAssertEqual(retenu, x < 0 ? CGPoint(x: 1, y: 120) : nil, "en \(x)")
        }
        XCTAssertEqual(systeme.bilan.passees, 0)
    }

    /// Un clic au-delà (curseur pas encore rendu) vise le panneau ; le curseur n'est rendu que par un mouvement.
    func testClicAuDela_visLePanneau() {
        let (systeme, rendus) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 10, y: 120))
        XCTAssertEqual(systeme.recevoir(.leftMouseDown, CGPoint(x: -4, y: 120)), CGPoint(x: 1, y: 120))
        XCTAssertEqual(systeme.recevoir(.leftMouseUp, CGPoint(x: -4, y: 120)), CGPoint(x: 1, y: 120))
        XCTAssertEqual(rendus.points, [])
        XCTAssertEqual(systeme.bilan.retenues, 0, "seuls les mouvements comptent")
    }

    func testTapCoupeParMacOS_compte() {
        let (systeme, _) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 10, y: 120))
        XCTAssertNil(systeme.recevoir(.tapDisabledByTimeout, .zero))
        XCTAssertNil(systeme.recevoir(.tapDisabledByUserInput, .zero), "coupé par Top Dock : pas compté")
        XCTAssertTrue(systeme.ligneDiagnostic.hasSuffix("tap coupé par macOS 1 fois"))
        XCTAssertFalse(systeme.tient, "aucun tap ouvert")
    }

    func testCoteSansMur_ellePasse() {
        XCTAssertNil(mur.retenir(CGPoint(x: 940, y: 120), depuis: CGPoint(x: 890, y: 120)))
        let droite = MurSouris(corps: mur.corps, gauche: nil, droite: .infinity)
        XCTAssertEqual(
            droite.retenir(CGPoint(x: 940, y: 120), depuis: CGPoint(x: 890, y: 120)),
            CGPoint(x: 898, y: 120)
        )
        XCTAssertNil(droite.retenir(CGPoint(x: -35, y: 120), depuis: CGPoint(x: 12, y: 120)))
    }

    /// Le tap suit la souris : poussée contre le mur à chaque mouvement, elle y reste ; revenue sur les aperçus puis
    /// partie par le bas, elle passe.
    func testSuiteDeMouvements_retenueAChaqueFois() {
        let (systeme, rendus) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 200, y: 120))
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: 20, y: 120)))
        XCTAssertEqual(systeme.recevoir(.mouseMoved, CGPoint(x: -15, y: 121)), CGPoint(x: 1, y: 121))
        // Les curseurs rendus ne sont pas encore pris : macOS compte la souris derrière le mur.
        XCTAssertEqual(systeme.recevoir(.mouseMoved, CGPoint(x: -18, y: 122)), CGPoint(x: 1, y: 122), "encore")
        XCTAssertEqual(systeme.bilan.retenues, 2)
        XCTAssertEqual(rendus.points, [CGPoint(x: 1, y: 121), CGPoint(x: 1, y: 122)])
        let bas = CGPoint(x: 5, y: 300)
        XCTAssertEqual(
            systeme.recevoir(.mouseMoved, CGPoint(x: -14, y: 300)),
            bas,
            "sortie par le bas, de ce qu'elle a bougé"
        )
        XCTAssertEqual(rendus.points.last, bas, "rendue là, contre un curseur rendu au mur en retard")
        XCTAssertEqual(
            systeme.recevoir(.mouseMoved, CGPoint(x: -30, y: 200)),
            CGPoint(x: -11, y: 200),
            "revenue à sa hauteur, d'ailleurs : pas retenue"
        )
    }

    func testBoutonEnfonce_suiviSansMur() {
        let (systeme, rendus) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 20, y: 120))
        XCTAssertNil(systeme.recevoir(.leftMouseDragged, CGPoint(x: -300, y: 120)), "traînée, elle passe")
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: -310, y: 121)), "relâchée là-bas, pas ramenée")
        XCTAssertEqual(rendus.points, [])
        // Retenue, puis traînée au-delà : elle ne pousse plus contre le mur.
        systeme.armer(nil, souris: .zero)
        systeme.armer(mur, souris: CGPoint(x: 2, y: 120))
        XCTAssertNotNil(systeme.recevoir(.mouseMoved, CGPoint(x: -3, y: 120)))
        XCTAssertTrue(systeme.pousse)
        XCTAssertNil(systeme.recevoir(.leftMouseDragged, CGPoint(x: -300, y: 120)))
        XCTAssertFalse(systeme.pousse)
    }

    func testMurRetire_plusRienNestRetenu() {
        let (systeme, _) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 20, y: 120))
        systeme.armer(nil, souris: .zero)
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: -15, y: 120)))
        XCTAssertTrue(systeme.ligneDiagnostic.hasPrefix("Mur des aperçus : aucun, pas encore posé"))
    }

    func testMurDeplace_laSourisGardeSonPointDeDepart() {
        let (systeme, rendus) = systeme()
        systeme.armer(mur, souris: CGPoint(x: 20, y: 120))
        var plusBas = mur
        plusBas.corps.origin.y = 60
        systeme.armer(plusBas, souris: CGPoint(x: 500, y: 500))
        XCTAssertEqual(systeme.recevoir(.mouseMoved, CGPoint(x: -15, y: 120)), CGPoint(x: 1, y: 120))
        XCTAssertEqual(rendus.points.count, 1)
    }
}

// MARK: - Passage en force

extension MurSourisTests {
    func testForce_deAucunMurAuMurComplet() throws {
        XCTAssertNil(MurSouris.seuil(force: 0), "aucun mur")
        XCTAssertEqual(MurSouris.seuil(force: 1), .infinity, "mur complet")
        let moyen = try XCTUnwrap(MurSouris.seuil(force: 0.5))
        XCTAssertEqual(moyen, 4899, accuracy: 1)
        let forces = stride(from: 0.05, through: 0.95, by: 0.05).compactMap { MurSouris.seuil(force: CGFloat($0)) }
        XCTAssertEqual(forces, forces.sorted(), "plus fort, plus vite")
        XCTAssertGreaterThan(try XCTUnwrap(forces.first), 400)
        XCTAssertGreaterThan(try XCTUnwrap(MurSouris.seuil(force: 0.95)), 40000, "un coup sec seulement")
    }

    /// Languette disparue au dernier aperçu : le mur faiblit, même complet, à la mesure de sa force.
    func testFinDeCourse_leMurFaiblit() throws {
        for force in [0.05, 0.5, 0.95, 1] as [CGFloat] {
            let reste = try XCTUnwrap(MurSouris.seuil(force: force, fin: true))
            XCTAssertEqual(reste, MurSouris.seuil(force: force / 3))
            XCTAssertLessThan(reste, 2500, "un geste ordinaire le passe")
        }
        XCTAssertNil(MurSouris.seuil(force: 0, fin: true))
    }

    func testLanceeAssezVite_ellePasse() {
        let depuis = CGPoint(x: 12, y: 120)
        let point = CGPoint(x: -35, y: 120)
        XCTAssertNil(murDeMille.retenir(point, depuis: depuis, vitesse: -1500), "vers le mur, assez vite")
        XCTAssertEqual(murDeMille.retenir(point, depuis: depuis, vitesse: -600), CGPoint(x: 1, y: 120), "trop lente")
        XCTAssertEqual(murDeMille.retenir(point, depuis: depuis, vitesse: 1500), CGPoint(x: 1, y: 120), "pas vers lui")
        XCTAssertNotNil(mur.retenir(point, depuis: depuis, vitesse: -50000), "mur complet")
        XCTAssertTrue(murDeMille.franchi(point, depuis: depuis))
        XCTAssertFalse(murDeMille.franchi(CGPoint(x: 5, y: 120), depuis: depuis), "encore sur le panneau")
    }

    /// Un coup de souris vers l'autre écran : l'événement qui franchit le mur repart tel quel, sans rien rendre.
    func testCoupDeSouris_passeTelQuel() {
        let (systeme, rendus) = systeme()
        systeme.armer(murDeMille, souris: CGPoint(x: 100, y: 120))
        var instant: TimeInterval = 10
        // 24 pt toutes les 8 ms : 3000 pt/s.
        for x in stride(from: 76, through: 4, by: -24) {
            instant += 0.008
            XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: CGFloat(x), y: 120), instant: instant))
        }
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: -20, y: 120), instant: instant + 0.008), "passée")
        XCTAssertEqual(rendus.points, [])
        XCTAssertEqual(systeme.bilan.retenues, 0)
        XCTAssertTrue(systeme.ligneDiagnostic.contains("passée en force 1 fois (dernière à 3000 pt/s)"))
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: -26, y: 121), instant: instant + 0.016), "elle continue")
    }

    func testPousseeDouce_retenue() {
        let (systeme, _) = systeme()
        systeme.armer(murDeMille, souris: CGPoint(x: 8, y: 120))
        var instant: TimeInterval = 10
        var retenus: [CGPoint?] = []
        // 3 pt toutes les 8 ms : 400 pt/s au plus.
        for x in stride(from: 5, through: -7, by: -3) {
            instant += 0.008
            retenus.append(systeme.recevoir(.mouseMoved, CGPoint(x: CGFloat(x), y: 120), instant: instant))
        }
        XCTAssertEqual(retenus.compactMap(\.self).count, 3, "au-delà du bord, à chaque fois")
    }

    /// Contre le mur, la vitesse est celle de la souris : mesurée depuis où macOS a mis le curseur (le curseur rendu
    /// compris), pas depuis la position retenue. Poussée plus fort, elle passe, et repart du bord.
    func testContreLeMur_pousseePlusFort_ellePasse() {
        let (systeme, rendus) = systeme()
        systeme.armer(murDeMille, souris: CGPoint(x: 4, y: 120))
        var instant: TimeInterval = 10
        func bouger(_ x: CGFloat) -> CGPoint? {
            instant += 0.008
            return systeme.recevoir(.mouseMoved, CGPoint(x: x, y: 120), instant: instant, annonce: .zero)
        }
        XCTAssertNil(bouger(3))
        XCTAssertEqual(bouger(-1), CGPoint(x: 1, y: 120), "doucement : retenue")
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: 1, y: 120), instant: instant, propre: true))
        XCTAssertEqual(bouger(-2), CGPoint(x: 1, y: 120), "3 pt depuis le curseur rendu")
        // Le curseur rendu n'est pas encore arrivé : le mouvement suivant part d'où la souris était, 24 pt plus loin.
        XCTAssertEqual(bouger(-26), CGPoint(x: -23, y: 120), "assez vite : elle passe, du bord")
        XCTAssertEqual(rendus.points.last, CGPoint(x: -23, y: 120), "rendue où elle va, après le curseur en retard")
        XCTAssertEqual(rendus.points.count, 3)
        for rendu in rendus.points.suffix(2) {
            XCTAssertNil(systeme.recevoir(.mouseMoved, rendu, instant: instant, propre: true))
        }
        XCTAssertNil(bouger(-49), "elle continue, plus rien n'est rendu")
        XCTAssertEqual(rendus.points.count, 3)
    }

    /// Passée après une longue poussée contre un mur très fort, la souris ne saute pas : elle repart du bord, de son
    /// seul dernier mouvement. Ce que le mur a retenu jusque-là ne la projette pas au loin sur l'autre écran.
    func testPasseeApresUnePoussee_aucunSaut() {
        let (systeme, rendus) = systeme()
        systeme.armer(MurSouris(corps: mur.corps, gauche: 45000, droite: nil), souris: CGPoint(x: 1, y: 120))
        var arrivee: CGPoint?
        for coup in 1 ... 30 {
            let instant = 10 + Double(coup) * 0.001
            arrivee = systeme.recevoir(
                .mouseMoved,
                CGPoint(x: -46.5, y: 120),
                instant: instant,
                annonce: CGVector(dx: -47, dy: 0)
            )
            guard systeme.bilan.passees == 0 else { break }
            XCTAssertEqual(arrivee, CGPoint(x: 1, y: 120), "retenue")
            _ = systeme.recevoir(.mouseMoved, CGPoint(x: 1, y: 120), instant: instant, propre: true)
        }
        XCTAssertEqual(systeme.bilan.passees, 1)
        XCTAssertGreaterThan(systeme.bilan.retenues, 25, "1300 pt retenus avant")
        XCTAssertEqual(arrivee, CGPoint(x: -46.5, y: 120))
        XCTAssertEqual(rendus.points.last, arrivee)
    }

    /// Curseur rendu au mur entre deux mouvements, sans que le tap l'ait vu à sa place : l'écart entre deux positions
    /// vaut plus que le mouvement. La vitesse reste celle que la souris annonce.
    func testEcartFausse_laVitesseResteCelleAnnoncee() {
        let annonce = CGVector(dx: -10, dy: 0)
        func dx(_ depart: CGFloat, _ x: CGFloat, _ annonce: CGVector, borne: Bool = true) -> CGFloat? {
            MurSouris.deplacement(
                de: CGPoint(x: depart, y: 120),
                a: CGPoint(x: x, y: 120),
                annonce: annonce,
                borne: borne
            )
        }
        XCTAssertEqual(dx(1, -300, annonce), -10)
        XCTAssertEqual(dx(-90, -9, annonce), -10, "de sens contraire")
        XCTAssertEqual(dx(1, -4, annonce), -5)
        XCTAssertEqual(dx(1, -9.5, annonce), -10.5, "arrondi de l'annonce")
        XCTAssertEqual(dx(1, -4, .zero), -5, "imité")
        XCTAssertEqual(
            dx(1, -11, CGVector(dx: 1726, dy: 0)),
            -12,
            "l'annonce compte un retour du curseur : elle ne grandit pas l'écart"
        )
        XCTAssertNil(dx(1, -900, annonce), "posée ailleurs")
        XCTAssertEqual(dx(1, -40, annonce, borne: false), -41, "aucun curseur en route : l'écart est exact")
    }

    /// Le curseur rendu est arrivé, et macOS compte son retour dans le mouvement suivant, qu'il annonce presque nul :
    /// un geste assez vif passe quand même.
    func testAnnonceFausseeParLeRetour_leGesteVifPasse() {
        let (systeme, _) = systeme()
        systeme.armer(murDeMille, souris: CGPoint(x: 5, y: 120))
        func bouger(_ x: CGFloat, _ instant: TimeInterval, annonce: CGFloat) -> CGPoint? {
            systeme.recevoir(
                .mouseMoved,
                CGPoint(x: x, y: 120),
                instant: instant,
                annonce: CGVector(dx: annonce, dy: 0)
            )
        }
        XCTAssertEqual(bouger(-11, 10, annonce: -16), CGPoint(x: 1, y: 120), "533 pt/s : retenue")
        XCTAssertTrue(systeme.pousse)
        _ = systeme.recevoir(.mouseMoved, CGPoint(x: 1, y: 120), instant: 10.001, propre: true)
        XCTAssertEqual(bouger(-19, 10.008, annonce: -8), CGPoint(x: -19, y: 120), "1058 pt/s : elle passe")
        XCTAssertFalse(systeme.pousse)
    }

    /// Le mur reposé, la dernière position vue avant qu'il soit retiré ne donne aucun élan.
    func testMurRepose_aucunElanDAvant() {
        let (systeme, _) = systeme()
        systeme.armer(murDeMille, souris: CGPoint(x: 500, y: 120))
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: 499, y: 120), instant: 10))
        systeme.armer(nil, souris: .zero)
        systeme.armer(murDeMille, souris: CGPoint(x: 2, y: 120))
        XCTAssertNotNil(systeme.recevoir(
            .mouseMoved,
            CGPoint(x: -1, y: 120),
            instant: 12,
            annonce: CGVector(dx: -3, dy: 0)
        ))
    }

    func testBilan_texteDuJournal() {
        let avant = BilanMur(retenues: 10, passees: 2, vitessePassage: 900, vitesseRetenue: 0)
        XCTAssertEqual(avant.texte(depuis: avant), "souris retenue 0 fois")
        XCTAssertEqual(
            BilanMur(retenues: 14, passees: 3, vitessePassage: 47000, vitesseRetenue: 12000).texte(depuis: avant),
            "souris retenue 4 fois (au plus 12000 pt/s), passée en force à 47000 pt/s"
        )
    }

    /// Un curseur rendu par Top Dock ne compte pas comme un mouvement de la souris.
    func testCurseurRendu_pasUnMouvement() {
        let (systeme, rendus) = systeme()
        systeme.armer(murDeMille, souris: CGPoint(x: 300, y: 120))
        XCTAssertNil(systeme.recevoir(.mouseMoved, CGPoint(x: -20, y: 120), instant: 10, propre: true))
        XCTAssertEqual(rendus.points, [])
        XCTAssertNotNil(
            systeme.recevoir(.mouseMoved, CGPoint(x: -22, y: 120), instant: 10.008),
            "le saut du curseur rendu n'a pas donné d'élan"
        )
    }

    /// Des mouvements retenus 150 ms par macOS puis reçus d'un coup gardent leur instant : la souris ne paraît pas plus
    /// vive.
    func testInstant_celuiDeLEvenement() {
        let maintenant = 500_000.0
        let top = 125.0 / 3 * 1e-9
        let eu = maintenant - 0.15
        let enNanosecondes = InstantEvenement.secondes(UInt64(eu * 1e9), maintenant: maintenant, top: top)
        XCTAssertEqual(enNanosecondes, eu, accuracy: 0.0001)
        let enTops = InstantEvenement.secondes(UInt64(eu / top), maintenant: maintenant, top: top)
        XCTAssertEqual(enTops, eu, accuracy: 0.0001)
        for faux in [0, UInt64(1e9), UInt64((maintenant + 60) * 1e9)] {
            XCTAssertEqual(InstantEvenement.secondes(faux, maintenant: maintenant, top: top), maintenant)
        }

        var elan = ElanSouris()
        for pas in 0 ..< 150 {
            elan.noter(dx: -1.5, a: eu + Double(pas) * 0.001)
        }
        XCTAssertEqual(elan.vitesse(a: eu + 0.149), -1500, accuracy: 60)
    }

    func testElan_vitesseDesDerniersMouvements() {
        var elan = ElanSouris()
        XCTAssertEqual(elan.vitesse(a: 10), 0)
        // 1000 Hz, 2 pt par mouvement : 2000 pt/s.
        for pas in 1 ... 50 {
            elan.noter(dx: 2, a: 10 + Double(pas) * 0.001)
        }
        XCTAssertEqual(elan.vitesse(a: 10.05), 2000, accuracy: 100)
        XCTAssertEqual(elan.vitesse(a: 10.2), 0, "arrêtée")

        // Des mouvements reçus d'un coup, après un retard, ne paraissent pas plus vifs que leur chemin.
        for pas in 1 ... 3 {
            elan.noter(dx: -10, a: 11 + Double(pas) * 0.00001)
        }
        XCTAssertEqual(elan.vitesse(a: 11.0001), -1000, accuracy: 2)

        // 30 pt réunis en un seul mouvement, macOS ayant été occupé 10 ms : 3000 pt/s, comme ceux d'avant.
        elan = ElanSouris()
        for pas in 1 ... 40 {
            elan.noter(dx: -3, a: 12 + Double(pas) * 0.001)
        }
        elan.noter(dx: -30, a: 12.05)
        XCTAssertEqual(elan.vitesse(a: 12.05), -3000, accuracy: 1)
    }
}

/// Positions où le curseur a été rendu, depuis le fil du tap.
private final class Rendus: @unchecked Sendable {
    private let verrou = NSLock()
    private var tous: [CGPoint] = []

    var points: [CGPoint] {
        verrou.withLock { tous }
    }

    func noter(_ point: CGPoint) {
        verrou.withLock { tous.append(point) }
    }
}
