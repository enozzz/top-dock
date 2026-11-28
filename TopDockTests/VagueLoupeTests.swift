import XCTest
@testable import TopDock

/// Loupe façon Dock : en largeur, toute la rangée s'étire d'un seul tenant
/// autour de la souris, les pastilles se poussent sans se recouvrir ; en hauteur, seule la pastille sous la
/// souris descend et ses logos grossissent. Logique pure.
final class VagueLoupeTests: XCTestCase {
    private let taille: CGFloat = 26
    private let ecart: CGFloat = 3
    private let debutLogos: CGFloat = 24
    private let finPastille: CGFloat = 6

    /// Une pastille de `nombre` logos côte à côte (sans logo : la largeur minimale, son numéro seul), posée à
    /// `debut`, comme la barre la donne à la loupe.
    private func pastille(_ debut: CGFloat, logos nombre: Int, blocs: [Int?] = []) -> PastilleVague {
        let positions = (0 ..< nombre).map { debutLogos + CGFloat($0) * (taille + ecart) }
        let largeur = nombre == 0
            ? 26
            : debutLogos + CGFloat(nombre) * taille + CGFloat(nombre - 1) * ecart + finPastille
        return .pastille(
            debut: debut,
            largeur: largeur,
            logos: positions,
            blocs: blocs,
            debutLogos: debutLogos,
            taille: taille
        )
    }

    /// Cinq pastilles à 4 pt d'écart : trois logos, deux, aucun, trois, trois.
    private var rangee: [PastilleVague] {
        var pastilles: [PastilleVague] = []
        var debut: CGFloat = 0
        for nombre in [3, 2, 0, 3, 3] {
            let suivante = pastille(debut, logos: nombre)
            pastilles.append(suivante)
            debut = suivante.fin + 4
        }
        return pastilles
    }

    private var vague: VagueLoupe {
        VagueLoupe(loupe: Loupe(), taille: taille, ecart: ecart, haut: 1)
    }

    /// Centre au repos du logo `rang` de la pastille, dans la rangée.
    private func centre(_ pastille: PastilleVague, _ rang: Int) -> CGFloat {
        pastille.debut + pastille.logos[rang] + taille / 2
    }

    /// Bords affichés d'une pastille étendue.
    private func bords(_ pastille: PastilleVague, _ etendue: PastilleEtendue) -> ClosedRange<CGFloat> {
        (pastille.debut + etendue.decalage) ... (pastille.fin + etendue.decalage + etendue.elargissement)
    }

    /// Pastille sous la souris, comme la barre la juge : jusqu'au milieu de l'écart avec ses voisines.
    private func sous(_ pointeur: CGFloat, _ rangee: [PastilleVague]) -> Int {
        rangee.indices.last { rang in rang == 0 || pointeur >= (rangee[rang - 1].fin + rangee[rang].debut) / 2 } ?? 0
    }

    /// La souris parcourt toute la rangée par pas de `pas`, la pastille sous elle comme la barre la juge.
    private func parcours(_ rangee: [PastilleVague], pas: CGFloat = 0.5) -> [(pointeur: CGFloat, sous: Int)] {
        guard let repos = VagueLoupe.repos(rangee) else { return [] }
        return stride(from: repos.lowerBound - 2, through: repos.upperBound + 2, by: pas).map { ($0, sous($0, rangee)) }
    }

    // MARK: En hauteur : la seule pastille sous la souris

    /// Où que soit la souris, seule la pastille sous elle descend, et seuls ses logos grossissent : ailleurs ils
    /// gardent leur taille au repos.
    func testEnHauteur_seuleLaPastilleSousLaSouris() {
        let rangee = rangee
        for (pointeur, sous) in parcours(rangee, pas: 1.5) {
            let etendues = vague.etendre(rangee, pointeur: pointeur, sous: sous)
            for (rang, etendue) in etendues.enumerated() where rang != sous {
                XCTAssertEqual(etendue.descente, 0, "pastille \(rang), souris sur \(sous) à \(pointeur)")
                XCTAssertEqual(etendue.proximite, 0)
                XCTAssertEqual(etendue.logos.map(\.width), rangee[rang].logos.map { _ in taille }, "au repos")
            }
            XCTAssertEqual(etendues[sous].proximite, 1, "devant les autres")
            XCTAssertEqual(etendues[sous].descente, taille, accuracy: 0.01, "elle descend de tout l'agrandissement")
        }
        XCTAssertTrue(vague.etendre(rangee, pointeur: centre(rangee[3], 1), sous: nil).allSatisfy(\.auRepos))
    }

