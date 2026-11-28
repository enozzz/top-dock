import AppKit
import XCTest
@testable import TopDock

/// Masquage automatique : Top Dock caché hors survol, comme le Dock. Calcul pur, puis
/// la barre de l'écran A (1920 × 1080 à l'abscisse 50000, menus jusqu'à 400 pt, icônes sur 400 pt).
@MainActor
final class MasquageAutomatiqueTests: XCTestCase {
    private let banc = BancMasquage()
    private var attente: AttenteFactice {
        banc.attente
    }

    private var souris: SourisMasquageFactice {
        banc.souris
    }

    private var interception: InterceptionFactice {
        banc.interception
    }

    private var glissements: GlissementsFactice {
        banc.glissements
    }

    // MARK: Calcul pur

    func testZone_placeAuRepos_sansLesMenusNiLesIcones() {
        XCTAssertEqual(MasquageAutomatique.zone(repos: 300 ... 900, libre: 400 ... 1500), 400 ... 900)
        XCTAssertEqual(MasquageAutomatique.zone(repos: 600 ... 900, libre: 400 ... 1500), 600 ... 900)
        // Presque toute sur les menus : toute la barre compte, pour qu'on puisse la viser.
        XCTAssertEqual(MasquageAutomatique.zone(repos: 300 ... 410, libre: 400 ... 1500), 300 ... 410)
    }

    func testAuBord_bandeDuHaut_bordCompris() {
        let ecran = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let zone: ClosedRange<CGFloat> = 800 ... 1100
        XCTAssertTrue(MasquageAutomatique.auBord(CGPoint(x: 900, y: 1080), ecran: ecran, zone: zone, bande: 2))
        XCTAssertTrue(MasquageAutomatique.auBord(CGPoint(x: 900, y: 1078), ecran: ecran, zone: zone, bande: 2))
        XCTAssertFalse(MasquageAutomatique.auBord(CGPoint(x: 900, y: 1077), ecran: ecran, zone: zone, bande: 2))
        XCTAssertFalse(MasquageAutomatique.auBord(CGPoint(x: 700, y: 1080), ecran: ecran, zone: zone, bande: 2))
        XCTAssertFalse(MasquageAutomatique.auBord(CGPoint(x: 1100, y: 1080), ecran: ecran, zone: zone, bande: 2))
        XCTAssertFalse(MasquageAutomatique.auBord(CGPoint(x: 900, y: 1081), ecran: ecran, zone: zone, bande: 2))
    }

    func testStyle_glissement_fondu_instantane() {
        typealias Masq = MasquageAutomatique
        XCTAssertEqual(Masq.style(performance: false, animationsReduites: false, sousUnEcran: false), .glissement)
        XCTAssertEqual(Masq.style(performance: false, animationsReduites: true, sousUnEcran: false), .fondu)
        XCTAssertEqual(Masq.style(performance: false, animationsReduites: false, sousUnEcran: true), .fondu)
        XCTAssertEqual(Masq.style(performance: true, animationsReduites: true, sousUnEcran: true), .instantane)
        XCTAssertEqual(Masq.duree(.instantane), 0)
    }

    func testDecalageEtOpacite() {
        typealias Masq = MasquageAutomatique
        // Cachée, la fenêtre garde un point sur son écran, transparent.
        XCTAssertEqual(Masq.decalage(progression: 0, style: .glissement, course: 34), 33)
        XCTAssertEqual(Masq.decalage(progression: 1, style: .glissement, course: 34), 0)
        XCTAssertEqual(Masq.decalage(progression: 0.5, style: .glissement, course: 34), 17, "au point entier")
        XCTAssertEqual(Masq.decalage(progression: 0, style: .fondu, course: 34), 0)
        XCTAssertEqual(Masq.alpha(progression: 0.3, style: .glissement, phase: .apparition), 1)
        XCTAssertEqual(Masq.alpha(progression: 0.3, style: .fondu, phase: .apparition), 0.3)
        XCTAssertEqual(Masq.alpha(progression: 0.3, style: .glissement, phase: .cachee), 0)
        XCTAssertEqual(Masq.adoucie(0), 0)
        XCTAssertEqual(Masq.adoucie(1), 1)
        XCTAssertEqual(Masq.adoucie(2), 1)
    }

    func testRetenues_premiereRaison() {
        XCTAssertNil(MasquageAutomatique.Retenues().raison)
        var retenues = MasquageAutomatique.Retenues()
        retenues.selection = true
        retenues.menuOuvert = true
        XCTAssertEqual(retenues.raison, "menu ouvert")
    }

