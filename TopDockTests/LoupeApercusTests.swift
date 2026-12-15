import XCTest
@testable import TopDock

/// Loupe des fenêtres, loupe des icônes posées et assombrissement dans les bureaux en miniature : réglages et
/// effets sur les calques des aperçus.
@MainActor
final class LoupeApercusTests: XCTestCase {
    // MARK: Réglages

    func testDefauts_loupeDesFenetresEtAssombrissementCoupes() {
        let profil = ReglagesApercus.standard
        XCTAssertFalse(profil.loupeFenetres)
        XCTAssertEqual(profil.assombrir, .jamais)
        XCTAssertNil(profil.visee.loupeFenetres)
        XCTAssertEqual(profil.loupeIconesPosees, LoupeIcones(agrandissement: Reglages.standard.agrandissementLoupe))
    }

    func testAnciensReglages_laLoupeDesIconesReprendCelleDeLaBarre() throws {
        let ancien = Data(#"{"loupe":false,"agrandissementLoupe":2.6,"apercusCourant":{"taille":1.2}}"#.utf8)
        let lu = try JSONDecoder().decode(Reglages.self, from: ancien)
        for profil in [lu.apercusCourant, lu.apercusAutres] {
            XCTAssertFalse(profil.loupeIcones)
            XCTAssertEqual(profil.grossissementIcones, 2.6, accuracy: 0.001)
        }
        XCTAssertEqual(lu.apercusCourant.taille, 1.2, accuracy: 0.001, "le reste du profil est gardé")
    }

    func testReglagesAPart_gardesEtIndependantsDeLaBarre() throws {
        var reglages = Reglages.standard
        reglages.loupe = false
        reglages.agrandissementLoupe = 1.5
        reglages.apercusCourant.loupeIcones = true
        reglages.apercusCourant.grossissementIcones = 2.8
        reglages.apercusCourant.loupeFenetres = true
        reglages.apercusCourant.grossissementFenetres = 1.6
        reglages.apercusCourant.assombrir = .toujours
        reglages.apercusCourant.assombrissement = 0.7
        reglages.apercusCourant.porteeAssombrissement = .autresBureaux
        reglages.apercusCourant.mode = .bureau
        reglages.apercusCourant.ou = .bureauxDeLEcran
        let lu = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertEqual(lu.apercusCourant.loupeIcones, true)
        XCTAssertEqual(lu.apercusCourant.grossissementIcones, 2.8, accuracy: 0.001)
        XCTAssertEqual(
            lu.apercusCourant.visee,
            OptionsVisee(loupeFenetres: 1.6, assombrir: .toujours, assombrissement: 0.7, portee: .autresBureaux)
        )
        XCTAssertEqual(ReglagesApercus.standard.porteeAssombrissement, .horsFenetre)
        // Un bureau seul n'a pas d'autres bureaux à assombrir : tout sauf la fenêtre visée.
        var seul = lu.apercusCourant
        seul.ou = .bureau
        XCTAssertEqual(seul.visee.portee, .horsFenetre)
    }

    func testBornes() {
        var profil = ReglagesApercus.standard
        profil.grossissementIcones = 9
        profil.grossissementFenetres = 0.5
        profil.assombrissement = 1
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant = profil
        let borne = reglages.bornes().apercusCourant
        XCTAssertEqual(borne.grossissementIcones, ReglagesApercus.bornesGrossissementIcones.upperBound)
        XCTAssertEqual(borne.grossissementFenetres, ReglagesApercus.bornesGrossissementFenetres.lowerBound)
        XCTAssertEqual(borne.assombrissement, ReglagesApercus.bornesAssombrissement.upperBound)
    }

    // MARK: Aperçus

    /// Bureau 2 de l'écran A en miniature (seul, ou ceux de l'écran côte à côte), fenêtres à leur place ; la
    /// souris sur l'icône de la fenêtre 10. `attente` : délais pilotés à la main (sinon, en temps réel).
    func monter(
        cases: Bool = false,
        reduites: Bool = false,
        attente: AttenteFactice? = nil,
        _ reglage: (inout ReglagesApercus) -> Void
    ) throws -> MontageApercus {
        let mt = MontageApercus(attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        if reduites {
            (mt.barres.dependances.apparence as? ApparenceFactice)?.animationsReduites = true
            mt.barres.ressorts.animationsReduites = true
        }
        mt.regler {
            $0.survol = .clicSeulement
            if cases {
                $0.bureauxMontres = .tous
                $0.iconesDe = .tousLesBureaux
            }
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].mode = .bureau
                $0[keyPath: chemin].tailleReelle = false
                $0[keyPath: chemin].ecarter = false
                if cases {
                    $0[keyPath: chemin].ou = .bureauxDeLEcran
                }
                reglage(&$0[keyPath: chemin])
            }
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        return mt
    }

    func vue(_ mt: MontageApercus) throws -> ApercusVue {
        try XCTUnwrap(mt.apercus?.panel.vue)
    }

    func rang(_ vue: ApercusVue, _ fenetre: CGWindowID) throws -> Int {
        try XCTUnwrap(vue.fenetresMontrees.firstIndex(of: fenetre), "fenêtre \(fenetre) montrée")
    }

    /// Rangs grossis, et le cadre affiché de chacun.
    func grossies(_ vue: ApercusVue) -> [Int: CGRect] {
        var grossies: [Int: CGRect] = [:]
        for (rang, miniature) in vue.calquesMiniatures.enumerated() {
            if let cadre = miniature.cadreGrossi {
                grossies[rang] = cadre
            }
        }
        return grossies
    }

    func voiles(_ vue: ApercusVue) -> [CGWindowID: Float] {
        var voiles: [CGWindowID: Float] = [:]
        for (rang, miniature) in vue.calquesMiniatures.enumerated() where miniature.voile.opacity > 0 {
            voiles[vue.fenetresMontrees[rang]] = miniature.voile.opacity
        }
        return voiles
    }

    func testLoupeCoupee_rienNeGrossit() throws {
        let mt = try monter { _ in }
        XCTAssertTrue(try grossies(vue(mt)).isEmpty)
        XCTAssertTrue(try voiles(vue(mt)).isEmpty)
    }

    func testLoupe_iconeSurvolee_rienNeGrossit_surLAperçuSaFenetreGrossitDevant() throws {
        let mt = try monter {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.5
        }
        let vue = try vue(mt)
        let rang = try rang(vue, 10)
        XCTAssertEqual(vue.marquee, rang)
        XCTAssertTrue(grossies(vue).isEmpty, "l'icône survolée dans la barre ne grossit pas sa fenêtre")
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 11)
        XCTAssertTrue(grossies(vue).isEmpty, "une autre icône non plus")
        let point = try XCTUnwrap(pointSur(vue) { $0 == rang }, "la fenêtre 10 sous la souris")
        try mt.sourisSurLePanneau()
        vue.entrer(point: point)
        let grossies = grossies(vue)
        XCTAssertEqual(Array(grossies.keys), [rang], "sur l'aperçu, la fenêtre sous la souris grossit")
        let miniature = vue.calquesMiniatures[rang]
        XCTAssertEqual(miniature.cadre.frame, grossies[rang])
        XCTAssertTrue(vue.bounds.contains(miniature.cadre.frame), "elle reste dans le panneau")
        XCTAssertEqual(miniature.cadre.zPosition, ApercusVue.planGrossie, "devant les autres")
    }

