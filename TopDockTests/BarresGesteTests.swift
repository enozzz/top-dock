import XCTest
@testable import TopDock

/// Glisser-déposer dans la barre, par l'interception : clic préservé, fantôme confiné à sa pastille,
/// cibles (dupliquer, cisaille, poubelle, autre logo), Échap, multi-écran, survol figé.
@MainActor
class BancGeste: XCTestCase {
    final class Horloge {
        var date = Date(timeIntervalSinceReferenceDate: 1000)
    }

    let interception = InterceptionFactice()
    let rangement = RangementFactice()
    let echap = EchapFactice()
    let attente = AttenteFactice()
    let horloge = Horloge()
    var annonces: [String] = []
    var bulles: [String] = []

    /// Bouton gauche selon NSEvent, et selon l'état HID (relevé : événements imités).
    var bouton = true
    var boutonHID = false
    var modificateurs: NSEvent.ModifierFlags = []
    /// Envoi de fenêtres sur un autre bureau, donné aux barres montées ensuite (`nil` : indisponible).
    var deplacement: DeplacementFactice?

    let f10 = Fenetre(id: 10, pid: 4, bundle: "app.a")
    let f11 = Fenetre(id: 11, pid: 4, bundle: "app.a")
    let f12 = Fenetre(id: 12, pid: 5, bundle: "app.b")
    let f20 = Fenetre(id: 20, pid: 6, bundle: "app.c")

    func monter(
        gestion: GestionBureauxFactice? = nil,
        menusApps: MenusAppsFactices? = nil,
        groupes: ServiceGroupes? = nil,
        apps: DonneesApps? = nil
    ) -> Montage {
        let depot = DependancesDepot(rangement: rangement, echap: echap)
        let mt = Montage(
            interception: interception,
            attente: attente,
            gestionBureaux: gestion,
            menusApps: menusApps,
            depot: depot,
            groupes: groupes,
            apps: apps,
            deplacement: deplacement
        )
        mt.index.fenetresParBureau = [1: [f10, f11, f12], 2: [f20], 3: []]
        mt.barres.rafraichir(force: true)
        let horloge = horloge
        mt.barres.horloge = { horloge.date }
        mt.barres.geste.annoncer = { [unowned self] in annonces.append($0) }
        mt.barres.geste.signaler = { [unowned self] in bulles.append($0.texte) }

        mt.barres.geste.boutonEnfonce = { [unowned self] in bouton }
        mt.barres.geste.boutonEnfonceHID = { [unowned self] in boutonHID }
        mt.barres.geste.modificateurs = { [unowned self] in modificateurs }
        mt.barres.publierZones()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    /// Sur le numéro de la pastille `index`, à gauche des logos (coordonnées du haut).
    func pastille(_ mt: Montage, _ ecran: String, _ index: Int) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres[ecran])
        let zones = barre.panel.vue.zonesPastilles
        XCTAssertLessThan(index, zones.count)
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + zones[index].minX + 10, y: origine.y + zones[index].midY)
    }

    /// Milieu du logo d'une fenêtre (coordonnées du haut).
    func logo(_ mt: Montage, _ ecran: String, _ fenetre: Fenetre, bureau: UInt64) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres[ecran])
        let cadre = try XCTUnwrap(barre.panel.vue.cadreLogo(fenetre.id, bureau: bureau))
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + cadre.midX, y: origine.y + cadre.midY)
    }

    func milieu(_ mt: Montage, _ ecran: String, _ index: Int) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres[ecran])
        let zone = barre.panel.vue.zonesPastilles[index]
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + zone.midX, y: origine.y + zone.midY)
    }

    /// Appui sur le premier point, puis glissements (l'horloge avance de 0,5 s : ce n'est pas un clic tremblé).
    @discardableResult
    func glisser(_ points: [CGPoint]) -> Bool {
        guard let premier = points.first else { return false }
        var avale = interception.simuler(.appui(.gauche), en: premier)
        horloge.date = horloge.date.addingTimeInterval(0.5)
        for point in points.dropFirst() {
            avale = interception.simuler(.glisse, en: point) && avale
        }
        return avale
    }

    /// Centre d'une cible ouverte par le geste en cours (coordonnées du haut).
    func cible(_ mt: Montage, _ genre: GenreCible) throws -> CGPoint {
        let zone = try XCTUnwrap(mt.barres.geste.geometrie?.cibles.first { $0.genre == genre }, "pas de \(genre)")
        return CGPoint(x: zone.cadre.midX, y: zone.cadre.midY)
    }

    /// Prend le logo en `depart`, franchit le seuil (les cibles s'ouvrent), puis va sur la cible.
    @discardableResult
    func glisserSur(_ mt: Montage, _ depart: CGPoint, _ genre: GenreCible) throws -> CGPoint {
        glisser([depart, vers(depart, dy: 6)])
        let point = try cible(mt, genre)
        _ = interception.simuler(.glisse, en: point)
        tenirSurLaCible(point)
        return point
    }

    /// Maintien sur une cible (poubelle, dupliquer, cisaille) : le curseur arrêté dessus 0,2 s (voie
    /// rapide, 0,15 s), puis un glissement sur place, qui l'arme.
    func tenirSurLaCible(_ point: CGPoint) {
        horloge.date = horloge.date.addingTimeInterval(0.2)
        _ = interception.simuler(.glisse, en: point)
    }

    /// Prend le logo en `depart`, va sur le logo d'une autre fenêtre de la pastille et s'y arrête le temps
    /// qu'il devienne cible (`arreter` faux : pas d'arrêt).
    @discardableResult
    func glisserSur(
        _ mt: Montage,
        _ depart: CGPoint,
        logo autre: Fenetre,
        bureau: UInt64,
        arreter: Bool = true
    ) async throws -> CGPoint {
        glisser([depart, vers(depart, dy: 6)])
        let point = try logo(mt, "A", autre, bureau: bureau)
        _ = interception.simuler(.glisse, en: point)
        if arreter {
            await attente.avancer(EtatGeste.arretSurLogo)
        }
        return point
    }

    func relacher(_ point: CGPoint) {
        _ = interception.simuler(.relache(.gauche), en: point)
    }

    func vers(_ point: CGPoint, dx: CGFloat = 0, dy: CGFloat = 0) -> CGPoint {
        CGPoint(x: point.x + dx, y: point.y + dy)
    }

    func ordre(_ mt: Montage, _ ecran: String = "A") -> [UInt64] {
        mt.barres.barres[ecran]?.panel.vue.ordre ?? []
    }

    func finRangement(_ mt: Montage) async {
        await attendreQue("rangement fini") { !mt.barres.operationEnCours }
    }

    /// Lance la fermeture d'une fenêtre (« Fermer 1 fenêtre » de la sélection) : avec
    /// `rangement.immediat = false`, l'opération reste en cours jusqu'à `rangement.finir()`.
    func lancerFermeture(_ mt: Montage, _ fenetre: CGWindowID = 10, bureau: UInt64 = 1, ecran: String = "A") {
        let choisie = SelectionBarre.FenetreChoisie(id: fenetre, bureau: bureau, ecran: ecran)
        mt.barres.fermerSelection([choisie], ecran: ecran)
    }
}

