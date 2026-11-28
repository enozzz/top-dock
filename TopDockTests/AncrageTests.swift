import XCTest
@testable import TopDock

/// Règle « rien ne se dérobe sous le curseur » : propriété sur des dispositions tirées au hasard, puis
/// dans la barre pendant une révélation d'apps gardées.
final class AncrageTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    private func contenus(_ logos: [Int], depuis: CGWindowID = 1) -> [ContenuPastille] {
        var id = depuis
        return logos.enumerated().map { rang, nombre in
            let fenetres = (0 ..< nombre).map { _ in
                defer { id += 1 }
                return Fenetre(id: id, pid: 1, bundle: "app")
            }
            return ContenuPastille(bureau: UInt64(rang + 1), numero: rang + 1, fenetres: fenetres)
        }
    }

    /// Les mêmes pastilles, avec des logos ajoutés à la fin (comme une révélation) : les anciens gardent
    /// leur numéro.
    private func avecAjouts(_ avant: [ContenuPastille], ajouts: [Int]) -> [ContenuPastille] {
        var id: CGWindowID = 10000
        return zip(avant, ajouts).map { contenu, ajout in
            var plus = contenu
            plus.fenetres += (0 ..< ajout).map { _ in
                defer { id += 1 }
                return Fenetre(id: id, pid: 2, bundle: "garde")
            }
            return plus
        }
    }

    func testPropriete_lElementViseNeBougePas() throws {
        var generateur = GenerateurReproductible(graine: 42)
        var essais = 0
        var ancres = 0
        for _ in 0 ..< 600 {
            let nombre = Int.random(in: 1 ... 6, using: &generateur)
            let logos = (0 ..< nombre).map { _ in Int.random(in: 0 ... 7, using: &generateur) }
            let largeurEcran = CGFloat(Int.random(in: 1200 ... 2560, using: &generateur))
            let place = PlaceBarre(
                largeurEcran: largeurEcran,
                finMenus: CGFloat(Int.random(in: 100 ... 500, using: &generateur)),
                debutIcones: CGFloat(Int.random(in: 100 ... 500, using: &generateur))
            )
            guard let avant = parametres.disposer(logos: logos, place: place) else { continue }
            let anciens = contenus(logos)
            let ajouts = logos.map { _ in Int.random(in: 0 ... 3, using: &generateur) }
            let nouveaux = avecAjouts(anciens, ajouts: ajouts)
            let ancre = Int.random(in: 0 ..< nombre, using: &generateur)
            guard let apres = parametres.etendre(
                avant,
                logos: nouveaux.map(\.fenetres.count),
                ancre: ancre,
                largeurEcran: largeurEcran,
                boutonAjout: Bool.random(using: &generateur) ? Int.random(in: 0 ..< nombre, using: &generateur) : nil
            ) else { continue }
            let elementsAvant = Ancrage.elements(avant, contenus: anciens, tailleLogo: parametres.tailleLogo)
            guard let vise = elementsAvant.randomElement(using: &generateur) else { continue }
            let souris = vise.debut + vise.largeur * CGFloat.random(in: 0.05 ... 0.95, using: &generateur)
            guard let cible = Ancrage.cible(a: souris, dans: elementsAvant) else { continue }
            let ancree = Ancrage.ancrer(
                apres,
                contenus: nouveaux,
                avant: elementsAvant,
                souris: souris,
                cadre: Ancrage.Cadre(largeurEcran: largeurEcran, tailleLogo: parametres.tailleLogo)
            ).disposition
            essais += 1
            let bornee = ancree.x == 0 || ancree.x == max(0, largeurEcran - ancree.largeur)
            let arrivee = Ancrage.elements(ancree, contenus: nouveaux, tailleLogo: parametres.tailleLogo)
                .first { $0.cible == cible.cible }
            let element = try XCTUnwrap(arrivee, "l'élément visé existe encore")
            if !bornee || abs(element.debut - cible.debut) < 0.5 {
                XCTAssertEqual(element.debut, cible.debut, accuracy: 0.5, "\(cible.cible) visé")
                ancres += 1
            }
        }
        XCTAssertGreaterThan(essais, 300)
        XCTAssertGreaterThan(ancres, essais * 9 / 10, "presque toujours sans buter sur un bord")
    }

    func testCible_logoAvantPastille_etRienHorsDeLaBarre() {
        let disposition = DispositionBarre(
            x: 100,
            largeur: 120,
            pastilles: [DispositionPastille(
                x: 2,
                largeur: 100,
                logos: DispositionLogos(positions: [30, 55], reste: 0)
            )],
            marge: 0
        )
        let elements = Ancrage.elements(disposition, contenus: contenus([2]), tailleLogo: 20)
        XCTAssertEqual(Ancrage.cible(a: 140, dans: elements)?.cible, .logo(bureau: 1, fenetre: 1))
        XCTAssertEqual(Ancrage.cible(a: 110, dans: elements)?.cible, .pastille(1))
        XCTAssertNil(Ancrage.cible(a: 50, dans: elements))
    }

    /// Loupe ouverte : l'élément visé est celui que la souris survole (`vises`), pas celui qui est sous elle au repos.
    /// Ici, au repos, la souris est encore sur le « + » ; la loupe montre déjà la pastille, qui doit rester en place
    /// quand le « + » part au bout de la barre.
    func testVises_lElementViseEstCeluiQueLaSourisSurvole() {
        let pastille = DispositionPastille(x: 32, largeur: 100, logos: DispositionLogos(positions: [], reste: 0))
        let avant = DispositionBarre(
            x: 100,
            largeur: 135,
            pastilles: [pastille],
            marge: 0,
            boutonAjout: PlaceBoutonAjout(x: 3, largeur: 26, debutZone: 1.5, apres: 0)
        )
        var apres = avant
        apres.boutonAjout?.x = 135
        let contenus = contenus([0])
        let elementsAvant = Ancrage.elements(avant, contenus: contenus, tailleLogo: 20)
        let vises = [
            Ancrage.Element(cible: .plus(apres: 1), debut: 98, largeur: 24),
            Ancrage.Element(cible: .pastille(1), debut: 122, largeur: 112),
        ]
        let cadre = Ancrage.Cadre(largeurEcran: 2000, tailleLogo: 20)
        XCTAssertEqual(Ancrage.cible(a: 125, dans: elementsAvant)?.cible, .plus(apres: 1), "au repos, sur le « + »")
        let ancree = Ancrage.ancrer(
            apres,
            contenus: contenus,
            avant: elementsAvant,
            vises: vises,
            souris: 125,
            cadre: cadre
        )
        XCTAssertEqual(ancree.disposition.x, 100, "la pastille survolée ne bouge pas")
        XCTAssertEqual(ancree.reste, 0)
        let auRepos = Ancrage.ancrer(apres, contenus: contenus, avant: elementsAvant, souris: 125, cadre: cadre)
        XCTAssertEqual(auRepos.disposition.x, 0, "sans eux, la barre suivait le « + », jusqu'au bord de l'écran")
        XCTAssertEqual(auRepos.reste, 32)
    }

    /// La loupe montre la souris sur le « + » entre deux pastilles, qui part au bout
    /// de la barre. Ce n'est plus le même repère : la barre ne le suit pas, la pastille sous la souris au repos reste
    /// en place. Avant, elle allait jusqu'au bord de l'écran.
    func testPlusQuiPartSuivreDAutresBureaux_laPastilleAuReposResteEnPlace() {
        let logos = DispositionLogos(positions: [], reste: 0)
        let avant = DispositionBarre(
            x: 600,
            largeur: 234,
            pastilles: [
                DispositionPastille(x: 0, largeur: 100, logos: logos),
                DispositionPastille(x: 134, largeur: 100, logos: logos),
            ],
            marge: 0,
            boutonAjout: PlaceBoutonAjout(x: 104, largeur: 26, debutZone: 102, apres: 0)
        )
        var apres = avant
        apres.pastilles[1].x = 104
        apres.boutonAjout = PlaceBoutonAjout(x: 208, largeur: 26, debutZone: 206, apres: 1)
        let contenus = contenus([0, 0])
        let elementsAvant = Ancrage.elements(avant, contenus: contenus, tailleLogo: 20)
        // La rangée étirée : le « + » est poussé sous la souris, qui au repos est déjà sur la seconde pastille.
        let vises = [
            Ancrage.Element(cible: .pastille(1), debut: 590, largeur: 120),
            Ancrage.Element(cible: .plus(apres: 1), debut: 710, largeur: 30),
            Ancrage.Element(cible: .pastille(2), debut: 740, largeur: 120),
        ]
        XCTAssertEqual(Ancrage.cible(a: 736, dans: elementsAvant)?.cible, .pastille(2), "au repos, sur la seconde")
        let ancree = Ancrage.ancrer(
            apres,
            contenus: contenus,
            avant: elementsAvant,
            vises: vises,
            souris: 736,
            cadre: Ancrage.Cadre(largeurEcran: 2560, tailleLogo: 20)
        )
        XCTAssertEqual(ancree.disposition.x, 630, "la seconde pastille garde son abscisse")
        XCTAssertEqual(ancree.reste, 0)
        XCTAssertEqual(ancree.cible, .pastille(2), "c'est elle qui est tenue en place")
    }

    /// Le logo visé se ferme pendant le survol (⌘W) : rien à tenir en place, la barre ne bouge pas. Le logo voisin,
    /// sous la souris au repos (la loupe décale les logos), n'est pas pris pour repère : il se resserre dans sa
    /// pastille, et la barre glisserait d'autant.
    func testLogoViseQuiSeFerme_pasDeRepliSurSonVoisin() {
        let avant = DispositionBarre(
            x: 100,
            largeur: 100,
            pastilles: [DispositionPastille(
                x: 0,
                largeur: 100,
                logos: DispositionLogos(positions: [30, 55], reste: 0)
            )],
            marge: 0
        )
        var apres = avant
        apres.pastilles[0].logos = DispositionLogos(positions: [40], reste: 0)
        var restants = contenus([2])
        restants[0].fenetres.removeFirst()
        let elementsAvant = Ancrage.elements(avant, contenus: contenus([2]), tailleLogo: 20)
        XCTAssertEqual(Ancrage.cible(a: 160, dans: elementsAvant)?.cible, .logo(bureau: 1, fenetre: 2), "au repos")
        let vises = [
            Ancrage.Element(cible: .pastille(1), debut: 95, largeur: 110),
            Ancrage.Element(cible: .logo(bureau: 1, fenetre: 1), debut: 150, largeur: 24),
        ]
        let ancree = Ancrage.ancrer(
            apres,
            contenus: restants,
            avant: elementsAvant,
            vises: vises,
            souris: 160,
            cadre: Ancrage.Cadre(largeurEcran: 2560, tailleLogo: 20)
        )
        XCTAssertEqual(ancree.disposition.x, 100, "la barre reste en place")
        XCTAssertNil(ancree.reste)
        XCTAssertNil(ancree.cible)
    }
}

