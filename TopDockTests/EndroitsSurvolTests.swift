import CoreGraphics
import XCTest
@testable import TopDock

/// Endroits de resize pendant un survol qui étend la barre : ceux du repos restent
/// là où ils sont dans la barre et gardent leur rôle, même quand ils ne sont plus ses bords ; ce que le survol fait
/// apparaître en ajoute. Tirés, ils étirent la barre étendue, et le survol continue.
@MainActor
final class EndroitsSurvolTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let attente: AttenteFactice
    }

    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    /// A (2560 pt) avec B à sa gauche, bureaux unifiés : les pastilles de B arrivent à gauche au survol. `aDroite` :
    /// B à droite, avec l'étagère : ses pastilles arrivent juste avant elle.
    private func monter(aDroite: Bool = false) -> Banc {
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: aDroite ? 2560 : -1920)],
            interception: InterceptionFactice(),
            attente: attente,
            apps: donnees,
            appsOuvertes: source
        )
        if aDroite {
            source.apps = [AppOuverte(bundle: "com.apple.mail", pid: 6), AppOuverte(bundle: "com.apple.Notes", pid: 7)]
        }
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 900)
        // Sans animation : rien ne se tire pendant que les pastilles glissent, la barre est aussitôt étendue.
        mt.apparence.animationsReduites = true
        mt.index.fenetresParBureau = [1: [Fenetre(id: 10, pid: 4, bundle: "app.a")]]
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        reglages.boutonAjout = false
        if aDroite {
            reglages.appsSansFenetre = .ouvertes
        }
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, attente: attente)
    }

    /// La souris au milieu de la pastille du bureau `bureau`, puis l'entrée sur elle.
    private func entrer(_ mt: Montage, bureau: UInt64) throws {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        let pastille = disposition.pastilles[rang]
        mt.ecrans.souris = CGPoint(x: barre.cadre.minX + pastille.x + pastille.largeur / 2, y: barre.panel.frame.midY)
        mt.barres.entrer(identifiant: "A", index: rang)
        mt.barres.finirGlissement("A")
    }

    /// Abscisse globale d'un endroit de resize de la barre A : la ligne d'un trait, juste dedans pour un bord.
    private func abscisse(_ mt: Montage, _ endroit: EndroitResize) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        switch endroit.poignee {
        case .bord(.gauche): return barre.cadre.minX + 1
        case .bord(.droite): return barre.cadre.maxX - 1
        case .trait: return mt.barres.origineHaut(barre).x + barre.panel.vue.rangee.frame.minX + endroit.x
        }
    }

    private func endroits(_ mt: Montage) throws -> [EndroitResize] {
        try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.endroits)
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

    private func appuyer(_ mt: Montage, _ x: CGFloat, _ phase: PhaseClic = .appui) {
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: CGPoint(x: x, y: 10), phase: phase))
    }

    func testSurvol_lAncienBordResteASaPlace_etUnNouveauApparait() throws {
        let banc = monter()
        let mt = banc.mt
        XCTAssertEqual(try endroits(mt).map(\.poignee), [.bord(.gauche), .bord(.droite)])
        let repos = try XCTUnwrap(mt.barres.barres["A"]?.cadre)
        try entrer(mt, bureau: 1)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [7, 8, 1, 2, 3], "B arrivé à gauche")
        let auSurvol = try endroits(mt)
        XCTAssertEqual(auSurvol.map(\.poignee), [
            .bord(.gauche), .trait(TraitParties(gauche: .ecrans, droite: .bureaux)), .bord(.droite),
        ])
        XCTAssertEqual(auSurvol.map(\.effet), [
            .bord(partie: 0, cote: .gauche, repos: false),
            .bord(partie: 1, cote: .gauche, repos: true),
            .bord(partie: 1, cote: .droite, repos: true),
        ], "l'ancien bord gauche fait toujours grandir les bureaux de A")
        // Il est resté au bord des bureaux de A, qui n'ont pas bougé.
        let x = try abscisse(mt, auSurvol[1])
        XCTAssertEqual(x, repos.minX + ParametresMiseEnPage.bordInterieur, accuracy: 1)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        XCTAssertEqual(barre.panel.vue.endroit(a: NSPoint(x: x - origine.x, y: 10)), auSurvol[1], "il se saisit")
        XCTAssertEqual(mt.barres.barres["A"]?.cadre.maxX, repos.maxX, "le bord droit aussi")

        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try endroits(mt).count, 2, "au repos, les deux bords seulement")
    }

    func testSurvol_tirerLAncienBord_lesBureauxGrandissent_leSurvolContinue() async throws {
        let banc = monter()
        let mt = banc.mt
        let repos = try XCTUnwrap(mt.barres.barres["A"])
        let largeur = try XCTUnwrap(repos.partiesRepos.first?.largeur)
        try entrer(mt, bureau: 1)
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.cadre)
        let x = try abscisse(mt, endroits(mt)[1])
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        appuyer(mt, x)
        appuyer(mt, x - 30, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        let pendant = try XCTUnwrap(mt.barres.barres["A"]?.cadre)
        XCTAssertEqual(pendant.maxX, avant.maxX, "l'autre bout ne bouge pas")
        XCTAssertEqual(pendant.minX, avant.minX - 30, "ce qui est à gauche suit")
        XCTAssertNotNil(mt.barres.survol, "le survol continue")
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [7, 8, 1, 2, 3])
        appuyer(mt, x - 30, .relache)

        XCTAssertNotNil(mt.barres.survol)
        XCTAssertEqual(mt.barres.barres["A"]?.cadre, pendant, "étirée jusqu'à la fin du survol")
        XCTAssertEqual(recues?.surchargesEcrans["A"]?.parties?.bureaux, largeur + 30, "depuis la place au repos")
        XCTAssertNil(recues?.surchargesEcrans["A"]?.parties?.ecrans)
        let position = try XCTUnwrap(recues?.surchargesEcrans["A"]?.position)
        XCTAssertEqual(position.cible, .manuelle)
        XCTAssertEqual(position.alignement, .droite)
        XCTAssertEqual(position.valeur, mt.ecrans.ecrans[0].cadre.maxX - repos.cadre.maxX)

        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        let apres = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(apres.partiesRepos.first?.largeur, largeur + 30)
        XCTAssertEqual(apres.cadre.maxX, repos.cadre.maxX, "au repos, le bout droit est resté")
        XCTAssertEqual(apres.cadre.minX, repos.cadre.minX - 30)
    }

    /// Deux tirages de l'ancien bord dans le même survol : le second part de ce que le premier a retenu, et la barre
    /// au repos est celle que montrait la barre étendue.
    func testSurvol_tirerDeuxFoisLAncienBord_leSecondPartDuPremier() async throws {
        let banc = monter()
        let mt = banc.mt
        let repos = try XCTUnwrap(mt.barres.barres["A"])
        let largeur = try XCTUnwrap(repos.partiesRepos.first?.largeur)
        try entrer(mt, bureau: 1)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        for _ in 0 ..< 2 {
            let x = try abscisse(mt, endroits(mt)[1])
            appuyer(mt, x)
            appuyer(mt, x - 30, .glisse)
            await banc.attente.avancer(.milliseconds(20))
            appuyer(mt, x - 30, .relache)
        }
        XCTAssertNotNil(mt.barres.survol)
        XCTAssertEqual(recues?.surchargesEcrans["A"]?.parties?.bureaux, largeur + 60, "les deux tirages comptent")

        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        let apres = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(apres.cadre.maxX, repos.cadre.maxX)
        XCTAssertEqual(apres.cadre.minX, repos.cadre.minX - 60)
    }

    func testSurvol_tirerLeNouveauBord_lesBureauxDeBGardentLeurPlaceAuSurvolSuivant() async throws {
        let banc = monter()
        let mt = banc.mt
        let repos = try XCTUnwrap(mt.barres.barres["A"]?.cadre)
        try entrer(mt, bureau: 1)
        let ecrans = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties.first)
        XCTAssertEqual(ecrans.partie, .ecrans)
        let x = try abscisse(mt, endroits(mt)[0])
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        appuyer(mt, x)
        appuyer(mt, x - 20, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        appuyer(mt, x - 20, .relache)
        XCTAssertEqual(recues?.surchargesEcrans["A"]?.parties?.ecrans, ecrans.largeur + 20)
        XCTAssertNil(recues?.surchargesEcrans["A"]?.position, "pas un bord du repos : la position ne change pas")

        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        XCTAssertEqual(mt.barres.barres["A"]?.cadre, repos, "au repos, rien n'a changé")
        try entrer(mt, bureau: 1)
        let revenus = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties.first)
        XCTAssertEqual(revenus.partie, .ecrans)
        XCTAssertEqual(revenus.largeur, ecrans.largeur + 20, accuracy: 0.5, "leur place, au survol suivant")
    }

    /// Le nouveau bord se tire aussi vers l'intérieur, jusqu'à la place que les pastilles
    /// de B ont quand le survol les révèle (leur contenu), et ce qui est au-delà ne bouge pas.
    func testSurvol_nouveauBordVersLInterieur_jusquAuContenuDeB() async throws {
        let banc = monter()
        let mt = banc.mt
        try entrer(mt, bureau: 1)
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties.first?.largeur)
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        var x = try abscisse(mt, endroits(mt)[0])
        appuyer(mt, x)
        appuyer(mt, x - 40, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        appuyer(mt, x - 40, .relache)
        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        try entrer(mt, bureau: 1)
        let larges = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties.first?.largeur)
        XCTAssertEqual(larges, contenu + 40, accuracy: 0.5)
        let droite = try XCTUnwrap(mt.barres.barres["A"]?.cadre.maxX)
        x = try abscisse(mt, endroits(mt)[0])
        appuyer(mt, x)
        appuyer(mt, x + 400, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        let serrees = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties.first?.largeur)
        XCTAssertEqual(serrees, contenu, accuracy: 0.5, "jusqu'à leur contenu, pas plus")
        XCTAssertEqual(mt.barres.barres["A"]?.cadre.maxX, droite, "l'autre bout reste")
        appuyer(mt, x + 400, .relache)
        XCTAssertEqual(try XCTUnwrap(recues?.surchargesEcrans["A"]?.parties?.ecrans), contenu, accuracy: 0.5)
    }

    func testSurvol_relacheHorsDeLaBarre_leSurvolFinit() async throws {
        let banc = monter()
        let mt = banc.mt
        try entrer(mt, bureau: 1)
        let x = try abscisse(mt, endroits(mt)[0])
        retenir(mt) { _ in }
        appuyer(mt, x)
        appuyer(mt, x - 20, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        // Pendant le tirage, la souris peut quitter la barre : le survol tient.
        mt.sourisAilleurs()
        mt.barres.rafraichir()
        XCTAssertNotNil(mt.barres.survol)
        appuyer(mt, x - 20, .relache)
        XCTAssertNil(mt.barres.survol, "relâchée dehors : comme une sortie")
    }

    /// B posé à droite, ses pastilles entrent entre les bureaux et l'étagère. Le trait du
    /// repos, resté au bout des bureaux, partage toujours entre eux et l'étagère ; les pastilles de B suivent.
    func testSurvol_autreEcranADroite_leTraitDuReposPartageToujoursAvecLEtagere() async throws {
        let banc = monter(aDroite: true)
        let mt = banc.mt
        let repos = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(repos.partiesRepos.map(\.partie), [.bureaux, .etagere])
        let bureaux = try XCTUnwrap(repos.partiesRepos.first?.largeur)
        let etagere = try XCTUnwrap(repos.partiesRepos.last?.largeur)
        try entrer(mt, bureau: 1)
        let parties = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties)
        XCTAssertEqual(parties.map(\.partie), [.bureaux, .ecrans, .etagere], "B arrivé avant l'étagère")
        let auSurvol = try endroits(mt)
        XCTAssertEqual(auSurvol.map(\.effet), [
            .bord(partie: 0, cote: .gauche, repos: true),
            .partage(gauche: 0, droite: 2),
            .partage(gauche: 1, droite: 2),
            .bord(partie: 2, cote: .droite, repos: true),
        ])
        let x = try abscisse(mt, auSurvol[1])
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        appuyer(mt, x)
        // L'étagère (deux apps) ne descend pas sous son « +n » seul : 10 pt restent dans sa course.
        appuyer(mt, x + 10, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        let etirees = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties)
        XCTAssertEqual(etirees[0].largeur, parties[0].largeur + 10)
        XCTAssertEqual(etirees[1].largeur, parties[1].largeur, "les pastilles de B suivent sans changer")
        XCTAssertEqual(etirees[1].debut, parties[1].debut + 10)
        XCTAssertEqual(etirees[2].largeur, parties[2].largeur - 10)
        appuyer(mt, x + 10, .relache)
        let posees = try XCTUnwrap(recues?.surchargesEcrans["A"]?.parties)
        XCTAssertEqual(posees.bureaux, bureaux + 10)
        XCTAssertEqual(posees.etagere, etagere - 10)
        XCTAssertNil(posees.ecrans, "rien de retenu pour les pastilles de B")
        XCTAssertNil(recues?.surchargesEcrans["A"]?.position, "un trait : la position ne change pas")
    }

    /// Un double-clic pendant un survol se voit aussitôt, comme un tirage.
    func testSurvol_doubleClic_laPlaceAutomatiqueSeVoitAussitot() async throws {
        let banc = monter()
        let mt = banc.mt
        try entrer(mt, bureau: 1)
        let ecrans = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties.first)
        let x = try abscisse(mt, endroits(mt)[0])
        retenir(mt) { _ in }
        appuyer(mt, x)
        appuyer(mt, x - 20, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        appuyer(mt, x - 20, .relache)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.resize.parties.first?.largeur, ecrans.largeur + 20)
        let bord = try abscisse(mt, endroits(mt)[0])
        appuyer(mt, bord)
        appuyer(mt, bord, .relache)
        appuyer(mt, bord)
        appuyer(mt, bord, .relache)
        mt.barres.finirGlissement("A")
        XCTAssertNil(mt.barres.reglages.surchargesEcrans["A"]?.parties?.ecrans)
        XCTAssertNotNil(mt.barres.survol, "le survol continue")
        let revenus = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties.first)
        XCTAssertEqual(revenus.partie, .ecrans)
        XCTAssertEqual(revenus.largeur, ecrans.largeur, "leur contenu, aussitôt")
    }

    func testSurvol_tirageAbandonne_laBarreRevientEtendue() async throws {
        let banc = monter()
        let mt = banc.mt
        try entrer(mt, bureau: 1)
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.cadre)
        let x = try abscisse(mt, endroits(mt)[1])
        var recues: Reglages?
        retenir(mt) { recues = $0 }
        appuyer(mt, x)
        appuyer(mt, x - 30, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        mt.barres.abandonnerTirage()
        mt.barres.finirGlissement("A")
        XCTAssertNil(recues)
        XCTAssertEqual(mt.barres.barres["A"]?.cadre, avant)
        XCTAssertNotNil(mt.barres.survol)
    }
}

