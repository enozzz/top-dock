import XCTest
@testable import TopDock

/// Ordre personnalisé : tri, fusion d'un ordre local, données gardées, place visée au glisser.
@MainActor
final class OrdreAppsTests: XCTestCase {
    private func fenetre(_ id: CGWindowID, _ bundle: String) -> Fenetre {
        Fenetre(id: id, pid: pid_t(id), bundle: bundle)
    }

    func testTrier_rangeesPuisNouvelles_memeAppCoteACote() {
        let fenetres = [fenetre(1, "c"), fenetre(2, "a"), fenetre(3, "x"), fenetre(4, "c"), fenetre(5, "b")]
        let triees = OrdreApps.trier(fenetres, ordre: ["a", "b", "c"])
        XCTAssertEqual(triees.map(\.id), [2, 5, 1, 4, 3], "x jamais rangée : à la fin ; les deux c côte à côte")
        XCTAssertEqual(
            OrdreApps.trier(fenetres, ordre: []).map(\.id),
            [1, 4, 2, 3, 5],
            "sans ordre : première fenêtre de chaque app"
        )
    }

    func testFusionner_blocALaPlaceDeLaPremiere() {
        XCTAssertEqual(OrdreApps.fusionner(local: ["c", "a"], dans: ["a", "b", "c", "d"]), ["c", "a", "b", "d"])
        XCTAssertEqual(OrdreApps.fusionner(local: ["b", "x"], dans: ["a", "b", "c"]), ["a", "b", "x", "c"])
        XCTAssertEqual(OrdreApps.fusionner(local: ["y", "x"], dans: ["a"]), ["a", "y", "x"], "rien de rangé : à la fin")
        XCTAssertEqual(OrdreApps.deplacer([1, 2, 3, 4], de: 3, a: 0), [4, 1, 2, 3])
        XCTAssertEqual(OrdreApps.deplacer([1, 2], de: 0, a: 5), [1, 2], "hors bornes : rien")
    }

    func testDonnees_gardeesEtObservees_oublierAPart() {
        var gardees: [String: [String]] = [:]
        let memoire = DonneesApps.Memoire(lire: { gardees[$0] }, ecrire: { gardees[$0] = $1 })
        let apps = DonneesApps(memoire: memoire)
        var changements = 0
        apps.observer { changements += 1 }
        apps.ranger(["b", "a", "b", ""])
        XCTAssertEqual(apps.ordre, ["b", "a"], "sans doublon ni vide")
        XCTAssertEqual(gardees[DonneesApps.cleOrdre], ["b", "a"])
        apps.ranger(["b", "a"])
        XCTAssertEqual(changements, 1, "inchangé : pas d'annonce")
        XCTAssertEqual(DonneesApps(memoire: memoire).ordre, ["b", "a"], "relu au lancement suivant")
        apps.oublierOrdre()
        XCTAssertTrue(apps.ordre.isEmpty)
        XCTAssertNil(gardees[DonneesApps.cleOrdre])
    }

    func testInsertion_milieuDUnLogoGroupe_bordsEtEspacesOuvrentUnePlace() {
        let centres: [CGFloat] = [10, 35, 60, 85]
        // Logo pris au rang 3 ; les autres sont aux places 0, 1, 2.
        XCTAssertEqual(ReordreGeste.insertion(pour: 84, centres: centres, actuelle: 3, demiLogo: 11), 3, "sur sa place")
        XCTAssertEqual(
            ReordreGeste.insertion(pour: 36, centres: centres, actuelle: 3, demiLogo: 11),
            3,
            "milieu d'un logo : grouper"
        )
        XCTAssertEqual(
            ReordreGeste.insertion(pour: 26, centres: centres, actuelle: 3, demiLogo: 11),
            1,
            "bord gauche du 2ᵉ"
        )
        XCTAssertEqual(
            ReordreGeste.insertion(pour: 1, centres: centres, actuelle: 3, demiLogo: 11),
            0,
            "avant le premier"
        )
        // Place ouverte au rang 0 : les autres sont aux places 1, 2, 3.
        XCTAssertEqual(
            ReordreGeste.insertion(pour: 72, centres: centres, actuelle: 0, demiLogo: 11),
            2,
            "entre le 2ᵉ et le 3ᵉ"
        )
    }
}