/// Clic préservé, réglages, pastilles (qui ne se glissent pas : emmenées de côté, c'est la barre qui suit,
/// `DeplacementBarreTests`).
@MainActor
final class BarresGesteTests: BancGeste {
    // MARK: - Clic

    func testClicSimple_traiteAuRelachement() throws {
        let mt = monter()
        let point = try pastille(mt, "A", 1)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        XCTAssertTrue(mt.demandes.isEmpty, "rien avant le relâchement")
        relacher(point)
        XCTAssertEqual(mt.demandes, [2], "le clic reste un clic")
        XCTAssertNil(mt.barres.geste.fantome)
        XCTAssertFalse(echap.active, "plus rien à surveiller")
    }

    func testPetitMouvement_resteUnClicAuPointDeLAppui() throws {
        let mt = monter()
        let point = try pastille(mt, "A", 2)
        glisser([point, vers(point, dx: 2, dy: 2)])
        XCTAssertFalse(mt.barres.gesteEnCours)
        relacher(vers(point, dx: 3))
        XCTAssertEqual(mt.demandes, [3])
    }

    func testClicTremble_surSaPastilleMoinsDe10pt_resteUnClic() throws {
        let mt = monter()
        let point = try pastille(mt, "A", 2)
        glisser([point, vers(point, dx: 6), vers(point, dx: 8)])
        XCTAssertNil(mt.barres.geste.fantome, "une pastille ne se glisse pas")
        relacher(vers(point, dx: 8))
        XCTAssertEqual(mt.demandes, [3], "lâché sur elle-même à 8 pt : un clic")
        XCTAssertNil(mt.barres.geste.fantome)
    }

