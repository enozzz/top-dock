import CoreGraphics
import XCTest
@testable import TopDock

/// Endroits de resize (bords et traits) : leur rôle du repos gardé au survol, et la barre étirée à la souris.
final class EndroitsResizeTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    /// Une barre aux parties `parties` (partie, logos de chaque pastille), ses pastilles à leur largeur de repos.
    private func barre(_ parties: [(PartieBarre, [Int])]) -> (DispositionBarre, [PartiePlacee]) {
        var disposition = DispositionBarre(x: 500, largeur: 0, pastilles: [], marge: 30)
        for (partie, logos) in parties {
            for nombre in logos {
                let largeur = partie == .etagere ? parametres.largeurEtagere(nombre) : parametres.largeurConfort(nombre)
                var pastille = DispositionPastille(
                    x: 0,
                    largeur: largeur,
                    logos: DispositionLogos(positions: [], reste: 0, positionReste: nil)
                )
                pastille.sansNumero = partie == .etagere
                pastille.logos = parametres.disposerLogos(nombre, dans: pastille)
                disposition.pastilles.append(pastille)
            }
        }
        parametres.enchainer(&disposition)
        return (disposition, placees(disposition, parties.map(\.0)))
    }

    private func placees(_ disposition: DispositionBarre, _ parties: [PartieBarre]) -> [PartiePlacee] {
        var resultat: [PartiePlacee] = []
        var rang = 0
        for (partie, nombre) in zip(parties, comptes) {
            let pastilles = disposition.pastilles[rang ..< rang + nombre]
            resultat.append(PartiePlacee(
                partie: partie,
                debut: pastilles.first?.x ?? 0,
                fin: (pastilles.last.map { $0.x + $0.largeur }) ?? 0,
                logos: pastilles.map { $0.logos.positions.count + $0.logos.reste }
            ))
            rang += nombre
        }
        return resultat
    }

    private var comptes: [Int] = []

    private func monter(_ parties: [(PartieBarre, [Int])]) -> (DispositionBarre, [PartiePlacee]) {
        comptes = parties.map(\.1.count)
        return barre(parties)
    }

    private let reglesRepos = ReglesResize(
        repos: [.bureaux, .etagere],
        bureauxFixes: true,
        nombreEcrans: 2,
        actives: true
    )

    // MARK: Endroits

    func testAuRepos_deuxBordsEtUnTrait() {
        let (disposition, parties) = monter([(.bureaux, [1, 2, 0]), (.etagere, [3])])
        let endroits = disposition.endroits(parties, regles: reglesRepos)
        XCTAssertEqual(endroits.map(\.poignee), [
            .bord(.gauche), .trait(TraitParties(gauche: .bureaux, droite: .etagere)), .bord(.droite),
        ])
        XCTAssertEqual(endroits.map(\.effet), [
            .bord(partie: 0, cote: .gauche, repos: true), .partage(gauche: 0, droite: 1), .bord(
                partie: 1,
                cote: .droite,
                repos: true
            ),
        ])
        XCTAssertEqual(endroits[1].x, parties[1].debut + 0.5, "sur la ligne du séparateur")
        XCTAssertEqual(endroits[2].x, disposition.largeur)
    }

    /// Au survol, les bureaux de B arrivent à gauche. Le bord gauche du repos devient un trait, mais
    /// garde son rôle ; un nouveau bord apparaît au bout des bureaux de B.
    func testAuSurvol_lesEndroitsDuReposGardentLeurRole_deNouveauxApparaissent() {
        let (disposition, parties) = monter([(.ecrans, [0, 1]), (.bureaux, [1, 2, 0]), (.etagere, [3])])
        let endroits = disposition.endroits(parties, regles: reglesRepos)
        XCTAssertEqual(endroits.count, 4)
        XCTAssertEqual(endroits.map(\.effet), [
            .bord(partie: 0, cote: .gauche, repos: false),
            .bord(partie: 1, cote: .gauche, repos: true),
            .partage(gauche: 1, droite: 2),
            .bord(partie: 2, cote: .droite, repos: true),
        ])
        XCTAssertEqual(endroits[1].poignee, .trait(TraitParties(gauche: .ecrans, droite: .bureaux)))
    }

    /// Un autre écran posé à droite, ses bureaux entrent avant l'étagère. Le trait du repos,
    /// resté au bout des bureaux, partage toujours entre les bureaux et l'étagère ; celui qui apparaît, entre les
    /// bureaux de B et l'étagère.
    func testPartieEntreDeux_auSurvol_leTraitDuReposGardeSesParties() {
        let (disposition, parties) = monter([(.bureaux, [1, 2]), (.ecrans, [0, 1]), (.etagere, [3])])
        let endroits = disposition.endroits(parties, regles: reglesRepos)
        XCTAssertEqual(endroits.map(\.effet), [
            .bord(partie: 0, cote: .gauche, repos: true),
            .partage(gauche: 0, droite: 2),
            .partage(gauche: 1, droite: 2),
            .bord(partie: 2, cote: .droite, repos: true),
        ])
        XCTAssertEqual(endroits[1].poignee, .trait(TraitParties(gauche: .bureaux, droite: .ecrans)))
        XCTAssertEqual(endroits[1].x, parties[1].debut + 0.5, "au bout des bureaux, là où il était au repos")
    }

    /// Des écrans des deux côtés : les bureaux des autres écrans comptent deux fois, mais le trait du repos ne les
    /// touche pas.
    func testEcransDesDeuxCotes_leTraitDuReposReste() {
        let (disposition, parties) = monter([(.ecrans, [0, 1]), (.bureaux, [1, 2]), (.ecrans, [2]), (.etagere, [3])])
        let regles = ReglesResize(repos: [.bureaux, .etagere], bureauxFixes: true, nombreEcrans: 3, actives: true)
        XCTAssertEqual(disposition.endroits(parties, regles: regles).map(\.effet), [
            .bord(partie: 1, cote: .gauche, repos: true),
            .partage(gauche: 1, droite: 3),
            .bord(partie: 3, cote: .droite, repos: true),
        ])
    }

    func testPartageEntreDeuxPartiesEloignees_celleDuMilieuSuit() {
        let (disposition, parties) = monter([(.bureaux, [1, 2]), (.ecrans, [0, 1]), (.etagere, [9])])
        let etiree = parametres.etirer(disposition, parties: parties, effet: .partage(gauche: 0, droite: 2), delta: 20)
        XCTAssertEqual(etiree.x, disposition.x)
        XCTAssertEqual(etiree.largeur, disposition.largeur, "la barre garde sa largeur")
        let apres = placees(etiree, [.bureaux, .ecrans, .etagere])
        XCTAssertEqual(apres[0].largeur, parties[0].largeur + 20)
        XCTAssertEqual(apres[1].largeur, parties[1].largeur, "les bureaux de B gardent leur place")
        XCTAssertEqual(apres[1].debut, parties[1].debut + 20, "et suivent")
        XCTAssertEqual(apres[2].largeur, parties[2].largeur - 20)
    }

    func testSansPlaceARetenir_pasDEndroit() {
        let (disposition, parties) = monter([(.ecrans, [0]), (.bureaux, [1, 2]), (.etagere, [3])])
        // Une seule des deux pastilles de B montrée : leur place posée ne vaut pas pour elles.
        let endroits = disposition.endroits(parties, regles: reglesRepos)
        XCTAssertEqual(endroits.map(\.effet), [
            .bord(partie: 1, cote: .gauche, repos: true),
            .partage(gauche: 1, droite: 2),
            .bord(partie: 2, cote: .droite, repos: true),
        ], "le bord extérieur de B n'est pas un endroit ; celui des bureaux, si")
        var regles = reglesRepos
        regles.bureauxFixes = false
        XCTAssertEqual(disposition.endroits(parties, regles: regles).map(\.effet), [
            .bord(partie: 2, cote: .droite, repos: true),
        ])
        regles.actives = false
        XCTAssertEqual(disposition.endroits(parties, regles: regles), [], "barre repliée")
    }

    func testPartieQuiRevient_ambigue_seulsLesBordsDesAutres() {
        let (disposition, parties) = monter([(.ecrans, [0, 1]), (.bureaux, [1]), (.ecrans, [2])])
        let regles = ReglesResize(repos: [.bureaux], bureauxFixes: true, nombreEcrans: 3, actives: true)
        XCTAssertEqual(
            disposition.endroits(parties, regles: regles).map(\.effet),
            [.bord(partie: 1, cote: .gauche, repos: true), .bord(partie: 1, cote: .droite, repos: true)],
            "les autres écrans comptent deux fois : seuls les bords des bureaux"
        )
    }

    // MARK: Course et étirement

    func testTrait_lesDeuxPartiesSeulement_laBarreNeBougePas() {
        let (disposition, parties) = monter([(.bureaux, [1, 2, 0]), (.etagere, [3])])
        let etiree = parametres.etirer(disposition, parties: parties, effet: .partage(gauche: 0, droite: 1), delta: 20)
        XCTAssertEqual(etiree.x, disposition.x)
        XCTAssertEqual(etiree.largeur, disposition.largeur)
        let apres = placees(etiree, [.bureaux, .etagere])
        XCTAssertEqual(apres[0].largeur, parties[0].largeur + 20)
        XCTAssertEqual(apres[1].largeur, parties[1].largeur - 20)
    }

    func testBordGauche_laPartieGrandit_lAutreBoutNeBougePas() {
        let (disposition, parties) = monter([(.ecrans, [0, 1]), (.bureaux, [1, 2, 0]), (.etagere, [3])])
        let etiree = parametres.etirer(
            disposition,
            parties: parties,
            effet: .bord(partie: 1, cote: .gauche, repos: true),
            delta: -30
        )
        XCTAssertEqual(etiree.x + etiree.largeur, disposition.x + disposition.largeur, "le bout droit reste")
        XCTAssertEqual(etiree.x, disposition.x - 30, "ce qui est à gauche suit")
        let apres = placees(etiree, [.ecrans, .bureaux, .etagere])
        XCTAssertEqual(apres[0].largeur, parties[0].largeur, "les bureaux de B gardent leur place")
        XCTAssertEqual(apres[1].largeur, parties[1].largeur + 30)
        XCTAssertEqual(apres[2].debut + etiree.x, parties[2].debut + disposition.x, "l'étagère ne bouge pas")
    }

    func testBordDroit_leBoutGaucheNeBougePas_etLePlusSuitSaPastille() {
        var (disposition, parties) = monter([(.bureaux, [1, 2, 0]), (.etagere, [3])])
        disposition.boutonAjout = PlaceBoutonAjout(x: 0, largeur: 0, debutZone: 0, apres: 2)
        parametres.enchainer(&disposition)
        parties = placees(disposition, [.bureaux, .etagere])
        let etiree = parametres.etirer(
            disposition,
            parties: parties,
            effet: .bord(partie: 0, cote: .droite, repos: true),
            delta: 24
        )
        XCTAssertEqual(etiree.x, disposition.x)
        let bouton = try? XCTUnwrap(etiree.boutonAjout)
        XCTAssertEqual(bouton?.apres, 2)
        XCTAssertEqual(bouton?.x, etiree.pastilles[2].x + etiree.pastilles[2].largeur + parametres.ecartPastilles)
        XCTAssertEqual(placees(etiree, [.bureaux, .etagere])[0].largeur, parties[0].largeur + 24)
    }

    func testCourse_bornesDesPartiesEtDeLEtendue() {
        let (disposition, parties) = monter([(.bureaux, [1, 2, 0]), (.etagere, [3])])
        let barre = disposition.x ... disposition.x + disposition.largeur
        let partage = parametres.course(
            .partage(gauche: 0, droite: 1),
            parties: parties,
            barre: barre,
            etendue: 0 ... 1920
        )
        let etagere = parametres.bornesPartie(.etagere, logos: [3])
        XCTAssertEqual(partage.upperBound, (parties[1].largeur - etagere.lowerBound).rounded(.down))
        XCTAssertTrue(partage.contains(0))

        let gauche = parametres.course(
            .bord(partie: 0, cote: .gauche, repos: true),
            parties: parties,
            barre: barre,
            etendue: 480 ... 1920
        )
        XCTAssertEqual(gauche.lowerBound, -20, "la barre reste dans son étendue")
        let droite = parametres.course(
            .bord(partie: 1, cote: .droite, repos: true),
            parties: parties,
            barre: barre,
            etendue: 0 ... barre.upperBound + 10
        )
        XCTAssertEqual(droite.upperBound, 10)
    }

    func testEtirerDeZero_rienNeBouge_memeHorsDesBornes() {
        var (disposition, parties) = monter([(.bureaux, [1, 9]), (.etagere, [3])])
        // Pastille étendue au survol au-delà de sa largeur maximale.
        disposition.pastilles[1].largeur = parametres.largeurMaxPastille + 80
        parametres.enchainer(&disposition)
        parties = placees(disposition, [.bureaux, .etagere])
        let etiree = parametres.etirer(disposition, parties: parties, effet: .partage(gauche: 0, droite: 1), delta: 0)
        XCTAssertEqual(etiree.pastilles.map(\.largeur), disposition.pastilles.map(\.largeur))
        let course = parametres.course(
            .partage(gauche: 0, droite: 1),
            parties: parties,
            barre: disposition.x ... disposition.x + disposition.largeur,
            etendue: 0 ... 3000
        )
        XCTAssertTrue(course.contains(0))
        let un = parametres.etirer(disposition, parties: parties, effet: .partage(gauche: 0, droite: 1), delta: -1)
        XCTAssertEqual(un.pastilles.map(\.largeur).reduce(0, +), disposition.pastilles.map(\.largeur).reduce(0, +))
        XCTAssertLessThanOrEqual(abs(un.pastilles[1].largeur - disposition.pastilles[1].largeur), 1, "aucun saut")
    }

    /// Des pastilles aux largeurs d'une place posée les gardent ainsi pendant le tirage, comme
    /// au repos après le relâchement (aucun saut à la fin du survol).
    func testEtirer_commeUnePlacePosee() {
        let (disposition, parties) = monter([(.bureaux, [5, 1, 1]), (.etagere, [3])])
        let etiree = parametres.etirer(
            disposition,
            parties: parties,
            effet: .bord(partie: 0, cote: .droite, repos: true),
            delta: 37
        )
        let attendues = parametres.largeursRemplies(.bureaux, logos: [5, 1, 1], place: parties[0].largeur + 37)
        XCTAssertEqual(Array(etiree.pastilles.prefix(3).map(\.largeur)), attendues)
    }

    func testRamener_lesPartiesDeLEndroitAToutesLeurPlaceAutomatique() {
        var (disposition, parties) = monter([(.ecrans, [0, 1]), (.bureaux, [1, 2]), (.etagere, [3])])
        for rang in disposition.pastilles.indices {
            disposition.pastilles[rang].largeur += 30
        }
        parametres.enchainer(&disposition)
        parties = placees(disposition, [.ecrans, .bureaux, .etagere])
        let ramenee = parametres.ramener(
            disposition,
            parties: parties,
            effet: .bord(partie: 0, cote: .gauche, repos: false),
            auRepos: [.bureaux, .etagere]
        )
        XCTAssertEqual(
            Array(ramenee.pastilles.prefix(2).map(\.largeur)),
            [0, 1].map { max(parametres.minimumVoulu, parametres.largeurContenu($0)) },
            "révélées au survol : leur contenu"
        )
        XCTAssertEqual(
            Array(ramenee.pastilles[2 ... 4].map(\.largeur)),
            Array(disposition.pastilles[2 ... 4].map(\.largeur))
        )
        XCTAssertEqual(
            ramenee.x + ramenee.largeur,
            disposition.x + disposition.largeur,
            "bord gauche : le bout droit reste"
        )
        let bureaux = parametres.ramener(
            disposition,
            parties: parties,
            effet: .partage(gauche: 1, droite: 2),
            auRepos: [.bureaux, .etagere]
        )
        XCTAssertEqual(
            Array(bureaux.pastilles[2 ... 3].map(\.largeur)),
            [1, 2].map { parametres.limitesPastille($0, partie: .bureaux).repos }
        )
        XCTAssertEqual(bureaux.pastilles[4].largeur, parametres.largeurEtagere(3))
    }

    func testRepartir_enProportionDeCeQueChacunePeutPrendre() {
        let largeurs: [CGFloat] = [50, 50, 100]
        let limites: [ClosedRange<CGFloat>] = [40 ... 60, 40 ... 150, 100 ... 100]
        XCTAssertEqual(ParametresMiseEnPage.repartir(largeurs, limites: limites, vers: 260), [55, 105, 100])
        XCTAssertEqual(ParametresMiseEnPage.repartir(largeurs, limites: limites, vers: 180), [40, 40, 100])
        XCTAssertEqual(ParametresMiseEnPage.repartir(largeurs, limites: limites, vers: 205).reduce(0, +), 205)
        XCTAssertEqual(ParametresMiseEnPage.repartir(largeurs, limites: limites, vers: 200), largeurs)
    }
}
