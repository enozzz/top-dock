import XCTest
@testable import TopDock

/// Une fenêtre dont l'app et le serveur de fenêtres ne disent pas la même place (envoyée sur un autre écran).
final class FenetrePosableTests: XCTestCase {
    /// Écran de 2560 × 1440, barre de menus de 30 pt, et à sa gauche un écran de 1920 × 1080 plus bas de 304 pt.
    private let grand = EcranCible(
        zone: CGRect(x: 0, y: 30, width: 2560, height: 1410),
        cadre: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        autres: [CGRect(x: -1920, y: 304, width: 1920, height: 1080)]
    )
    private let petit = EcranCible(
        zone: CGRect(x: -1920, y: 334, width: 1920, height: 1050),
        cadre: CGRect(x: -1920, y: 304, width: 1920, height: 1080),
        autres: [CGRect(x: 0, y: 0, width: 2560, height: 1440)]
    )

    /// Une app : elle ne fait rien d'une position ou d'une taille qu'elle croit déjà celle de sa fenêtre.
    private final class App {
        var place: CGRect?
        var crue: CGRect
        var tailleMin = CGSize.zero
        var figee = false
        var positions: [CGPoint] = []

        init(place: CGRect, crue: CGRect) {
            self.place = place
            self.crue = crue
        }

        func ramener(vers cible: EcranCible) -> AjustementFenetre {
            FenetrePosable(
                place: { self.place },
                crue: { self.crue },
                poserPosition: { position in
                    self.positions.append(position)
                    self.poser(CGRect(origin: position, size: self.crue.size))
                },
                poserTaille: { taille in
                    self.poser(CGRect(
                        origin: self.crue.origin,
                        size: CGSize(
                            width: max(taille.width, self.tailleMin.width),
                            height: max(taille.height, self.tailleMin.height)
                        )
                    ))
                }
            ).ramener(vers: cible)
        }

        private func poser(_ cadre: CGRect) {
            guard !figee, cadre != crue else { return }
            crue = cadre
            place = cadre
        }
    }

    /// Du grand écran au petit : macOS la pose à -26, son app la croit encore sur le grand.
    func testDuGrandAuPetit_entiereSousLaBarreDeMenus() {
        let avant = CGRect(x: -1920, y: -26, width: 2560, height: 1410)
        let app = App(place: avant, crue: CGRect(x: 0, y: 30, width: 2560, height: 1410))
        XCTAssertEqual(app.ramener(vers: petit), .ajustee(avant: avant, apres: petit.zone))
        XCTAssertEqual(app.place, petit.zone)
    }

    /// Du petit au grand : macOS la pose à -330, son app la croit déjà à la bonne place et ignorerait un
    /// déplacement vers elle.
    func testDuPetitAuGrand_crueDejaEnPlace() {
        let avant = CGRect(x: 0, y: -330, width: 2560, height: 1410)
        let app = App(place: avant, crue: grand.zone)
        XCTAssertEqual(app.ramener(vers: grand), .ajustee(avant: avant, apres: grand.zone))
        XCTAssertEqual(app.place, grand.zone)
        XCTAssertEqual(app.positions, [CGPoint(x: 0, y: 31), CGPoint(x: 0, y: 30)])
    }

    /// Une app au courant de sa place : une seule position posée.
    func testCrueAuBonEndroit_uneSeulePosition() {
        let avant = CGRect(x: -1920, y: -26, width: 1200, height: 900)
        let app = App(place: avant, crue: avant)
        XCTAssertEqual(
            app.ramener(vers: petit),
            .ajustee(avant: avant, apres: CGRect(x: -1920, y: 334, width: 1200, height: 900))
        )
        XCTAssertEqual(app.positions, [CGPoint(x: -1920, y: 334)])
    }

    /// Vraiment dans l'écran, où que son app la croie : rien n'est touché.
    func testDejaDansLEcran_rienNEstPose() {
        let place = CGRect(x: -1800, y: 400, width: 800, height: 600)
        let app = App(place: place, crue: CGRect(x: 120, y: 96, width: 800, height: 600))
        XCTAssertEqual(app.ramener(vers: petit), .dejaDedans(place))
        XCTAssertTrue(app.positions.isEmpty)
    }

