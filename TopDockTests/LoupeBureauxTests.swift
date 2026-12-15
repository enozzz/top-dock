import XCTest
@testable import TopDock

/// Loupe des bureaux côte à côte : réglages, case grossie dans une encoche sous la frise, et ce qui compte comme
/// le panneau autour d'elle.
@MainActor
final class LoupeBureauxTests: XCTestCase {
    // MARK: Réglages

    func testDefauts_coupee() {
        let profil = ReglagesApercus.standard
        XCTAssertFalse(profil.loupeBureaux)
        XCTAssertNil(profil.visee.loupeBureaux)
    }

    func testReglage_gardeEtBorne() throws {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.loupeBureaux = true
        reglages.apercusCourant.grossissementBureaux = 1.7
        let lu = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertTrue(lu.apercusCourant.loupeBureaux)
        XCTAssertEqual(lu.apercusCourant.grossissementBureaux, 1.7, accuracy: 0.001)
        reglages.apercusCourant.grossissementBureaux = 5
        XCTAssertEqual(
            reglages.bornes().apercusCourant.grossissementBureaux,
            ReglagesApercus.bornesGrossissementBureaux.upperBound
        )
    }

    func testReglage_seulementBureauxCoteACote() {
        var profil = ReglagesApercus.standard
        profil.loupeBureaux = true
        profil.mode = .bureau
        profil.ou = .bureau
        XCTAssertNil(profil.visee.loupeBureaux, "un bureau seul n'a pas de voisins à écarter")
        profil.ou = .bureauxDeLEcran
        XCTAssertEqual(profil.visee.loupeBureaux, profil.grossissementBureaux)
    }

    // MARK: Aperçus

