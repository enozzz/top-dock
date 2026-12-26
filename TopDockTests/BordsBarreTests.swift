import CoreGraphics
import XCTest
@testable import TopDock

/// Bords de la barre tirés à la souris, comme ceux d'une fenêtre : la partie de leur côté grandit ou rétrécit,
/// l'autre bout de la barre ne bouge pas, et la barre reste où on l'a lâchée. Le
/// survol : `EndroitsSurvolTests` ; les traits : `TraitsPartiesTests`.
@MainActor
final class BordsBarreTests: XCTestCase {
    private func monter(seulEcran: Bool = false) -> Montage {
        let mt = Montage(interception: InterceptionFactice())
        if seulEcran {
            mt.ecrans.ecrans = [mt.ecranA]
        }
        // Sans animation : la barre est aussitôt à sa place.
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 500, debutIcones: 400)
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func cadre(_ mt: Montage) throws -> CGRect {
        try XCTUnwrap(mt.barres.barres["A"]?.cadre)
    }

    private func tirer(_ mt: Montage, de depart: CGFloat, a arrivee: CGFloat, option: Bool = false) {
        let y: CGFloat = 10
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: depart, y: y), option: option))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: arrivee, y: y), phase: .glisse))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: arrivee, y: y), phase: .relache))
    }

    /// Les réglages retenus, appliqués aussitôt.
    private func retenir(_ mt: Montage, dans recues: @escaping (Reglages) -> Void) {
        mt.barres.retenirReglages = { [weak barres = mt.barres] changement in
            guard let barres else { return }
            var reglages = barres.reglages
            changement(&reglages)
            recues(reglages)
            barres.reglages = reglages
        }
    }

    func testAuRepos_deuxBords_quiGardentLeRoleDeBordsDeLaBarre() throws {
        let mt = monter()
        let endroits = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.endroits)
        XCTAssertEqual(endroits.map(\.poignee), [.bord(.gauche), .bord(.droite)])
        XCTAssertEqual(endroits.map(\.effet), [
            .bord(partie: 0, cote: .gauche, repos: true), .bord(partie: 0, cote: .droite, repos: true),
        ])
    }

    func testBordDroitTire_lesBureauxGrandissent_leBoutGaucheResteEtLaPositionEstRetenue() throws {
        let mt = monter()
        let avant = try cadre(mt)
        let largeur = try XCTUnwrap(mt.barres.barres["A"]?.partiesRepos.first?.largeur)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        tirer(mt, de: avant.maxX - 1, a: avant.maxX + 39)
        // Deux écrans : chacun a ses bureaux et sa place, le tirage ne vaut que pour celui-ci.
        XCTAssertEqual(recues?.surchargesEcrans["A"]?.parties?.bureaux, largeur + 40)
        let position = try XCTUnwrap(recues?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(position.cible, .manuelle)
        XCTAssertEqual(position.reference, .tout)
        XCTAssertEqual(position.alignement, .gauche)
        XCTAssertEqual(position.depuis, .gauche)
        XCTAssertEqual(position.valeur, avant.minX - mt.ecranA.cadre.minX)
        XCTAssertEqual(recues?.zones.parties, PlacesParties(), "les autres écrans n'en voient rien")
        XCTAssertEqual(recues?.zones.position, PositionBarre())

        let apres = try cadre(mt)
        XCTAssertEqual(apres.minX, avant.minX, "l'autre bout ne bouge pas")
        XCTAssertEqual(apres.width, avant.width + 40)
        XCTAssertEqual(mt.barres.lignesPosition(), ["Position A : manuelle, point tout gauche"])
    }

    func testBordGaucheTire_leBoutDroitResteFixe() throws {
        let mt = monter()
        let avant = try cadre(mt)
        let largeur = try XCTUnwrap(mt.barres.barres["A"]?.partiesRepos.first?.largeur)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        tirer(mt, de: avant.minX + 1, a: avant.minX - 49)
        XCTAssertEqual(recues?.surchargesEcrans["A"]?.parties?.bureaux, largeur + 50, "vers l'extérieur : elle grandit")
        let position = try XCTUnwrap(recues?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(position.alignement, .droite)
        XCTAssertEqual(position.depuis, .droite)
        XCTAssertEqual(position.valeur, mt.ecranA.cadre.maxX - avant.maxX)
        let apres = try cadre(mt)
        XCTAssertEqual(apres.maxX, avant.maxX, "l'autre bout ne bouge pas")
        XCTAssertEqual(apres.minX, avant.minX - 50)
    }

    func testPendantLeTirage_lAutreBoutNeBougePas() throws {
        let mt = monter()
        let avant = try cadre(mt)
        retenir(mt) { _ in }
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: avant.maxX - 1, y: 10)))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: avant.maxX + 29, y: 10), phase: .glisse))
        XCTAssertTrue(mt.barres.tirageEnCours)
        mt.barres.rafraichir(force: true)
        let pendant = try cadre(mt)
        XCTAssertEqual(pendant.minX, avant.minX)
        XCTAssertEqual(pendant.width, avant.width + 30, "la barre suit la souris")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.poignee, .bord(.droite))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: avant.maxX + 29, y: 10), phase: .relache))
        XCTAssertEqual(try cadre(mt), pendant, "relâchée, elle reste où on l'a lâchée")
    }

    func testTirage_borneParLaPlace() throws {
        let mt = monter(seulEcran: true)
        let avant = try cadre(mt)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        tirer(mt, de: avant.maxX - 1, a: avant.maxX + 3000)
        let place = try XCTUnwrap(mt.barres.etatZones.places["A"])
        let apres = try cadre(mt)
        XCTAssertLessThanOrEqual(apres.maxX - mt.ecranA.cadre.minX, place.bordDroit(marge: 0))
        XCTAssertEqual(apres.minX, avant.minX)
        // Un seul écran : pour tous.
        XCTAssertNotNil(recues?.zones.parties.bureaux)
        XCTAssertEqual(recues?.zones.position.cible, .manuelle)
        XCTAssertNil(recues?.surchargesEcrans["A"])
    }

    /// Une barre que sa position garde déjà là où on l'a lâchée (contre le bord gauche de sa
    /// place) garde cette position ; seule la place des bureaux est retenue.
    func testBordDroit_laPositionLeGardeDeja_seuleLaPlaceEstRetenue() throws {
        let mt = monter(seulEcran: true)
        mt.barres.reglages.zones.position = PositionBarre(cible: .placeGauche, reference: .tout, alignement: .gauche)
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let avant = try cadre(mt)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        tirer(mt, de: avant.maxX - 1, a: avant.maxX + 39)
        XCTAssertNotNil(recues?.zones.parties.bureaux)
        XCTAssertEqual(recues?.zones.position.cible, .placeGauche, "sa position, inchangée")
        XCTAssertEqual(try cadre(mt).minX, avant.minX)
    }

    func testDoubleClicSurUnBord_rendLaPlaceAutomatique_laBarreResteAlignee() throws {
        let mt = monter()
        let avant = try cadre(mt)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        tirer(mt, de: avant.maxX - 1, a: avant.maxX + 39)
        mt.barres.finirGlissement("A")
        let tire = try cadre(mt)
        tirer(mt, de: tire.maxX - 1, a: tire.maxX - 1)
        XCTAssertNotNil(recues?.surchargesEcrans["A"]?.parties?.bureaux, "un clic seul ne change rien")
        tirer(mt, de: tire.maxX - 1, a: tire.maxX - 1)
        XCTAssertNil(recues?.surchargesEcrans["A"]?.parties?.bureaux)
        let apres = try cadre(mt)
        XCTAssertEqual(apres.width, avant.width)
        XCTAssertEqual(apres.minX, avant.minX, "sa position reste celle du tirage")
    }

    func testClicTremble_neRetientRien() throws {
        let mt = monter()
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let bord = try cadre(mt).minX
        tirer(mt, de: bord + 2, a: bord + 8)
        XCTAssertNil(recues, "6 pt en moins de 0,3 s : un clic")
    }

    func testAvecOption_resteUnClic() throws {
        let mt = monter()
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let bord = try cadre(mt).maxX
        tirer(mt, de: bord - 1, a: bord + 49, option: true)
        XCTAssertNil(recues, "⌥ garde son action sur la pastille")
        XCTAssertNil(mt.barres.etatZones.tirage)
    }

    func testBureauCourantSeul_sansPlaceARetenir_aucunBord() throws {
        let mt = Montage(interception: InterceptionFactice())
        mt.barres.reglages.bureauxMontres = .courant
        mt.barres.rafraichir(force: true)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.partiesRepos.map(\.partie), [.bureaux])
        XCTAssertTrue(barre.panel.vue.resize.endroits.isEmpty, "les bureaux changent avec le bureau affiché")
        XCTAssertTrue(mt.barres.zonesBords(barre).isEmpty)
    }

    func testRelachementJamaisRecu_lesZonesVideesAbandonnent() throws {
        let mt = monter()
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let bord = try cadre(mt).maxX
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord - 1, y: 10)))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 59, y: 10), phase: .glisse))
        XCTAssertTrue(mt.barres.tirageEnCours)
        mt.barres.masquer()
        XCTAssertFalse(mt.barres.tirageEnCours)
        XCTAssertNil(recues)
    }

    func testFilet_lesGlissementsImitesTiennentLeTirage() async throws {
        let attente = AttenteFactice()
        let mt = Montage(interception: InterceptionFactice(), attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let bord = try cadre(mt).maxX
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord - 1, y: 10)))
        for pas in 0 ..< 6 {
            let point = CGPoint(x: bord + 59 + CGFloat(pas), y: 10)
            mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: point, phase: .glisse))
            await attente.avancer(.milliseconds(150))
        }
        XCTAssertTrue(mt.barres.tirageEnCours, "état matériel relevé, mais des glissements arrivent")
        await attente.avancer(.milliseconds(500))
        XCTAssertFalse(mt.barres.tirageEnCours, "plus rien : le relâchement a été manqué")
    }

    func testTirage_reprendUnCoteDegage() throws {
        let mt = monter()
        mt.barres.etatZones.degagees["A"] = .gauche
        let bord = try cadre(mt).maxX
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord - 1, y: 10)))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 59, y: 10), phase: .glisse))
        XCTAssertNil(mt.barres.etatZones.degagees["A"])
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 59, y: 10), phase: .relache))
    }

    /// Un côté dégagé sur l'autre écran attend encore d'être rendu : un tirage ici ne l'oublie pas.
    func testTirage_gardeLAttenteDUnAutreEcranDegage() throws {
        let mt = monter()
        mt.barres.etatZones.degagees = ["A": .gauche, "B": .droite]
        let sortie = Task<Void, Never> {}
        mt.barres.etatZones.sortie = sortie
        let bord = try cadre(mt).maxX
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord - 1, y: 10)))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 59, y: 10), phase: .glisse))
        XCTAssertEqual(mt.barres.etatZones.degagees, ["B": .droite])
        XCTAssertFalse(sortie.isCancelled)
        XCTAssertNotNil(mt.barres.etatZones.sortie)
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 59, y: 10), phase: .relache))
    }

    func testPasDeBandeExterieure_surUnCoteRecouvert() throws {
        let mt = monter()
        mt.barres.etatZones.recouverts["A"] = (10, 0)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(mt.barres.zonesBords(barre).first?.minX, barre.panel.frame.minX)
    }

    func testAppuiSansMouvement_resteUnClic() throws {
        let mt = monter()
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let bord = try cadre(mt).minX
        tirer(mt, de: bord + 4, a: bord + 5)
        XCTAssertNil(recues)
        XCTAssertNil(mt.barres.etatZones.tirage)
    }

    func testZonesDAppui_debordentDeLaBarre() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zones = mt.barres.zonesBords(barre)
        XCTAssertEqual(zones.first?.minX, barre.panel.frame.minX - TirageEndroit.dehors)
        XCTAssertEqual(zones.last?.maxX, barre.panel.frame.maxX + TirageEndroit.dehors)
    }

    func testArriveeSurUnBord_pasDeSurvol_puisSurvolPlusLoin() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        var entrees: [Int] = []
        vue.entree = { entrees.append($0) }
        vue.suivre(point: NSPoint(x: 2, y: 10))
        XCTAssertEqual(vue.poignee, .bord(.gauche))
        XCTAssertEqual(entrees, [], "le bord ne s'étend pas sous le curseur")
        let suivi = SuiviLogos()
        var signalees: [Int?] = []
        suivi.rappel = { pastille, _ in signalees.append(pastille) }
        suivi.suivre(point: NSPoint(x: 2, y: 10), vue: vue)
        XCTAssertNil(suivi.pastille, "les aperçus non plus")
        XCTAssertEqual(signalees, [])
        vue.suivre(point: NSPoint(x: 20, y: 10))
        XCTAssertEqual(entrees.count, 1)
        // La loupe ouverte, la fenêtre s'est élargie sur les côtés : le bord de la barre a bougé dans la vue.
        vue.suivre(depuisLaBarre: 2, y: 10)
        XCTAssertEqual(entrees.count, 1, "déjà en survol, le bord ne le coupe pas")
        XCTAssertNotNil(vue.survolee)
    }

    func testPoignee_auxBordsSeulement() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.suivrePoignee(NSPoint(x: 2, y: 10))
        XCTAssertEqual(vue.poignee, .bord(.gauche))
        vue.suivrePoignee(NSPoint(x: vue.bounds.width - 2, y: 10))
        XCTAssertEqual(vue.poignee, .bord(.droite))
        vue.suivrePoignee(NSPoint(x: 100, y: 10))
        XCTAssertNil(vue.poignee)
    }
}

