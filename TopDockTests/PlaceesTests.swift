import XCTest
@testable import TopDock

/// Icônes placées : donnée gardée, montrée sans doublon, clic, groupe, ordre d'importance.
@MainActor
final class PlaceesTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()
    private let groupes = Groupes(memoire: nil)

    func testDonnees_placerRetirer_relues() {
        var gardees: [String: Data] = [:]
        var memoire = DonneesApps.Memoire.aucune
        memoire.lireDonnees = { gardees[$0] }
        memoire.ecrireDonnees = { gardees[$0] = $1 }
        let apps = DonneesApps(memoire: memoire)
        let ici = IconePlacee(bundle: "com.x", lieu: .bureau(ecran: "A", numero: 2))
        let groupe = IconePlacee(bundle: "com.x", lieu: .groupe(UUID()))
        apps.placer(ici)
        apps.placer(ici)
        apps.placer(groupe)
        XCTAssertEqual(apps.placees, [ici, groupe], "une app en plusieurs lieux, sans doublon")
        XCTAssertEqual(DonneesApps(memoire: memoire).placees, [ici, groupe], "relues au lancement suivant")
        apps.retirer(ici)
        XCTAssertEqual(apps.placees, [groupe])
        apps.oublierPlacees()
        XCTAssertNil(gardees[DonneesApps.clePlacees])
        let premier = ContenuPastille.idPlacee(ici)
        XCTAssertEqual(premier, ContenuPastille.idPlacee(ici))
        XCTAssertNotEqual(premier, ContenuPastille.idPlacee(groupe))
        XCTAssertGreaterThanOrEqual(premier, ContenuPastille.premierIdPlacee)
        XCTAssertLessThan(premier, ContenuPastille.premierIdEtagere)
    }

    private func monter(_ placees: [IconePlacee]) -> Montage {
        let mt = Montage(groupes: groupes, apps: donnees, appsOuvertes: source)
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a"), Fenetre(id: 11, pid: 5, bundle: "app.b")],
            2: [Fenetre(id: 20, pid: 6, bundle: "app.c")],
        ]
        for icone in placees {
            donnees.placer(icone)
        }
        mt.barres.rafraichir(force: true)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func contenu(_ mt: Montage, _ rang: Int) -> ContenuPastille? {
        mt.barres.barres["A"]?.contenus[safe: rang]
    }

    func testSurLeBureau_iconeSansFenetre_fusionneeAvecUneFenetre() throws {
        let mt = monter([
            IconePlacee(bundle: "com.x", lieu: .bureau(ecran: "A", numero: 2)),
            IconePlacee(bundle: "app.a", lieu: .bureau(ecran: "A", numero: 1)),
        ])
        XCTAssertEqual(contenu(mt, 0)?.fenetres.map(\.id), [10, 11], "app.a y a une fenêtre : une seule icône")
        let deux = try XCTUnwrap(contenu(mt, 1))
        XCTAssertEqual(deux.fenetres.map(\.bundle), ["app.c", "com.x"], "à la fin dans l'ordre récent")
        XCTAssertEqual(deux.placees.values.map(\.bundle), ["com.x"])
        XCTAssertTrue(deux.placeesOuvertes.isEmpty, "com.x est éteinte")
        XCTAssertTrue(mt.barres.lignePlacees().contains("com.x sur A bureau 2"))
        let placee = try XCTUnwrap(deux.placees.keys.first)
        XCTAssertFalse(mt.barres.descriptionLogos().contains { $0.contains("fenêtre \(placee) ") }, "pas de ligne Logo")
    }

    /// Le logo d'une icône placée porte un numéro de processus fictif : « Quitter » vise l'app ouverte, et
    /// n'est pas proposé pour une app éteinte.
    func testMenu_quitterLAppOuverte() throws {
        let mt = monter([IconePlacee(bundle: "com.x", lieu: .bureau(ecran: "A", numero: 1))])
        let un = try XCTUnwrap(contenu(mt, 0))
        let (id, icone) = try XCTUnwrap(un.placees.first)
        let fenetre = try XCTUnwrap(un.fenetres.first { $0.id == id })
        let eteinte = mt.barres.menuPlacee(icone, fenetre: fenetre, identifiant: "A", index: 0)
        XCTAssertFalse(eteinte.items.contains { $0.title.hasPrefix("Quitter") }, "éteinte : rien à quitter")

        source.apps = [AppOuverte(bundle: "com.x", pid: 77)]
        let ouverte = mt.barres.menuPlacee(icone, fenetre: fenetre, identifiant: "A", index: 0)
        let quitter = try XCTUnwrap(ouverte.items.first { $0.title.hasPrefix("Quitter") })
        XCTAssertEqual(ouverte.items.firstIndex(of: quitter), 3, "à part de « Ouvrir une fenêtre ici »")
        XCTAssertTrue(ouverte.items[2].isSeparatorItem)
        mt.barres.menus.choisir(quitter)
        XCTAssertEqual(mt.actions.quittees, [77])
    }

    func testClic_ouvreLAppSurSonBureau() throws {
        let mt = monter([IconePlacee(bundle: "com.x", lieu: .bureau(ecran: "A", numero: 1))])
        let un = try XCTUnwrap(contenu(mt, 0))
        let id = try XCTUnwrap(un.placees.keys.first)
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: id)
        XCTAssertEqual(source.ouvertes, ["com.x"], "éteinte : lancée")
        XCTAssertNil(mt.barres.prise(en: .zero), "une icône placée ne se glisse pas")
    }

    func testDansUnGroupe_dansSonFond_etLaNouvelleFenetreYEntre() throws {
        let mt = monter([])
        let groupe = try XCTUnwrap(groupes.creer([
            Fenetre(id: 10, pid: 4, bundle: "app.a"),
            Fenetre(id: 11, pid: 5, bundle: "app.b"),
        ]))
        donnees.placer(IconePlacee(bundle: "com.y", lieu: .groupe(groupe.id)))
        let un = try XCTUnwrap(contenu(mt, 0))
        let id = try XCTUnwrap(un.placees.keys.first)
        XCTAssertEqual(un.fenetres.map(\.id), [10, 11, id], "dans la suite du groupe")
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: id)
        XCTAssertNotNil(mt.barres.attentePlacee)
        mt.index.fenetresParBureau[1]?.append(Fenetre(id: 12, pid: 7, bundle: "com.y"))
        mt.barres.rafraichir(force: true)
        XCTAssertNil(mt.barres.attentePlacee)
        XCTAssertEqual(
            groupes.etat.groupe(id: groupe.id)?.ids.sorted(),
            [10, 11, 12],
            "la nouvelle fenêtre y est entrée"
        )
        XCTAssertTrue(contenu(mt, 0)?.placees.isEmpty == true, "l'app a maintenant une fenêtre dans le groupe")
    }

    func testIconesSeules_uneFois_etBureauxSeuls_rien() {
        let mt = monter([
            IconePlacee(bundle: "com.x", lieu: .bureau(ecran: "A", numero: 2)),
            IconePlacee(bundle: "com.x", lieu: .bureau(ecran: "A", numero: 3)),
        ])
        var reglages = mt.barres.reglages
        reglages.contenu = .iconesSeules
        mt.barres.reglages = reglages
        XCTAssertEqual(contenu(mt, 0)?.placees.count, 1, "sans doublon dans la rangée unique")
        reglages.contenu = .bureauxSeuls
        mt.barres.reglages = reglages
        XCTAssertTrue(mt.barres.barres["A"]?.contenus.allSatisfy(\.placees.isEmpty) == true)
    }

    func testCederPlacees_derriereLePlusN_etImportance() {
        var contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: [
            Fenetre(id: 1, pid: -1, bundle: "x"), Fenetre(id: 2, pid: 2, bundle: "b"), Fenetre(
                id: 3,
                pid: 3,
                bundle: "c"
            ),
        ])
        contenu.placees = [1: IconePlacee(bundle: "x", lieu: .bureau(ecran: "A", numero: 1))]
        let logos = DispositionLogos(positions: [0, 20], reste: 1, positionReste: 40)
        let disposition = DispositionBarre(
            x: 0, largeur: 80, pastilles: [DispositionPastille(x: 0, largeur: 80, logos: logos)], marge: 0
        )
        XCTAssertEqual(
            BarresController.cederPlacees([contenu], disposition: disposition)[0].fenetres.map(\.id),
            [2, 3, 1]
        )
        var reglages = Reglages.standard
        XCTAssertFalse(reglages.importanceActive.contains(.iconesPlacees), "sans icône placée")
        XCTAssertTrue(reglages.importanceActive(placees: true).contains(.iconesPlacees))
        XCTAssertTrue(reglages.placeesCedent)
        XCTAssertTrue(reglages.arbitragesImportance(placees: true).contains { $0.hasPrefix("Icônes placées après") })
        reglages.deplacerImportance(.iconesPlacees, vers: -1, placees: true)
        reglages.deplacerImportance(.iconesPlacees, vers: -1, placees: true)
        XCTAssertFalse(reglages.placeesCedent)
    }
}