    /// Bureaux de l'écran A côte à côte, fenêtres à leur place ; la souris sur l'icône de la fenêtre 10 (bureau 2).
    private func monter(_ facteur: CGFloat? = 1.5) throws -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        // « Réduire les animations » : le grossissement passe d'une case à l'autre sans horloge d'images.
        let apparence = try XCTUnwrap(mt.barres.dependances.apparence as? ApparenceFactice)
        apparence.animationsReduites = true
        mt.barres.ressorts.animationsReduites = true
        mt.regler {
            $0.survol = .clicSeulement
            $0.bureauxMontres = .tous
            $0.iconesDe = .tousLesBureaux
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].mode = .bureau
                $0[keyPath: chemin].ou = .bureauxDeLEcran
                $0[keyPath: chemin].tailleReelle = false
                $0[keyPath: chemin].ecarter = false
                $0[keyPath: chemin].loupeBureaux = facteur != nil
                $0[keyPath: chemin].grossissementBureaux = facteur ?? 1.3
            }
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        return mt
    }

    private func vue(_ mt: MontageApercus) throws -> ApercusVue {
        try XCTUnwrap(mt.apercus?.panel.vue)
    }

    private func cases(_ vue: ApercusVue) -> [UInt64: CGRect] {
        Dictionary(
            (vue.disposition?.groupesInclus ?? []).compactMap { inclus in inclus.bureau.map { ($0, inclus.cadre) } }
        ) { premier, _ in premier }
    }

    func testLoupeCoupee_niEncocheNiCaseGrossie() throws {
        let vue = try vue(monter(nil))
        XCTAssertNil(vue.hauteurFrise)
        XCTAssertTrue(vue.encoches.isEmpty)
        let cases = cases(vue)
        XCTAssertEqual(cases[2]?.size, cases[3]?.size)
    }

    func testPastilleSurvolee_saCaseGrossitDansUneEncoche() throws {
        let mt = try monter()
        let vue = try vue(mt)
        let cases = cases(vue)
        let grossie = try XCTUnwrap(cases[2])
        let autre = try XCTUnwrap(cases[3])
        XCTAssertEqual(grossie.width, autre.width * 1.5, accuracy: 0.01)
        XCTAssertEqual(grossie.height, autre.height * 1.5, accuracy: 0.01)
        XCTAssertEqual(grossie.minY, autre.minY, accuracy: 0.01, "elle grossit vers le bas")
        XCTAssertEqual(Array(vue.encoches.keys), [2])
        let frise = try XCTUnwrap(vue.hauteurFrise)
        XCTAssertEqual(vue.bounds.height - frise, (autre.height * 0.5).rounded(.up), accuracy: 0.01)
        let encoche = try XCTUnwrap(vue.encoches[2])
        XCTAssertEqual(encoche.maxY, vue.bounds.maxY, accuracy: 0.01, "l'encoche descend jusqu'au bas")
        XCTAssertTrue(
            encoche.insetBy(dx: -0.01, dy: -0.01).contains(grossie),
            "la case \(grossie) est dans son encoche \(encoche)"
        )
        // La fenêtre de la case grossit avec elle.
        let images = vue.disposition?.images ?? []
        let rang10 = try XCTUnwrap(vue.fenetresMontrees.firstIndex(of: 10))
        let rang30 = try XCTUnwrap(vue.fenetresMontrees.firstIndex(of: 30))
        XCTAssertTrue(grossie.insetBy(dx: -0.01, dy: -0.01).contains(images[rang10]), "fenêtre dans sa case")
        XCTAssertEqual(images[rang30].width, 200, accuracy: 0.01, "les fenêtres des autres cases gardent leur taille")
        // Le nom sous la case la suit sans grossir, dans l'encoche.
        let nom = try XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 2 }?.place)
        let nomAutre = try XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 3 }?.place)
        XCTAssertEqual(nom.height, nomAutre.height, accuracy: 0.01)
        XCTAssertEqual(nom.minY - grossie.maxY, nomAutre.minY - autre.maxY, accuracy: 0.01)
        XCTAssertLessThanOrEqual(nom.maxY, encoche.maxY)
    }

    func testAutrePastille_laCaseGrossieLaSuit() throws {
        let mt = try monter()
        let vue = try vue(mt)
        let largeur = try XCTUnwrap(cases(vue)[3]?.width)
        try mt.survolerLogo(30, pastille: 2)
        XCTAssertEqual(Array(vue.encoches.keys), [3])
        XCTAssertEqual(cases(vue)[3]?.width ?? 0, largeur * 1.5, accuracy: 0.01)
        XCTAssertEqual(cases(vue)[2]?.width ?? 0, largeur, accuracy: 0.01, "l'ancienne a repris sa taille")
    }

    func testSourisSurLesApercus_laCaseSousElleGrossit() throws {
        let mt = try monter()
        let vue = try vue(mt)
        mt.quitterLogo()
        let case3 = try XCTUnwrap(cases(vue)[3])
        vue.entrer(point: NSPoint(x: case3.midX, y: case3.midY))
        XCTAssertEqual(Array(vue.encoches.keys), [3])
        // Entre deux cases, la dernière reste grossie.
        let marge = try XCTUnwrap(cases(vue)[3])
        vue.suivre(point: NSPoint(x: marge.minX - 2, y: marge.midY))
        XCTAssertEqual(Array(vue.encoches.keys), [3])
    }

    func testSousLaFrise_seulesLesEncochesSontAuPanneau() throws {
        let mt = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try vue(mt)
        let formes = vue.formeEcran
        XCTAssertEqual(formes.count, 2, "la frise et une encoche")
        let frise = formes[0]
        let encoche = formes[1]
        let corps = apercus.panel.corps
        XCTAssertEqual(encoche.minY, corps.minY, accuracy: 0.01)
        XCTAssertGreaterThan(frise.minY, corps.minY)
        XCTAssertTrue(apercus.contient(CGPoint(x: encoche.midX, y: corps.minY + 1)))
        let dehors = [frise.minX + 2, frise.maxX - 2].first { $0 < encoche.minX || $0 > encoche.maxX }
        let x = try XCTUnwrap(dehors, "une place de la frise hors de l'encoche")
        XCTAssertFalse(apercus.contient(CGPoint(x: x, y: corps.minY + 1)), "la fenêtre y laisse passer la souris")
        XCTAssertTrue(apercus.contient(CGPoint(x: x, y: frise.minY + 1)))
        XCTAssertEqual(apercus.formeClic.count, 2)
        XCTAssertEqual(apercus.basSous(encoche.midX), corps.minY, accuracy: 0.01)
        XCTAssertEqual(apercus.basSous(x), frise.minY, accuracy: 0.01)
    }

    func testFermeture_plusRienDeGrossi() throws {
        let mt = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.fermer()
        XCTAssertEqual(apercus.casesGrossies, .aucune)
        XCTAssertNil(apercus.caseVisee)
    }

    // MARK: Case coupée par le bord de l'écran

    /// Bureaux de l'écran côte à côte, grossis de 1,5 ; la pastille du bureau 2 au bord gauche du cadre visible :
    /// sa case, grossie dès l'ouverture, est coupée par le bord.
    private func monterAuBord() throws -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a")],
            2: [Fenetre(id: 20, pid: 4, bundle: "app.a")],
            3: [Fenetre(id: 30, pid: 4, bundle: "app.a")],
        ]
        mt.regler {
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].mode = .bureau
                $0[keyPath: chemin].ou = .bureauxDeLEcran
                $0[keyPath: chemin].loupeBureaux = true
                $0[keyPath: chemin].grossissementBureaux = 1.5
            }
        }
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let ouverts = try XCTUnwrap(mt.apercus?.ouverts)
        let pastille = try XCTUnwrap(mt.apercus?.pastilleBarre?(ouverts))
        mt.apercus?.fermer()
        mt.barres.ressorts.animationsReduites = true
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus())
        dependances.cadreVisible = { _ in CGRect(x: pastille.minX - 20, y: 0, width: 900, height: 1080) }
        mt.barres.brancherApercus(dependances)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        return mt
    }

    func testCaseGrossieCoupee_laSourisSurElle_elleEntreEntiereGrossie() throws {
        let mt = try monterAuBord()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        let sansLoupe = try XCTUnwrap(apercus.rangee?.groupesInclus.first { $0.bureau == 2 }?.cadre)
        let montree = { () throws -> CGRect in
            try vue.cadreEcran(XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 2 }).cadre)
        }
        let avant = try montree()
        XCTAssertEqual(avant.width, sansLoupe.width * 1.5, accuracy: 1, "grossie dès l'ouverture")
        XCTAssertLessThan(avant.minX, bornes.lowerBound, "coupée à l'ouverture")
        let curseur = bornes.lowerBound + 40
        XCTAssertGreaterThan(avant.maxX, curseur)

        mt.ecrans.souris = CGPoint(x: curseur, y: avant.midY)
        vue.languettes.mouvement?()
        let apres = try montree()
        XCTAssertEqual(apres.width, avant.width, accuracy: 1, "toujours grossie")
        XCTAssertEqual(apres.minX, bornes.lowerBound + BandeApercus.fondu, accuracy: 0.5, "entrée entière, grossie")
    }

    func testCaseGrossieCoupee_laLanguetteLaFaitEntrerEntiereGrossie() throws {
        let mt = try monterAuBord()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        let montree = { () throws -> CGRect in
            try vue.cadreEcran(XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 2 }).cadre)
        }
        XCTAssertLessThan(try montree().minX, bornes.lowerBound, "coupée à l'ouverture")
        XCTAssertFalse(apercus.auBout(.gauche))

        XCTAssertTrue(apercus.montrerSuivant(.gauche))
        XCTAssertEqual(try montree().minX, bornes.lowerBound + BandeApercus.fondu, accuracy: 0.5)
    }

    func testCaseGrossieCoupee_sonEncocheSArreteAuPanneau() throws {
        let mt = try monterAuBord()
        let apercus = try XCTUnwrap(mt.apercus)
        let corps = apercus.panel.corps
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        XCTAssertFalse(apercus.panel.vue.encoches.isEmpty)
        for forme in apercus.panel.vue.formeEcran {
            XCTAssertGreaterThanOrEqual(forme.minX, corps.minX - 0.01, "\(forme) dans \(corps)")
            XCTAssertLessThanOrEqual(forme.maxX, corps.maxX + 0.01, "\(forme) dans \(corps)")
        }
        XCTAssertFalse(
            apercus.contient(CGPoint(x: bornes.lowerBound - 5, y: corps.minY + 1)),
            "au-delà du bord de l'écran, rien du panneau"
        )
    }

    func testCaseGrossieCoupee_laMoletteFaitEntrerLaRangeeGrossie() throws {
        let mt = try monterAuBord()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        let premiere = { () throws -> CGRect in
            try vue.cadreEcran(XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 1 }).cadre)
        }
        XCTAssertLessThan(try premiere().minX, bornes.lowerBound, "hors de l'écran à l'ouverture")
        mt.ecrans.souris = CGPoint(x: bornes.lowerBound + 40, y: apercus.panel.corps.maxY - 20)
        for _ in 0 ..< 30 {
            apercus.defiler(-100)
        }
        XCTAssertGreaterThanOrEqual(try premiere().minX, bornes.lowerBound - 0.5, "entrée entière, la loupe comprise")
    }
}