    func testRetenues_chaqueRaisonSeule() {
        let raisons: [(WritableKeyPath<MasquageAutomatique.Retenues, Bool>, String)] = [
            (\.sourisDessus, "souris sur la barre ou ses aperçus"),
            (\.menuOuvert, "menu ouvert"),
            (\.geste, "geste en cours"),
            (\.glissementFenetre, "fenêtre glissée"),
            (\.selection, "sélection"),
            (\.tirage, "endroit tiré"),
            (\.renommage, "renommage"),
            (\.operation, "opération en cours"),
            (\.survol, "survol en cours"),
            (\.bulle, "message affiché"),
        ]
        for (chemin, raison) in raisons {
            var retenues = MasquageAutomatique.Retenues()
            retenues[keyPath: chemin] = true
            XCTAssertEqual(retenues.raison, raison)
        }
    }

    // MARK: Réglage

    func testReglage_coupeParDefaut_etEnregistre() throws {
        XCTAssertFalse(Reglages.standard.masquageAutomatique)
        let vide = try JSONDecoder().decode(Reglages.self, from: Data("{}".utf8))
        XCTAssertFalse(vide.masquageAutomatique)
        var reglages = Reglages.standard
        reglages.masquageAutomatique = true
        let relus = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertTrue(relus.masquageAutomatique)
        // Rétabli avec la page « Écrans », où il se règle.
        for champ in Module.ecrans.champs {
            champ.reinitialiser(&reglages)
        }
        XCTAssertFalse(reglages.masquageAutomatique)
    }

    // MARK: Barre

    private func monter(
        performance: Bool = false,
        animationsReduites: Bool = false,
        voiceOver: Bool = false
    ) -> Montage {
        banc.monter(self, performance: performance, animationsReduites: animationsReduites, voiceOver: voiceOver)
    }

    private func barre(_ mt: Montage, _ identifiant: String = "A") throws -> BarresController.Barre {
        try banc.barre(mt, identifiant)
    }

    private func sourisAuBord(_ mt: Montage, x: CGFloat) {
        banc.sourisAuBord(mt, x: x)
    }

    private func sourisAilleurs(_ mt: Montage) {
        banc.sourisAilleurs(mt)
    }

    private func apparaitre(_ mt: Montage) async throws {
        try await banc.apparaitre(mt)
    }

    func testNaitCachee_transparente_sansClics() throws {
        let mt = monter()
        let barre = try barre(mt)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
        XCTAssertEqual(barre.panel.alphaValue, 0)
        XCTAssertTrue(barre.panel.ignoresMouseEvents)
        XCTAssertEqual(barre.panel.frame.minY, mt.ecranA.cadre.maxY - 1, "un point gardé sur son écran")
        XCTAssertEqual(barre.cadre.minY, mt.ecranA.cadre.maxY - mt.ecranA.hauteurBarreMenus, "sa place ne change pas")
        mt.barres.publierZones()
        XCTAssertFalse(interception.zones.cadres.contains { $0.intersects(mt.barres.bandeRepos(barre)) })
        // La souris au bord haut, dans le point gardé de sa fenêtre : ce n'est pas la barre.
        sourisAuBord(mt, x: barre.cadreRepos.midX)
        XCTAssertTrue(BarresController.contient(barre.panel.frame, mt.ecrans.souris))
        XCTAssertFalse(mt.barres.sourisSurUneBarre())
        XCTAssertNotNil(souris.rappel, "la souris est écoutée")
        XCTAssertNotNil(mt.barres.observationVoiceOver, "VoiceOver est observé")
        XCTAssertEqual(mt.barres.lignesMasquage(), ["Masquage automatique A : caché", "Masquage automatique B : caché"])
    }

