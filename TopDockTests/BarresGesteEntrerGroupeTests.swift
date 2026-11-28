import XCTest
@testable import TopDock

/// Entrer dans un groupe par glisser-déposer : tout le fond commun du groupe (logos et espaces entre eux)
/// le vise, après le même arrêt de 0,4 s qu'un logo ; c'est ce fond qui s'éclaire, pas un halo sous un
/// logo. Un logo seul ou une sélection y entrent ; jamais dans son propre groupe ; un groupe emporté, non.
@MainActor
final class BarresGesteEntrerGroupeTests: BancGroupes {
    let f13 = Fenetre(id: 13, pid: 9, bundle: "app.e")

    /// Bureau 1 : f10, f11, f12 et f13.
    private func monterQuatre() throws -> Montage {
        let mt = try monterGroupes()
        mt.index.fenetresParBureau[1] = [f10, f11, f12, f13]
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        return mt
    }

    /// Point au milieu de l'espace entre les logos de deux fenêtres voisines (coordonnées du haut).
    private func entre(_ mt: Montage, _ gauche: Fenetre, _ droite: Fenetre) throws -> CGPoint {
        let un = try logo(mt, "A", gauche, bureau: 1)
        let deux = try logo(mt, "A", droite, bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let cadreUn = try XCTUnwrap(vue.cadreLogo(gauche.id, bureau: 1))
        let cadreDeux = try XCTUnwrap(vue.cadreLogo(droite.id, bureau: 1))
        let (premier, second) = cadreUn.minX < cadreDeux.minX ? (cadreUn, cadreDeux) : (cadreDeux, cadreUn)
        XCTAssertGreaterThan(second.minX, premier.maxX, "un espace entre les deux logos")
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + (premier.maxX + second.minX) / 2, y: (un.y + deux.y) / 2)
    }

    /// Prend le logo en `depart`, franchit le seuil, va entre les deux logos et s'y arrête 0,4 s.
    @discardableResult
    private func glisserEntre(
        _ mt: Montage,
        _ depart: CGPoint,
        _ gauche: Fenetre,
        _ droite: Fenetre,
        arreter: Bool = true
    ) async throws -> CGPoint {
        glisser([depart, vers(depart, dy: 6)])
        let point = try entre(mt, gauche, droite)
        _ = interception.simuler(.glisse, en: point)
        if arreter {
            await attente.avancer(EtatGeste.arretSurLogo)
        }
        return point
    }

