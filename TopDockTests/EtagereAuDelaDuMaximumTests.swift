import CoreGraphics
import XCTest
@testable import TopDock

/// Ce que l'étagère ajustée laisse va toujours à la partie à sa gauche, au-delà de la largeur maximale de ses
/// pastilles s'il le faut : jamais de vide dans l'étagère, et le bord droit n'est plus arrêté par ce maximum. Le
/// maximum reste celui d'une place posée, et un endroit tiré qui ne touche pas l'étagère le garde.
extension EtagereAjusteeBordDroitTests {
    /// Les quatre pastilles des bureaux de l'écran, de gauche à droite.
    private func pastilles(_ mt: Montage) throws -> [CGFloat] {
        try Array(XCTUnwrap(barre(mt).disposition).pastilles.prefix(4).map(\.largeur))
    }

    /// Largeur maximale d'une pastille, et les quatre pastilles à cette largeur plus `en plus` chacune.
    private func quatre(_ enPlus: CGFloat = 0) -> [CGFloat] {
        Array(repeating: ParametresMiseEnPage.standard.largeurMaxPastille + enPlus, count: 4)
    }

    /// Quatre pastilles à leur place posée de quatre fois la largeur maximale.
    private var auMaximum: CGFloat {
        4 * ParametresMiseEnPage.standard.largeurMaxPastille + 3 * ParametresMiseEnPage.standard.ecartPastilles
    }

    /// Le trait de l'étagère tiré de `delta` : la barre pendant le tirage, puis une fois lâchée.
    private func tirerTrait(_ mt: Montage, _ delta: CGFloat) throws -> (pendant: Vue, apres: Vue) {
        let x = try endroit(mt, traitEtagere)
        clic(mt, x, .appui)
        clic(mt, x + delta, .glisse)
        mt.barres.rafraichir(force: true)
        let pendant = try vue(mt)
        clic(mt, x + delta, .relache)
        mt.barres.finirGlissement("A")
        return try (pendant, vue(mt))
    }

    /// Quatre bureaux déjà à leur largeur maximale, le bord droit tiré vers la droite : il continue, l'étagère glisse
    /// avec lui et les pastilles dépassent leur maximum, en parts égales, pendant le tirage comme au relâchement.
    /// Ramené vers l'intérieur, elles rendent d'abord ce qu'elles ont reçu, puis l'étagère se serre.
    func testQuatreBureauxAuMaximum_bordDroitVersLaDroite_lesPastillesDepassent() async throws {
        let mt = monter(bureaux: [1, 2, 3, 4], posee: auMaximum)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        let depart = try vue(mt)
        XCTAssertEqual(depart.largeurs, [auMaximum, deux])
        XCTAssertEqual(try pastilles(mt), quatre())

        let dehors = try await tirerBordDroit(mt, 60)
        XCTAssertEqual(dehors.pendant.largeurs, [auMaximum + 60, deux], "l'étagère glisse, les bureaux comblent")
        XCTAssertEqual(dehors.pendant.debut, depart.debut)
        XCTAssertEqual(dehors.pendant.fin, depart.fin + 60)
        XCTAssertEqual(dehors.apres, dehors.pendant, "lâchée, rien ne bouge")
        XCTAssertEqual(try pastilles(mt), quatre(15), "au-delà de leur maximum, en parts égales")
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 60)
        XCTAssertEqual(mt.barres.reglages.zones.parties.bureaux, auMaximum, "leur place posée reste au maximum")