    /// Vraiment sur l'autre écran : jamais tirée.
    func testVraimentAilleurs_rienNEstPose() {
        let place = CGRect(x: 100, y: 100, width: 800, height: 600)
        let app = App(place: place, crue: CGRect(x: -1800, y: 100, width: 800, height: 600))
        XCTAssertEqual(app.ramener(vers: petit), .ailleurs(place))
        XCTAssertTrue(app.positions.isEmpty)
    }

    /// Taille refusée, à une place que l'app croit déjà bonne : sa barre de titre est quand même dans l'écran.
    func testTailleRefusee_barreDeTitreDansLEcran() {
        let app = App(
            place: CGRect(x: -1920, y: -26, width: 2560, height: 1410),
            crue: CGRect(x: -1920, y: 334, width: 2560, height: 1410)
        )
        app.tailleMin = CGSize(width: 2560, height: 1410)
        let apres = CGRect(x: -1920, y: 334, width: 2560, height: 1410)
        XCTAssertEqual(
            app.ramener(vers: petit),
            .ajustee(avant: CGRect(x: -1920, y: -26, width: 2560, height: 1410), apres: apres)
        )
        XCTAssertEqual(app.place, apres)
    }

    func testAppQuiRefuseTout() {
        let app = App(
            place: CGRect(x: -1920, y: -26, width: 2560, height: 1410),
            crue: CGRect(x: 0, y: 30, width: 2560, height: 1410)
        )
        app.figee = true
        XCTAssertEqual(app.ramener(vers: petit), .refusee)
    }

    /// Au bon endroit, trop grande, et de taille fixe : refusé, sans la faire sauter d'un point.
    func testTailleFixeDejaEnPlace_refuseeSansBouger() {
        let place = CGRect(x: -1920, y: 334, width: 2560, height: 1410)
        let app = App(place: place, crue: place)
        app.tailleMin = place.size
        XCTAssertEqual(app.ramener(vers: petit), .refusee)
        XCTAssertTrue(app.positions.isEmpty)
    }

    /// Son app vient de la rapetisser seule, le serveur de fenêtres donne encore l'ancienne taille : pas un
    /// refus.
    func testRapetisseeParSonApp_serveurEnRetard_pasUnRefus() {
        let place = CGRect(x: -1920, y: 334, width: 2560, height: 1410)
        let app = App(place: place, crue: petit.zone)
        XCTAssertEqual(app.ramener(vers: petit), .ajustee(avant: place, apres: petit.zone))
        XCTAssertTrue(app.positions.isEmpty)
    }

    /// Au bon endroit mais trop grande : seule sa taille change.
    func testTropGrandeDejaEnPlace_seuleLaTailleChange() {
        let place = CGRect(x: -1920, y: 334, width: 2560, height: 1410)
        let app = App(place: place, crue: place)
        XCTAssertEqual(app.ramener(vers: petit), .ajustee(avant: place, apres: petit.zone))
        XCTAssertTrue(app.positions.isEmpty)
    }

    /// Au bon endroit et trop grande, mais crue sur l'autre écran : sa position est posée d'abord, sinon sa
    /// nouvelle taille l'y ramènerait.
    func testTropGrandeEnPlaceMaisCrueAilleurs_positionPosee() {
        let place = CGRect(x: -1920, y: 334, width: 2560, height: 1410)
        let app = App(place: place, crue: CGRect(x: 0, y: 30, width: 2560, height: 1410))
        XCTAssertEqual(app.ramener(vers: petit), .ajustee(avant: place, apres: petit.zone))
        XCTAssertEqual(app.place, petit.zone)
        XCTAssertEqual(app.positions, [petit.zone.origin])
    }

    /// Place inconnue du serveur de fenêtres : rien n'est fait d'après la place que croit son app.
    func testPlaceInconnue_rienNEstPose() {
        let app = App(place: .zero, crue: CGRect(x: 0, y: -330, width: 2560, height: 1410))
        app.place = nil
        XCTAssertEqual(app.ramener(vers: grand), .inaccessible)
        XCTAssertTrue(app.positions.isEmpty)
    }
}