/// Les bureaux de l'écran au-delà de leur largeur maximale par ce que l'étagère leur cède.
extension EndroitsSurvolTests {
    /// B posé à droite, les bureaux de A au-delà de leur largeur maximale par ce que l'étagère leur cède : pendant un
    /// survol, le trait entre les pastilles de B et l'étagère ne la serre pas (les bureaux de A, qui prendraient ce
    /// qu'elle perd, n'en peuvent pas plus, comme au repos), rien n'est retenu, et la barre au repos reste celle
    /// d'avant.
    func testSurvol_autreEcranADroite_bureauxAuDelaDuMaximum_leTraitNeSerrePasLEtagere() async throws {
        let banc = monter(aDroite: true)
        let mt = banc.mt
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 300, debutIcones: 300)
        let parametres = mt.barres.parametresMiseEnPage(de: "A")
        let maximum = 3 * parametres.largeurMaxPastille + 2 * parametres.ecartPastilles
        let places = PlacesParties(bureaux: maximum, etagere: parametres.largeurEtagere(2) + 50)
        var reglages = mt.barres.reglages
        reglages.zones.parties = places
        mt.barres.reglages = reglages
        retenir(mt) { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let repos = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(repos.partiesRepos.first?.largeur, maximum + 50, "au-delà de leur maximum")
        let (cadre, avant) = (repos.cadre, repos.partiesRepos)
        try entrer(mt, bureau: 1)
        let parties = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.resize.parties)
        XCTAssertEqual(parties.map(\.partie), [.bureaux, .ecrans, .etagere])
        let trait = try XCTUnwrap(endroits(mt).first { $0.effet == .partage(gauche: 1, droite: 2) })
        let x = try abscisse(mt, trait)
        appuyer(mt, x)
        appuyer(mt, x + 30, .glisse)
        await banc.attente.avancer(.milliseconds(20))
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.resize.parties, parties, "aucune course vers la droite")
        appuyer(mt, x + 30, .relache)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(mt.barres.reglages(de: "A").zones.parties, places, "rien de changé")

        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        XCTAssertEqual(mt.barres.barres["A"]?.cadre, cadre, "la barre au repos d'avant")
        XCTAssertEqual(mt.barres.barres["A"]?.partiesRepos, avant)
    }
}