        let dedans = try await tirerBordDroit(mt, -70)
        XCTAssertEqual(dedans.pendant.largeurs, [auMaximum, deux - 10], "rendu, puis serrée")
        XCTAssertEqual(dedans.pendant.fin, depart.fin - 10)
        XCTAssertEqual(dedans.apres, dedans.pendant)
        XCTAssertEqual(try pastilles(mt), quatre())
    }

    /// Le même tirage pendant un survol : la barre étendue montre les pastilles au-delà de leur maximum, et la barre
    /// au repos, à la fin du survol, est celle que montrait le tirage.
    func testSurvol_quatreBureauxAuMaximum_laBarreAuReposEstCelleMontree() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente, bureaux: [1, 2, 3, 4], posee: auMaximum)
        let deux = mt.barres.parametresMiseEnPage(de: "A").largeurEtagere(2)
        try survoler(mt)
        let avant = try vue(mt)

        let dehors = try await tirerBordDroit(mt, 60, attente: attente)
        XCTAssertEqual(dehors.pendant.largeurs, [avant.largeurs[0] + 60, deux])
        XCTAssertEqual(dehors.pendant.fin, avant.fin + 60)
        XCTAssertEqual(dehors.apres, dehors.pendant)
        XCTAssertEqual(try pastilles(mt), quatre(15))

        await finirSurvol(mt, attente: attente)
        XCTAssertEqual(try vue(mt), dehors.apres, "au repos, la barre que montrait le tirage")
        XCTAssertEqual(try pastilles(mt), quatre(15))
    }

    /// Les pastilles au-delà de leur maximum, le trait de l'étagère tiré vers la gauche : il suit la souris dès le
    /// premier mouvement (aucun saut), lâché l'étagère se resserre et la barre revient telle qu'elle était. Posé en
    /// deçà de leur maximum, il y reste comme le plus loin de l'étagère ; au-delà, ce plus loin est leur maximum.
    func testAuDelaDuMaximum_traitDeLEtagere_suitLaSouris() throws {
        let deux = ParametresMiseEnPage.standard.largeurEtagere(2)
        let mt = monter(etagere: deux + 60, bureaux: [1, 2, 3, 4], posee: auMaximum)
        let avant = try vue(mt)
        XCTAssertEqual(avant.largeurs, [auMaximum + 60, deux])

        // Vers la droite, il la serrerait : les bureaux, qui prendraient ce qu'elle perd, n'en peuvent pas plus.
        let droite = try tirerTrait(mt, 30)
        XCTAssertEqual(droite.pendant, avant, "aucune course vers la droite")
        XCTAssertEqual(droite.apres, avant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 60)

        let court = try tirerTrait(mt, -30)
        XCTAssertEqual(court.pendant.largeurs, [auMaximum + 30, deux + 30], "le trait suit la souris")
        XCTAssertEqual(court.pendant.debut, avant.debut)
        XCTAssertEqual(court.pendant.fin, avant.fin)
        XCTAssertEqual(court.apres, avant, "lâchée, l'étagère se resserre")
        XCTAssertEqual(mt.barres.reglages.zones.parties.bureaux, auMaximum)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 60, "le plus loin : leur maximum")
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, "Place maximale de l'étagère retenue")

        let long = try tirerTrait(mt, -100)
        XCTAssertEqual(long.pendant.largeurs, [auMaximum - 40, deux + 100])
        XCTAssertEqual(long.pendant.fin, avant.fin)
        XCTAssertEqual(long.apres, avant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.bureaux, auMaximum - 40)
        XCTAssertEqual(mt.barres.reglages.zones.parties.etagere, deux + 100, "posé où on l'a lâché")
        XCTAssertEqual(try pastilles(mt), quatre(15))
    }

    /// Les pastilles au-delà de leur maximum par ce que l'étagère leur cède, leur place posée en deçà : le bord gauche
    /// tiré vers l'extérieur les élargit jusqu'à ce que leur place posée atteigne leur maximum, pas plus loin, et
    /// vers l'intérieur la barre suit la souris jusqu'au bout de sa course.
    func testAuDelaDuMaximum_bordGauche_jusquAuMaximumDeLaPlacePosee() async throws {
        let deux = ParametresMiseEnPage.standard.largeurEtagere(2)
        let mt = monter(etagere: deux + 100, bureaux: [1, 2, 3, 4], posee: auMaximum - 40)
        let avant = try vue(mt)
        XCTAssertEqual(avant.largeurs, [auMaximum + 60, deux])

        let dehors = try await tirer(mt, .gauche, -60)
        XCTAssertEqual(dehors.pendant.largeurs, [auMaximum + 100, deux], "jusqu'au maximum de leur place posée")
        XCTAssertEqual(dehors.pendant.debut, avant.debut - 40)
        XCTAssertEqual(dehors.pendant.fin, avant.fin)
        XCTAssertEqual(dehors.apres, dehors.pendant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.bureaux, auMaximum)

        let dedans = try await tirer(mt, .gauche, 100)
        XCTAssertEqual(dedans.pendant.largeurs, [auMaximum, deux], "la barre suit la souris")
        XCTAssertEqual(dedans.pendant.debut, dehors.apres.debut + 100)
        XCTAssertEqual(dedans.apres, dedans.pendant)
        XCTAssertEqual(mt.barres.reglages.zones.parties.bureaux, auMaximum - 100)
    }

    /// La loupe sur une pastille au-delà de sa largeur maximale : elle seule descend, ses logos restent dans sa forme
    /// et aucune pastille n'en recouvre une autre.
    func testLoupe_pastillesAuDelaDuMaximum_sansRecouvrement() throws {
        let deux = ParametresMiseEnPage.standard.largeurEtagere(2)
        let mt = monter(etagere: deux + 120, bureaux: [1, 2, 3, 4], posee: auMaximum)
        var reglages = mt.barres.reglages
        reglages.extensionAuSurvol = false
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try pastilles(mt), quatre(30))
        let vue = try barre(mt).panel.vue
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("A")
        // La loupe ouverte, la fenêtre élargie pour elle : les zones des pastilles y sont relues.
        let ouverture = try XCTUnwrap(vue.zones[safe: 1])
        vue.suivre(point: NSPoint(x: (ouverture.lowerBound + ouverture.upperBound) / 2, y: 12))
        mt.barres.finirGlissement("A")
        let zone = try XCTUnwrap(vue.zones[safe: 1])
        for x in stride(from: zone.lowerBound + 1, through: zone.upperBound - 1, by: 9) {
            vue.suivre(point: NSPoint(x: x, y: 12))
            XCTAssertTrue(vue.loupeActive, "à \(x)")
            let formes = try [UInt64(1), 2, 3, 4].map { bureau in
                let calques = try XCTUnwrap(vue.calques(du: bureau))
                return couche.convert(calques.cadreForme, from: calques.fond)
            }
            XCTAssertGreaterThan(vue.calques(du: 2)?.etendue?.descente ?? 0, 0, "à \(x)")
            for bureau: UInt64 in [1, 3, 4] {
                XCTAssertEqual(vue.calques(du: bureau)?.etendue?.descente ?? 0, 0, "bureau \(bureau) (\(x))")
            }
            for (gauche, droite) in zip(formes, formes.dropFirst()) {
                XCTAssertGreaterThanOrEqual(droite.minX, gauche.maxX + 3.5, "aucun recouvrement (\(x))")
            }
            let calques = try XCTUnwrap(vue.calques(du: 2))
            for (fenetre, _) in calques.montrees {
                let logo = try XCTUnwrap(vue.cadreLogo(fenetre.id, bureau: 2))
                XCTAssertGreaterThanOrEqual(logo.minX, formes[1].minX, "logo \(fenetre.id) dans sa forme (\(x))")
                XCTAssertLessThanOrEqual(logo.maxX, formes[1].maxX, "logo \(fenetre.id) dans sa forme (\(x))")
            }
        }
    }
}
