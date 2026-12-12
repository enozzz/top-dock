import CoreGraphics
import XCTest
@testable import TopDock

/// Le bord droit de la barre, l'étagère ajustée à ses apps : pendant le tirage, la barre montre déjà ce que donnera le
/// relâchement. L'étagère glisse avec le bord, le trait la suit et les bureaux prennent la différence, au-delà de leur
/// largeur maximale s'il le faut ; ils rendent ce qu'ils ont reçu avant que l'étagère se serre.
@MainActor
final class EtagereAjusteeBordDroitTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    /// `bureaux` : bureaux de l'écran, chacun avec des fenêtres ; `posee` : la place posée de leurs pastilles.
    func monter(
        attente: AttenteFactice? = nil,
        etagere: CGFloat? = nil,
        bureaux: [UInt64] = [1],
        posee: CGFloat? = nil
    ) -> Montage {
        let mt = Montage(
            bureaux: [Fabrique.bureaux("A", bureaux, actif: 1)],
            interception: InterceptionFactice(),
            attente: attente,
            apps: donnees,
            appsOuvertes: source
        )
        mt.ecrans.ecrans = [mt.ecranA]
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = bureaux.count > 1
            ? PlaceBarre(largeurEcran: 1920, finMenus: 150, debutIcones: 150)
            : PlaceBarre(largeurEcran: 1920, finMenus: 500, debutIcones: 400)
        for bureau in bureaux {
            let premiere = 10 * Int(bureau)
            mt.index.fenetresParBureau[bureau] = (premiere ..< premiere + 3)
                .map { Fenetre(id: CGWindowID($0), pid: 4, bundle: "app.a") }
        }
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4),
            AppOuverte(bundle: "com.apple.mail", pid: 6),
            AppOuverte(bundle: "com.apple.Notes", pid: 7),
        ]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.zones.parties.etagere = etagere
        reglages.zones.parties.bureaux = posee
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

    func barre(_ mt: Montage) throws -> BarresController.Barre {
        try XCTUnwrap(mt.barres.barres["A"])
    }

    /// Ce que la barre montre : ses parties et son cadre.
    struct Vue: Equatable {
        let largeurs: [CGFloat]
        let debut: CGFloat
        let fin: CGFloat
    }

    func vue(_ mt: Montage) throws -> Vue {
        let barre = try barre(mt)
        let parties = barre.panel.vue.resize.parties
        return Vue(largeurs: parties.map(\.largeur), debut: barre.cadre.minX, fin: barre.cadre.maxX)
    }

    func endroit(_ mt: Montage, _ poignee: PoigneeBarre) throws -> CGFloat {
        let barre = try barre(mt)
        let vue = barre.panel.vue
        let endroit = try XCTUnwrap(vue.resize.endroits.first { $0.poignee == poignee })
        return mt.barres.origineHaut(barre).x + vue.rangee.frame.minX + endroit.x
    }

    let traitEtagere = PoigneeBarre.trait(TraitParties(gauche: .bureaux, droite: .etagere))

    func clic(_ mt: Montage, _ x: CGFloat, _ phase: PhaseClic) {
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: 10), phase: phase))
    }

    /// Le bord droit tiré de `delta` : la barre pendant le tirage, puis une fois lâchée.
    func tirerBordDroit(
        _ mt: Montage,
        _ delta: CGFloat,
        attente: AttenteFactice? = nil
    ) async throws -> (pendant: Vue, apres: Vue) {
        try await tirer(mt, .droite, delta, attente: attente)
    }

    /// Le bord `cote` tiré de `delta` (appuyé juste dedans) : la barre pendant le tirage, puis une fois lâchée.
    func tirer(
        _ mt: Montage,
        _ cote: CoteBarre,
        _ delta: CGFloat,
        attente: AttenteFactice? = nil
    ) async throws -> (pendant: Vue, apres: Vue) {
        let bord = try endroit(mt, .bord(cote)) + (cote == .droite ? -1 : 1)
        clic(mt, bord, .appui)
        clic(mt, bord + delta, .glisse)
        if let attente {
            await attente.avancer(.milliseconds(20))
        } else {
            mt.barres.rafraichir(force: true)
        }
        let pendant = try vue(mt)
        clic(mt, bord + delta, .relache)
        mt.barres.finirGlissement("A")
        return try (pendant, vue(mt))
    }

    /// Le trait de l'étagère tiré de 40 pt vers la gauche et lâché : les bureaux reçoivent 40 pt.
    private func ceder40(_ mt: Montage) throws {
        let x = try endroit(mt, traitEtagere)
        clic(mt, x, .appui)
        clic(mt, x - 40, .glisse)
        mt.barres.rafraichir(force: true)
        clic(mt, x - 40, .relache)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(mt.barres.etatZones.cessionsEtagere["A"]?.largeur, 40)
    }

    /// Vers l'extérieur puis vers l'intérieur, au-delà de ce que les bureaux ont reçu : la barre lâchée reste telle
    /// que le tirage la montrait. L'étagère glisse avec le bord tant que les bureaux prennent ou rendent la
    /// différence, puis se serre.
    func testApercuDuTirage_egalAuRelachement_deuxSens() async throws {
        let mt = monter()
        try ceder40(mt)
        let avant = try vue(mt)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        XCTAssertEqual(avant.largeurs[1], deux)

        let dehors = try await tirerBordDroit(mt, 20)
        XCTAssertEqual(dehors.pendant.largeurs, [avant.largeurs[0] + 20, deux], "l'étagère glisse, les bureaux suivent")
        XCTAssertEqual(dehors.pendant.fin, avant.fin + 20)
        XCTAssertEqual(dehors.apres, dehors.pendant, "lâchée, rien ne bouge")
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 60, "le plus loin à gauche, au même endroit")

        let dedans = try await tirerBordDroit(mt, -70)
        XCTAssertEqual(dedans.pendant.largeurs, [avant.largeurs[0] - 40, deux - 10], "rendu, puis serrée")
        XCTAssertEqual(dedans.pendant.fin, avant.fin - 50)
        XCTAssertEqual(dedans.apres, dedans.pendant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux - 10)
    }

    /// Deux tirages du bord droit dans le même survol : le second part de ce que les bureaux viennent de recevoir. Il
    /// ne serre pas l'étagère tant qu'ils ne l'ont pas rendu.
    func testSurvol_deuxTirages_leSecondPartDuPremier() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try ceder40(mt)
        try survoler(mt)
        let avant = try vue(mt)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)

        let premier = try await tirerBordDroit(mt, 20, attente: attente)
        XCTAssertEqual(premier.pendant.largeurs, [avant.largeurs[0] + 20, deux])
        XCTAssertEqual(premier.apres, premier.pendant)
        XCTAssertEqual(mt.barres.etatZones.cessionsEtagere["A"]?.largeur, 60, "ce qu'ils ont reçu, relevé")

        let second = try await tirerBordDroit(mt, -50, attente: attente)
        XCTAssertNotNil(mt.barres.survol, "le survol continue")
        XCTAssertEqual(second.pendant.largeurs, [avant.largeurs[0] - 30, deux], "l'étagère reste ajustée")
        XCTAssertEqual(second.apres, second.pendant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 10)
    }

    /// Dans le même survol, le bord droit tiré vers l'intérieur au-delà de ce que les bureaux ont reçu (l'étagère se
    /// serre), puis vers l'extérieur : l'étagère regagne d'abord sa place, et la barre au repos, à la fin du survol,
    /// est celle que le tirage montrait.
    func testSurvol_serreePuisRendue_laBarreAuReposEstCelleMontree() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try ceder40(mt)
        try survoler(mt)
        let avant = try vue(mt)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)

        let serree = try await tirerBordDroit(mt, -50, attente: attente)
        XCTAssertEqual(serree.pendant.largeurs, [avant.largeurs[0] - 40, deux - 10])
        XCTAssertEqual(serree.apres, serree.pendant)
        let rendue = try await tirerBordDroit(mt, 20, attente: attente)
        XCTAssertEqual(rendue.pendant.largeurs, [avant.largeurs[0] - 30, deux], "l'étagère d'abord, puis les bureaux")
        XCTAssertEqual(rendue.apres, rendue.pendant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 10)

        await finirSurvol(mt, attente: attente)
        XCTAssertEqual(try vue(mt), rendue.apres, "au repos, la barre que montrait le tirage")
    }

    /// Le trait de l'étagère tiré pendant un survol : la bulle dit, comme au repos, que c'est sa place maximale.
    func testSurvol_traitTire_bulleDeLaPlaceMaximale() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try survoler(mt)
        let x = try endroit(mt, traitEtagere)
        clic(mt, x, .appui)
        clic(mt, x - 40, .glisse)
        await attente.avancer(.milliseconds(20))
        clic(mt, x - 40, .relache)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, "Place maximale de l'étagère retenue")
    }

    /// La souris entrée sur la pastille du bureau : un survol commence, la barre reste telle quelle.
    func survoler(_ mt: Montage) throws {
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

    /// La souris partie : le survol finit, la barre revient au repos.
    func finirSurvol(_ mt: Montage, attente: AttenteFactice) async {
        mt.ecrans.souris = CGPoint(x: 10, y: 800)
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        await attente.avancer(.milliseconds(500))
        XCTAssertNil(mt.barres.survol)
    }

    /// Dans le même survol, le bord droit puis le bord gauche : le second part de ce que le premier a changé (bureaux
    /// et bout droit), et la barre au repos est celle que montrait le tirage.
    func testSurvol_bordDroitPuisBordGauche_laBarreAuReposEstCelleMontree() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try ceder40(mt)
        let posee = try XCTUnwrap(mt.barres.reglages.zones.parties.bureaux)
        try survoler(mt)
        let avant = try vue(mt)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)

        let droit = try await tirerBordDroit(mt, 20, attente: attente)
        let gauche = try await tirer(mt, .gauche, -10, attente: attente)
        XCTAssertEqual(gauche.pendant.largeurs, [avant.largeurs[0] + 30, deux])
        XCTAssertEqual(gauche.pendant.debut, avant.debut - 10)
        XCTAssertEqual(gauche.pendant.fin, droit.apres.fin)
        XCTAssertEqual(gauche.apres, gauche.pendant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.bureaux, posee + 10, "sans ce que l'étagère leur cède")

        await finirSurvol(mt, attente: attente)
        XCTAssertEqual(try vue(mt), gauche.apres, "au repos, la barre que montrait le tirage")
    }

    /// Double-clic sur le bord droit pendant un survol : l'étagère redevient automatique, les bureaux rendent aussitôt
    /// ce qu'elle leur cédait, comme au repos.
    func testSurvol_doubleClicSurLeBordDroit_lesBureauxRendentAussitot() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try ceder40(mt)
        try survoler(mt)
        let avant = try vue(mt)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        let bord = try endroit(mt, .bord(.droite)) - 1
        for _ in 0 ..< 2 {
            clic(mt, bord, .appui)
            clic(mt, bord, .relache)
        }
        XCTAssertNil(mt.barres.reglages.zones.parties.etagere, "automatique")
        let montree = try vue(mt)
        XCTAssertEqual(montree.largeurs, [avant.largeurs[0] - 40, deux])
        XCTAssertNil(mt.barres.etatZones.cessionsEtagere["A"])

        await finirSurvol(mt, attente: attente)
        XCTAssertEqual(try vue(mt).largeurs, montree.largeurs)
    }
}
