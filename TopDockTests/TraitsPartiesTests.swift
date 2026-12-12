import CoreGraphics
import XCTest
@testable import TopDock

/// Traits entre les parties de la barre tirés à la souris, comme les colonnes d'un tableur, et leur place dans les
/// Préférences (les bords : `BordsBarreTests`, le survol : `EndroitsSurvolTests`).
@MainActor
final class TraitsPartiesTests: XCTestCase {
    // MARK: Tirer à la souris

    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    private func monter(seulEcran: Bool = false, regler: (inout Reglages) -> Void = { _ in }) -> Montage {
        let mt = Montage(interception: InterceptionFactice(), apps: donnees, appsOuvertes: source)
        if seulEcran {
            mt.ecrans.ecrans = [mt.ecranA]
        }
        // Sans animation : la barre est aussitôt à sa place quand l'étagère arrive.
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 500, debutIcones: 400)
        // Cinq fenêtres sur le bureau 1 : sa pastille peut se serrer (logos qui se chevauchent).
        mt.index.fenetresParBureau[1] = (10 ..< 15).map { Fenetre(id: CGWindowID($0), pid: 4, bundle: "app.a") }
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4),
            AppOuverte(bundle: "com.apple.mail", pid: 6),
            AppOuverte(bundle: "com.apple.Notes", pid: 7),
        ]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        regler(&reglages)
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        // L'étagère arrivée, la barre a glissé : ses traits se tirent une fois arrivée.
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    /// Le trait entre les bureaux et l'étagère, en abscisse globale (coordonnées du haut) : là où il est dessiné, et
    /// là où il se tire.
    private func trait(_ mt: Montage) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let endroit = try XCTUnwrap(vue.resize.endroits.first { !$0.bord })
        XCTAssertEqual(endroit.poignee, .trait(TraitParties(gauche: .bureaux, droite: .etagere)))
        XCTAssertEqual(endroit.effet, .partage(gauche: 0, droite: 1))
        let x = mt.barres.origineHaut(barre).x + vue.rangee.frame.minX + endroit.x
        let etagere = try XCTUnwrap(barre.partiesRepos.last)
        XCTAssertEqual(x, barre.cadreRepos.minX + etagere.debut + 0.5, accuracy: 0.5, "sur la ligne du séparateur")
        return x
    }

    private func tirer(_ mt: Montage, de depart: CGFloat, a arrivee: CGFloat, option: Bool = false) {
        let y: CGFloat = 10
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: depart, y: y), option: option))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: arrivee, y: y), phase: .glisse))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: arrivee, y: y), phase: .relache))
    }

    private func retenir(_ mt: Montage, dans recues: @escaping (Reglages) -> Void) {
        mt.barres.retenirReglages = { [weak barres = mt.barres] changement in
            guard let barres else { return }
            var reglages = barres.reglages
            changement(&reglages)
            recues(reglages)
            barres.reglages = reglages
        }
    }

    func testTirerLeTrait_lesDeuxPartiesSeulement_retenuesPourCetEcran() throws {
        let mt = monter()
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.partiesRepos)
        XCTAssertEqual(avant.map(\.partie), [.bureaux, .etagere])
        let cadre = try XCTUnwrap(mt.barres.barres["A"]?.cadreRepos)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let x = try trait(mt)
        tirer(mt, de: x, a: x - 30)
        // Deux écrans : chacun a ses bureaux et sa place, le tirage ne vaut que pour celui-ci.
        let parties = try XCTUnwrap(recues?.surchargesEcrans["A"]?.parties)
        XCTAssertEqual(parties.bureaux, avant[0].largeur - 30)
        XCTAssertEqual(parties.etagere, avant[1].largeur + 30)
        XCTAssertNil(parties.ecrans)
        XCTAssertEqual(recues?.zones.parties, PlacesParties(), "les autres écrans n'en voient rien")

        // Plus large que ses apps, l'étagère s'y resserre : les bureaux reprennent ce qu'elle laisse, le trait revient.
        let apres = try XCTUnwrap(mt.barres.barres["A"]?.partiesRepos)
        XCTAssertEqual(apres.map(\.largeur), avant.map(\.largeur))
        XCTAssertEqual(mt.barres.barres["A"]?.cadreRepos, cadre, "la barre garde sa largeur et sa place")
        let ligne = try XCTUnwrap(mt.barres.lignesParties().first { $0.hasPrefix("Parties A : ") })
        XCTAssertTrue(ligne.contains("bureaux x "), ligne)
        XCTAssertTrue(ligne.contains("(posée)"), ligne)
        XCTAssertFalse(ligne.contains("traits aucun"), ligne)
        XCTAssertTrue(ligne.hasSuffix(" ; étagère ajustée, 30 pt à bureaux"), ligne)
        // Les Préférences comptent en places posées.
        let enCours = mt.barres.partiesEnCours(ecran: "A")
        XCTAssertEqual(enCours[.etagere]?.place, avant[1].largeur + 30)
        XCTAssertEqual(enCours[.bureaux]?.place, avant[0].largeur - 30)
    }

    func testUnSeulEcran_retenuesPourTous() throws {
        let mt = monter(seulEcran: true)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let x = try trait(mt)
        tirer(mt, de: x, a: x - 30)
        XCTAssertNotNil(recues?.zones.parties.bureaux)
        XCTAssertNil(recues?.surchargesEcrans["A"]?.parties)
    }

    func testTirerLeTrait_borneParLaPlusPetiteEtagere() throws {
        let mt = monter(seulEcran: true)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let x = try trait(mt)
        tirer(mt, de: x, a: x + 600)
        let etagere = try XCTUnwrap(recues?.zones.parties.etagere)
        XCTAssertGreaterThanOrEqual(etagere, ParametresMiseEnPage.largeurEtagereMin - 1)
        let bureaux = try XCTUnwrap(recues?.zones.parties.bureaux)
        XCTAssertLessThanOrEqual(bureaux, mt.barres.parametresMiseEnPage(de: "A").largeurMaxPastille * 3 + 20)
    }

    func testEcranAuxPlacesPropres_gardeSonTirageChezLui() throws {
        let mt = monter()
        var surcharges = SurchargesEcran()
        surcharges.parties = PlacesParties()
        mt.barres.reglages.surchargesEcrans["A"] = surcharges
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let x = try trait(mt)
        tirer(mt, de: x, a: x - 20)
        XCTAssertNotNil(recues?.surchargesEcrans["A"]?.parties?.bureaux)
        XCTAssertEqual(recues?.zones.parties, PlacesParties(), "les autres écrans n'en voient rien")
    }

    func testRevenuAuDepart_rienDeRetenu_laBarreReprendSesPlaces() throws {
        let mt = monter()
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.partiesRepos)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let x = try trait(mt)
        let y: CGFloat = 10
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: y)))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x - 40, y: y), phase: .glisse))
        mt.barres.rafraichir(force: true)
        XCTAssertNotEqual(mt.barres.barres["A"]?.partiesRepos, avant, "le tirage est appliqué")
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: y), phase: .glisse))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: y), phase: .relache))
        XCTAssertNil(recues)
        XCTAssertEqual(mt.barres.barres["A"]?.partiesRepos, avant)
        XCTAssertTrue(mt.barres.lignesParties().first { $0.hasPrefix("Parties A : ") }?.contains("(posée)") == false)
    }

    func testDoubleClicSurLeTrait_rendLaPlaceAutomatique() throws {
        let mt = monter()
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.partiesRepos)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let x = try trait(mt)
        tirer(mt, de: x, a: x + 10)
        XCTAssertNotNil(recues?.surchargesEcrans["A"]?.parties?.bureaux)
        mt.barres.finirGlissement("A")
        let pose = try trait(mt)
        XCTAssertEqual(pose, x + 10, accuracy: 0.5, "plus étroite que ses apps, l'étagère y reste")
        tirer(mt, de: pose, a: pose)
        XCTAssertNotNil(recues?.surchargesEcrans["A"]?.parties?.bureaux, "un clic seul ne change rien")
        tirer(mt, de: pose, a: pose)
        XCTAssertNil(recues?.surchargesEcrans["A"]?.parties?.bureaux)
        XCTAssertNil(recues?.surchargesEcrans["A"]?.parties?.etagere)
        XCTAssertEqual(mt.barres.barres["A"]?.partiesRepos.map(\.largeur), avant.map(\.largeur))
    }

    func testPendantLeTirage_laBarreNeBougePas() throws {
        // L'étagère alignée sur le centre de l'écran : sans rien de figé, la barre suivrait le trait.
        let mt = monter(seulEcran: true) { reglages in
            reglages.zones.position = PositionBarre(cible: .centreEcran, reference: .etagere, alignement: .gauche)
        }
        let depart = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.x)
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.partiesRepos)
        retenir(mt) { _ in }
        let x = try trait(mt)
        // Comme un survol qui a étendu la barre vers la gauche : l'appui part de la barre au repos.
        mt.barres.barres["A"]?.disposition?.x = depart - 40
        let y: CGFloat = 10
        // Vers la droite : l'étagère, plus étroite que ses apps, le reste une fois lâchée.
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: y)))
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x + 15, y: y), phase: .glisse))
        mt.barres.rafraichir(force: true)
        let pendant = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(pendant.partiesRepos.first?.largeur, avant[0].largeur + 15, "le tirage est appliqué")
        XCTAssertEqual(pendant.disposition?.x, depart, "la barre ne bouge pas")
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x + 15, y: y), phase: .relache))
        XCTAssertEqual(mt.barres.barres["A"]?.disposition?.x, depart - 15, "relâchée, elle reprend sa position")
    }

    /// Place libre de `largeur` points au milieu de l'écran.
    private func placer(_ mt: Montage, largeur: CGFloat) {
        let bord = (1920 - largeur) / 2
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: bord, debutIcones: bord)
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
    }

    func testAutresEcransEnPartie_ouBarreRepliee_aucunTrait() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        placer(mt, largeur: 420)
        let partielle = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(partielle.partiesRepos.map(\.logos.count), [3, 1, 1], "une pastille de l'autre écran sur deux")
        let endroits = partielle.panel.vue.resize.endroits
        XCTAssertEqual(endroits.map(\.poignee), [.bord(.gauche), .bord(.droite)], "leur place posée ne vaudrait pas")
        placer(mt, largeur: 120)
        let repliee = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(repliee.repliee)
        XCTAssertTrue(repliee.panel.vue.resize.endroits.isEmpty)
        placer(mt, largeur: 600)
        let entiere = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.endroits)
        XCTAssertEqual(entiere.filter { !$0.bord }.count, 2, "tout tient : les deux traits")
        XCTAssertEqual(entiere.count, 4, "et les deux bords")
    }

    func testClicDansLEcart_ouDoubleClic_neChangePasDeBureau() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let paire = TraitParties(gauche: .bureaux, droite: .ecrans)
        let endroit = try XCTUnwrap(vue.resize.endroits.first { $0.poignee == .trait(paire) })
        // Juste avant la ligne, dans l'écart entre les bureaux de l'écran et ceux de l'autre écran.
        let x = mt.barres.origineHaut(barre).x + vue.rangee.frame.minX + endroit.x - 1
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        tirer(mt, de: x, a: x)
        XCTAssertTrue(mt.bascule.demandes.isEmpty, "le clic ne va pas à la pastille de l'autre écran")
        tirer(mt, de: x, a: x)
        XCTAssertTrue(mt.bascule.demandes.isEmpty)
        XCTAssertNil(recues, "rien n'était posé : rien à oublier")
    }

    func testTraitAffiche_suitLaRangee() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let endroit = try XCTUnwrap(vue.resize.endroits.first { !$0.bord })
        // Rangée décalée dans une fenêtre plus large (loupe, fondu) : le trait reste à sa place sur l'écran.
        let cadre = barre.panel.frame
        barre.panel.setFrame(cadre.offsetBy(dx: -12, dy: 0).insetBy(dx: 0, dy: 0), display: false)
        vue.rangee.frame.origin.x += 12
        XCTAssertEqual(vue.endroit(a: NSPoint(x: vue.rangee.frame.minX + endroit.x, y: 10)), endroit)
        // Rangée déplacée (survol qui étend la barre) : le trait la suit, il se tire là où il est affiché.
        vue.rangee.frame.origin.x += 20
        XCTAssertEqual(vue.endroit(a: NSPoint(x: vue.rangee.frame.minX + endroit.x, y: 10)), endroit)
        XCTAssertNil(vue.endroit(a: NSPoint(x: vue.rangee.frame.minX + endroit.x - 20, y: 10)))
    }

    func testBureauCourantSeul_aucunTraitDesBureaux() throws {
        let mt = monter { $0.bureauxMontres = .courant }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.partiesRepos.map(\.partie), [.bureaux, .etagere])
        // Seul le bord de l'étagère se tire : les bureaux changent avec le bureau affiché.
        XCTAssertEqual(barre.panel.vue.resize.endroits.map(\.poignee), [.bord(.droite)])
        let ligne = try XCTUnwrap(mt.barres.lignesParties().first { $0.hasPrefix("Parties A : ") })
        XCTAssertTrue(ligne.hasSuffix("traits aucun"), ligne)
    }

    func testAppuiSansMouvement_ouAvecOption_resteUnClic() throws {
        let mt = monter()
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        let x = try trait(mt)
        tirer(mt, de: x, a: x + 1)
        XCTAssertNil(recues)
        XCTAssertNil(mt.barres.etatZones.tirage)
        tirer(mt, de: x, a: x - 40, option: true)
        XCTAssertNil(recues?.zones.parties.bureaux, "⌥ garde son action sur la pastille")
    }

    func testPoignee_surLeTrait() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let endroit = try XCTUnwrap(vue.resize.endroits.first { !$0.bord })
        let x = vue.rangee.frame.minX + endroit.x
        vue.suivrePoignee(NSPoint(x: x + 1, y: 10))
        XCTAssertEqual(vue.poignee, .trait(TraitParties(gauche: .bureaux, droite: .etagere)))
        vue.suivrePoignee(NSPoint(x: x + EndroitResize.zone + 2, y: 10))
        XCTAssertNil(vue.poignee)
    }

    func testPreferences_placesPropresOubliees() {
        var reglages = Reglages()
        var surcharges = SurchargesEcran()
        surcharges.parties = PlacesParties(bureaux: 250)
        reglages.surchargesEcrans["A"] = surcharges
        let modele = ModelePreferences(
            reglages: reglages,
            ecrans: [EcranNomme(id: "A", nom: "A"), EcranNomme(id: "B", nom: "B")],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in }
        )
        modele.ecranPosition = "A"
        XCTAssertTrue(modele.positionPropre)
        XCTAssertEqual(modele.bloc(\.zones.parties, \.parties).wrappedValue.bureaux, 250)
        modele.oublierPosition()
        XCTAssertNil(modele.reglages.surchargesEcrans["A"]?.parties)
        XCTAssertFalse(modele.positionPropre)
    }
}
