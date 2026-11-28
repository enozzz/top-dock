import XCTest
@testable import TopDock

/// Configurations d'écrans qu'aucun Mac de développement n'a : encoche, écrans empilés, place très réduite,
/// bureaux partagés entre écrans.
@MainActor
final class EcransParticuliersTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    /// MacBook Pro 14 pouces : 1512 pt de large, encoche de 661 à 851.
    private let encoche = Encoche(debut: 661, fin: 851)

    private func macBook(_ identifiant: String = "MBP", x: CGFloat = 0, hautY: CGFloat = 0) -> Ecran {
        Ecran(
            identifiant: identifiant,
            cadre: CGRect(x: x, y: 0, width: 1512, height: 982),
            cadreHaut: CGRect(x: x, y: hautY, width: 1512, height: 982),
            hauteurBarreMenus: 37,
            encoche: encoche
        )
    }

    private func place(menus: CGFloat, icones: CGFloat) -> PlaceBarre {
        PlaceBarre(largeurEcran: 1512, finMenus: menus, debutIcones: icones).avecEncoche(encoche)
    }

    private func service(_ accessibilite: AccessibiliteFactice, ecrans: [Ecran]) -> MiseEnPage {
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: ecrans),
            evenements: Evenements()
        )
        service.icones.sondesMax = 200
        return service
    }

    // MARK: Encoche : place et disposition

    func testEncoche_laRangeeNePasseJamaisSousElle() {
        // Toutes les largeurs de menus et d'icônes : la barre est d'un seul côté, ou cachée.
        for menus in stride(from: CGFloat(40), through: 1100, by: 60) {
            for icones in stride(from: CGFloat(60), through: 660, by: 60) {
                let place = place(menus: menus, icones: icones)
                guard let barre = parametres.disposer(logos: [3, 1, 2, 0], place: place) else { continue }
                XCTAssertTrue(
                    barre.x + barre.largeur <= encoche.debut || barre.x >= encoche.fin,
                    "menus \(menus), icônes \(icones) : barre de \(barre.x) à \(barre.x + barre.largeur)"
                )
                XCTAssertTrue(place.contient(gauche: barre.x, droite: barre.x + barre.largeur))
            }
        }
    }

    func testEncoche_rangeeAccoleeASaDroiteAvecPetiteMarge() throws {
        let barre = try XCTUnwrap(parametres.disposer(
            logos: [3, 1],
            place: place(menus: 400, icones: 300)
        ))
        XCTAssertEqual(barre.x, encoche.fin + Encoche.marge, "au plus près du centre, sans la marge de 60 pt")
    }

    func testEncoche_sansCoteRetenu_leBonCote() {
        XCTAssertEqual(place(menus: 100, icones: 660).zone, encoche.zoneGauche, "icônes jusqu'à l'encoche")
        XCTAssertEqual(place(menus: 500, icones: 300).zone, encoche.zoneDroite(largeurEcran: 1512))
        // Gauche 411, droite 361 : l'avance garde la droite.
        XCTAssertEqual(place(menus: 250, icones: 300).zone, encoche.zoneDroite(largeurEcran: 1512))
        // Gauche 461, droite 361 : la différence dépasse l'avance.
        XCTAssertEqual(place(menus: 200, icones: 300).zone, encoche.zoneGauche)
    }

    func testEncoche_laRangeeNeTraversePasAChaqueApp() {
        let ecran = macBook()
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 7, nom: "App")
        accessibilite.pidFond = 7
        accessibilite.icones = 1212 ... 1512
        accessibilite.menus[7] = [CGRect(x: 0, y: 0, width: 240, height: 37)]
        let service = service(accessibilite, ecrans: [ecran])
        service.mesurerTout()
        let depart = service.place(pour: ecran).zone
        XCTAssertEqual(depart, encoche.zoneDroite(largeurEcran: 1512))
        // Une app aux menus plus courts : la gauche a plus de place, la rangée ne saute pas pour autant.
        accessibilite.menus[7] = [CGRect(x: 0, y: 0, width: 190, height: 37)]
        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: ecran).zone, depart)
    }

    func testEncoche_cotePlein_laRangeeChangeDeCote() {
        let droite = PlaceBarre(largeurEcran: 1512, finMenus: 300, debutIcones: 640)
            .avecEncoche(encoche, aDroite: true)
        XCTAssertEqual(droite.zone, encoche.zoneGauche, "21 pt à droite : plus rien n'y tient")
    }

    func testEncoche_coteDroitTropEtroit_pasDAvance() {
        // Gauche 107, droite 31 : la barre se cachait à droite alors que la gauche pouvait la montrer.
        let place = place(menus: 554, icones: 630)
        XCTAssertEqual(place.zone, encoche.zoneGauche)
        XCTAssertNotNil(parametres.disposer(logos: [1], place: place))
    }

    func testEncoche_lesIconesSontBorneesASonBord() {
        XCTAssertEqual(place(menus: 300, icones: 900).debutIcones, 1512 - 851)
    }

    func testEncoche_menusQuiLaSautent_laPlaceCommenceApresEux() throws {
        let barre = try XCTUnwrap(parametres.disposer(logos: [1], place: place(menus: 980, icones: 200)))
        XCTAssertGreaterThanOrEqual(barre.x, 980 + parametres.margeReduite)
    }

    func testEncoche_extensionEtCiblesRestentDuMemeCote() throws {
        let ecran = macBook()
        let place = place(menus: 400, icones: 300)
        let barre = try XCTUnwrap(parametres.disposer(logos: [8, 8, 8], place: place))
        let zone = ecran.zoneBarre(a: barre.x)
        let etendue = try XCTUnwrap(parametres.etendre(
            barre,
            logos: [8, 8, 8],
            ancre: 1,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound
        ))
        XCTAssertGreaterThanOrEqual(etendue.x, zone.lowerBound)
        XCTAssertLessThanOrEqual(etendue.x + etendue.largeur, zone.upperBound)

        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            barre,
            pastille: 0,
            gauche: 1,
            droite: 2,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound
        ))
        XCTAssertGreaterThanOrEqual(ouverte.x, zone.lowerBound, "la cible de gauche ne va pas sous l'encoche")
    }

    func testEncoche_barreEtendueQuiRemplitSaZone_lesCiblesRestentDedans() throws {
        let zone = macBook().zoneBarre(a: 900)
        let logos = [6, 6, 6, 6]
        let barre = try XCTUnwrap(parametres.disposer(logos: logos, place: place(menus: 400, icones: 40)))
        let etendue = try XCTUnwrap(parametres.etendre(
            barre,
            logos: logos,
            ancre: 0,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound
        ))
        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            etendue,
            pastille: 1,
            gauche: 1,
            droite: 2,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound
        ))
        XCTAssertGreaterThanOrEqual(ouverte.x, zone.lowerBound)
        XCTAssertLessThanOrEqual(ouverte.x + ouverte.largeur, zone.upperBound)
        let somme = ouverte.pastilles.reduce(CGFloat(0)) { $0 + $1.largeur }
        XCTAssertEqual(
            ouverte.largeur,
            somme + CGFloat(ouverte.pastilles.count - 1) * parametres.ecartPastilles
                + 2 * ParametresMiseEnPage.bordInterieur
        )
    }

    func testAppsGardeesAuSurvol_pasSousLEncoche() {
        let barre = DispositionBarre(
            x: 300,
            largeur: 340,
            pastilles: [DispositionPastille(
                x: 3,
                largeur: 334,
                logos: parametres.disposerLogos(13, largeurPastille: 334)
            )],
            marge: 60
        )
        XCTAssertNil(parametres.ajouterLogos(3, a: 0, dans: barre, finZone: encoche.zoneGauche.upperBound))
        XCTAssertNotNil(parametres.ajouterLogos(3, a: 0, dans: barre))
    }

    func testEncoche_revelerRespecteLaZone() throws {
        let place = place(menus: 400, icones: 300)
        let seule = try XCTUnwrap(parametres.disposer(logos: [2], place: place))
        let zone = macBook().zoneBarre(a: seule.x)
        // Une pastille à gauche de la courante, qui est collée à l'encoche : pas la place.
        XCTAssertNil(parametres.reveler(
            seule,
            logos: [1, 2],
            rang: 1,
            largeurEcran: zone.upperBound,
            debut: zone.lowerBound
        ))
    }

    func testAncrage_gardeLaBarreDansSaZone() {
        let barre = DispositionBarre(x: 900, largeur: 100, pastilles: [], marge: 60)
        let cadre = Ancrage.Cadre(largeurEcran: 1512, tailleLogo: 20, debut: 859)
        let ancree = Ancrage.ancrer(barre, contenus: [], avant: [], souris: 0, cadre: cadre)
        XCTAssertEqual(ancree.disposition.x, 900, "sans élément visé, rien ne bouge")
        XCTAssertNil(ancree.reste)
    }

    // MARK: Encoche : mesures

    func testMenusQuiSautentLEncoche_gardesEntiers() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 7, nom: "Grosse app")
        accessibilite.menus[7] = [
            CGRect(x: 0, y: 0, width: 330, height: 37),
            CGRect(x: 330, y: 0, width: 325, height: 37),
            CGRect(x: 860, y: 0, width: 60, height: 37),
        ]
        let service = service(accessibilite, ecrans: [macBook()])
        service.mesurerMenus()
        XCTAssertEqual(service.finMenus["MBP"], 930, "les menus après l'encoche comptent")
    }

    func testMenusEstimes_sautentLEncoche() {
        XCTAssertEqual(MiseEnPage.apresEncoche(500, encoche: encoche), 500)
        XCTAssertEqual(MiseEnPage.apresEncoche(700, encoche: encoche), 890)
        XCTAssertEqual(MiseEnPage.apresEncoche(700, encoche: nil), 700)
    }

    func testIconesJusquALEncoche_leCoteGaucheResteLibre() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 7, nom: "App")
        accessibilite.pidFond = 7
        accessibilite.menus[7] = [CGRect(x: 0, y: 0, width: 200, height: 37)]
        // Des icônes de l'encoche au bord droit.
        accessibilite.icones = 851 ... 1512
        let ecran = macBook()
        let service = service(accessibilite, ecrans: [ecran])
        service.mesurerTout()
        let place = service.place(pour: ecran)
        XCTAssertLessThanOrEqual(place.debutIcones, 1512 - 851, "jamais au-delà de l'encoche")
        XCTAssertEqual(place.zone, encoche.zoneGauche, "la rangée passe à gauche au lieu de disparaître")
        XCTAssertNotNil(parametres.disposer(logos: [1, 1], place: place))
    }

    func testLimiteDesSondes_auBordDeLEncoche() {
        let cadre = CGRect(x: 100, y: 0, width: 1512, height: 982)
        XCTAssertEqual(MesureIcones.limiteGauche(cadre, finMenus: 300, encoche: encoche), 951)
        XCTAssertEqual(MesureIcones.limiteGauche(cadre, finMenus: 900, encoche: encoche), 1010)
    }

    func testBorneDeLIcone_pasPourUnEcranAEncocheOuElleNEstPas() {
        let accessibilite = AccessibiliteFactice()
        let externe = Ecran(
            identifiant: "EXT",
            cadre: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            cadreHaut: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            hauteurBarreMenus: 24
        )
        let portable = macBook()
        let service = service(accessibilite, ecrans: [portable, externe])
        service.cadreIconeTopDock = { CGRect(x: 3200, y: 1420, width: 22, height: 22) }
        XCTAssertEqual(service.borneIcones(pour: externe), 882)
        XCTAssertNil(service.borneIcones(pour: portable), "macOS y cache les icônes de trop")
    }

    // MARK: Écrans empilés

    func testEcransEmpiles_lOrdonneeDepartage() {
        let accessibilite = AccessibiliteFactice()
        let haut = Ecran(
            identifiant: "HAUT",
            cadre: CGRect(x: 0, y: 982, width: 2560, height: 1440),
            cadreHaut: CGRect(x: 0, y: -1440, width: 2560, height: 1440),
            hauteurBarreMenus: 24
        )
        let bas = macBook()
        let service = service(accessibilite, ecrans: [bas, haut])
        accessibilite.menus[7] = [CGRect(x: 10, y: -1440, width: 40, height: 24)]
        XCTAssertEqual(service.ecranDesMenus(7, ecrans: [bas, haut]), haut)
        accessibilite.menus[7] = [CGRect(x: 10, y: 0, width: 40, height: 37)]
        XCTAssertEqual(service.ecranDesMenus(7, ecrans: [bas, haut]), bas)
        // Ordonnée fausse sur des écrans empilés : on ne devine pas, la fenêtre de l'app décidera.
        accessibilite.menus[7] = [CGRect(x: 10, y: 5000, width: 40, height: 24)]
        XCTAssertNil(service.ecranDesMenus(7, ecrans: [bas, haut]))
    }

    // MARK: Hauteur de la barre de menus masquée

    func testHauteurBarreMenus_laFenetreDeCetEcran() {
        let cadre = CGRect(x: -1920, y: 56, width: 1920, height: 1080)
        let fenetres = [
            CGRect(x: 0, y: 0, width: 2560, height: 30),
            CGRect(x: -1920, y: 304, width: 1920, height: 36),
            CGRect(x: -1920, y: 304, width: 40, height: 5),
        ]
        XCTAssertEqual(EcransAppKit.hauteur(dans: fenetres, cadre: cadre), 36)
        XCTAssertNil(EcransAppKit.hauteur(dans: [], cadre: cadre))
    }

    // MARK: Bureaux partagés

    func testBureauxPartages_uneSeuleBarreSurLEcranPrincipal() {
        XCTAssertEqual(EcransAppKit.avecBarreMenus(["principal", "autre"], bureauxSepares: false), ["principal"])
        XCTAssertEqual(
            EcransAppKit.avecBarreMenus(["principal", "autre"], bureauxSepares: true),
            ["principal", "autre"]
        )
        XCTAssertEqual(EcransAppKit.avecBarreMenus([String](), bureauxSepares: false), [])
    }

    // MARK: Place très réduite

    private func monterEtroit(finMenus: CGFloat, icones: CGFloat) -> Montage {
        let montage = Montage(bureaux: [
            Fabrique.bureaux("A", [1, 2, 3, 4, 5, 6, 7, 8], actif: 2),
            Fabrique.bureaux("B", [9], actif: 9),
        ])
        montage.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: finMenus, debutIcones: icones)
        montage.index.fenetresParBureau[2] = [Fenetre(id: 20, pid: 2, bundle: "b")]
        montage.barres.rafraichir()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testPlaceTresReduite_leBureauCourantSeulPlutotQueRien() throws {
        // 200 pt libres : huit pastilles de 26 pt ne tiennent pas, une seule si.
        let mt = monterEtroit(finMenus: 850, icones: 870)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(barre.visible)
        XCTAssertTrue(barre.repliee)
        XCTAssertEqual(barre.contenus.map(\.bureau), [2])
        XCTAssertEqual(barre.contenus.first?.numero, 2, "avec son vrai numéro")
    }

    func testPlaceRevenue_toutesLesPastillesReviennent() throws {
        let mt = monterEtroit(finMenus: 850, icones: 870)
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 300)
        mt.barres.rafraichir(force: true)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertFalse(barre.repliee)
        XCTAssertEqual(barre.contenus.count, 8)
    }

    func testBarreRepliee_lesAutresBureauxAuSurvol() throws {
        // Assez de place autour de la barre sur l'écran, pas dans la place libre.
        let mt = monterEtroit(finMenus: 850, icones: 870)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count, 8)
    }
}
