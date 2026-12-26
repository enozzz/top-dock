import QuartzCore
import XCTest
@testable import TopDock

/// « + » réactif : il apparaît après une courte pause du survol (50 ms, délai piloté par `AttenteFactice`),
/// ses fondus sont courts et démarrent fort (pas de ressort, qui part à vitesse nulle), et il s'efface dès
/// que la souris quitte la barre affichée, même si la fenêtre de la barre la contient encore.
@MainActor
final class PlusReactifTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let attente: AttenteFactice
    }

    private func monter() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(attente: attente, gestionBureaux: gestion)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, attente: attente)
    }

    private func vue(_ mt: Montage) throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
    }

    /// Survol de la pastille `index` de A, jusqu'à l'apparition du « + ».
    private func faireApparaitre(_ banc: Banc, _ index: Int = 1) async throws {
        try banc.mt.sourisSurLaBarre("A")
        banc.mt.barres.entrer(identifiant: "A", index: index)
        await banc.attente.avancer(OutilsBureaux.delaiAjoutParDefaut)
        XCTAssertTrue(try vue(banc.mt).boutonAjout.visible, "le « + » est apparu")
    }

    /// Fondu d'apparition confié au serveur de rendu, puis `duree` de temps réel (au moins : sous la charge,
    /// plus, ce qui ne change rien à un fondu attendu fini).
    private func laisserAfficher(_ duree: Duration = .milliseconds(200)) async throws {
        CATransaction.flush()
        try await Task.sleep(for: duree)
    }

    /// Temps du fond du « + » figé à `instant` (secondes ; le fond est dans la fenêtre de la barre, un
    /// contexte : ses animations y restent). Un fondu ajouté ensuite commence à l'instant figé et n'avance
    /// que par un nouvel `instant` posé : jamais fini ni retiré avant d'être lu, quel que soit le temps
    /// réel (sous la charge, celui des `Task.yield` d'`avancer` dépassait ses 0,1 à 0,15 s). Ni sa durée
    /// ni sa courbe n'en dépendent. Les changements en attente sont validés avant : un fondu encore non
    /// validé prendrait le nouvel instant pour début.
    private func figerFondu(_ vue: BarreVue, a instant: CFTimeInterval = 0) {
        CATransaction.flush()
        changerCalques(anime: false) {
            vue.boutonAjout.fond.speed = 0
            vue.boutonAjout.fond.timeOffset = instant
        }
        CATransaction.flush()
    }

    /// Fondu explicite de l'opacité du « + » (une `CABasicAnimation`, pas un ressort), lu validé : la
    /// validation, que la boucle du fil principal fait plus ou moins tôt selon la charge, a déjà eu lieu.
    private func fondu(_ vue: BarreVue) throws -> CABasicAnimation {
        CATransaction.flush()
        let animation = try XCTUnwrap(vue.boutonAjout.fond.animation(forKey: BoutonAjout.cleFondu) as? CABasicAnimation)
        XCTAssertFalse(animation is CASpringAnimation, "pas de ressort : il partirait à vitesse nulle")
        return animation
    }

    /// Avancement de la courbe `fonction` au temps relatif `x` (0 à 1).
    private static func avancement(_ fonction: CAMediaTimingFunction?, a x: Double) -> Double {
        guard let fonction else { return x }
        var points = [Float](repeating: 0, count: 2)
        var controle: [(Double, Double)] = []
        for indice in 1 ... 2 {
            fonction.getControlPoint(at: indice, values: &points)
            controle.append((Double(points[0]), Double(points[1])))
        }
        func bezier(_ param: Double, _ premier: Double, _ second: Double) -> Double {
            let reste = 1 - param
            return 3 * reste * reste * param * premier + 3 * reste * param * param * second + param * param * param
        }
        var (bas, haut) = (0.0, 1.0)
        for _ in 0 ..< 60 {
            let milieu = (bas + haut) / 2
            if bezier(milieu, controle[0].0, controle[1].0) < x {
                bas = milieu
            } else {
                haut = milieu
            }
        }
        return bezier(bas, controle[0].1, controle[1].1)
    }

    /// Part du fondu faite à la première image (60 i/s).
    private static func premiereImage(_ fondu: CABasicAnimation) -> Double {
        avancement(fondu.timingFunction, a: min(1, (1.0 / 60) / fondu.duration))
    }

    // MARK: - Délai d'apparition

    func testDelaiParDefaut_cinquanteMillisecondes() {
        XCTAssertEqual(OutilsBureaux.delaiAjoutParDefaut, .milliseconds(50))
    }

    func testApparition_apresCinquanteMillisecondesDeSurvol() async throws {
        let banc = monter()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        await banc.attente.avancer(.milliseconds(45))
        XCTAssertFalse(try vue(mt).boutonAjout.visible, "pas encore : la souris peut ne faire que passer")
        XCTAssertNil(mt.barres.barres["A"]?.disposition?.boutonAjout)
        await banc.attente.avancer(.milliseconds(5))
        XCTAssertTrue(try vue(mt).boutonAjout.visible, "apparu à 50 ms")
        XCTAssertTrue(banc.attente.demandees.contains(.milliseconds(50)), "délai demandé à la doublure")
    }

    func testTraverseeDeLaBarre_pasDeBouton() async throws {
        let banc = monter()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        await banc.attente.avancer(.milliseconds(40))
        XCTAssertNil(mt.barres.barres["A"]?.disposition?.boutonAjout, "pas encore apparu à la sortie")
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        await banc.attente.avancer(.milliseconds(200))
        XCTAssertFalse(try vue(mt).boutonAjout.visible, "une souris qui traverse ne fait pas clignoter le « + »")
        XCTAssertEqual(try vue(mt).boutonAjout.fond.opacity, 0)
    }

    func testBarreLongee_laPauseRepartAChaquePastille() async throws {
        let banc = monter()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        // La souris longe le haut de l'écran : une pastille toutes les 40 ms.
        for index in 0 ..< 3 {
            mt.barres.entrer(identifiant: "A", index: index)
            await banc.attente.avancer(.milliseconds(40))
        }
        XCTAssertFalse(try vue(mt).boutonAjout.visible, "pas de « + » au passage")
        // Arrêtée sur la dernière : le « + » vient 50 ms après son entrée.
        await banc.attente.avancer(.milliseconds(5))
        XCTAssertFalse(try vue(mt).boutonAjout.visible, "45 ms sur la même pastille : pas encore")
        await banc.attente.avancer(.milliseconds(5))
        XCTAssertTrue(try vue(mt).boutonAjout.visible, "50 ms sur la même pastille : le « + »")
    }

    // MARK: - Fondus

    func testFonduDEntree_courtEtQuiDemarreFort() async throws {
        let banc = monter()
        try figerFondu(vue(banc.mt))
        try await faireApparaitre(banc)
        let vue = try vue(banc.mt)
        let fondu = try fondu(vue)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)
        XCTAssertEqual(fondu.toValue as? Float, 1)
        XCTAssertEqual(fondu.fromValue as? Float, 0)
        XCTAssertLessThanOrEqual(fondu.duration, 0.15)
        let premiere = Self.premiereImage(fondu)
        print("Plus réactif : apparition \(fondu.duration) s, \(Int(premiere * 100)) % à la première image")
        XCTAssertGreaterThanOrEqual(premiere, 0.3, "visible dès la première image (un ressort en faisait 4 %)")
    }

    func testFonduDeSortie_courtEtQuiDemarreFort() async throws {
        let banc = monter()
        try figerFondu(vue(banc.mt))
        try await faireApparaitre(banc)
        // Fondu d'entrée fini (posé 1 s plus tard) : opacité affichée 1, que le fondu de sortie reprend.
        try figerFondu(vue(banc.mt), a: 1)
        XCTAssertEqual(try vue(banc.mt).boutonAjout.fond.presentation()?.opacity, 1, "entrée finie")
        banc.mt.sourisAilleurs()
        banc.mt.barres.quitterPastille()
        let vue = try vue(banc.mt)
        XCTAssertFalse(vue.boutonAjout.visible)
        let fondu = try fondu(vue)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 0)
        XCTAssertEqual(fondu.toValue as? Float, 0)
        XCTAssertLessThanOrEqual(fondu.duration, 0.1)
        let premiere = Self.premiereImage(fondu)
        print("Plus réactif : disparition \(fondu.duration) s, \(Int(premiere * 100)) % à la première image")
        XCTAssertGreaterThanOrEqual(premiere, 0.4, "la moitié effacée dès la première image")
    }

    /// Rendu réel : le « + » sort de derrière la dernière pastille sans que rien de lui (fond ni croix) ne se
    /// voie à travers elle, alors que son fondu démarre fort ; à 50 ms, il est déjà visible à sa droite.
    func testApparition_renduReel_rienAuTraversDeLaDernierePastille() async throws {
        let banc = monter()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.finirGlissement("A")
        let vue = try vue(mt)
        // `CARenderer` ne dessine rien d'un calque confié à une fenêtre : la rangée passe sous une racine hors
        // écran (comme `ApparitionPlusTests.testApparitionDuPlus_renduReel_rienNeSaute`).
        let contenu = try XCTUnwrap(vue.contenu.layer)
        let racine = CALayer()
        changerCalques(anime: false) {
            // Plus large que la fenêtre d'avant : la place du « + » est rendue aussi.
            racine.frame = contenu.bounds.union(contenu.bounds.offsetBy(dx: 80, dy: 0))
            racine.isGeometryFlipped = contenu.isGeometryFlipped
        }
        // Racine confiée au rendu et temps figé avant l'apparition : ses animations (fondu, glissements du
        // « + », de la découpe et de la rangée) prennent `tempsFige` pour début à leur validation, quel que
        // soit le moment où elle a lieu, et ne finissent jamais ; chaque image est rendue à un instant posé.
        let rendu = try RenduHorsEcran(racine)
        changerCalques(anime: false) { racine.addSublayer(vue.rangee) }
        let derniere = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles.last)
        let debut = vue.cadreRangee.minX + derniere.x
        let pastille = Int(debut.rounded(.down)) ..< Int((debut + derniere.largeur).rounded(.up))
        let aDroite = pastille.upperBound ..< Int(racine.bounds.width)
        // Couleurs du survol posées (leurs ressorts finis) : seul le « + » peut changer l'image.
        RenduHorsEcran.retirerAnimations(vue.rangee)
        let avant = try rendu.rendre()

        await banc.attente.avancer(OutilsBureaux.delaiAjoutParDefaut)
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » est apparu")
        XCTAssertGreaterThan(try fondu(vue).duration, 0, "fondu lancé")
        // Validées (tôt ou tard) sous la racine figée : toutes commencent à `tempsFige`, rien n'est retiré.
        CATransaction.flush()
        let animees = RenduHorsEcran.animations(vue.rangee)
        let cles = animees.map(\.cle)
        XCTAssertTrue(cles.contains(BoutonAjout.cleFondu), "fondu compris : \(cles)")
        XCTAssertTrue(cles.contains { $0.hasPrefix("glissement.position") }, "glissement compris : \(cles)")
        XCTAssertEqual(Set(animees.map(\.debut)), [RenduHorsEcran.tempsFige], "début au temps figé : \(animees)")
        let instants = [("première image", 0.0), ("16 ms", 1.0 / 60), ("33 ms", 2.0 / 60), ("50 ms", 0.05)]
        for (instant, plusTard) in instants {
            rendu.instant = plusTard
            let image = try rendu.rendre()
            let auTravers = image.pixelsDifferents(de: avant, colonnes: pastille)
            XCTAssertEqual(auTravers, 0, "\(instant) : \(auTravers) pixels du « + » à travers la dernière pastille")
            if plusTard >= 0.05 {
                XCTAssertGreaterThan(image.pixelsDifferents(de: avant, colonnes: aDroite), 0, "visible à 50 ms")
            }
        }
    }

    func testReduireLesAnimations_fonduCourtSansGlissement() async throws {
        let banc = monter()
        banc.mt.apparence.animationsReduites = true
        banc.mt.barres.rafraichir()
        try await faireApparaitre(banc)
        let vue = try vue(banc.mt)
        let fond = vue.boutonAjout.fond
        XCTAssertLessThanOrEqual(try fondu(vue).duration, 0.15, "fondu court, comme les autres")
        XCTAssertTrue(
            (fond.animationKeys() ?? []).allSatisfy { !$0.hasPrefix("glissement") },
            "pas de glissement"
        )
        try await laisserAfficher()
        banc.mt.sourisAilleurs()
        banc.mt.barres.quitterPastille()
        XCTAssertLessThanOrEqual(try fondu(vue).duration, 0.15)
    }

    func testApparitionInterrompue_repartDeLOpaciteAffichee() async throws {
        let banc = monter()
        let vue = try vue(banc.mt)
        figerFondu(vue)
        try await faireApparaitre(banc)
        let fond = vue.boutonAjout.fond
        // Sortie au milieu de l'apparition (posée à 40 ms, pas attendue) : le fondu de sortie part de
        // l'opacité affichée.
        figerFondu(vue, a: 0.04)
        let affichee = try XCTUnwrap(fond.presentation()).opacity
        XCTAssertLessThan(affichee, 1, "apparition pas finie")
        banc.mt.sourisAilleurs()
        banc.mt.barres.quitterPastille()
        let depart = try XCTUnwrap(fondu(vue).fromValue as? Float)
        XCTAssertGreaterThan(depart, 0, "déjà en partie visible")
        XCTAssertEqual(depart, affichee, accuracy: 0.15, "aucun saut : le fondu part de l'affichage")
    }
}

