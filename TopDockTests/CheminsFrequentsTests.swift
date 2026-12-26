import XCTest
@testable import TopDock

/// Chemins appelés à chaque mouvement de souris ou à chaque passage du filet (2 s) : lectures de
/// SkyLight, de CGWindowList et des noms d'apps comptées dans les doublures.
@MainActor
final class CheminsFrequentsTests: BancGroupes {
    private struct Comptes: Equatable, CustomStringConvertible {
        var espaces = 0
        var decrire = 0
        var affichees = 0
        var titres = 0
        var bundles = 0
        var noms = 0

        var description: String {
            "espaces \(espaces), decrire \(decrire), affichées \(affichees), titres \(titres), "
                + "bundles \(bundles), noms \(noms)"
        }
    }

    private func comptes(_ mt: Montage) -> Comptes {
        let autres = mt.fenetres.autresLectures
        return Comptes(
            espaces: mt.espaces.lectures,
            decrire: mt.fenetres.lectures,
            affichees: autres.affichees,
            titres: autres.titres,
            bundles: autres.bundles,
            noms: mt.actions.lecturesNom
        )
    }

    /// Lectures faites par `action`.
    private func lectures(_ mt: Montage, _ action: () -> Void) -> Comptes {
        let debut = comptes(mt)
        action()
        let fin = comptes(mt)
        return Comptes(
            espaces: fin.espaces - debut.espaces,
            decrire: fin.decrire - debut.decrire,
            affichees: fin.affichees - debut.affichees,
            titres: fin.titres - debut.titres,
            bundles: fin.bundles - debut.bundles,
            noms: fin.noms - debut.noms
        )
    }