    func testLogoSeulLacheEntreDeuxLogosDuGroupe_yEntre() async throws {
        let mt = try monterGroupes()
        let travail = try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserEntre(mt, depart, f11, f12)
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"))
        XCTAssertEqual(try vue(mt).groupeEclaire(bureau: 1), travail.id, "tout le fond du groupe s'éclaire")
        XCTAssertNil(try vue(mt).logoEnEvidence(bureau: 1), "plus de halo sous un logo")
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Entrer dans Travail")
        XCTAssertEqual(annonces.last, "Entrer dans Travail", "VoiceOver annonce la cible")
        relacher(point)
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.id, travail.id)
        XCTAssertEqual(groupes.etat.groupes.count, 1)
        XCTAssertEqual(annonces.last, "1 fenêtre ajoutée à Travail")
        XCTAssertNil(try vue(mt).groupeEclaire(bureau: 1), "éteint à la fin du geste")
        XCTAssertTrue(rangement.demandes.isEmpty)
        let depot = mt.barres.lignesDiagnostic().first { $0.hasPrefix("Dépôt (barre) : ") }
        XCTAssertTrue(depot?.contains("lâché sur le groupe « Travail » en ") == true, depot ?? "aucune ligne")
    }

    /// Un groupe large traversé à 200 pt/s (vers la poubelle) n'est pas armé, même au-delà de 0,4 s passées
    /// sur lui ; le curseur arrêté 0,4 s l'arme.
    func testTraverseeDUnGroupeLarge_nArmePas_unArretArme() async throws {
        let mt = try monterGroupes()
        let autres = (13 ... 16).map { Fenetre(id: CGWindowID($0), pid: pid_t($0), bundle: "app.\($0)") }
        mt.index.fenetresParBureau[1] = [f10, f11, f12] + autres
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        let travail = try grouper([f11, f12] + autres, nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let zone = try XCTUnwrap(mt.barres.geste.geometrie?.groupes.first)
        XCTAssertEqual(zone.id, travail.id)
        XCTAssertGreaterThan(zone.cadre.width, 100, "un groupe large")
        // 5 pt toutes les 25 ms : 200 pt/s, de son bord gauche à son bord droit.
        var x = zone.cadre.minX + 1
        var duree: TimeInterval = 0
        while x < zone.cadre.maxX - 1 {
            _ = interception.simuler(.glisse, en: CGPoint(x: x, y: zone.cadre.midY))
            horloge.date = horloge.date.addingTimeInterval(0.025)
            await attente.avancer(.milliseconds(25))
            duree += 0.025
            XCTAssertEqual(mt.barres.geste.cible, .aucune, "traversé à 200 pt/s : pas armé (x \(x))")
            x += 5
        }
        XCTAssertGreaterThan(duree, 0.4, "plus de 0,4 s passées sur le groupe")
        XCTAssertNil(try vue(mt).groupeEclaire(bureau: 1))
        await attente.avancer(EtatGeste.arretSurLogo)
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"), "arrêté 0,4 s : armé")
    }

    /// Une main qui tremble : allers-retours de ±2 pt toutes les 10 ms (400 pt/s) pendant 0,5 s, dans le
    /// cercle de 4 pt : le groupe est armé.
    func testTremblement_arme() async throws {
        let mt = try monterGroupes()
        let travail = try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserEntre(mt, depart, f11, f12, arreter: false)
        for rang in 0 ..< 50 {
            horloge.date = horloge.date.addingTimeInterval(0.01)
            _ = interception.simuler(.glisse, en: vers(point, dx: rang % 2 == 0 ? 2 : -2))
            await attente.avancer(.milliseconds(10))
        }
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"), "tremblement de ±2 pt : armé")
    }

    /// Petits mouvements de moins de 4 pt, lents : l'arrêt continue ; un écart de plus de 4 pt le relance.
    func testArret_petitsMouvementsGardes_grandEcartRelance() async throws {
        let mt = try monterGroupes()
        let travail = try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserEntre(mt, depart, f11, f12, arreter: false)
        await attente.avancer(.milliseconds(200))
        horloge.date = horloge.date.addingTimeInterval(0.2)
        _ = interception.simuler(.glisse, en: vers(point, dx: 1))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"), "1 pt en 0,2 s : toujours arrêté")
        let mt2 = try monterGroupes()
        let depart2 = try logo(mt2, "A", f10, bureau: 1)
        let point2 = try await glisserEntre(mt2, depart2, f11, f12, arreter: false)
        await attente.avancer(.milliseconds(300))
        horloge.date = horloge.date.addingTimeInterval(0.3)
        _ = interception.simuler(.glisse, en: vers(point2, dy: 5))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt2.barres.geste.cible, .aucune, "5 pt : l'arrêt est reparti")
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt2.barres.geste.cible, .groupe(travail.id, nom: "Travail"))
    }

    /// Un groupe armé ne l'est plus souris loin sous la barre (le fantôme reste collé à la pastille) :
    /// éclairage éteint, relâché là, l'objet revient. Juste sous la pastille (tolérance), il reste visé.
    func testReceveurArme_sourisLoinSousLaBarre_desarme() async throws {
        let mt = try monterGroupes()
        let travail = try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserEntre(mt, depart, f11, f12)
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"))
        let pastille = try XCTUnwrap(mt.barres.geste.geometrie?.pastille)
        let juste = CGPoint(x: point.x, y: pastille.maxY + BarresController.toleranceDessous - 1)
        _ = interception.simuler(.glisse, en: juste)
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"), "juste sous la pastille : visé")
        let loin = CGPoint(x: point.x, y: pastille.maxY + 60)
        _ = interception.simuler(.glisse, en: loin)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "loin sous la barre : plus visé")
        XCTAssertNil(try vue(mt).groupeEclaire(bureau: 1), "éclairage éteint")
        await attente.avancer(EtatGeste.arretSurLogo)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "un arrêt loin sous la barre n'arme rien")
        relacher(loin)
        XCTAssertNil(groupes.etat.groupe(de: 10))
        let depot = mt.barres.lignesDiagnostic().first { $0.hasPrefix("Dépôt (barre) : ") }
        XCTAssertTrue(depot?.contains("lâché nulle part (l'objet revient)") == true, depot ?? "aucune ligne")
    }

    /// Un logo seul armé, de même.
    func testLogoArme_sourisLoinSousLaBarre_desarme() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserSur(mt, depart, logo: f12, bureau: 1)
        XCTAssertEqual(mt.barres.geste.cible, .logo(12))
        let loin = vers(point, dy: 80)
        _ = interception.simuler(.glisse, en: loin)
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        XCTAssertNil(try vue(mt).logoEnEvidence(bureau: 1))
        relacher(loin)
        XCTAssertTrue(groupes.etat.estVide)
    }

    /// Cibles pas ouvertes (aucune barre où les ouvrir) : l'éclairage et le halo s'éteignent quand même à
    /// la fin du geste.
    func testSansCiblesOuvertes_eclairageEteintALaFin() async throws {
        let mt = try monterGroupes()
        let travail = try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserEntre(mt, depart, f11, f12)
        XCTAssertEqual(try vue(mt).groupeEclaire(bureau: 1), travail.id)
        mt.barres.geste.ecranCibles = nil
        echap.appuyer()
        XCTAssertNil(try vue(mt).groupeEclaire(bureau: 1), "éteint sans les cibles")
    }

    func testSansCiblesOuvertes_haloEteintALaFin() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserSur(mt, depart, logo: f12, bureau: 1)
        XCTAssertEqual(try vue(mt).logoEnEvidence(bureau: 1), 12)
        mt.barres.geste.ecranCibles = nil
        echap.appuyer()
        XCTAssertNil(try vue(mt).logoEnEvidence(bureau: 1), "éteint sans les cibles")
    }

    /// Le fond commun déborde des logos (marge) : son bord, hors de tout logo, vise encore le groupe.
    func testBordDuFondCommun_viseLeGroupe() async throws {
        let mt = try monterGroupes()
        let travail = try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let zone = try XCTUnwrap(mt.barres.geste.geometrie?.groupes.first)
        XCTAssertEqual(zone.id, travail.id)
        let bord = CGPoint(x: zone.cadre.maxX - 0.5, y: zone.cadre.midY)
        _ = interception.simuler(.glisse, en: bord)
        await attente.avancer(EtatGeste.arretSurLogo)
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"))
    }

    /// Sur le groupe : l'arrêt de 0,4 s, comme pour un logo ; quitté avant, rien. La ligne « Arrêt » le dit.
    func testArretSurLeGroupe_puisCible() async throws {
        let mt = try monterGroupes()
        try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserEntre(mt, depart, f11, f12, arreter: false)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "pas encore")
        XCTAssertNil(try vue(mt).groupeEclaire(bureau: 1))
        let arret = try XCTUnwrap(mt.barres.lignesDiagnostic().first { $0.hasPrefix("Arrêt (geste) : ") })
        XCTAssertTrue(arret.hasPrefix("Arrêt (geste) : groupe « Travail » survolé depuis "), arret)
        XCTAssertTrue(arret.hasSuffix(", receveurs groupe « Travail »"), arret)
        relacher(point)
        XCTAssertNil(groupes.etat.groupe(de: 10), "lâché avant l'arrêt : rien")
    }

    /// Glisser d'un logo à l'autre du même groupe ne relance pas l'arrêt : c'est la même cible.
    func testDUnLogoALAutreDuGroupe_memeCible() async throws {
        let mt = try monterGroupes()
        let travail = try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserSur(mt, depart, logo: f11, bureau: 1)
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"))
        _ = try interception.simuler(.glisse, en: logo(mt, "A", f12, bureau: 1))
        XCTAssertEqual(mt.barres.geste.cible, .groupe(travail.id, nom: "Travail"), "aucun nouvel arrêt")
    }

    /// Un groupe emporté entre dans un autre : ses fenêtres le rejoignent, l'ancien groupe disparaît.
    func testGroupeEmporteSurUnAutreGroupe_rien() async throws {
        let mt = try monterQuatre()
        let courrier = try grouper([f10, f11], nom: "Courrier")
        let travail = try grouper([f12, f13], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserEntre(mt, depart, f12, f13)
        XCTAssertEqual(mt.barres.geste.geometrie?.groupes, [], "aucun groupe receveur")
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        XCTAssertNil(try vue(mt).groupeEclaire(bureau: 1))
        relacher(point)
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.id, courrier.id, "Courrier garde ses fenêtres, son nom")
        XCTAssertEqual(groupes.etat.groupe(de: 12)?.ids.sorted(), [12, 13])
        XCTAssertEqual(groupes.etat.groupe(de: 12)?.id, travail.id)
    }

    /// Une sélection entre dans un groupe : toutes ses fenêtres, et la sélection est consommée.
    func testSelectionSurUnGroupe_yEntre() async throws {
        let mt = try monterQuatre()
        let travail = try grouper([f12, f13], nom: "Travail")
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await relacher(glisserEntre(mt, depart, f12, f13))
        XCTAssertEqual(groupes.etat.groupe(de: 11)?.id, travail.id)
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.ids.sorted(), [10, 11, 12, 13])
        XCTAssertTrue(mt.barres.selection.contenu.estVide, "la sélection est consommée")
        XCTAssertEqual(annonces.last, "2 fenêtres ajoutées à Travail")
    }

    /// Une sélection qui a une fenêtre sur un autre bureau n'entre pas (un groupe vit sur un seul bureau).
    func testSelectionSurDeuxBureaux_aucunGroupeReceveur() async throws {
        let mt = try monterGroupes()
        try grouper([f11, f12], nom: "Travail")
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserEntre(mt, depart, f11, f12)
        XCTAssertEqual(mt.barres.geste.geometrie?.groupes, [])
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
    }

    /// Le groupe emporté au-dessus de sa propre place : rien (ni cible, ni éclairage).
    func testGroupeAuDessusDeSonPropreGroupe_rien() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserSur(mt, depart, logo: f11, bureau: 1)
        XCTAssertEqual(mt.barres.geste.geometrie?.groupes, [])
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        XCTAssertNil(try vue(mt).groupeEclaire(bureau: 1))
    }

    /// Lâché sur un logo seul : grouper les deux, comme avant (halo sous le logo, pas de fond éclairé).
    func testLogoSeulSurUnLogoSeul_inchange() async throws {
        let mt = try monterQuatre()
        try grouper([f12, f13], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await relacher(glisserSur(mt, depart, logo: f11, bureau: 1))
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.ids.sorted(), [10, 11])
        XCTAssertEqual(groupes.etat.groupe(de: 12)?.ids.sorted(), [12, 13], "Travail ne bouge pas")
    }

    /// « Réduire les animations » : l'éclairage est coupé net, sans fondu ; sinon le remplissage suit le
    /// ressort des couleurs.
    func testEclairage_anime() async throws {
        try await verifierEclairage(reduites: false)
    }

    func testEclairage_animationsReduites_coupeNet() async throws {
        try await verifierEclairage(reduites: true)
    }

    private func verifierEclairage(reduites: Bool) async throws {
        let mt = try monterGroupes()
        mt.apparence.animationsReduites = reduites
        mt.barres.rafraichir(force: true)
        try grouper([f11, f12], nom: "Travail")
        let fond = try XCTUnwrap(vue(mt).repereGroupe(logo: 11, bureau: 1))
        let repos = fond.backgroundColor
        fond.removeAllAnimations()
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserEntre(mt, depart, f11, f12)
        XCTAssertNotEqual(fond.backgroundColor, repos, "plus marqué")
        XCTAssertGreaterThan(fond.borderWidth, 0, "un contour")
        let anime = fond.animationKeys()?.isEmpty == false
        XCTAssertEqual(anime, !reduites, reduites ? "coupé net" : "animé")
        echap.appuyer()
        XCTAssertEqual(fond.backgroundColor, repos, "rendu au repos")
        XCTAssertEqual(fond.borderWidth, 0)
    }
}