// MARK: - Effacement anticipé

extension PlusReactifTests {
    /// Le vrai cas : logos coupés, la barre s'étend au survol (avec le « + »), puis rétrécit pendant le
    /// survol (logos de nouveau coupés, « + » gardé). Pendant ce glissement, la fenêtre couvre l'union de
    /// l'ancienne et de la nouvelle place : la souris restée au bout de l'ancienne est dans la fenêtre, mais
    /// hors de la barre affichée (`Barre.cadre`).
    private func monterPuisRetrecirSousLaSouris() async throws -> Banc {
        let banc = monter()
        let mt = banc.mt
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 820, debutIcones: 820)
        mt.index.fenetresParBureau = [2: (0 ..< 12).map { Fenetre(id: CGWindowID($0), pid: 1, bundle: "app") }]
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        let initiale = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        let etendue = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertNotNil(etendue.disposition?.boutonAjout, "le « + » vient avec l'extension")
        mt.barres.finirGlissement("A")
        try await laisserAfficher()
        let parametres = mt.miseEnPage.parametres
        let retrecie = try XCTUnwrap(parametres.etendre(
            initiale,
            logos: etendue.contenus.map(\.fenetres.count),
            ancre: 1,
            largeurEcran: etendue.ecran.cadre.width,
            boutonAjout: etendue.contenus.count - 1,
            logosEntiers: false
        ))
        mt.barres.appliquerExtension(retrecie, identifiant: "A")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertLessThan(barre.cadre.width, etendue.cadre.width, "la barre rétrécit")
        XCTAssertEqual(barre.panel.frame, barre.cadre.union(etendue.cadre), "fenêtre sur l'union pendant le glissement")
        // Souris au bout de l'ancienne place, à droite de la nouvelle.
        mt.ecrans.souris = CGPoint(x: (barre.cadre.maxX + etendue.cadre.maxX) / 2, y: barre.cadre.midY)
        XCTAssertTrue(BarresController.contient(barre.panel.frame, mt.ecrans.souris))
        XCTAssertFalse(BarresController.contient(barre.cadre, mt.ecrans.souris))
        return banc
    }

    func testSourisHorsDeLaBarreDansSaFenetre_lePlusSEffaceAussitot() async throws {
        let banc = try await monterPuisRetrecirSousLaSouris()
        let mt = banc.mt
        mt.barres.quitterPastille()
        let vue = try vue(mt)
        XCTAssertNotNil(mt.barres.survol, "le survol continue (vérifié dans 100 ms)")
        XCTAssertNotNil(mt.barres.barres["A"]?.disposition?.boutonAjout, "la disposition ne bouge pas encore")
        XCTAssertTrue(vue.boutonAjout.visible, "sa place et sa zone restent")
        XCTAssertTrue(vue.boutonAjout.estompe)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 0, "effacé sans attendre la fin du survol")
        XCTAssertLessThanOrEqual(try fondu(vue).duration, 0.1)
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        XCTAssertFalse(
            vue.boutonAjout.cliquer(a: NSPoint(x: zone.midX, y: 1), hauteur: vue.hauteurBarre),
            "effacé, il ignore les clics"
        )

        // De retour sur une pastille : le « + » revient.
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertFalse(vue.boutonAjout.estompe)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)
    }

    func testSourisRevenueSurLePlus_ilRevientAussitot() async throws {
        let banc = try await monterPuisRetrecirSousLaSouris()
        let mt = banc.mt
        mt.barres.quitterPastille()
        let vue = try vue(mt)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 0)
        // Sur le « + » (dans la barre, sur aucune pastille) : il revient dès le mouvement, sans attendre la
        // vérification suivante.
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        mt.ecrans.souris = CGPoint(x: barre.panel.frame.minX + zone.midX, y: barre.cadre.midY)
        vue.suivre(point: NSPoint(x: zone.midX, y: vue.hauteurBarre / 2))
        XCTAssertNotNil(mt.barres.survol)
        XCTAssertFalse(vue.boutonAjout.estompe)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)
    }

    func testSourisRevenueSurLaBarre_laVerificationLeRamene() async throws {
        let banc = try await monterPuisRetrecirSousLaSouris()
        let mt = banc.mt
        mt.barres.quitterPastille()
        let vue = try vue(mt)
        XCTAssertTrue(vue.boutonAjout.estompe)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        mt.ecrans.souris = CGPoint(x: barre.cadre.maxX - 1, y: barre.cadre.midY)
        mt.barres.sortir()
        XCTAssertNotNil(mt.barres.survol)
        XCTAssertFalse(vue.boutonAjout.estompe)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)
    }

    func testSurLePlus_ilResteAffiche() async throws {
        let banc = monter()
        let mt = banc.mt
        try await faireApparaitre(banc)
        try await laisserAfficher()
        mt.barres.finirGlissement("A")
        let vue = try vue(mt)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        mt.ecrans.souris = CGPoint(x: barre.panel.frame.minX + zone.midX, y: barre.cadre.midY)
        mt.barres.quitterPastille()
        XCTAssertNotNil(mt.barres.survol)
        XCTAssertFalse(vue.boutonAjout.estompe, "souris sur le « + » : il reste")
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)
    }

    func testEffacePuisSortieDuSurvol_disparitionSansSaut() async throws {
        let banc = try await monterPuisRetrecirSousLaSouris()
        let mt = banc.mt
        mt.barres.quitterPastille()
        XCTAssertTrue(try vue(mt).boutonAjout.estompe)
        let vue = try vue(mt)
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertNil(mt.barres.survol)
        XCTAssertNil(mt.barres.barres["A"]?.disposition?.boutonAjout)
        XCTAssertFalse(vue.boutonAjout.visible)
        XCTAssertFalse(vue.boutonAjout.estompe, "remis à zéro pour le prochain survol")
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 0)

        // Survol suivant : il réapparaît normalement.
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        try await faireApparaitre(banc)
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)
    }

    /// Pendant le glissement d'apparition, le « + » affiché est encore en partie coupé sous la dernière
    /// pastille : sa zone n'y commence pas (un clic sur la pastille ne crée pas de bureau).
    func testPendantLApparition_laDernierePastilleGardeSaZone() async throws {
        let banc = monter()
        let mt = banc.mt
        let vue = try vue(mt)
        // Temps de la rangée figé (elle est dans la fenêtre de la barre : ses animations y restent) : le
        // glissement commence à l'instant figé et est lu 20 ms plus tard, posés, pas attendus.
        changerCalques(anime: false) {
            vue.rangee.speed = 0
            vue.rangee.timeOffset = 0
        }
        try await faireApparaitre(banc, 2)
        CATransaction.flush()
        changerCalques(anime: false) { vue.rangee.timeOffset = 0.02 }
        // Glissement encore en cours (0,35 s) : zones lues sur l'affichage.
        let derniere = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles.last)
        XCTAssertLessThan(
            vue.boutonAjout.cadreDansRangee(affiche: true).minX,
            derniere.x + derniere.largeur,
            "le « + » affiché est encore sous la dernière pastille"
        )
        let point = NSPoint(x: vue.cadreRangee.minX + derniere.x + derniere.largeur - 1, y: vue.hauteurBarre / 2)
        XCTAssertEqual(vue.pastille(a: point), 2, "toujours la dernière pastille")
        XCTAssertFalse(vue.boutonAjout.contient(point, hauteur: vue.hauteurBarre), "pas le « + »")
    }

    /// Avec l'extension des logos, la dernière pastille s'élargit en même temps que le « + » apparaît : la
    /// découpe part de son bord affiché et glisse avec elle (il sort vraiment de derrière elle).
    func testAvecLExtension_laDecoupePartDuBordAfficheDeLaDernierePastille() throws {
        let banc = monter()
        let mt = banc.mt
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 820, debutIcones: 820)
        mt.index.fenetresParBureau = [3: (0 ..< 12).map { Fenetre(id: CGWindowID($0), pid: 1, bundle: "app") }]
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        let vue = try vue(mt)
        let derniere = mt.barres.barres["A"]?.contenus.last?.bureau
        let calques = try XCTUnwrap(derniere.flatMap { vue.calques(du: $0) })
        // Validée, la rangée est affichée telle que posée (sans cela, la présentation est celle d'avant le montage).
        CATransaction.flush()
        let bordAvant = (calques.fond.presentation() ?? calques.fond).frame.maxX
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » vient avec l'extension")
        let decoupe = vue.boutonAjout.decoupe
        XCTAssertGreaterThan(decoupe.frame.minX, bordAvant + 1, "la dernière pastille s'élargit")
        let ecart = (decoupe.animationKeys() ?? []).filter { $0.hasPrefix("glissement.position") }
            .compactMap { (decoupe.animation(forKey: $0) as? CABasicAnimation)?.fromValue as? NSValue }
            .map(\.pointValue.x).reduce(0, +)
        XCTAssertEqual(decoupe.frame.minX + ecart, bordAvant, accuracy: 0.5, "départ au bord affiché de la pastille")
    }
}
