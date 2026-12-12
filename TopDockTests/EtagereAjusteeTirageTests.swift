import CoreGraphics
import XCTest
@testable import TopDock

/// Place posée de l'étagère comme un maximum, à la souris : le trait entre les bureaux et l'étagère suit la souris
/// pendant le tirage puis revient sur ses apps, le bord droit et le bord gauche comptent ce que l'étagère cède.
@MainActor
final class EtagereAjusteeTirageTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    private func monter(attente: AttenteFactice? = nil) -> Montage {
        let mt = Montage(interception: InterceptionFactice(), attente: attente, apps: donnees, appsOuvertes: source)
        mt.ecrans.ecrans = [mt.ecranA]
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 500, debutIcones: 400)
        mt.index.fenetresParBureau[1] = (10 ..< 13).map { Fenetre(id: CGWindowID($0), pid: 4, bundle: "app.a") }
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4),
            AppOuverte(bundle: "com.apple.mail", pid: 6),
            AppOuverte(bundle: "com.apple.Notes", pid: 7),
        ]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        mt.barres.reglages = reglages
        mt.barres.retenirReglages = { [weak barres = mt.barres] changement in
            guard let barres else { return }
            var reglages = barres.reglages
            changement(&reglages)
            barres.reglages = reglages
        }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func barre(_ mt: Montage) throws -> BarresController.Barre {
        try XCTUnwrap(mt.barres.barres["A"])
    }

    /// Abscisse globale (coordonnées du haut) de l'endroit `poignee`.
    private func endroit(_ mt: Montage, _ poignee: PoigneeBarre) throws -> CGFloat {
        let barre = try barre(mt)
        let vue = barre.panel.vue
        let endroit = try XCTUnwrap(vue.resize.endroits.first { $0.poignee == poignee })
        return mt.barres.origineHaut(barre).x + vue.rangee.frame.minX + endroit.x
    }

    private let traitEtagere = PoigneeBarre.trait(TraitParties(gauche: .bureaux, droite: .etagere))
    /// Le trait tiré de tant vers la gauche (les bureaux peuvent céder jusqu'à 46 pt).
    private let tire: CGFloat = 40

    private func appuyer(_ mt: Montage, _ x: CGFloat) {
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: 10)))
    }

    private func glisser(_ mt: Montage, _ x: CGFloat) {
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: 10), phase: .glisse))
        mt.barres.rafraichir(force: true)
    }

    private func relacher(_ mt: Montage, _ x: CGFloat) {
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: 10), phase: .relache))
        mt.barres.finirGlissement("A")
    }

    /// Le trait tiré vers la gauche : l'étagère s'élargit en suivant la souris, puis, lâchée, se resserre sur ses
    /// apps ; le plus loin qu'elle peut aller est retenu, et des apps de plus l'y emmènent.
    func testTraitTireAGauche_suitLaSouris_seResserre_puisLesAppsLEmmenent() throws {
        let mt = monter()
        let avant = try barre(mt)
        let parametres = mt.barres.parametresMiseEnPage(de: "A")
        let deux = parametres.largeurEtagere(2)
        XCTAssertEqual(avant.partiesRepos.map(\.partie), [.bureaux, .etagere])
        XCTAssertEqual(avant.partiesRepos[1].largeur, deux)
        let x = try endroit(mt, traitEtagere)
        appuyer(mt, x)
        glisser(mt, x - tire)
        let pendant = try barre(mt)
        XCTAssertEqual(pendant.partiesRepos[1].largeur, deux + tire, "le trait suit la souris, vide compris")
        XCTAssertEqual(pendant.partiesRepos[0].largeur, avant.partiesRepos[0].largeur - tire)
        relacher(mt, x - tire)

        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + tire, "le plus loin, retenu")
        let lachee = try barre(mt)
        XCTAssertEqual(lachee.partiesRepos.map(\.largeur), avant.partiesRepos.map(\.largeur), "le trait revient")
        XCTAssertEqual(lachee.cadreRepos, avant.cadreRepos)
        XCTAssertEqual(try endroit(mt, traitEtagere), x, accuracy: 0.5)

        // Une app de plus : l'étagère grandit vers la gauche, les bureaux lui rendent la place.
        source.apps.append(AppOuverte(bundle: "com.apple.Safari", pid: 8))
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let trois = try barre(mt)
        XCTAssertEqual(trois.partiesRepos[1].largeur, parametres.largeurEtagere(3))
        XCTAssertEqual(trois.cadreRepos, avant.cadreRepos, "même bord droit, même largeur")
        // Plus d'apps que la place retenue n'en montre : à sa place, ses icônes se chevauchent.
        source.apps += (20 ..< 24).map { AppOuverte(bundle: "app.\($0)", pid: pid_t($0)) }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let pleine = try barre(mt)
        XCTAssertEqual(pleine.partiesRepos[1].largeur, deux + tire)
        XCTAssertEqual(pleine.partiesRepos[0].largeur, avant.partiesRepos[0].largeur - tire)
        XCTAssertEqual(pleine.cadreRepos, avant.cadreRepos)
        XCTAssertNil(mt.barres.etatZones.cessionsEtagere["A"])
    }

    /// Le bord droit de la barre, l'étagère ajustée : elle reste à la largeur de ses apps, les bureaux prennent le
    /// changement, pendant le tirage comme après ; le bout droit reste où on l'a lâché.
    func testBordDroit_lEtagereResteAjustee_lesBureauxPrennent() throws {
        let mt = monter()
        let x = try endroit(mt, traitEtagere)
        appuyer(mt, x)
        glisser(mt, x - tire)
        relacher(mt, x - tire)
        let avant = try barre(mt)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        let bord = try endroit(mt, .bord(.droite))
        appuyer(mt, bord - 1)
        glisser(mt, bord + 39)
        let pendant = try barre(mt)
        XCTAssertEqual(pendant.partiesRepos[1].largeur, deux, "pendant le tirage aussi")
        XCTAssertEqual(pendant.partiesRepos[0].largeur, avant.partiesRepos[0].largeur + 40)
        relacher(mt, bord + 39)

        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + tire + 40, "son maximum suit le bord")
        let apres = try barre(mt)
        XCTAssertEqual(apres.partiesRepos[1].largeur, deux)
        XCTAssertEqual(apres.partiesRepos[0].largeur, avant.partiesRepos[0].largeur + 40)
        XCTAssertEqual(apres.cadreRepos.minX, avant.cadreRepos.minX, "l'autre bout ne bouge pas")
        XCTAssertEqual(apres.cadreRepos.maxX, avant.cadreRepos.maxX + 40, "le bout droit où on l'a lâché")
    }

    /// Le bord gauche, l'étagère ajustée : la place retenue des bureaux ne compte pas ce que l'étagère leur cède, la
    /// barre reste où on l'a lâchée.
    func testBordGauche_laCessionNeCompteQuUneFois() throws {
        let mt = monter()
        let x = try endroit(mt, traitEtagere)
        appuyer(mt, x)
        glisser(mt, x - tire)
        relacher(mt, x - tire)
        let avant = try barre(mt)
        let bord = try endroit(mt, .bord(.gauche))
        appuyer(mt, bord + 1)
        glisser(mt, bord - 19)
        relacher(mt, bord - 19)
        XCTAssertEqual(mt.barres.reglages.zones.parties.bureaux, avant.partiesRepos[0].largeur + 20 - tire)
        let apres = try barre(mt)
        XCTAssertEqual(apres.partiesRepos[0].largeur, avant.partiesRepos[0].largeur + 20)
        XCTAssertEqual(apres.cadreRepos.maxX, avant.cadreRepos.maxX, "l'autre bout ne bouge pas")
        XCTAssertEqual(apres.cadreRepos.minX, avant.cadreRepos.minX - 20)
    }

    /// Le bord droit vers l'intérieur au-delà de ce que l'étagère cède : les bureaux rendent ce qu'ils ont reçu, puis
    /// l'étagère se serre ; le bout droit suit la souris jusqu'au bout.
    func testBordDroitVersLInterieur_auDelaDeCeQuIlsOntRecu() throws {
        let mt = monter()
        let x = try endroit(mt, traitEtagere)
        appuyer(mt, x)
        glisser(mt, x - tire)
        relacher(mt, x - tire)
        let avant = try barre(mt)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        let bord = try endroit(mt, .bord(.droite))
        appuyer(mt, bord - 1)
        glisser(mt, bord - 51)
        relacher(mt, bord - 51)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + tire - 50)
        let apres = try barre(mt)
        XCTAssertEqual(apres.partiesRepos[1].largeur, deux + tire - 50, "ses icônes se chevauchent")
        XCTAssertEqual(apres.partiesRepos[0].largeur, avant.partiesRepos[0].largeur - tire)
        XCTAssertEqual(apres.cadreRepos.maxX, avant.cadreRepos.maxX - 50)
        XCTAssertEqual(apres.cadreRepos.minX, avant.cadreRepos.minX)
    }

    /// Une barre alignée sur l'étagère : une app de plus la fait grandir vers la gauche, la barre ne bouge pas.
    func testPositionAligneeSurLEtagere_uneAppDePlus_laBarreNeBougePas() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.zones.position = PositionBarre(cible: .centreEcran, reference: .etagere, alignement: .gauche)
        reglages.zones.parties.etagere = 200
        mt.barres.reglages = reglages
        mt.barres.finirGlissement("A")
        let avant = try barre(mt)
        XCTAssertNotNil(mt.barres.etatZones.cessionsEtagere["A"])
        source.apps.append(AppOuverte(bundle: "com.apple.Safari", pid: 8))
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let apres = try barre(mt)
        XCTAssertGreaterThan(apres.partiesRepos[1].largeur, avant.partiesRepos[1].largeur, "elle grandit")
        XCTAssertEqual(apres.cadreRepos, avant.cadreRepos)
    }

    // MARK: Pendant un survol

    /// La souris entrée sur la pastille du bureau 1 : un survol commence, la barre reste telle quelle.
    private func survoler(_ mt: Montage) throws {
        var reglages = mt.barres.reglages
        reglages.survol = .clicSeulement
        mt.barres.reglages = reglages
        mt.barres.finirGlissement("A")
        let barre = try barre(mt)
        let pastille = try XCTUnwrap(barre.disposition?.pastilles.first)
        mt.ecrans.souris = CGPoint(x: barre.cadre.minX + pastille.x + pastille.largeur / 2, y: barre.panel.frame.midY)
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.barres.finirGlissement("A")
        XCTAssertNotNil(mt.barres.survol)
    }

    private func partiesAffichees(_ mt: Montage) throws -> [PartiePlacee] {
        try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties)
    }

    /// Pendant un survol, le trait suit la souris, vide compris ; lâché sur la barre, la barre étendue montre
    /// aussitôt l'étagère resserrée sur ses apps, et le survol continue.
    func testSurvol_traitTire_seResserreAussitotAuRelachement() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try survoler(mt)
        let parties = try partiesAffichees(mt)
        let x = try endroit(mt, traitEtagere)
        appuyer(mt, x)
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x - tire, y: 10), phase: .glisse))
        await attente.avancer(.milliseconds(20))
        let pendant = try partiesAffichees(mt)
        XCTAssertEqual(pendant[1].largeur, parties[1].largeur + tire, "le trait suit la souris")
        relacher(mt, x - tire)
        XCTAssertNotNil(mt.barres.survol, "le survol continue")
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + tire, "le plus loin, retenu")
        XCTAssertEqual(try partiesAffichees(mt).map(\.largeur), parties.map(\.largeur), "le trait revient")
    }

    /// Pendant un survol, le bord droit tiré vers l'extérieur : l'étagère reste ajustée, les bureaux prennent tout.
    func testSurvol_bordDroit_lesBureauxPrennent() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try survoler(mt)
        let parties = try partiesAffichees(mt)
        let bord = try endroit(mt, .bord(.droite))
        appuyer(mt, bord - 1)
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: bord + 19, y: 10), phase: .glisse))
        await attente.avancer(.milliseconds(20))
        let pendant = try partiesAffichees(mt)
        XCTAssertEqual(pendant[1].largeur, parties[1].largeur, "l'étagère reste ajustée")
        XCTAssertEqual(pendant[0].largeur, parties[0].largeur + 20)
        relacher(mt, bord + 19)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 20, "son maximum suit le bord")
    }
}