/// Arrêt du curseur sur un receveur. Logique pure.
final class ArretCurseurTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 0)

    func testArret_repartSeulementHorsDuCercleDeQuatrePoints() {
        var arret = ArretCurseur()
        XCTAssertTrue(arret.suivre(CGPoint(x: 0, y: 0), a: t0), "premier mouvement : l'arrêt part")
        XCTAssertFalse(arret.suivre(CGPoint(x: 2, y: 0), a: t0.addingTimeInterval(0.1)), "2 pt : arrêté")
        XCTAssertFalse(arret.suivre(CGPoint(x: 4, y: 0), a: t0.addingTimeInterval(0.2)), "4 pt de l'arrêt : arrêté")
        XCTAssertTrue(
            arret.suivre(CGPoint(x: 4.5, y: 0), a: t0.addingTimeInterval(10)),
            "plus de 4 pt, même lentement : reparti"
        )
        XCTAssertFalse(
            arret.suivre(CGPoint(x: 6, y: 0), a: t0.addingTimeInterval(10.01)),
            "1,5 pt en 10 ms (150 pt/s) dans le cercle : toujours arrêté"
        )
        XCTAssertFalse(arret.suivre(CGPoint(x: 2.5, y: 0), a: t0.addingTimeInterval(10.02)), "tremblement : arrêté")
        XCTAssertEqual(arret.arret?.depuis, t0.addingTimeInterval(10), "l'arrêt court depuis 10 s")
    }
}