    /// La frontière franchie, rien ne glisse : la précédente remonte et ses logos reprennent leur taille, la
    /// nouvelle descend et les siens grossissent, aussitôt.
    func testFrontiereFranchie_rienNeGlisse_laHauteurPasseALaNouvelle() {
        let rangee = rangee
        let frontiere = (rangee[3].fin + rangee[4].debut) / 2
        let avant = vague.etendre(rangee, pointeur: frontiere - 0.25, sous: 3)
        let apres = vague.etendre(rangee, pointeur: frontiere + 0.25, sous: 4)
        for (rang, (ancienne, nouvelle)) in zip(avant, apres).enumerated() {
            XCTAssertEqual(ancienne.decalage, nouvelle.decalage, accuracy: 0.5, "pastille \(rang)")
            XCTAssertEqual(ancienne.elargissement, nouvelle.elargissement, accuracy: 0.5, "pastille \(rang)")
            for (logo, suivant) in zip(ancienne.logos, nouvelle.logos) {
                XCTAssertEqual(logo.midX, suivant.midX, accuracy: 0.5, "pastille \(rang) : logo à sa place")
            }
        }
        XCTAssertEqual(avant[3].descente, taille, accuracy: 0.01)
        XCTAssertEqual(apres[3].descente, 0, "la précédente remonte")
        XCTAssertEqual(apres[4].descente, taille, accuracy: 0.01, "la nouvelle descend directement")
        XCTAssertGreaterThan(avant[3].logos.last?.width ?? 0, taille)
        XCTAssertEqual(apres[3].logos.last?.width, taille, "ses logos reprennent leur taille")
        XCTAssertGreaterThan(apres[4].logos.first?.width ?? 0, taille, "les siens grossissent")
    }

    // MARK: En largeur : d'un seul tenant

    /// La souris qui avance d'un demi-point ne fait sauter aucun bord ni aucun logo, frontières comprises.
    func testEnLargeur_suiviContinu_frontieresComprises() {
        let rangee = rangee
        var precedentes: [PastilleEtendue]?
        for (pointeur, sous) in parcours(rangee) {
            let etendues = vague.etendre(rangee, pointeur: pointeur, sous: sous)
            defer { precedentes = etendues }
            guard let precedentes else { continue }
            for (rang, (etendue, avant)) in zip(etendues, precedentes).enumerated() {
                XCTAssertLessThan(abs(etendue.decalage - avant.decalage), 1, "pastille \(rang) à \(pointeur)")
                XCTAssertLessThan(abs(etendue.elargissement - avant.elargissement), 1, "pastille \(rang) à \(pointeur)")
                for (logo, ancien) in zip(etendue.logos, avant.logos) {
                    XCTAssertLessThan(abs(logo.midX - ancien.midX), 1, "logo de \(rang) à \(pointeur)")
                }
            }
        }
    }

    /// Les pastilles se poussent : aucune ne recouvre sa voisine, l'écart entre elles ne se resserre jamais ;
    /// les logos restent dans leur pastille sans se recouvrir.
    func testEnLargeur_aucunChevauchement() {
        let rangee = rangee
        for (pointeur, sous) in parcours(rangee, pas: 0.75) {
            let etendues = vague.etendre(rangee, pointeur: pointeur, sous: sous)
            let affichees = zip(rangee, etendues).map { bords($0, $1) }
            for (gauche, droite) in zip(affichees, affichees.dropFirst()) {
                XCTAssertGreaterThanOrEqual(droite.lowerBound - gauche.upperBound, 4 - 0.01, "écart à \(pointeur)")
            }
            // La pastille vide (2) n'a qu'une place de logo fictive, jamais dessinée.
            for (rang, etendue) in etendues.enumerated() where rang != 2 {
                for (indice, logo) in etendue.logos.enumerated() {
                    XCTAssertGreaterThanOrEqual(logo.minX, etendue.decalage - 0.01, "\(rang), \(pointeur)")
                    XCTAssertLessThanOrEqual(
                        logo.maxX,
                        etendue.decalage + rangee[rang].largeur + etendue.elargissement + 0.01,
                        "\(rang), \(pointeur)"
                    )
                    XCTAssertLessThanOrEqual(logo.maxY, 1 + taille + etendue.descente + 0.01, "\(pointeur)")
                    if indice > 0 {
                        XCTAssertGreaterThanOrEqual(logo.minX, etendue.logos[indice - 1].maxX - 0.01, "recouvrement")
                    }
                }
            }
        }
    }