/// La règle dans la barre : révélation des apps gardées au survol de la barre, souris sur un logo.
@MainActor
final class AncrageBarreTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    func testRevelationAuSurvol_leLogoSousLaSourisNeBougePas() throws {
        let mt = Montage(apps: donnees, appsOuvertes: source)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau[1] = [
            Fenetre(id: 10, pid: 4, bundle: "app.a"),
            Fenetre(id: 11, pid: 5, bundle: "app.b"),
        ]
        var reglages = mt.barres.reglages
        reglages.gardeesCourant = .auSurvol
        reglages.extensionAuSurvol = false
        mt.barres.reglages = reglages
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "A", numero: 1)))
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let origine = mt.ecranA.cadre.minX
        let avant = try XCTUnwrap(vue.elementsAffiches(origineEcran: origine).first {
            $0.cible == .logo(bureau: 1, fenetre: 11)
        })
        // La souris sur le second logo, dans la barre.
        let cadre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        mt.ecrans.souris = CGPoint(x: origine + avant.debut + avant.largeur / 2, y: cadre.midY)
        mt.barres.entrer(identifiant: "A", index: 0)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.contenus[0].fenetres.count, 3, "l'app gardée est révélée")
        let apres = try XCTUnwrap(vue.elementsAffiches(origineEcran: origine).first {
            $0.cible == .logo(bureau: 1, fenetre: 11)
        })
        XCTAssertEqual(apres.debut, avant.debut, accuracy: 0.5, "le logo visé ne bouge pas")
        let ligne = try XCTUnwrap(mt.barres.suiviVise.lignes().first)
        XCTAssertTrue(ligne.hasPrefix("Visé (survol) A : ") && ligne.hasSuffix("déplacement max 0.5 pt"), ligne)
    }
}