/// Teinte du groupe visé, et choix du groupe par son fond commun. Logique pure.
@MainActor
final class EntrerGroupePurTests: XCTestCase {
    func testTeinteEclairee_plusMarqueeAvecUnContour() {
        let repos = TeinteFondGroupe(remplissage: CGColor(gray: 1, alpha: 0.18), bordure: nil)
        let eclairee = repos.eclairee
        XCTAssertEqual(eclairee.remplissage.alpha, 0.38, accuracy: 0.001)
        XCTAssertEqual(eclairee.bordure?.alpha ?? 0, TeinteFondGroupe.opaciteContourEclaire, accuracy: 0.001)
        XCTAssertEqual(eclairee.epaisseur, TeinteFondGroupe.epaisseurEclairee)
        let forte = TeinteFondGroupe(remplissage: CGColor(gray: 0, alpha: 0.7), bordure: CGColor(gray: 0, alpha: 1))
        XCTAssertEqual(forte.eclairee.remplissage.alpha, TeinteFondGroupe.remplissageEclaireMax, accuracy: 0.001)
        XCTAssertEqual(forte.eclairee.bordure, forte.bordure, "le contour d'« Augmenter le contraste »")
        XCTAssertGreaterThan(forte.eclairee.epaisseur, TeinteFondGroupe.epaisseurEclairee)
    }