// MARK: - Loupe

extension BordsBarreTests {
    /// Les pastilles glissent : la loupe et son retour s'animent.
    private func monterAnime() -> Montage {
        let mt = Montage(interception: InterceptionFactice())
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 500, debutIcones: 400)
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    /// Loupe ouverte, la fenêtre s'élargit sur les côtés : les bords qui se tirent restent ceux de la barre,
    /// dedans (poignée, zone d'appui et tirage), pas ceux de la fenêtre.
    func testLoupeOuverte_fenetreElargie_bordsDeLaBarre() throws {
        let mt = monterAnime()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.suivre(point: NSPoint(x: 20, y: 10))
        XCTAssertTrue(vue.loupeActive)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(mt.barres.fenetreElargie(barre), "fenêtre élargie pour la loupe")
        let marge = barre.cadre.minX - barre.panel.frame.minX
        XCTAssertGreaterThan(marge, 0)
        let zones = mt.barres.zonesBords(barre)
        XCTAssertEqual(zones.count, 2, "une zone d'appui à chaque bord")
        XCTAssertEqual(zones.first?.minX, barre.cadre.minX - TirageEndroit.dehors, "au bord de la barre")
        XCTAssertEqual(zones.last?.maxX, barre.cadre.maxX + TirageEndroit.dehors)
        vue.suivrePoignee(NSPoint(x: 2, y: 10))
        XCTAssertNil(vue.poignee, "pas de poignée au bord de la fenêtre élargie")
        vue.suivrePoignee(NSPoint(x: marge + 2, y: 10))
        XCTAssertEqual(vue.poignee, .bord(.gauche), "poignée au bord de la barre")
        vue.suivrePoignee(NSPoint(x: marge + barre.cadre.width - 2, y: 10))
        XCTAssertEqual(vue.poignee, .bord(.droite))

        // Un appui au bord de la barre la tire, loupe ouverte.
        retenir(mt) { _ in }
        let bord = barre.cadre.maxX
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord - 1, y: 10)))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 59, y: 10), phase: .glisse))
        XCTAssertTrue(mt.barres.tirageEnCours, "le bord se tire pendant la loupe")
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 59, y: 10), phase: .relache))
    }

    /// Loupe refermée : la fenêtre garde sa place le temps du retour des pastilles au repos, les bords restent
    /// ceux de la barre, puis elle revient à la barre.
    func testLoupeFermee_fenetreGardeeLeTempsDuRetour_bordsDeLaBarre() throws {
        let mt = monterAnime()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.suivre(point: NSPoint(x: 20, y: 10))
        let ouverte = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        vue.suivre(point: NSPoint(x: -500, y: 10))
        XCTAssertFalse(vue.loupeActive)
        var barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.panel.frame, ouverte, "gardée pendant le retour au repos")
        XCTAssertEqual(mt.barres.zonesBords(barre).first?.minX, barre.cadre.minX - TirageEndroit.dehors)
        mt.barres.finirRetrait("A")
        barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.panel.frame, barre.cadre, "fenêtre revenue à la barre")
        XCTAssertEqual(mt.barres.zonesBords(barre).count, 2, "les bords se tirent toujours")
        vue.suivrePoignee(NSPoint(x: 2, y: 10))
        XCTAssertEqual(vue.poignee, .bord(.gauche))
    }

    /// « Réduire les animations » : rien ne glisse, la fenêtre revient aussitôt à la barre.
    func testLoupeFermee_animationsReduites_fenetreRendueAussitot() throws {
        let mt = monter()
        mt.barres.ressorts.animationsReduites = true
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.suivre(point: NSPoint(x: 20, y: 10))
        vue.suivre(point: NSPoint(x: -500, y: 10))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.panel.frame, barre.cadre)
        XCTAssertNil(barre.cadreRetenu)
    }

    /// La loupe rouverte pendant le retour au repos reprend la fenêtre telle quelle : rien ne saute.
    func testLoupeRouverte_pendantLeRetour_fenetreInchangee() throws {
        let mt = monterAnime()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.suivre(point: NSPoint(x: 20, y: 10))
        let ouverte = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        vue.suivre(point: NSPoint(x: -500, y: 10))
        vue.suivre(depuisLaBarre: 20, y: 10)
        XCTAssertTrue(vue.loupeActive)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.panel.frame, ouverte)
        XCTAssertNil(barre.cadreRetenu, "plus rien de retenu")
        XCTAssertNil(barre.finRetrait)
    }
}