    func testLoupe_sourisSurLAperçu_laFenetreSousElleGrossit() throws {
        let mt = try monter { $0.loupeFenetres = true }
        let vue = try vue(mt)
        mt.quitterLogo()
        let point = try XCTUnwrap(pointSur(vue) { $0 != vue.marquee }, "une autre fenêtre à viser")
        let vise = try XCTUnwrap(vue.rang(a: point))
        vue.entrer(point: point)
        XCTAssertEqual(Array(grossies(vue).keys), [vise])
        // Grossie à sa place, elle reste sous la souris, et visée sur toute sa taille.
        let grossi = try XCTUnwrap(grossies(vue)[vise])
        XCTAssertTrue(grossi.contains(point), "\(grossi) sous la souris \(point)")
        XCTAssertEqual(vue.rang(a: point), vise)
        XCTAssertEqual(vue.rang(a: NSPoint(x: grossi.minX + 1, y: grossi.minY + 1)), vise)
    }

    /// Un point d'une miniature dont le rang vérifie `condition`, là où la souris la vise.
    func pointSur(_ vue: ApercusVue, _ condition: (Int) -> Bool) -> NSPoint? {
        for (rang, cellule) in (vue.disposition?.cellules ?? []).enumerated() where condition(rang) {
            for x in stride(from: cellule.minX + 1, to: cellule.maxX, by: 3) {
                for y in stride(from: cellule.minY + 1, to: cellule.maxY, by: 3) {
                    let point = NSPoint(x: x, y: y)
                    if vue.rang(a: point) == rang {
                        return point
                    }
                }
            }
        }
        return nil
    }