    func testFondCommun_viseLeGroupeEntreSesLogos() {
        let id = UUID()
        let geometrie = GeometrieGeste(
            pastille: CGRect(x: 800, y: 3, width: 160, height: 24),
            cibles: [],
            logos: [GeometrieGeste.ZoneLogo(id: 11, cadre: CGRect(x: 820, y: 5, width: 20, height: 20))],
            groupes: [GeometrieGeste.ZoneGroupe(
                id: id,
                nom: "Travail",
                cadre: CGRect(x: 848.5, y: 3.5, width: 46, height: 23)
            )]
        )
        let groupe = CibleDepot.groupe(id, nom: "Travail")
        XCTAssertEqual(ChoixCible.cible(en: CGPoint(x: 871.5, y: 10), geometrie: geometrie), groupe, "entre deux logos")
        XCTAssertEqual(ChoixCible.cible(en: CGPoint(x: 849, y: 10), geometrie: geometrie), groupe, "le bord du fond")
        XCTAssertEqual(ChoixCible.cible(en: CGPoint(x: 830, y: 10), geometrie: geometrie), .logo(11))
        XCTAssertEqual(ChoixCible.cible(en: CGPoint(x: 900, y: 10), geometrie: geometrie), .aucune)
        XCTAssertTrue(groupe.receveur)
        XCTAssertEqual(BarresController.texte(groupe), "sur le groupe « Travail »")
    }
}