/// Réordonner en glissant, dans la barre (ordre personnalisé seulement).
@MainActor
final class BarresReordreTests: BancGeste {
    private let apps = DonneesApps()

    private func monterPersonnalise(_ ordre: Reglages.OrdreLogos = .personnalise) -> Montage {
        let mt = monter(apps: apps)
        var reglages = mt.barres.reglages
        reglages.ordreLogos = ordre
        mt.barres.reglages = reglages
        return mt
    }

    private func ids(_ mt: Montage) -> [CGWindowID] {
        mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id) ?? []
    }

    func testGlisserAvantLePremier_nouvelOrdrePourTousLesBureaux() throws {
        let mt = monterPersonnalise()
        XCTAssertEqual(ids(mt), [10, 11, 12])
        let depart = try logo(mt, "A", f12, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        // Cibles ouvertes : les logos ont glissé ; le bord gauche du premier ouvre la place 0.
        let premier = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.glisse, en: vers(premier, dx: -10))
        XCTAssertEqual(mt.barres.ligneReordre(), "Ordre (geste) : logo 12 du rang 2 vers le rang 0")
        relacher(vers(premier, dx: -10))
        XCTAssertEqual(apps.ordre, ["app.b", "app.a", "app.c"], "app.c, sur le bureau 2, déjà retenue")
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(ids(mt), [12, 10, 11])
        XCTAssertNil(mt.barres.ligneReordre(), "geste fini")
    }

    /// Une opération commencée pendant le geste n'empêche pas de ranger un logo dans sa pastille.
    func testPendantUneOperation_leNouvelOrdreEstGarde() async throws {
        let mt = monterPersonnalise()
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        let depart = try logo(mt, "A", f12, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let premier = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.glisse, en: vers(premier, dx: -10))
        rangement.immediat = false
        lancerFermeture(mt, 20, bureau: 2)
        await attendreQue("fermeture en cours") { self.rangement.enCours }
        relacher(vers(premier, dx: -10))
        XCTAssertEqual(ids(mt), [12, 10, 11])
        XCTAssertEqual(bips, 0)
        rangement.finir()
        await finRangement(mt)
        XCTAssertEqual(ids(mt), [12, 10, 11])
    }

    func testFenetreEntreDeuxAppsResteOuPosee_memeSousUnSurvol() throws {
        let mt = monterPersonnalise()
        // Survol en cours : la disposition est figée, le nouvel ordre doit quand même se voir.
        mt.barres.entrer(identifiant: "A", index: 0)
        let x = mt.barres.barres["A"]?.disposition?.x
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let dernier = try logo(mt, "A", f12, bureau: 1)
        _ = interception.simuler(.glisse, en: vers(dernier, dx: 10))
        relacher(vers(dernier, dx: 10))
        XCTAssertEqual(ids(mt), [11, 12, 10], "deux fenêtres d'une même app peuvent être séparées")
        XCTAssertEqual(mt.barres.barres["A"]?.disposition?.x, x, "la barre ne bouge pas sous la souris")
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(ids(mt), [11, 12, 10], "le rafraîchissement ne défait rien")
    }

    func testSansGlissement_ordreFigeNouvelleAppADroite() {
        let mt = monterPersonnalise()
        XCTAssertEqual(apps.ordre, ["app.a", "app.b", "app.c"], "retenu dès l'activation, sans rien glisser")
        // La plus récente passe devant dans l'index : rien ne bouge ; une nouvelle app vient à droite.
        let nouvelle = Fenetre(id: 13, pid: 9, bundle: "app.n")
        mt.index.fenetresParBureau[1] = [nouvelle, f12, f11, f10]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(ids(mt), [10, 11, 12, 13])
        XCTAssertEqual(apps.ordre, ["app.a", "app.b", "app.c", "app.n"])
    }

    func testAppSeuleSurSonBureau_laSuivanteVaADroite() {
        let mt = monterPersonnalise()
        mt.index.fenetresParBureau = [2: [f20], 1: [f10]]
        apps.oublierOrdre()
        mt.barres.rafraichir(force: true)
        let nouvelle = Fenetre(id: 13, pid: 9, bundle: "app.n")
        mt.index.fenetresParBureau[1] = [nouvelle, f10]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(ids(mt), [10, 13])
    }

    func testAutreOrdre_rienNeSEcarte() throws {
        let mt = monterPersonnalise(.recent)
        let depart = try logo(mt, "A", f12, bureau: 1)
        let premier = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6), vers(premier, dx: -10)])
        XCTAssertNil(mt.barres.ligneReordre())
        relacher(vers(premier, dx: -10))
        XCTAssertTrue(apps.ordre.isEmpty)
        XCTAssertEqual(ids(mt), [10, 11, 12])
    }
}