    func testAssombrir_surLaBarre_lesAutresFenetresEtLesAutresBureaux() throws {
        let mt = try monter(cases: true) {
            $0.assombrir = .barre
            $0.assombrissement = 0.5
        }
        let vue = try vue(mt)
        let cases = vue.disposition?.groupesInclus.compactMap(\.bureau) ?? []
        XCTAssertTrue(cases.contains(3), "le bureau 3 a sa case : \(cases)")
        XCTAssertEqual(voiles(vue), [11: 0.5, 12: 0.5, 30: 0.5], "la fenêtre de l'icône reste claire")
        XCTAssertEqual(vue.blocs.voilesBureaux[3], 0.5)
        XCTAssertEqual(vue.blocs.voilesBureaux[2], 0.5, "le fond du bureau de la fenêtre visée aussi")
    }

    func testAssombrir_bureauSeul_sonFondAussi() throws {
        let mt = try monter { $0.assombrir = .barre }
        let vue = try vue(mt)
        XCTAssertEqual(vue.groupe.voile.opacity, 0.4, "seule la fenêtre visée reste claire")
        mt.regler {
            $0.apercusCourant.assombrir = .jamais
            $0.apercusAutres.assombrir = .jamais
        }
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 11)
        XCTAssertEqual(vue.groupe.voile.opacity, 0)
    }

    func testAssombrir_surLesApercus_rienDepuisLaBarre() throws {
        let mt = try monter(cases: true) { $0.assombrir = .apercus }
        let vue = try vue(mt)
        XCTAssertTrue(voiles(vue).isEmpty)
        XCTAssertTrue(vue.blocs.voilesBureaux.isEmpty)
        mt.quitterLogo()
        let point = try XCTUnwrap(pointSur(vue) { vue.fenetresMontrees[$0] == 30 })
        vue.entrer(point: point)
        XCTAssertEqual(voiles(vue), [10: 0.4, 11: 0.4, 12: 0.4], "le bureau sous la souris reste clair")
        XCTAssertEqual(vue.blocs.voilesBureaux[2], 0.4)
    }

    func testAssombrir_seulementLesAutresBureaux_leBureauViseResteClair() throws {
        let mt = try monter(cases: true) {
            $0.assombrir = .toujours
            $0.porteeAssombrissement = .autresBureaux
        }
        let vue = try vue(mt)
        XCTAssertEqual(voiles(vue), [30: 0.4], "le bureau de l'icône reste clair en entier")
        XCTAssertNil(vue.blocs.voilesBureaux[2])
        XCTAssertEqual(vue.blocs.voilesBureaux[3], 0.4)
    }

    func testLoupeDesIcones_reglageAPart() throws {
        let mt = try monter {
            $0.loupeIcones = true
            $0.grossissementIcones = 2.5
        }
        XCTAssertEqual(mt.apercus?.loupeIcones, LoupeIcones(agrandissement: 2.5))
        mt.regler {
            $0.loupe = true
            $0.apercusCourant.loupeIcones = false
            $0.apercusAutres.loupeIcones = false
        }
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 11)
        XCTAssertNil(mt.apercus?.loupeIcones, "coupée sur les aperçus, même avec la loupe de la barre")
    }
}
