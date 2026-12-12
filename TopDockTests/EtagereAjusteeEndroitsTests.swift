import CoreGraphics
import XCTest
@testable import TopDock

/// L'étagère ajustée à ses icônes et les endroits de resize : course du bord droit, barre étendue par un survol,
/// places posées retenues au relâchement. Calculs purs.
@MainActor
final class EtagereAjusteeEndroitsTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    // MARK: Bord droit

    /// Course du bord droit : vers l'extérieur, celle de la barre, la partie de gauche prenant tout au-delà de son
    /// maximum s'il le faut, jusqu'à la plus grande place de l'étagère ; vers l'intérieur, ce qu'elle a reçu compris,
    /// jusqu'au « +n » de l'étagère.
    func testCourseDuBordDroit() throws {
        var poses = parametres
        poses.placesParties = PlacesParties(bureaux: 400, etagere: 250)
        let ajustee = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 3)
        let parties = ajustee.apres.parties(BancEtagere.contenus(bureaux: [2, 1, 3], apps: 3))
        let bord = EffetResize.bord(partie: 1, cote: .droite, repos: true)
        let course = poses.courseEtagere(
            -50 ... 1000,
            effet: bord,
            parties: parties,
            repos: parties,
            cession: ajustee.cession
        )
        XCTAssertEqual(course.lowerBound, -50 - ajustee.cession)
        XCTAssertEqual(course.upperBound, 1000, "celle de la barre")
        let plafond = poses.bornesPartie(.etagere, logos: [3]).upperBound - parties[1].largeur - ajustee.cession
        XCTAssertEqual(
            poses.courseEtagere(
                -50 ... 3000,
                effet: bord,
                parties: parties,
                repos: parties,
                cession: ajustee.cession
            )
            .upperBound,
            plafond.rounded(.down),
            "la plus grande place de l'étagère"
        )
        // La partie de gauche à sa largeur maximale : le bord va quand même vers l'extérieur.
        poses.placesParties = PlacesParties(bureaux: 230, etagere: 300)
        let pleine = try BancEtagere.disposer(poses, bureaux: [1], apps: 2)
        let partiesPleines = pleine.apres.parties(BancEtagere.contenus(bureaux: [1], apps: 2))
        let pleineCourse = poses.courseEtagere(
            -50 ... 1000,
            effet: bord,
            parties: partiesPleines,
            repos: partiesPleines,
            cession: pleine.cession
        )
        XCTAssertEqual(pleineCourse.upperBound, 1000)
        // Un autre endroit : rien ne change.
        let gauche = EffetResize.bord(partie: 0, cote: .gauche, repos: true)
        XCTAssertEqual(
            poses.courseEtagere(-50 ... 1000, effet: gauche, parties: parties, repos: parties, cession: 10),
            -50 ... 1000
        )
    }

    /// Un trait de l'étagère tiré vers la droite la serre : la partie qui est à sa gauche au repos prend ce qu'elle
    /// perd jusqu'à ce qu'elle peut prendre, comme au repos, et pendant un survol aussi, quand les bureaux d'un autre
    /// écran les séparent (la course, bornée sur eux, irait plus loin). Vers la gauche, rien ne change.
    func testCourseDuTrait_laVoisineDuReposBorneLaDroite() {
        let haut = parametres.bornesPartie(.bureaux, logos: [2, 1]).upperBound
        let barres = { (bureaux: CGFloat) -> (repos: [PartiePlacee], etendue: [PartiePlacee]) in
            let fin = 4 + bureaux
            return (
                [
                    PartiePlacee(partie: .bureaux, debut: 4, fin: fin, logos: [2, 1]),
                    PartiePlacee(partie: .etagere, debut: fin + 8, fin: fin + 63, logos: [2]),
                ],
                [
                    PartiePlacee(partie: .bureaux, debut: 4, fin: fin, logos: [2, 1]),
                    PartiePlacee(partie: .ecrans, debut: fin + 8, fin: fin + 96, logos: [1, 0]),
                    PartiePlacee(partie: .etagere, debut: fin + 104, fin: fin + 159, logos: [2]),
                ]
            )
        }
        let sous = barres(400)
        let survol = EffetResize.partage(gauche: 1, droite: 2)
        XCTAssertEqual(
            parametres.courseEtagere(
                -100 ... 1000,
                effet: survol,
                parties: sous.etendue,
                repos: sous.repos,
                cession: 0
            ),
            -100 ... (haut - 400).rounded(.down)
        )
        XCTAssertEqual(
            parametres.courseEtagere(
                -100 ... 1000,
                effet: .partage(gauche: 0, droite: 1),
                parties: sous.repos,
                repos: sous.repos,
                cession: 0
            ),
            -100 ... (haut - 400).rounded(.down),
            "le trait du repos : la même borne"
        )
        // Les bureaux au-delà de ce qu'ils peuvent prendre, par ce que l'étagère leur cède : rien vers la droite.
        let auDela = barres(haut + 50)
        XCTAssertEqual(
            parametres.courseEtagere(
                -100 ... 1000,
                effet: survol,
                parties: auDela.etendue,
                repos: auDela.repos,
                cession: 50
            ),
            -100 ... 0
        )
    }

    /// Loin de l'étagère (bord gauche), la course est comptée en places posées : les bureaux au-delà de leur
    /// maximum par ce que l'étagère leur cède vont encore jusqu'au maximum de leur place posée, et pas plus loin vers
    /// l'intérieur que leur place posée ne peut aller.
    func testCourse_loinDeLEtagere_enPlacesPosees() {
        let parties = [
            PartiePlacee(partie: .bureaux, debut: 4, fin: 4 + 1032, logos: [3, 2, 2, 1]),
            PartiePlacee(partie: .etagere, debut: 1040, fin: 1100, logos: [2]),
        ]
        let cession = CessionEtagere(partie: .bureaux, largeur: 100)
        let gauche = EffetResize.bord(partie: 0, cote: .gauche, repos: true)
        let posees = parties.enPlacesPosees(cession, effet: gauche)
        XCTAssertEqual(posees.map(\.largeur), [932, 160])
        let course = parametres.course(gauche, parties: posees, barre: 500 ... 1604, etendue: 0 ... 2560)
        let bornes = parametres.bornesPartie(.bureaux, logos: [3, 2, 2, 1])
        XCTAssertEqual(course.lowerBound, -(bornes.upperBound - 932), "jusqu'au maximum de leur place posée")
        XCTAssertEqual(course.upperBound, 932 - bornes.lowerBound)
        // Le bord droit et le trait de l'étagère gardent les places affichées, comme sans rien de cédé.
        let droit = EffetResize.bord(partie: 1, cote: .droite, repos: true)
        XCTAssertEqual(parties.enPlacesPosees(cession, effet: droit), parties)
        XCTAssertEqual(parties.enPlacesPosees(cession, effet: .partage(gauche: 0, droite: 1)), parties)
        XCTAssertEqual(parties.enPlacesPosees(nil, effet: gauche), parties)
    }

    // MARK: Barre étendue par un survol

    func testSurvol_bordDroit_lEtagereResteAjustee() throws {
        var poses = parametres
        poses.placesParties = PlacesParties(bureaux: 400, etagere: 250)
        let ajustee = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 3)
        let etalee = ajustee.apres
        let parties = etalee.parties(BancEtagere.contenus(bureaux: [2, 1, 3], apps: 3))
        let rangs = RangsEtagere(etagere: 1, voisine: 0)
        let apps = poses.largeurEtagere(3)
        let vers = { (delta: CGFloat) in
            poses.etirerBordEtagere(etalee, parties: parties, rangs: rangs, cession: ajustee.cession, delta: delta)
        }
        // Vers l'extérieur : les bureaux prennent tout, au-delà de leur maximum s'il le faut, comme au repos.
        let dehors = vers(20)
        XCTAssertEqual(dehors.pastilles.last?.largeur, apps)
        XCTAssertEqual(BancEtagere.largeurs(dehors, bureaux: 3), parties[0].largeur + 20)
        XCTAssertEqual(dehors.largeur, etalee.largeur + 20)
        XCTAssertEqual(dehors.x, etalee.x)
        let loin = vers(500)
        XCTAssertEqual(loin.pastilles.last?.largeur, apps)
        XCTAssertEqual(loin.largeur, etalee.largeur + 500)
        var auRepos = poses
        auRepos.placesParties.etagere = 250 + 500
        let attendue = try BancEtagere.disposer(auRepos, bureaux: [2, 1, 3], apps: 3).apres
        XCTAssertEqual(loin.pastilles.map(\.largeur), attendue.pastilles.map(\.largeur), "comme au repos")
        XCTAssertTrue(loin.pastilles.prefix(3).allSatisfy { $0.largeur > poses.largeurMaxPastille })
        // Vers l'intérieur : les bureaux rendent ce qu'ils ont reçu, puis l'étagère se serre.
        let dedans = vers(-ajustee.cession - 10)
        XCTAssertEqual(dedans.pastilles.last?.largeur, apps - 10)
        XCTAssertEqual(BancEtagere.largeurs(dedans, bureaux: 3), 400)
        XCTAssertEqual(dedans.largeur, etalee.largeur - ajustee.cession - 10)
    }

    func testSurvol_traitRelache_lEtagereSeResserre() throws {
        var poses = parametres
        poses.placesParties = PlacesParties(bureaux: 400, etagere: 150)
        // Bureaux d'un autre écran entre les bureaux et l'étagère, comme au survol.
        let ajustee = try BancEtagere.disposer(poses, bureaux: [2, 1], ecrans: [1, 0], apps: 7)
        let etalee = ajustee.apres
        let parties = etalee.parties(BancEtagere.contenus(bureaux: [2, 1], ecrans: [1, 0], apps: 7))
        XCTAssertEqual(parties.map(\.partie), [.bureaux, .ecrans, .etagere])
        let rangs = RangsEtagere(etagere: 2, voisine: 0)
        let trait = EffetResize.partage(gauche: 1, droite: 2)
        let serree = try XCTUnwrap(parties.last?.largeur)
        let apps = poses.largeurEtagere(7)
        XCTAssertLessThan(serree, apps, "ses icônes se chevauchent")
        // Tiré vers la gauche bien au-delà de ses apps : elle ne garde que ce qui les montre, pris aux bureaux ; ceux
        // de l'autre écran reviennent à leur place.
        let resserree = poses.resserrerApresTrait(etalee, parties: parties, effet: trait, rangs: rangs, delta: -200)
        XCTAssertEqual(resserree.pastilles.last?.largeur, apps)
        XCTAssertEqual(
            BancEtagere.largeurs(resserree, bureaux: 2),
            BancEtagere.largeurs(etalee, bureaux: 2) - (apps - serree)
        )
        XCTAssertEqual(resserree.pastilles[2].largeur, etalee.pastilles[2].largeur)
        XCTAssertEqual(resserree.largeur, etalee.largeur)
        // Vers la droite : elle reste serrée, les bureaux prennent ce qu'elle laisse.
        let plusSerree = poses.resserrerApresTrait(etalee, parties: parties, effet: trait, rangs: rangs, delta: 10)
        XCTAssertEqual(plusSerree.pastilles.last?.largeur, serree - 10)
        XCTAssertEqual(BancEtagere.largeurs(plusSerree, bureaux: 2), BancEtagere.largeurs(etalee, bureaux: 2) + 10)
        // Rien à garder : la barre telle qu'avant le tirage.
        var ajusteeTrois = poses
        ajusteeTrois.placesParties.etagere = 250
        let trois = try BancEtagere.disposer(ajusteeTrois, bureaux: [2, 1], apps: 3).apres
        let partiesTrois = trois.parties(BancEtagere.contenus(bureaux: [2, 1], apps: 3))
        let revenue = ajusteeTrois.resserrerApresTrait(
            trois,
            parties: partiesTrois,
            effet: .partage(gauche: 0, droite: 1),
            rangs: RangsEtagere(etagere: 1, voisine: 0),
            delta: -40
        )
        XCTAssertEqual(revenue, trois)
    }

    // MARK: Endroit tiré, en places posées

    private func tirage(_ effet: EffetResize, cession: CGFloat) -> TirageEndroit {
        let parties = [
            PartiePlacee(partie: .bureaux, debut: 4, fin: 404, logos: [2, 1]),
            PartiePlacee(partie: .etagere, debut: 412, fin: 467, logos: [2]),
        ]
        return TirageEndroit(
            ecran: "A",
            endroit: EndroitResize(poignee: .bord(.droite), limite: 2, x: 0, effet: effet),
            parties: parties,
            partiesRepos: parties,
            repos: 0 ... 471,
            etalee: nil,
            course: -100 ... 100,
            depart: 1000,
            ecart: 0 ... 0,
            cession: cession > 0 ? CessionEtagere(partie: .bureaux, largeur: cession) : nil
        )
    }

    func testTirage_placesPosees_selonLEndroit() {
        // Le trait entre les bureaux et l'étagère : là où on le lâche, tel quel.
        var trait = tirage(.partage(gauche: 0, droite: 1), cession: 120)
        XCTAssertTrue(trait.traitEtagere)
        XCTAssertEqual(trait.places(-30), [.bureaux: 370, .etagere: 85])
        XCTAssertEqual(trait.etagereTiree(-30), 85, "l'étagère sous la souris")
        // Ce que les bureaux ont au-delà de leur maximum reste à l'étagère, qui le leur cède.
        trait.hautVoisine = 350
        XCTAssertEqual(trait.places(-30), [.bureaux: 350, .etagere: 105])
        XCTAssertEqual(trait.etagereTiree(-30), 85)
        // Le bord droit : le maximum de l'étagère, ce que les bureaux ont reçu compris.
        let droit = tirage(.bord(partie: 1, cote: .droite, repos: true), cession: 120)
        XCTAssertFalse(droit.traitEtagere)
        XCTAssertNil(droit.etagereTiree(40))
        XCTAssertEqual(droit.places(40), [.etagere: 55 + 40 + 120])
        // Le bord gauche des bureaux : leur place posée, sans ce que l'étagère leur cède (il revient).
        let gauche = tirage(.bord(partie: 0, cote: .gauche, repos: true), cession: 120)
        XCTAssertEqual(gauche.places(-20), [.bureaux: 400 + 20 - 120])
        // Rien de cédé : les places affichées.
        XCTAssertEqual(tirage(.bord(partie: 1, cote: .droite, repos: true), cession: 0).places(40), [.etagere: 95])
    }

    /// Au survol, les bureaux d'un autre écran entre les bureaux et l'étagère : leur trait avec l'étagère compte comme
    /// celui du repos ; les bureaux prennent ce que l'étagère gagne, rien n'est retenu pour l'autre écran.
    func testTirage_traitDuSurvol_commeCeluiDuRepos() {
        let repos = [
            PartiePlacee(partie: .bureaux, debut: 4, fin: 524, logos: [2, 1]),
            PartiePlacee(partie: .etagere, debut: 532, fin: 587, logos: [2]),
        ]
        let etendue = [
            PartiePlacee(partie: .bureaux, debut: 4, fin: 524, logos: [2, 1]),
            PartiePlacee(partie: .ecrans, debut: 532, fin: 620, logos: [1, 0]),
            PartiePlacee(partie: .etagere, debut: 628, fin: 683, logos: [2]),
        ]
        let trait = TirageEndroit(
            ecran: "A",
            endroit: EndroitResize(poignee: .bord(.droite), limite: 2, x: 0, effet: .partage(gauche: 1, droite: 2)),
            parties: etendue,
            partiesRepos: repos,
            repos: 0 ... 591,
            etalee: nil,
            course: -100 ... 100,
            depart: 1000,
            ecart: 0 ... 0,
            cession: CessionEtagere(partie: .bureaux, largeur: 120)
        )
        XCTAssertTrue(trait.traitEtagere)
        XCTAssertEqual(trait.voisineRepos?.rang, 0)
        XCTAssertEqual(trait.places(-30), [.etagere: 85, .bureaux: 490])
    }
}