    /// Groupe de trois fenêtres, dont une réduite (absente de l'index, vivante dans CGWindowList).
    private func monterAvecGroupe() throws -> Montage {
        let mt = try monterGroupes()
        mt.fenetres.descriptions = [Fabrique.description(99, pid: 9)]
        mt.fenetres.bundles = [9: "app.reduite"]
        try grouper([f10, f20, Fenetre(id: 99, pid: 9, bundle: "app.reduite")])
        mt.barres.rafraichir(force: true)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    func testFiletDesBarres_rienNEstRelu() throws {
        let mt = try monterAvecGroupe()
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20, 99], "la fenêtre réduite est gardée")
        let lu = lectures(mt) {
            for _ in 0 ..< 5 {
                mt.barres.rafraichir()
            }
        }
        // Une lecture des bureaux par passage ; le nom de l'app de la fenêtre réduite seulement (fin
        // d'une app non vue). Ni CGWindowList ni bundle.
        XCTAssertEqual(lu, Comptes(espaces: 5, noms: 5), "\(lu)")
    }

    func testFiletDesBarres_appQuitteeSansFinVue_retireeQuandMeme() throws {
        let mt = try monterAvecGroupe()
        mt.barres.rafraichir()
        mt.actions.appsQuittees = [9]
        mt.barres.rafraichir()
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20])
    }

    func testRetraitParLeCheminRapide_sansRelireCGWindowList() throws {
        let mt = try monterAvecGroupe()
        mt.barres.rafraichir()
        mt.actions.appsQuittees = [9]
        let lu = lectures(mt) { mt.barres.rafraichir() }
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20], "app de la fenêtre réduite quittée : retirée")
        XCTAssertEqual(lu.decrire + lu.bundles, 0, "\(lu)")
        // Ensuite, plus rien d'absent : plus aucun nom lu.
        let ensuite = lectures(mt) { mt.barres.rafraichir() }
        XCTAssertEqual(ensuite.noms + ensuite.decrire, 0, "\(ensuite)")
    }

    func testCapturesGardees_uneFoisParChangementDeLIndex() {
        let captures = CapturesComptees()
        let mt = Montage(captures: captures)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [1: [f10, f11]]
        mt.barres.rafraichir(force: true)
        let avant = captures.gardes.count
        for _ in 0 ..< 5 {
            mt.barres.rafraichir()
        }
        XCTAssertEqual(captures.gardes.count, avant, "index inchangé : rien n'est refait")
        mt.index.fenetresParBureau = [1: [f10]]
        mt.barres.rafraichir()
        XCTAssertEqual(captures.gardes.count, avant + 1)
        XCTAssertEqual(captures.gardes.last, [10])
    }

    func testIndexChange_groupesRevérifies() throws {
        let mt = try monterAvecGroupe()
        mt.index.fenetresParBureau[2] = []
        mt.barres.rafraichir()
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 99], "fenêtre 20 fermée : retirée")
    }

    func testTriParApp_unNomParApp() throws {
        let mt = try monterAvecGroupe()
        var reglages = mt.barres.reglages
        reglages.ordreLogos = .parApp
        mt.barres.reglages = reglages
        let lu = lectures(mt) {
            for _ in 0 ..< 5 {
                mt.barres.rafraichir(force: true)
            }
        }
        // Fenêtre réduite : son nom à chaque coloration ; les apps des logos : plus jamais relues.
        XCTAssertEqual(lu.noms, 5, "\(lu)")
        XCTAssertEqual(lu.espaces, 5)
    }

    func testEntreesEtMouvements_lecturesBornees() throws {
        let mt = try monterAvecGroupe()
        let vue = try vue(mt)
        let entrees = lectures(mt) {
            for index in [0, 1, 2, 0] {
                mt.barres.entrer(identifiant: "A", index: index)
            }
        }
        // Le bureau de départ, lu une fois ; les entrées reprennent les bureaux gardés pour le survol (`EspacesSurvol`,
        // posés par la dernière redisposition) : pendant la loupe, une lecture attendrait le serveur de fenêtres.
        XCTAssertEqual(entrees, Comptes(espaces: 1, noms: 4), "\(entrees)")
        let coloriages = vue.coloriagesBulle
        let souris = lectures(mt) {
            for pas in 0 ..< 200 {
                vue.suivre(depuisLaBarre: CGFloat(pas % 50) * 2, y: 10)
            }
        }
        // Quatre passages sur trois logos : un coloriage par changement de titre, pas un par mouvement.
        XCTAssertLessThanOrEqual(
            vue.coloriagesBulle - coloriages,
            12,
            "bulle recolorée au changement de titre seulement"
        )
        // 200 mouvements : un titre par fenêtre survolée (gardé pendant la loupe), les bureaux à chaque
        // changement de pastille seulement.
        XCTAssertLessThanOrEqual(souris.titres, 3, "\(souris)")
        XCTAssertLessThanOrEqual(souris.noms, 3 + souris.espaces, "\(souris)")
        XCTAssertLessThanOrEqual(souris.espaces, 8, "\(souris)")
        XCTAssertEqual(souris.decrire + souris.affichees + souris.bundles, 0, "\(souris)")
    }

    // MARK: - Noms des apps

    func testNomsApps_unParProcessus_relusSiLeBundleChange() {
        var noms = NomsApps()
        var lus = 0
        let lire: (pid_t) -> String? = { pid in
            lus += 1
            return "App \(pid)"
        }
        XCTAssertEqual(noms.nom(Fenetre(id: 1, pid: 4, bundle: "a"), lire: lire), "App 4")
        XCTAssertEqual(noms.nom(Fenetre(id: 2, pid: 4, bundle: "a"), lire: lire), "App 4")
        XCTAssertEqual(lus, 1)
        _ = noms.nom(Fenetre(id: 3, pid: 4, bundle: "autre"), lire: lire)
        XCTAssertEqual(lus, 2, "numéro de processus repris par une autre app : relu")
        XCTAssertEqual(noms.nom(Fenetre(id: 4, pid: 5, bundle: "b"), lire: { _ in nil }), "b")
        // Pas gardée par processus ; son paquet introuvable l'est, jusqu'au prochain changement des fenêtres.
        XCTAssertEqual(noms.nombre, 2, "une app sans nom n'est pas gardée")
        noms.garder([])
        XCTAssertEqual(noms.nombre, 0)
    }

    func testNomsApps_borne() {
        var noms = NomsApps()
        for pid in 0 ..< pid_t(NomsApps.maximum * 3) {
            _ = noms.nom(Fenetre(id: 1, pid: pid, bundle: "a"), lire: { _ in "A" })
        }
        XCTAssertLessThanOrEqual(noms.nombre, NomsApps.maximum)
    }

    // MARK: - Table des groupes

    func testTableDesGroupes_suitChaqueChangement() throws {
        var etat = EtatGroupes()
        let premier = try XCTUnwrap(etat.creer([f10, f11]))
        let second = try XCTUnwrap(etat.creer([f12, f20]))
        XCTAssertEqual(etat.groupeDe, [10: premier.id, 11: premier.id, 12: second.id, 20: second.id])
        XCTAssertEqual(etat.groupe(de: 12)?.id, second.id)
        _ = etat.retirer([12])
        XCTAssertNil(etat.groupe(de: 20), "groupe réduit à une fenêtre : dissous")
        XCTAssertEqual(etat.groupeDe.keys.sorted(), [10, 11])
        let relu = try XCTUnwrap(EtatGroupes.decoder(XCTUnwrap(etat.encoder())))
        XCTAssertEqual(relu.groupeDe, etat.groupeDe, "table refaite à la lecture des réglages")
        _ = etat.dissoudre(premier.id)
        XCTAssertTrue(etat.groupeDe.isEmpty)
    }

    func testTableDesGroupes_ajouterGrouperNettoyerRenommer() throws {
        var etat = EtatGroupes()
        var dissous: [String] = []
        let f30 = Fenetre(id: 30, pid: 8, bundle: "app.e")
        let premier = try XCTUnwrap(etat.creer([f10, f11]))
        let second = try XCTUnwrap(etat.creer([f12, f20, f70]))
        etat.ajouter([MembreGroupe(f30)], a: premier.id, dissous: &dissous)
        XCTAssertEqual(etat.groupeDe[30], premier.id, "ajoutée")
        // f12 passe du second groupe au premier (absorbant : il contient déjà 10, 11 et 30).
        _ = etat.grouper([f10, f11, f30, f12].map { MembreGroupe($0) }, dissous: &dissous)
        XCTAssertEqual(etat.groupeDe[12], premier.id, "déplacée d'un groupe à l'autre")
        XCTAssertEqual(etat.groupeDe[20], second.id)
        etat.nettoyer { $0.id != 20 }
        XCTAssertNil(etat.groupeDe[20], "fenêtre disparue")
        XCTAssertNil(etat.groupeDe[70], "son groupe réduit à une fenêtre : dissous")
        let avant = etat.groupeDe
        XCTAssertTrue(etat.renommer(premier.id, en: "Travail"))
        XCTAssertEqual(etat.groupeDe, avant, "renommer ne change pas la table")
        XCTAssertEqual(etat.groupe(de: 12)?.nom, "Travail")
        XCTAssertEqual(etat.groupeDe.keys.sorted(), [10, 11, 12, 30])
    }
}

/// Captures qui ne font que compter `garder`.
@MainActor
final class CapturesComptees: CapturesFenetres {
    private(set) var gardes: [Set<CGWindowID>] = []
    var refusee: (() -> Void)?
    let suspendues = false
    var echelleMiniatures: CGFloat = 1

    func verifierAutorisation() -> Bool {
        false
    }

    func connue(_: CGWindowID, qualite _: QualiteCapture) -> CaptureFenetre? {
        nil
    }

    func demander(_: [DemandeCapture], qualite _: QualiteCapture) {}

    func garder(_ fenetres: Set<CGWindowID>) {
        gardes.append(fenetres)
    }

    func terminer() {}
}