/// Place étroite : recouvrement des menus (un bord ne passe dessus que si le recouvrement suit la largeur de la
/// barre) et barre serrée à la marge réduite.
extension BordsBarreTests {
    /// Menus sur 900 pt, icônes sur 500 : 400 pt de place stricte, et le bureau affiché veut 700 pt d'icônes ; les
    /// menus peuvent être recouverts jusqu'à 200 pt du bord.
    private func monterRecouvrante(recouvrir: Bool = true) -> Montage {
        let mt = monter(seulEcran: true)
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 900, debutIcones: 500)
        mt.index.fenetresParBureau = [1: (0 ..< 30).map { Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "a") }]
        mt.miseEnPage.parametres.largeurMaxPastille = 1000
        mt.barres.reglages.zones.recouvrirMenus = recouvrir
        mt.barres.reglages.zones.limiteMenus = 200
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        return mt
    }

    /// « Top Dock peut recouvrir les menus », et la barre les recouvre déjà pour sa
    /// largeur : son bord gauche tiré passe encore dessus, jusqu'à la limite, et elle reste où on l'a lâchée.
    func testRecouvrement_barreQuiRecouvreDeja_sonBordPasseSurLesMenus() throws {
        let mt = monterRecouvrante()
        let avant = try cadre(mt)
        let ecran = mt.ecranA.cadre.minX
        XCTAssertLessThan(avant.minX - ecran, 900, "elle recouvre déjà les menus")
        retenir(mt) { _ in }
        tirer(mt, de: avant.minX + 1, a: avant.minX - 99)
        mt.barres.finirGlissement("A")
        let apres = try cadre(mt)
        XCTAssertEqual(apres.minX, avant.minX - 100, "plus loin sur les menus")
        XCTAssertEqual(apres.maxX, avant.maxX)
        tirer(mt, de: apres.minX + 1, a: apres.minX - 3000)
        mt.barres.finirGlissement("A")
        XCTAssertGreaterThanOrEqual(try cadre(mt).minX - ecran, 200, "jusqu'à la limite")
        XCTAssertEqual(try cadre(mt).maxX, avant.maxX)
    }

    /// Un côté dégagé (la souris vient de passer sur les menus) se regagne en tirant le
    /// bord de la barre.
    func testRecouvrement_unCoteDegageSeRegagne() throws {
        let mt = monterRecouvrante()
        mt.barres.etatZones.degagees["A"] = .gauche
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let degagee = try cadre(mt)
        XCTAssertGreaterThanOrEqual(degagee.minX - mt.ecranA.cadre.minX, 900, "les menus dégagés")
        retenir(mt) { _ in }
        tirer(mt, de: degagee.minX + 1, a: degagee.minX - 99)
        mt.barres.finirGlissement("A")
        XCTAssertLessThan(try cadre(mt).minX - mt.ecranA.cadre.minX, 850, "de nouveau sur les menus")
    }

    /// Une barre qui tient dans sa place ne recouvre rien pour sa position : son bord s'arrête au bord de la place,
    /// à la marge réduite, et l'autre bout ne bouge pas (lâchée plus loin, le recouvrement, fait pour la largeur,
    /// l'y ramènerait).
    func testRecouvrement_barreQuiTientDansSaPlace_sonBordSArreteALaPlace() throws {
        let mt = monter(seulEcran: true)
        mt.barres.reglages.zones.recouvrirMenus = true
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let avant = try cadre(mt)
        let place = try XCTUnwrap(mt.barres.etatZones.places["A"])
        let marge = mt.miseEnPage.parametres.margeReduite
        retenir(mt) { _ in }
        tirer(mt, de: avant.minX + 1, a: avant.minX - 3000)
        mt.barres.finirGlissement("A")
        let apres = try cadre(mt)
        XCTAssertEqual(apres.minX - mt.ecranA.cadre.minX, place.bordGauche(marge: marge))
        XCTAssertEqual(apres.maxX, avant.maxX)
    }

    /// Une barre serrée à la marge réduite dont on rentre un bord garde son autre
    /// bout, aussi quand elle tient de nouveau à la marge normale.
    func testBarreSerree_bordRentre_lAutreBoutNeSautePas() throws {
        let mt = monterRecouvrante(recouvrir: false)
        let avant = try cadre(mt)
        XCTAssertEqual(mt.barres.barres["A"]?.disposition?.marge, mt.miseEnPage.parametres.margeReduite, "serrée")
        retenir(mt) { _ in }
        for rentre: CGFloat in [30, 60] {
            let bord = try cadre(mt).maxX
            tirer(mt, de: bord - 1, a: bord - 1 - rentre)
            mt.barres.finirGlissement("A")
            XCTAssertEqual(try cadre(mt).minX, avant.minX, "rentré de \(rentre) pt")
            XCTAssertEqual(try cadre(mt).maxX, bord - rentre)
        }
        // Ressorti d'un coup, il rend toute la place, jusqu'à la marge réduite.
        let bord = try cadre(mt).maxX
        tirer(mt, de: bord - 1, a: avant.maxX - 1)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try cadre(mt), avant)
    }
}