    func testBordHaut_apparaitApresLaPause_puisSeCacheQuandLaSourisPart() async throws {
        let mt = monter()
        try sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(TempsMasquage.avantApparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "pas avant la fin de la pause")
        await attente.avancer(TempsMasquage.enApparition - TempsMasquage.avantApparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        XCTAssertFalse(try barre(mt).panel.ignoresMouseEvents)
        await attente.avancer(TempsMasquage.apparue)
        let affichee = try barre(mt)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        XCTAssertEqual(affichee.panel.alphaValue, 1)
        XCTAssertEqual(affichee.panel.frame.minY, mt.barres.cadreFenetre(affichee).minY)
        XCTAssertEqual(affichee.panel.frame.maxY, mt.ecranA.cadre.maxY, "revenue exactement à sa place")
        XCTAssertEqual(mt.barres.phaseMasquage("B"), .cachee, "chaque écran est indépendant")
        mt.barres.publierZones()
        XCTAssertFalse(interception.zones.cadres.isEmpty, "ses clics sont de nouveau pris")

        // La souris reste sur la barre : elle reste.
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)

        sourisAilleurs(mt)
        await attente.avancer(TempsMasquage.avantDisparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "pas avant la fin de la pause")
        await attente.avancer(TempsMasquage.enDisparition - TempsMasquage.avantDisparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .disparition)
        XCTAssertTrue(try barre(mt).panel.ignoresMouseEvents, "un clic pendant qu'elle remonte va à macOS")
        await attente.avancer(TempsMasquage.cachee)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
        XCTAssertEqual(try barre(mt).panel.alphaValue, 0)
    }

    func testBordHaut_auDessusDesMenusOuEnPassant_rienNApparait() async throws {
        let mt = monter()
        sourisAuBord(mt, x: mt.ecranA.cadre.minX + 100)
        await attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "au-dessus des menus")

        try sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(TempsMasquage.avantApparition)
        sourisAilleurs(mt)
        await attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "la souris n'a fait que passer")
    }

    func testMissionControl_resteCachee() async throws {
        let mt = monter()
        mt.fenetres.missionControl = true
        try sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
    }

    func testApparueSousLaSouris_rienNEstSurvoleAvantQuElleBouge() async throws {
        let mt = monter()
        try await apparaitre(mt)
        let barre = try barre(mt)
        let vue = barre.panel.vue
        XCTAssertTrue(vue.apparueSousLaSouris)
        let depart = try XCTUnwrap(vue.pointApparition)
        // Sur la première pastille, la souris n'ayant pas bougé : rien n'est survolé, aucun bureau montré.
        let zone = try XCTUnwrap(vue.zones.first)
        let surPastille = NSPoint(x: zone.lowerBound + 2, y: vue.hauteurBarre / 2)
        XCTAssertNil(vue.pastilleSurvolable(a: surPastille))
        vue.suivre(point: NSPoint(x: depart.x + 1, y: depart.y))
        XCTAssertTrue(vue.apparueSousLaSouris, "un point ne compte pas")
        vue.suivre(point: NSPoint(x: depart.x + 4, y: depart.y))
        XCTAssertFalse(vue.apparueSousLaSouris)
        XCTAssertNotNil(vue.pastilleSurvolable(a: surPastille))
    }

    func testMenuOuvert_retientLaBarre() async throws {
        let mt = monter()
        try await apparaitre(mt)
        mt.barres.menuOuvert = true
        sourisAilleurs(mt)
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "menu ouvert")
        mt.barres.menuOuvert = false
        await attente.avancer(TempsMasquage.enDisparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .disparition, "menu fermé, souris partie : elle se cache")
    }

    func testRetourDeLaSouris_pendantQuElleSeCache_laRameneAussitot() async throws {
        let mt = monter()
        try await apparaitre(mt)
        sourisAilleurs(mt)
        await attente.avancer(TempsMasquage.enDisparition)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .disparition)
        let cadre = try barre(mt).panel.frame
        mt.ecrans.souris = CGPoint(x: cadre.midX, y: cadre.maxY - 1)
        souris.rappel?(CGPoint(x: cadre.midX, y: 1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
    }

    func testGlissementDeFenetre_faitApparaitreLaBarre() throws {
        let mt = monter()
        let barre = try barre(mt)
        let bande = mt.barres.bandeRepos(barre)
        XCTAssertTrue(glissements.bandes.contains(bande), "sa bande au repos reste écoutée")
        mt.barres.apparaitrePourGlissement(en: CGPoint(x: bande.midX, y: bande.midY))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        XCTAssertEqual(mt.barres.phaseMasquage("B"), .cachee)
    }

    func testModePerformance_sansAnimation() async throws {
        let mt = monter(performance: true)
        try sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        // La pause seule : le glissement n'aurait pas eu le temps de finir.
        await attente.avancer(MasquageAutomatique.delaiApparition + .milliseconds(10))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "d'un coup")
        XCTAssertEqual(try barre(mt).panel.alphaValue, 1)
    }

    func testReduireLesAnimations_fonduSurPlace() async throws {
        let mt = monter(animationsReduites: true)
        let barre = try barre(mt)
        XCTAssertEqual(barre.panel.frame.minY, mt.barres.cadreFenetre(barre).minY)
        XCTAssertEqual(barre.panel.frame.maxY, mt.ecranA.cadre.maxY, "sur place, transparente")
        XCTAssertEqual(barre.panel.alphaValue, 0)
        sourisAuBord(mt, x: barre.cadreRepos.midX)
        await attente.avancer(.milliseconds(600))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        XCTAssertEqual(barre.panel.alphaValue, 1)
    }

    func testVoiceOver_suspendLeMasquage() throws {
        let mt = monter(voiceOver: true)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        XCTAssertFalse(try barre(mt).panel.ignoresMouseEvents)
        XCTAssertEqual(try barre(mt).panel.frame.maxY, mt.ecranA.cadre.maxY, "à sa place")
        XCTAssertEqual(mt.barres.lignesMasquage().first, "Masquage automatique A : affiché (suspendu : VoiceOver)")
    }
}