    /// Le point sous la souris ne bouge pas : centre d'un logo (le plus grand, deux fois sa taille), bord
    /// d'une pastille.
    func testAncrage_lePointSousLaSourisNeBougePas() {
        let rangee = rangee
        for (indice, rang) in [(1, 0), (1, 1), (3, 0), (3, 2)] {
            let pointeur = centre(rangee[indice], rang)
            let etendues = vague.etendre(rangee, pointeur: pointeur, sous: indice)
            let logo = etendues[indice].logos[rang]
            XCTAssertEqual(rangee[indice].debut + logo.midX, pointeur, accuracy: 0.01, "pastille \(indice)")
            XCTAssertEqual(logo.width, 2 * taille, accuracy: 0.01)
            XCTAssertEqual(etendues[indice].logos.map(\.width).max(), logo.width)
        }
        let droite = vague.etendre(rangee, pointeur: rangee[1].fin, sous: 1)[1]
        XCTAssertEqual(bords(rangee[1], droite).upperBound, rangee[1].fin, accuracy: 0.01, "bord droit")
        let gauche = vague.etendre(rangee, pointeur: rangee[3].debut, sous: 3)[3]
        XCTAssertEqual(gauche.decalage, 0, accuracy: 0.01, "bord gauche")
    }

    /// Au milieu de la rangée, la souris peut aller d'une pastille à l'autre : les bouts de la rangée étirée ne
    /// bougent pas (le verre de la barre non plus) ; près d'un bout, ils suivent la souris, jamais au-delà de
    /// la place prévue de chaque côté de la fenêtre, qui sert en entier.
    func testBoutsImmobilesAuMilieu_etDansLaPlacePrevue() throws {
        let rangee = rangee
        let repos = try XCTUnwrap(VagueLoupe.repos(rangee))
        let (gauche, droite) = vague.debordements(rangee)
        XCTAssertEqual(gauche, vague.rayon / 2, accuracy: 0.01, "une demi-cloche de chaque côté")
        XCTAssertEqual(droite, vague.rayon / 2, accuracy: 0.01)
        var pris = (CGFloat(0), CGFloat(0))
        for (pointeur, sous) in parcours(rangee, pas: 0.25) {
            let etendues = vague.etendre(rangee, pointeur: pointeur, sous: sous)
            let debut = rangee[0].debut + etendues[0].decalage
            let fin = try XCTUnwrap(rangee.last).fin + (etendues.last.map { $0.decalage + $0.elargissement } ?? 0)
            if pointeur >= repos.lowerBound + vague.rayon, pointeur <= repos.upperBound - vague.rayon {
                XCTAssertEqual(debut, repos.lowerBound - gauche, accuracy: 0.01, "bout gauche immobile (\(pointeur))")
                XCTAssertEqual(fin, repos.upperBound + droite, accuracy: 0.01, "bout droit immobile (\(pointeur))")
            }
            XCTAssertGreaterThanOrEqual(debut, repos.lowerBound - gauche - 0.5, "\(pointeur)")
            XCTAssertLessThanOrEqual(fin, repos.upperBound + droite + 0.5, "\(pointeur)")
            pris = (max(pris.0, repos.lowerBound - debut), max(pris.1, fin - repos.upperBound))
        }
        XCTAssertEqual(pris.0, gauche, accuracy: 0.5, "toute la place à gauche sert")
        XCTAssertEqual(pris.1, droite, accuracy: 0.5, "toute la place à droite sert")
    }