    func testClicTremble_logoLacheAussitot_afficheSaFenetre() async throws {
        let mt = monter()
        let point = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.glisse, en: vers(point, dx: 12))
        relacher(vers(point, dx: 12))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "moins de 0,3 s : un clic sur le logo")
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    func testClicSurUnLogo_afficheLaFenetre() async throws {
        let mt = monter()
        let point = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        relacher(point)
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10])
    }

    func testClicDroit_inchange() throws {
        let mt = monter()
        var menus = 0
        mt.barres.ouvrirMenuContextuel = { _, _, _ in menus += 1 }
        _ = try interception.simuler(.appui(.droit), en: pastille(mt, "A", 0))
        XCTAssertEqual(menus, 1, "le menu s'ouvre dès l'appui")
    }

    func testReglageCoupe_clicDesLAppuiEtRienNeSeGlisse() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.glisserDeposer = false
        mt.barres.reglages = reglages
        XCTAssertFalse(mt.barres.depotDisponible)
        let point = try pastille(mt, "A", 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        XCTAssertEqual(mt.demandes, [2], "clic à l'appui, comme avant")
        _ = interception.simuler(.glisse, en: vers(point, dx: 30))
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertFalse(echap.active)
    }

    func testDiagnostic_uneLigneParLogo() throws {
        let mt = monter()
        let lignes = mt.barres.lignesDiagnostic().filter { $0.hasPrefix("Logo ") }
        XCTAssertEqual(lignes.count, 4, "trois fenêtres sur le bureau 1, une sur le 2")
        let point = try logo(mt, "A", f20, bureau: 2)
        let ligne = try XCTUnwrap(lignes.first { $0.hasPrefix("Logo A 2 fenêtre 20 : ") })
        let mots = ligne.split(separator: " ")
        let x = try XCTUnwrap(Double(mots[7]))
        let largeur = try XCTUnwrap(Double(mots[11]))
        XCTAssertEqual(x + largeur / 2, Double(point.x), accuracy: 0.1)
    }

    // MARK: - Pastilles

    /// Une pastille ne se glisse pas (on ne peut pas déplacer un bureau) : tenue et bougée, rien ne suit
    /// la souris ; relâchée sur elle-même, c'est un clic.
    func testPastilleBougeeRelacheeSurElle_clicSansGeste() throws {
        let mt = monter()
        let depart = try pastille(mt, "A", 0)
        glisser([depart, vers(depart, dx: 6), vers(depart, dx: 8)])
        XCTAssertTrue(mt.barres.gesteEnCours, "tenue et bougée : ni prévisualisation ni retour")
        XCTAssertNil(mt.barres.geste.fantome, "aucun fantôme")
        XCTAssertTrue(mt.barres.barres["A"]?.panel.vue.ciblesMontrees(bureau: 1).isEmpty == true, "ni cibles")
        relacher(vers(depart, dx: 8))
        XCTAssertEqual(mt.demandes, [1], "un clic sur la pastille 1")
        XCTAssertTrue(Reglages.standard.glisserDeposer, "activé par défaut")
    }

    /// Tenue et emmenée vers une autre pastille : la barre suit, aucun bureau n'est prévisualisé ; relâchée,
    /// pas de prévisualisation avant une sortie de la barre.
    func testPastilleBougeeSurUneAutre_niPrevisualisationNiClic() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        let depart = try pastille(mt, "A", 0)
        let autre = try milieu(mt, "A", 2)
        glisser([depart, vers(depart, dx: 8), autre])
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.demandes.isEmpty, "pas de bascule pendant la tenue")
        relacher(autre)
        XCTAssertTrue(mt.barres.ignorerJusquaSortie)
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    /// Relâchée sous la barre : rien (ni clic, ni bureau fermé).
    func testPastilleBougeeRelacheeAilleurs_rien() throws {
        let mt = monter()
        let depart = try pastille(mt, "A", 0)
        glisser([depart, vers(depart, dy: 10), vers(depart, dy: 200)])
        relacher(vers(depart, dy: 200))
        XCTAssertTrue(mt.demandes.isEmpty, "ni clic ni prévisualisation")
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertTrue(bulles.isEmpty)
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertFalse(echap.active, "plus rien à surveiller")
    }
}