// MARK: - Clic droit

extension MasquageAutomatiqueTests {
    private func evenementClicDroit() throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
    }

    private func dernierElement(_ mt: Montage, index: Int = 0, fenetre: CGWindowID? = nil) throws -> NSMenuItem {
        var ouvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in ouvert = menu }
        try mt.barres.ouvrirMenu(identifiant: "A", index: index, fenetre: fenetre, evenement: evenementClicDroit())
        let menu = try XCTUnwrap(ouvert)
        let dernier = try XCTUnwrap(menu.items.last)
        let enTete = try XCTUnwrap(menu.items.dropLast().last)
        XCTAssertTrue(enTete.isSectionHeader && enTete.title == "Top Dock", "sous l'en-tête « Top Dock »")
        XCTAssertTrue(menu.items.dropLast(2).last?.isSeparatorItem ?? false, "après un séparateur")
        return dernier
    }

    func testClicDroit_activerPuisDesactiverLeMasquage() async throws {
        let mt = Montage(attente: attente, sourisZones: souris)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        banc.brancher(mt)
        let activer = try dernierElement(mt)
        XCTAssertEqual(activer.title, "Activer le masquage")
        try XCTUnwrap(activer as? ElementMenuBureaux).choisir()
        XCTAssertTrue(mt.barres.reglages.masquageAutomatique)
        // Déjà là, la barre ne disparaît pas d'un coup : une bulle dit comment la faire revenir, et elle reste le
        // temps de la lire.
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        let bulle = mt.barres.outilsBureaux.bulle
        XCTAssertEqual(bulle.ecran, "A")
        XCTAssertEqual(bulle.texte, "Top Dock revient quand la souris s'arrête en haut de l'écran.")
        sourisAilleurs(mt)
        await attente.avancer(.milliseconds(1000))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "retenue par la bulle")
        bulle.retirer()
        await attente.avancer(.milliseconds(1000))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee, "la bulle partie, elle glisse hors de l'écran")

        try sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(.milliseconds(600))
        let desactiver = try dernierElement(mt)
        XCTAssertEqual(desactiver.title, "Désactiver le masquage")
        try XCTUnwrap(desactiver as? ElementMenuBureaux).choisir()
        XCTAssertFalse(mt.barres.reglages.masquageAutomatique)
        sourisAilleurs(mt)
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee, "coupé : elle reste")
        XCTAssertTrue(mt.barres.lignesMasquage().isEmpty)
    }

    func testClicDroit_avecVoiceOver_pasDeBulle() throws {
        let mt = Montage(attente: attente, sourisZones: souris)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        banc.brancher(mt, voiceOver: true)
        try XCTUnwrap(dernierElement(mt) as? ElementMenuBureaux).choisir()
        XCTAssertTrue(mt.barres.reglages.masquageAutomatique)
        XCTAssertNil(mt.barres.outilsBureaux.bulleCreee?.ecran, "la barre ne se cache pas : rien à expliquer")
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
    }

    func testClicDroit_surUnLogo_aussi() throws {
        let mt = Montage(attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        banc.brancher(mt)
        mt.index.fenetresParBureau = [1: [Fenetre(id: 10, pid: 1, bundle: "a")]]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(try dernierElement(mt, fenetre: 10).title, "Activer le masquage")
    }

    func testCoupe_laBarreCacheeRevient() async throws {
        let mt = monter()
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .cachee)
        mt.barres.reglages.masquageAutomatique = false
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .apparition)
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
        XCTAssertEqual(try barre(mt).panel.alphaValue, 1)
        XCTAssertFalse(try barre(mt).panel.ignoresMouseEvents)
        XCTAssertNil(souris.rappel, "plus rien n'écoute la souris")
    }
}