    /// La place prévue suffit aussi pour une pastille seule, un groupe soudé, des logos qui se chevauchent
    /// au repos (séparés une fois agrandis) ou espacés irrégulièrement.
    func testDebordements_laRangeeEtireeNenSortJamais() throws {
        let groupe = pastille(0, logos: 8, blocs: Array(repeating: 2, count: 8))
        let negatif = VagueLoupe(loupe: Loupe(), taille: taille, ecart: -5, haut: 1)
        let chevauches = PastilleVague(debut: 0, largeur: 200, logos: (0 ..< 8).map { debutLogos + CGFloat($0) * 21 })
        let irreguliers = PastilleVague(debut: 0, largeur: 160, logos: [0, 30, 45, 90, 120])
        let cas: [(String, (VagueLoupe, [PastilleVague]))] = [
            ("pastille seule", (vague, [pastille(0, logos: 4)])),
            ("grand groupe", (vague, [pastille(0, logos: 0), PastilleVague(
                debut: 30,
                largeur: groupe.largeur,
                logos: groupe.logos,
                blocs: groupe.blocs
            )])),
            ("écart négatif", (negatif, [chevauches])),
            ("logos irréguliers", (vague, [irreguliers, pastille(164, logos: 1)])),
        ]
        for (nom, (vague, rangee)) in cas {
            let repos = try XCTUnwrap(VagueLoupe.repos(rangee))
            let (gauche, droite) = vague.debordements(rangee)
            for (pointeur, sous) in parcours(rangee, pas: 0.25) {
                let etendues = vague.etendre(rangee, pointeur: pointeur, sous: sous)
                let affichees = zip(rangee, etendues).map { bords($0, $1) }
                let debut = affichees.map(\.lowerBound).min() ?? 0
                let fin = affichees.map(\.upperBound).max() ?? 0
                XCTAssertGreaterThanOrEqual(debut, repos.lowerBound - gauche - 0.5, "\(nom), \(pointeur)")
                XCTAssertLessThanOrEqual(fin, repos.upperBound + droite + 0.5, "\(nom), \(pointeur)")
            }
        }
    }

    /// Des logos qui se chevauchent au repos se séparent sous la souris, sans se recouvrir.
    func testLogosChevauches_separesSousLaSouris() {
        let negatif = VagueLoupe(loupe: Loupe(), taille: taille, ecart: -5, haut: 1)
        let chevauches = PastilleVague(debut: 0, largeur: 200, logos: (0 ..< 8).map { debutLogos + CGFloat($0) * 21 })
        let pointeur = chevauches.debut + chevauches.logos[4] + taille / 2
        let logos = negatif.etendre([chevauches], pointeur: pointeur, sous: 0)[0].logos
        for rang in 3 ... 5 {
            XCTAssertGreaterThanOrEqual(logos[rang + 1].minX, logos[rang].maxX - 0.01, "logos \(rang) et \(rang + 1)")
        }
    }

    /// Dans une fenêtre plus étroite que la rangée étirée (bord de l'écran), elle s'étire moins et y tient.
    func testLaRangeeEtireeResteDansLaFenetre() throws {
        let rangee = rangee
        let repos = try XCTUnwrap(VagueLoupe.repos(rangee))
        for serree in [repos.lowerBound - 10 ... repos.upperBound + 60, repos.lowerBound ... repos.upperBound + 5] {
            for (pointeur, sous) in parcours(rangee, pas: 3) {
                let etendues = vague.etendre(rangee, pointeur: pointeur, sous: sous, limite: serree)
                let affichees = zip(rangee, etendues).map { bords($0, $1) }
                XCTAssertGreaterThanOrEqual(affichees.first?.lowerBound ?? 0, serree.lowerBound - 0.01, "\(pointeur)")
                XCTAssertLessThanOrEqual(affichees.last?.upperBound ?? 0, serree.upperBound + 0.01, "\(pointeur)")
            }
        }
        let juste = repos.lowerBound - 10 ... repos.upperBound + 10
        let auMilieu = vague.etendre(rangee, pointeur: centre(rangee[3], 1), sous: 3, limite: juste)
        XCTAssertGreaterThan(auMilieu[3].elargissement, 0, "elle s'étire encore un peu")
        XCTAssertLessThan(auMilieu[3].logos[1].width, 2 * taille, "moins grossie")
        // Elle descend de ce que grossit le logo sous la souris, sans bande vide sous ses logos.
        XCTAssertEqual(auMilieu[3].descente, auMilieu[3].logos[1].height - taille, accuracy: 0.01, "descend d'autant")
        let sansPlace = vague.etendre(rangee, pointeur: centre(rangee[3], 1), sous: 3, limite: repos)
        XCTAssertEqual(sansPlace[3].elargissement, 0, "sans place, elle ne s'étire pas")
        XCTAssertEqual(sansPlace[3].descente, 0, accuracy: 0.01, "ni ne descend")
        XCTAssertEqual(sansPlace[3].logos.map(\.width), [taille, taille, taille], "logos au repos")
    }

