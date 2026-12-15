import XCTest
@testable import TopDock

/// Verre sous une pastille étendue par la loupe, au bout de la barre : la bosse monte jusqu'au haut du verre de
/// la barre, sans encoche entre le coin du bas de la barre et celui du haut de la bosse ; son bord ne dépasse
/// jamais le sien, et ne rentre que jusqu'au bord d'une barre plus étroite, d'une marge au plus.
@MainActor
final class VerreBoutsTests: XCTestCase {
    /// Barre de menus de 24 pt, verre de la barre de 100 à 400, du haut de la rangée au bas de la barre.
    private let basBarre: CGFloat = 24
    private let barre = CGRect(x: 100, y: -3, width: 300, height: 26.5)
    /// Pastilles au repos de 0 à 24, verre de la barre jusqu'à 23,5 (un pixel au-dessus du bas de la barre de menus).
    private let pied = PiedVerre(verre: 23.5, pastilles: 24, pixel: 0.5)
    private let marge = VerreVague.marge

    /// Forme d'une pastille descendue de `debut` à `fin` (repère de la vue).
    private func forme(_ debut: CGFloat, _ fin: CGFloat) -> CGRect {
        CGRect(x: debut, y: 0, width: fin - debut, height: 40)
    }

    /// Au milieu de la barre, rien ne change : la bosse entre de `dansLaBarre` dans la barre, à la largeur de
    /// la pastille et de sa marge.
    func testAuMilieu_bosseInchangee() throws {
        let pastille = forme(200, 260)
        let bosse = try XCTUnwrap(VerreVague.bosse(pastille, basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(bosse, VerreVague.bosse(pastille, basBarre: basBarre, pied: pied))
        XCTAssertEqual(bosse.minX, 200 - marge)
        XCTAssertEqual(bosse.maxX, 260 + marge)
        XCTAssertEqual(bosse.minY, basBarre - VerreVague.dansLaBarre)
    }

    /// Pastille au bout gauche : la bosse part du bord gauche de la barre et de son haut (verre liquide, ses
    /// coins se perdent dans ceux de la barre) ; son bord droit et son bas ne changent pas.
    func testAuBoutGauche_bordEtHautDeLaBarre() throws {
        let pastille = forme(100 + marge, 160)
        let bosse = try XCTUnwrap(VerreVague.bosse(pastille, basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(bosse.minX, barre.minX)
        XCTAssertEqual(bosse.minY, barre.minY)
        XCTAssertEqual(bosse.maxX, 160 + marge)
        XCTAssertEqual(bosse.maxY, pastille.maxY + marge)
    }

    /// Barre un peu plus large que la pastille au bout (un « + » qui arrive, une image de retard) : la bosse
    /// monte dans la barre, qui la couvre, mais garde son bord, sans épaule de verre sous la barre.
    func testBarrePlusLarge_bordGarde_hautDeLaBarre() throws {
        let fin = barre.maxX - marge - 3
        let bosse = try XCTUnwrap(VerreVague.bosse(forme(330, fin), basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(bosse.maxX, fin + marge, "pas au-delà de son bord")
        XCTAssertEqual(bosse.minY, barre.minY)
        XCTAssertEqual(bosse.minX, 330 - marge)
    }

    /// Barre un peu plus étroite que la pastille au bout (en retard d'une image) : la bosse rentre jusqu'à son
    /// bord, d'une marge au plus ; au-delà, elle garde la pastille entière.
    func testBarrePlusEtroite_bordDeLaBarre_uneMargeAuPlus() throws {
        let fin = barre.maxX - marge
        let proche = try XCTUnwrap(VerreVague.bosse(forme(330, fin + 2), basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(proche.maxX, barre.maxX, "au bord de la barre")
        XCTAssertEqual(proche.minY, barre.minY)
        let loin = try XCTUnwrap(VerreVague.bosse(forme(330, fin + 8), basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(loin.maxX, fin + 8, "la pastille ne sort pas de son verre")
    }

    /// Un « + » qui arrive au bout : la barre s'allonge, la bosse garde son bord à chaque image ; elle reste
    /// dans la barre tant que son bord en est à moins de l'aimant, puis redevient celle du milieu.
    func testBarreQuiSAllonge_bordFixe_puisBosseDuMilieu() throws {
        let fin = barre.maxX - marge
        for allonge in stride(from: CGFloat(0), through: 30, by: 0.5) {
            var allongee = barre
            allongee.size.width += allonge
            let bosse = try XCTUnwrap(VerreVague.bosse(
                forme(330, fin),
                basBarre: basBarre,
                pied: pied,
                barre: allongee
            ))
            XCTAssertEqual(bosse.maxX, barre.maxX, "bord fixe (allongée de \(allonge) pt)")
            let haut = allonge < VerreVague.aimantBout ? barre.minY : basBarre - VerreVague.dansLaBarre
            XCTAssertEqual(bosse.minY, haut, "allongée de \(allonge) pt")
        }
    }

    /// Limite de l'aimant : en deçà, au bout ; à l'aimant, celle du milieu.
    func testLimiteDeLAimant() throws {
        let fin = barre.maxX - marge - VerreVague.aimantBout
        let dedans = try XCTUnwrap(VerreVague.bosse(
            forme(330, fin + 0.1),
            basBarre: basBarre,
            pied: pied,
            barre: barre
        ))
        XCTAssertEqual(dedans.minY, barre.minY)
        let dehors = try XCTUnwrap(VerreVague.bosse(forme(330, fin), basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(dehors.minY, basBarre - VerreVague.dansLaBarre)
    }

    /// Un « + » au bout l'écarte du bord de bien plus que l'aimant : la bosse reste celle du milieu.
    func testPlusAuBout_bosseDuMilieu() throws {
        let fin = barre.maxX - marge - 4 - 24
        let pastille = forme(330, fin)
        let bosse = try XCTUnwrap(VerreVague.bosse(pastille, basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(bosse.maxX, fin + marge)
        XCTAssertEqual(bosse.minY, basBarre - VerreVague.dansLaBarre)
    }

    /// Repli (coins du haut droits) : la bosse au bout commence sous l'arrondi du haut de la barre.
    func testRepli_commenceSousLArrondiDuHaut() throws {
        let pastille = forme(100 + marge, 160)
        let bosse = try XCTUnwrap(VerreVague.bosse(
            pastille,
            basBarre: basBarre,
            pied: pied,
            barre: barre,
            retraitHaut: FondFlou.rayon
        ))
        XCTAssertEqual(bosse.minX, barre.minX)
        XCTAssertEqual(bosse.minY, barre.minY + FondFlou.rayon)
    }

    /// Seule pastille de la barre : la bosse en prend les deux bords.
    func testSeulePastille_lesDeuxBords() throws {
        let pastille = forme(100 + marge, 400 - marge)
        let bosse = try XCTUnwrap(VerreVague.bosse(pastille, basBarre: basBarre, pied: pied, barre: barre))
        XCTAssertEqual(bosse.minX, barre.minX)
        XCTAssertEqual(bosse.maxX, barre.maxX)
        XCTAssertEqual(bosse.minY, barre.minY)
    }

    /// Pastille qui tient dans la barre de menus : pas de bosse, même au bout.
    func testDansLaBarre_pasDeBosse() {
        let pastille = CGRect(x: 100 + marge, y: 0, width: 60, height: 20)
        XCTAssertNil(VerreVague.bosse(pastille, basBarre: basBarre, pied: pied, barre: barre))
    }

    // MARK: Descente

    /// La pastille descend pas à pas sous la loupe : pas de bosse tant qu'elle ne descend pas (poussée sur le côté),
    /// puis le bas du verre sort de celui de la barre sans saut ni recul, jusqu'à la marge entière sous elle. Verre et
    /// pastilles au repos comme `ParametresMiseEnPage.verticale` les pose : rangée qui tient (encoche), barre qui pend
    /// (×2, ×1), pastilles plus hautes que la barre de menus (le verre passe sous elles).
    func testDescente_bosseSansSaut() {
        let cas = [
            PiedVerre(verre: 35, pastilles: 32, pixel: 0.5),
            PiedVerre(verre: 29.5, pastilles: 28.5, pixel: 0.5),
            PiedVerre(verre: 29, pastilles: 28, pixel: 1),
            PiedVerre(verre: 30.5, pastilles: 28, pixel: 0.5),
        ]
        let pas: CGFloat = 0.05
        for pied in cas {
            // Bas visible : le verre de la bosse s'arrête un pixel au-dessus de son cadre (`FondFlou.sousLaBarre`).
            var precedent = pied.verre
            for etape in 0 ... 520 {
                let descente = CGFloat(etape) * pas
                let pastille = CGRect(x: 200, y: pied.pastilles - 28 + descente, width: 60, height: 28)
                let bosse = VerreVague.bosse(pastille, basBarre: 24, pied: pied)
                if etape == 0 {
                    XCTAssertNil(bosse, "\(pied) : pas de bosse sans descente")
                }
                let bas = bosse.map { $0.maxY - pied.pixel } ?? pied.verre
                XCTAssertGreaterThanOrEqual(bas, precedent - 0.001, "\(pied), descente \(descente) : pas de recul")
                XCTAssertLessThanOrEqual(bas - precedent, 2 * pas + pied.pixel, "\(pied), descente \(descente)")
                if descente >= marge {
                    XCTAssertEqual(bosse?.maxY ?? 0, pastille.maxY + marge, accuracy: 0.001, "\(pied) : marge entière")
                }
                precedent = bas
            }
        }
    }
}
