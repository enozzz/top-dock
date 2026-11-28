import Darwin
import QuartzCore
import XCTest
@testable import TopDock

/// Fluidité du bouton « + » : il apparaît sous une loupe ouverte sans ramener les logos agrandis au
/// repos, et sort du bord de la rangée affichée. Chaque test affiche sa mesure (`Fluidité …`).
@MainActor
final class FluiditeBoutonTests: XCTestCase {
    // MARK: - Bouton « + »

    private struct Banc {
        let mt: Montage
        let attente: AttenteFactice
    }

    /// Barre A, trois logos sur le bureau 2 (pastille 1), création des bureaux disponible.
    private func monterBarre() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(attente: attente, gestionBureaux: gestion)
        gestion.espaces = mt.espaces
        // La loupe s'ouvre sur la pastille du bureau visité (bureau 2) : ses logos doivent être actifs.
        mt.barres.reglages.logosAutresBureauxActifs = true
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.index.fenetresParBureau = [2: (0 ..< 3).map { Fenetre(id: CGWindowID(20 + $0), pid: 1, bundle: "app\($0)") }]
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, attente: attente)
    }

    /// Point de la vue au centre du logo `rang` de la pastille du bureau `bureau`.
    private func pointLogo(_ vue: BarreVue, bureau: UInt64, rang: Int) throws -> NSPoint {
        let calques = try XCTUnwrap(vue.calques(du: bureau))
        let cadre = try XCTUnwrap(calques.montrees[safe: rang]?.cadre)
        let couche = try XCTUnwrap(vue.contenu.layer)
        return couche.convert(CGPoint(x: cadre.midX, y: cadre.midY), from: calques.fond)
    }

    /// Souris sur le deuxième logo de la pastille 1 : survol du bureau 2, puis loupe ouverte dessus.
    private func ouvrirLoupe(_ banc: Banc) throws -> (vue: BarreVue, point: NSPoint) {
        let vue = try XCTUnwrap(banc.mt.barres.barres["A"]?.panel.vue)
        try banc.mt.sourisSurLaBarre("A")
        let point = try pointLogo(vue, bureau: 2, rang: 1)
        vue.suivre(point: point)
        // Deuxième mouvement : la pastille survolée est maintenant celle de la loupe.
        vue.suivre(point: NSPoint(x: point.x + 1, y: point.y))
        XCTAssertTrue(vue.loupeActive)
        return (vue, NSPoint(x: point.x + 1, y: point.y))
    }

    /// Animations en cours dans un arbre de calques.
    private static func animations(_ calque: CALayer) -> Int {
        (calque.animationKeys()?.count ?? 0) + (calque.sublayers ?? []).reduce(0) { $0 + animations($1) }
    }

    func testApparitionDuPlus_laLoupeResteOuverteSansAnimationDesLogos() async throws {
        let banc = monterBarre()
        let (vue, _) = try ouvrirLoupe(banc)
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let agrandis = calques.montrees.compactMap { calques.logos[$0.fenetre.id]?.frame }
        let auRepos = calques.montrees.map(\.cadre)
        XCTAssertNotEqual(agrandis, auRepos, "la loupe agrandit les logos")
        calques.logos.values.forEach { $0.removeAllAnimations() }

        await banc.attente.avancer(.milliseconds(300))
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » est apparu")

        let apres = calques.montrees.compactMap { calques.logos[$0.fenetre.id]?.frame }
        let animationsLogos = calques.logos.values.reduce(0) { $0 + ($1.animationKeys()?.count ?? 0) }
        let rameneAuRepos = zip(apres, auRepos).count(where: { $0 == $1 })
        print(
            "Fluidité + : \(animationsLogos) animations sur les logos, \(rameneAuRepos) ramenés au repos"
        )
        XCTAssertEqual(apres, agrandis, "les logos restent agrandis sous la souris immobile")
        XCTAssertEqual(animationsLogos, 0, "aucun glissement des logos ne se bat avec la loupe")
        XCTAssertTrue(vue.loupeActive)
    }

    func testPastilleDecaleeSousLaSourisImmobile_sesLogosReviennentAuRepos() throws {
        let banc = monterBarre()
        let (vue, _) = try ouvrirLoupe(banc)
        let barre = try XCTUnwrap(banc.mt.barres.barres["A"])
        var decalee = try XCTUnwrap(barre.disposition)
        // Les pastilles 2 et 3 partent loin à droite : la souris immobile tombe dans la zone de la première.
        for rang in 1 ..< decalee.pastilles.count {
            decalee.pastilles[rang].x += 300
        }
        decalee.largeur += 300
        vue.appliquer(
            decalee,
            contenus: barre.contenus,
            parametres: banc.mt.miseEnPage.parametres,
            decalage: 0,
            anime: true
        )
        let calques = try XCTUnwrap(vue.calques(du: 2))
        XCTAssertNil(calques.cadresLoupe, "loupe défaite sur la pastille partie")
        let cadres = calques.montrees.compactMap { calques.logos[$0.fenetre.id]?.frame }
        XCTAssertEqual(cadres, calques.montrees.map(\.cadre), "logos au repos")
        XCTAssertEqual(vue.bulle.opacity, 0)
    }

    func testApparitionDuPlus_sortDuBordDeLaRangeeAffichee() async throws {
        let banc = monterBarre()
        try banc.mt.sourisSurLaBarre("A")
        banc.mt.barres.entrer(identifiant: "A", index: 1)
        let vue = try XCTUnwrap(banc.mt.barres.barres["A"]?.panel.vue)
        let largeurAvant = vue.cadreRangee.width
        await banc.attente.avancer(.milliseconds(300))
        let fond = vue.boutonAjout.fond
        let glissements = (fond.animationKeys() ?? []).filter { $0.hasPrefix("glissement.position") }
        let ecart = glissements.compactMap { (fond.animation(forKey: $0) as? CABasicAnimation)?.fromValue as? NSValue }
            .map(\.pointValue.x).reduce(0, +)
        // Le « + » part sous la fin de la rangée d'avant : de sa largeur et de l'écart avec la dernière pastille.
        print("Fluidité + : départ \(ecart) pt de sa place (rangée de \(largeurAvant) pt avant)")
        XCTAssertLessThan(ecart, 0, "il glisse depuis la gauche, du bord de la rangée affichée")
        XCTAssertEqual(
            vue.boutonAjout.cadreDansRangee(affiche: false).maxX,
            vue.cadreRangee.width - ParametresMiseEnPage.bordInterieur,
            accuracy: 0.5
        )
        XCTAssertEqual(
            vue.boutonAjout.cadreDansRangee(affiche: false).minX + ecart,
            largeurAvant - ParametresMiseEnPage.bordInterieur - fond.frame.width,
            accuracy: 0.5
        )
    }

    func testApparitionDuPlus_calculSousHuitMillisecondes() throws {
        let banc = monterBarre()
        let (vue, point) = try ouvrirLoupe(banc)
        let mt = banc.mt
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let sans = try XCTUnwrap(barre.disposition)
        var durees: [Double] = []
        var animations = 0
        for tour in 0 ..< 50 {
            mt.barres.appliquerExtension(sans, identifiant: "A")
            mt.barres.finirGlissement("A")
            // La souris bouge un peu : la loupe agrandit les logos, comme avant chaque apparition.
            vue.suivre(point: NSPoint(x: point.x + CGFloat(tour % 2), y: point.y))
            let calqueBarre = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.layer)
            Self.retirerAnimations(calqueBarre)
            let debut = Self.tempsProcesseur()
            mt.barres.montrerBoutonAjout(identifiant: "A")
            CATransaction.flush()
            durees.append(Self.tempsProcesseur() - debut)
            animations = try Self.animations(XCTUnwrap(mt.barres.barres["A"]?.panel.vue.layer))
        }
        durees.sort()
        let mediane = durees[durees.count / 2]
        let pire = durees.last ?? 0
        print("Fluidité + : apparition médiane \(mediane) ms, pire \(pire) ms, \(animations) animations lancées")
        XCTAssertLessThan(pire, 8)
    }

    private static func retirerAnimations(_ calque: CALayer) {
        calque.removeAllAnimations()
        calque.sublayers?.forEach(retirerAnimations)
    }

    /// Temps processeur du fil courant, en millisecondes.
    private static func tempsProcesseur() -> Double {
        var temps = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &temps)
        return Double(temps.tv_sec) * 1000 + Double(temps.tv_nsec) / 1e6
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