/// Réordonner un bloc : groupe, sélection, intérieur d'un groupe. Calculs purs.
final class ReordreBlocTests: XCTestCase {
    private let centres: [CGFloat] = [10, 35, 60, 85, 110]

    func testBloc_seDeplaceDUnePlaceEntiere() {
        // Bloc de deux au début ; les autres aux places 2, 3, 4.
        XCTAssertEqual(ReordreGeste.insertion(pour: 20, centres: centres, actuelle: 0, demiLogo: 0, taille: 2), 0)
        XCTAssertEqual(ReordreGeste.insertion(pour: 95, centres: centres, actuelle: 0, demiLogo: 0, taille: 2), 2)
        XCTAssertEqual(ReordreGeste.insertion(pour: 120, centres: centres, actuelle: 0, demiLogo: 0, taille: 2), 3)
    }

    func testPossibles_jamaisDansUnGroupe_saufPourUnDeSesLogos() {
        let groupe = UUID()
        let groupeDe: [CGWindowID: UUID] = [2: groupe, 3: groupe, 4: groupe]
        let seul = ReordreGeste.rangsPossibles(autres: [1, 2, 3, 4, 5], bloc: [6], groupeDe: groupeDe)
        XCTAssertEqual(seul.bornes, 0 ... 5)
        XCTAssertEqual(seul.interdits, [2, 3], "ni entre 2 et 3, ni entre 3 et 4")
        let dedans = ReordreGeste.rangsPossibles(autres: [1, 2, 4, 5], bloc: [3], groupeDe: groupeDe)
        XCTAssertEqual(dedans.bornes, 1 ... 3, "de part et d'autre des logos restés dans le groupe")
        XCTAssertTrue(dedans.interdits.isEmpty)
    }

    func testRangInterdit_laPlaceNeChangePas_borneRamenee() {
        let interdit = ReordreGeste.RangsPossibles(bornes: 0 ... 4, interdits: [2])
        func vise(_ x: CGFloat, _ possibles: ReordreGeste.RangsPossibles) -> Int {
            ReordreGeste.insertion(pour: x, centres: centres, actuelle: 4, demiLogo: 0, possibles: possibles)
        }
        XCTAssertEqual(vise(72, interdit), 3)
        XCTAssertEqual(vise(48, interdit), 3, "au bord du groupe, du côté d'où l'on vient")
        let bornes = ReordreGeste.RangsPossibles(bornes: 1 ... 3)
        XCTAssertEqual(vise(1, bornes), 1)
    }