    // MARK: Pastille

    /// Une pastille vide grossit comme si elle avait un logo : au milieu de sa place quand elle n'a que son
    /// numéro, après le numéro quand elle a la place d'un logo (« Pastilles vides »).
    func testPastilleVide_zoomeeCommeUnLogo() {
        let numeroSeul = pastille(0, logos: 0)
        XCTAssertEqual(numeroSeul.logos, [0], "place fictive au milieu")
        let auMilieu = vague.etendre([numeroSeul], pointeur: 13, sous: 0)[0]
        XCTAssertGreaterThan(auMilieu.elargissement, 0)
        XCTAssertEqual(auMilieu.decalage, -auMilieu.elargissement / 2, accuracy: 0.01, "des deux côtés de la souris")
        XCTAssertEqual(auMilieu.logos.first?.width ?? 0, 2 * taille, accuracy: 0.01)
        let largeurConfort = debutLogos + taille + finPastille
        let confort = PastilleVague.pastille(
            debut: 0,
            largeur: largeurConfort,
            logos: [],
            debutLogos: debutLogos,
            taille: taille
        )
        XCTAssertEqual(confort.logos, [debutLogos], "à la place du premier logo")
        let unLogo = PastilleVague(debut: 0, largeur: largeurConfort, logos: [debutLogos])
        for pointeur in stride(from: -20, through: largeurConfort + 20, by: 7) {
            XCTAssertEqual(
                vague.etendre([confort], pointeur: pointeur, sous: 0),
                vague.etendre([unLogo], pointeur: pointeur, sous: 0)
            )
        }
    }

    /// Loupe sur une seule pastille : les autres restent rigides, poussées par elle ; sous la souris, une autre
    /// garde ses logos au repos et descend seulement.
    func testPastilleInactive_rigide_descendSeulement() {
        var rangee = rangee
        for rang in [0, 1, 2, 4] {
            rangee[rang].active = false
        }
        let survolee = vague.etendre(rangee, pointeur: rangee[4].debut + 1, sous: 4)[4]
        XCTAssertEqual(survolee.descente, taille, accuracy: 0.01, "mise en valeur sous la souris")
        XCTAssertEqual(survolee.proximite, 1)
        XCTAssertEqual(survolee.elargissement, 0, "rigide")
        XCTAssertEqual(survolee.logos.map(\.width), [taille, taille, taille])
        let pointeur = centre(rangee[3], 0)
        let etendues = vague.etendre(rangee, pointeur: pointeur, sous: 3)
        XCTAssertGreaterThan(etendues[3].elargissement, 0)
        for rang in [0, 1, 2, 4] {
            XCTAssertEqual(etendues[rang].elargissement, 0, "pastille \(rang) rigide")
        }
        XCTAssertLessThan(etendues[2].decalage, 0, "poussée vers la gauche")
        XCTAssertGreaterThan(etendues[4].decalage, 0, "poussée vers la droite")
        XCTAssertTrue(vague.etendre(rangee, pointeur: centre(rangee[1], 0), sous: 1).allSatisfy {
            $0.decalage == 0 && $0.elargissement == 0
        }, "loin de la pastille où elle agit, rien ne bouge")
    }

    /// La pastille tenue (aperçus ouverts sous elle) reste étendue vers le bas, logos au repos, la souris
    /// ailleurs ou nulle part ; sous la souris, elle grossit comme les autres.
    func testPastilleTenue_resteEtendue() {
        let rangee = rangee
        for sous in [nil, 3] {
            let tenue = vague
                .etendre(rangee, pointeur: centre(rangee[3], 1), sous: sous, tenue: 1, descenteTenue: 26)[1]
            XCTAssertEqual(tenue.descente, 26)
            XCTAssertEqual(tenue.logos.map(\.width), [taille, taille], "ses logos au repos")
            XCTAssertEqual(tenue.proximite, 0, "derrière la pastille sous la souris")
        }
        let seule = vague.etendre(rangee, pointeur: 0, sous: nil, tenue: 1, descenteTenue: 26)
        XCTAssertTrue(seule.enumerated().allSatisfy { $0.offset == 1 || $0.element.auRepos }, "les autres au repos")
        let survolee = vague.etendre(rangee, pointeur: centre(rangee[1], 0), sous: 1, tenue: 1, descenteTenue: 30)[1]
        XCTAssertEqual(survolee.descente, 30)
        XCTAssertGreaterThan(survolee.elargissement, 0)
    }