    func testSurSonGroupe_auDelaDeLaMargeNon() {
        XCTAssertTrue(ReordreGeste.surSonGroupe(70, centres: centres, bornes: 0 ... 2, taille: 1))
        XCTAssertFalse(ReordreGeste.surSonGroupe(85, centres: centres, bornes: 0 ... 2, taille: 1))
    }

    func testTrier_fenetresPoseesSurLeursPlaces_nouvelleALaSienne() {
        func f(_ id: CGWindowID, _ bundle: String) -> Fenetre {
            Fenetre(id: id, pid: pid_t(id), bundle: bundle)
        }
        let fenetres = [f(1, "a"), f(2, "a"), f(3, "b"), f(4, "a")]
        XCTAssertEqual(
            OrdreApps.trier(fenetres, ordre: ["a", "b"], rangees: [3, 2, 1]).map(\.id),
            [3, 2, 4, 1],
            "4, jamais posée, garde sa place d'app ; 3, 2, 1 occupent les autres"
        )
    }
}

/// Réordonner un groupe, une sélection, l'intérieur d'un groupe, dans la barre.
@MainActor
final class BarresReordreBlocsTests: BancGroupes {
    private let apps = DonneesApps()

    private func monterPersonnalise() throws -> Montage {
        let mt = try monterGroupes(apps: apps)
        var reglages = mt.barres.reglages
        reglages.ordreLogos = .personnalise
        mt.barres.reglages = reglages
        return mt
    }

    private func ids(_ mt: Montage) -> [CGWindowID] {
        mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id) ?? []
    }

    private func deplacer(_ mt: Montage, _ pris: Fenetre, versLaGaucheDe autre: Fenetre) throws {
        let depart = try logo(mt, "A", pris, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let arrivee = try vers(logo(mt, "A", autre, bureau: 1), dx: -10)
        _ = interception.simuler(.glisse, en: arrivee)
        relacher(arrivee)
    }

    func testGroupe_seDeplaceToutEntier() throws {
        let mt = try monterPersonnalise()
        try grouper([f11, f12])
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(ids(mt), [10, 11, 12])
        try deplacer(mt, f12, versLaGaucheDe: f10)
        XCTAssertEqual(ids(mt), [11, 12, 10])
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(ids(mt), [11, 12, 10])
        XCTAssertEqual(groupes.etat.groupe(de: 11)?.ids.sorted(), [11, 12], "le groupe reste entier")
    }

    func testSelection_seDeplaceDUnBloc() throws {
        let mt = try monterPersonnalise()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        interception.modificateurs = []
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let arrivee = try vers(logo(mt, "A", f12, bureau: 1), dx: 10)
        _ = interception.simuler(.glisse, en: arrivee)
        relacher(arrivee)
        XCTAssertEqual(ids(mt), [12, 10, 11])
    }

    func testSelectionEparse_rassembleeSurSonRangDeDepart() throws {
        let mt = try monterPersonnalise()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        interception.modificateurs = []
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dx: 12, dy: 6)
        glisser([depart, arrivee])
        relacher(arrivee)
        XCTAssertEqual(ids(mt), [10, 12, 11])
    }

    func testPoubelle_puisAutreGlisser_repartDeZero() throws {
        let mt = try monterPersonnalise()
        let point = try glisserSur(mt, logo(mt, "A", f12, bureau: 1), .poubelle)
        relacher(point)
        XCTAssertNil(mt.barres.ligneReordre(), "plus rien du geste jeté")
    }

    func testOption_logoRangeDansSonGroupe() throws {
        let mt = try monterPersonnalise()
        try grouper([f10, f11, f12])
        mt.barres.rafraichir(force: true)
        modificateurs = .option
        try deplacer(mt, f12, versLaGaucheDe: f10)
        modificateurs = []
        XCTAssertEqual(ids(mt), [12, 10, 11])
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(ids(mt), [12, 10, 11], "gardé au rafraîchissement")
        XCTAssertEqual(groupes.etat.groupe(de: 12)?.ids.count, 3, "toujours dans son groupe")
    }
}