    /// Aperçus ouverts sous une pastille, une autre sous la souris s'étire en largeur sans descendre
    /// ni grossir ses logos (deux pastilles descendues se toucheraient, et l'on ne pourrait pas l'atteindre).
    func testPastilleTenue_uneAutreSousLaSouris_neDescendPas() {
        let rangee = rangee
        let etendues = vague.etendre(rangee, pointeur: centre(rangee[3], 1), sous: 3, tenue: 1, descenteTenue: 26)
        XCTAssertEqual(etendues[1].descente, 26, "la tenue reste descendue")
        XCTAssertEqual(etendues[3].descente, 0, "la survolée ne descend pas")
        XCTAssertEqual(etendues[3].logos.map(\.width), [taille, taille, taille], "ni ne grossit ses logos")
        XCTAssertGreaterThan(etendues[3].elargissement, 0, "mais la rangée s'étire autour de la souris")
    }
}

// MARK: - Groupes et logos qui se chevauchent

extension VagueLoupeTests {
    /// Un groupe ne fait pas bouger les bouts de la rangée, la souris hors de lui (il s'étire en tout
    /// de ce que la cloche étirerait sa place) ; la souris sur lui, ils glissent un peu (le groupe s'étire d'un
    /// bloc, le point sous la souris ne bouge pas) : 2 pt pour un groupe de deux, 20 pour un groupe de huit.
    func testGroupe_boutsImmobilesHorsDuGroupe() throws {
        for nombre in [2, 4, 8] {
            var rangee = rangee
            rangee.insert(pastille(0, logos: nombre, blocs: Array(repeating: 7, count: nombre)), at: 2)
            var debut: CGFloat = 0
            for rang in rangee.indices {
                rangee[rang].debut = debut
                debut = rangee[rang].fin + 4
            }
            let repos = try XCTUnwrap(VagueLoupe.repos(rangee))
            let groupe = rangee[2]
            // Places de ses logos, jusqu'au milieu des écarts qui les bordent.
            let surLeGroupe = (groupe.debut + groupe.logos[0] - ecart / 2)
                ... (groupe.debut + (groupe.logos.last ?? 0) + taille + ecart / 2)
            for (pointeur, sous) in parcours(rangee, pas: 0.5)
                where pointeur >= repos.lowerBound + vague.rayon && pointeur <= repos.upperBound - vague.rayon
            {
                let etendues = vague.etendre(rangee, pointeur: pointeur, sous: sous)
                let fin = try XCTUnwrap(rangee.last).fin + (etendues.last.map { $0.decalage + $0.elargissement } ?? 0)
                let ecarts = (etendues[0].decalage + vague.rayon / 2, fin - repos.upperBound - vague.rayon / 2)
                let tolere = surLeGroupe.contains(pointeur) ? vague.rayon * 0.3 : 0.01
                XCTAssertEqual(ecarts.0, 0, accuracy: tolere, "groupe de \(nombre), bout gauche à \(pointeur)")
                XCTAssertEqual(ecarts.1, 0, accuracy: tolere, "groupe de \(nombre), bout droit à \(pointeur)")
            }
        }
    }

    /// Des logos qui se chevauchent au repos, groupés ou non, ne couvrent jamais le numéro de leur
    /// pastille, ni ce qui suit leur dernier logo (« +n », voisine), quelle que soit la souris : leurs bords
    /// extérieurs gardent leur distance du repos aux bords de la pastille étendue.
    func testLogosChevauches_neCouvrentNiLeNumeroNiLaVoisine() {
        var triple = Loupe()
        triple.agrandissementMax = 3
        struct Cas {
            var nom: String
            var vague: VagueLoupe
            var chargee: PastilleVague
        }
        let cas = [
            // 9 logos groupés au pas de 23 (moins que leur taille) dans 240 pt.
            Cas(nom: "groupe chevauché", vague: vague, chargee: PastilleVague(
                debut: 40,
                largeur: 240,
                logos: (0 ..< 9).map { debutLogos + CGFloat($0) * 23 },
                blocs: Array(repeating: 1, count: 9)
            )),
            // Marge des icônes négative, ×3, sans groupe.
            Cas(
                nom: "écart négatif ×3",
                vague: VagueLoupe(loupe: triple, taille: taille, ecart: -13, haut: 1),
                chargee: PastilleVague(
                    debut: 40,
                    largeur: 180,
                    logos: (0 ..< 10).map { debutLogos + CGFloat($0) * 13 }
                )
            ),
            // 14 logos montrés et un « +n » après eux.
            Cas(nom: "avec un « +n »", vague: vague, chargee: PastilleVague(
                debut: 40,
                largeur: 24 + 13 * 12 + 26 + 30,
                logos: (0 ..< 14).map { debutLogos + CGFloat($0) * 12 },
                blocs: Array(repeating: 3, count: 14)
            )),
        ]
        for essai in cas {
            verifierBordsExterieurs(essai.nom, essai.vague, essai.chargee)
        }
    }

    /// Les bords extérieurs des logos de `chargee`, entre deux voisines, gardent leur distance du repos aux bords
    /// de la pastille étendue, la souris n'importe où.
    private func verifierBordsExterieurs(_ nom: String, _ vague: VagueLoupe, _ chargee: PastilleVague) {
        let rangee = [pastille(0, logos: 1), chargee, pastille(chargee.fin + 4, logos: 2)]
        let premier = chargee.logos[0]
        let apresDernier = chargee.largeur - ((chargee.logos.last ?? 0) + taille)
        for (pointeur, sous) in parcours(rangee, pas: 0.5) {
            let etendue = vague.etendre(rangee, pointeur: pointeur, sous: sous)[1]
            let logos = etendue.logos
            XCTAssertGreaterThanOrEqual(
                logos.map(\.minX).min() ?? 0,
                etendue.decalage + premier - 0.01,
                "\(nom) : numéro couvert à \(pointeur)"
            )
            XCTAssertLessThanOrEqual(
                logos.map(\.maxX).max() ?? 0,
                etendue.decalage + chargee.largeur + etendue.elargissement - apresDernier + 0.01,
                "\(nom) : « +n » ou voisine couverts à \(pointeur)"
            )
        }
    }

    /// Les logos d'un groupe grossissent d'un bloc : même taille, et entre eux l'écart du repos.
    func testGroupeSoude_memeTaille_memesEcarts() {
        var rangee = rangee
        rangee[3] = pastille(rangee[3].debut, logos: 3, blocs: [nil, 4, 4])
        let logos = vague.etendre(rangee, pointeur: centre(rangee[3], 0), sous: 3)[3].logos
        XCTAssertEqual(logos[1].width, logos[2].width, accuracy: 0.01)
        XCTAssertLessThan(logos[1].width, logos[0].width, "plus loin de la souris")
        XCTAssertGreaterThan(logos[1].width, taille, "grossis")
        XCTAssertEqual(logos[2].minX - logos[1].maxX, ecart, accuracy: 0.01, "écart du repos gardé")
        XCTAssertGreaterThan(logos[1].minX - logos[0].maxX, ecart, "hors du groupe, la rangée s'étire")
    }

    /// Sur le « + », sans pastille sous la souris : la rangée reste étirée autour d'elle comme sur une pastille (la
    /// loupe est continue en largeur), mais rien ne descend et aucun logo ne grossit.
    func testEtiree_sansPastilleSousLaSouris_laRangeeSEtireSansDescente() {
        let rangee = rangee
        // Dans l'écart entre la deuxième et la troisième pastille, là où un « + » se met.
        let pointeur = (rangee[1].fin + rangee[2].debut) / 2
        let etiree = vague.etendre(rangee, pointeur: pointeur, sous: nil, etiree: true)
        let survolee = vague.etendre(rangee, pointeur: pointeur, sous: 1)
        for (rang, (etendue, reference)) in zip(etiree, survolee).enumerated() {
            XCTAssertEqual(etendue.decalage, reference.decalage, accuracy: 0.01, "pastille \(rang) : même étirement")
            XCTAssertEqual(etendue.elargissement, reference.elargissement, accuracy: 0.01, "pastille \(rang)")
            XCTAssertEqual(etendue.descente, 0, "pastille \(rang) : rien ne descend")
            XCTAssertEqual(etendue.logos.map(\.width), rangee[rang].logos.map { _ in taille }, "logos au repos")
        }
        XCTAssertTrue(etiree.contains { !$0.auRepos }, "la rangée est étirée")
        XCTAssertTrue(vague.etendre(rangee, pointeur: pointeur, sous: nil).allSatisfy(\.auRepos), "sinon, au repos")
    }
}
