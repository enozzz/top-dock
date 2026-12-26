import QuartzCore
import XCTest
@testable import TopDock

/// Le « + » qui apparaît pendant le survol sort du bord de la pastille qu'il suit telle qu'elle est affichée, et y
/// reste collé : la barre peut glisser en même temps (bureaux d'un autre écran révélés au début du survol), la loupe
/// peut avoir poussé cette pastille. Partie seule du bord affiché, avec son propre ressort, sa découpe restait en
/// arrière d'une pastille déjà lancée : le « + » se voyait à travers elle, comme sorti de son milieu, puis glissait
/// vers la droite.
@MainActor
final class ApparitionPlusSurvolTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let attente: AttenteFactice
    }

    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    /// A (2560 pt) avec B à sa gauche, bureaux unifiés, autres écrans au survol, une étagère : au survol de A, les
    /// bureaux de B arrivent à gauche, la pastille survolée restant sous la souris (la rangée glisse à gauche, ses
    /// pastilles à droite d'autant).
    private func monterDeuxEcrans() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            bureaux: [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1), Fabrique.bureaux("B", [7, 8, 9], actif: 7)],
            attente: attente,
            gestionBureaux: gestion,
            apps: donnees,
            appsOuvertes: source
        )
        gestion.espaces = mt.espaces
        // Réglages et pastilles posés sans animation : seuls le survol et l'apparition glissent ensuite.
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 490, debutIcones: 836)
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a"), Fenetre(id: 11, pid: 5, bundle: "app.b")],
            3: [Fenetre(id: 13, pid: 4, bundle: "app.a"), Fenetre(id: 14, pid: 5, bundle: "app.b")],
            4: [Fenetre(id: 15, pid: 7, bundle: "app.c")],
            7: [Fenetre(id: 20, pid: 4, bundle: "app.a"), Fenetre(id: 21, pid: 5, bundle: "app.b")],
            9: [Fenetre(id: 22, pid: 4, bundle: "app.a")],
        ]
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "app.b", pid: 5),
            AppOuverte(bundle: "app.c", pid: 7), AppOuverte(bundle: "com.apple.mail", pid: 6),
        ]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        reglages.logosAutresBureauxActifs = true
        mt.barres.reglages = reglages
        return preparer(mt, attente: attente)
    }

    /// Une seule barre, A : trois bureaux, des logos sur chacun ; tout tient, le survol n'étend rien.
    private func monterUnEcran() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(attente: attente, gestionBureaux: gestion)
        gestion.espaces = mt.espaces
        mt.apparence.animationsReduites = true
        mt.barres.reglages.logosAutresBureauxActifs = true
        mt.index.fenetresParBureau = [
            1: (0 ..< 3).map { Fenetre(id: CGWindowID(10 + $0), pid: 1, bundle: "app\($0)") },
            2: (0 ..< 3).map { Fenetre(id: CGWindowID(20 + $0), pid: 1, bundle: "app\($0)") },
            3: (0 ..< 2).map { Fenetre(id: CGWindowID(30 + $0), pid: 1, bundle: "app\($0)") },
        ]
        return preparer(mt, attente: attente)
    }

    /// Pastilles posées sans animation (animations réduites jusque-là) : seuls le survol et l'apparition glissent
    /// ensuite.
    private func preparer(_ mt: Montage, attente: AttenteFactice) -> Banc {
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        mt.apparence.animationsReduites = false
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, attente: attente)
    }

    /// La souris arrive sur le premier logo du bureau `bureau` de A et y bouge : survol, loupe ouverte.
    private func survoler(_ banc: Banc, bureau: UInt64) throws -> BarreVue {
        let mt = banc.mt
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: bureau))
        let logo = try XCTUnwrap(calques.montrees.first?.cadre)
        let couche = try XCTUnwrap(vue.contenu.layer)
        let point = couche.convert(CGPoint(x: logo.midX, y: logo.midY), from: calques.fond)
        let fenetre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        mt.ecrans.souris = CGPoint(x: fenetre.minX + point.x, y: 12)
        vue.suivre(point: point)
        // La fenêtre a pu s'élargir (loupe, bureaux révélés) : la souris, immobile à l'écran, s'est décalée dans la
        // vue.
        let decalage = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame).minX - fenetre.minX
        vue.suivre(point: NSPoint(x: point.x + 1 - decalage, y: point.y))
        XCTAssertTrue(vue.loupeActive, "loupe ouverte")
        return vue
    }

    /// Temps des calques de la barre suspendu (`speed` 0 sur `contenu`) : il n'avance que par `avancer`, et ce qui
    /// est ajouté ensuite commence à l'instant atteint. Suspendu dans la transaction de ce qui vient d'être ajouté (le
    /// survol), sans la valider avant : une animation validée avant la suspension n'est pas lue au même instant que
    /// celles validées après (Core Animation la recale d'une lecture de la présentation à l'autre), et le « + »
    /// paraîtrait décollé de sa pastille sans l'être à l'écran.
    @MainActor
    private final class Temps {
        let couche: CALayer
        private let debut: CFTimeInterval
        private(set) var ecoule: CFTimeInterval = 0

        init(_ vue: BarreVue) throws {
            couche = try XCTUnwrap(vue.contenu.layer)
            debut = couche.convertTime(CACurrentMediaTime(), from: nil)
            changerCalques(anime: false) {
                couche.speed = 0
                couche.timeOffset = debut
            }
            CATransaction.flush()
        }

        func avancer(_ duree: CFTimeInterval) {
            CATransaction.flush()
            ecoule += duree
            changerCalques(anime: false) { couche.timeOffset = debut + ecoule }
            CATransaction.flush()
        }
    }

    /// Une image : bord droit affiché de la pastille suivie, bord gauche de la découpe du « + » et le « + » lui-même,
    /// dans le repère de la vue.
    private struct Image {
        var bordPastille: CGFloat
        var decoupe: CGFloat
        var plus: ClosedRange<CGFloat>
    }

    private static func affiche(_ calque: CALayer) -> CGRect {
        (calque.presentation() ?? calque).frame
    }

    private func image(_ vue: BarreVue, suivie calques: CalquesPastille) -> Image {
        let rangee = Self.affiche(vue.rangee).minX
        let bord = rangee + Self.affiche(calques.fond).minX + Self.affiche(calques.forme).maxX
        let decoupe = rangee + Self.affiche(vue.boutonAjout.decoupe).minX
        let plus = Self.affiche(vue.boutonAjout.fond)
        return Image(bordPastille: bord, decoupe: decoupe, plus: (decoupe + plus.minX) ... (decoupe + plus.maxX))
    }

    /// Images toutes les 20 ms pendant 0,4 s, la première à l'apparition (validée avant d'être lue).
    private func relever(_ vue: BarreVue, suivie calques: CalquesPastille, temps: Temps) -> [Image] {
        CATransaction.flush()
        return (0 ..< 20).map { _ in
            let image = image(vue, suivie: calques)
            temps.avancer(0.02)
            return image
        }
    }

    /// Le « + » collé au bord de sa pastille sur toutes les images, sorti de derrière elle (jamais à travers), et
    /// arrivé à sa place.
    private func verifierColle(_ images: [Image], fichier: StaticString = #filePath, ligne: UInt = #line) {
        let ecart = images.map { abs($0.decoupe - $0.bordPastille) }.max() ?? 0
        let auTravers = images.map { $0.bordPastille - max($0.decoupe, $0.plus.lowerBound) }.max() ?? 0
        let releve = images.map { "pastille \($0.bordPastille), découpe \($0.decoupe), + \($0.plus)" }
            .joined(separator: " | ")
        XCTAssertLessThanOrEqual(ecart, 0.5, "découpe au bord de la pastille : \(releve)", file: fichier, line: ligne)
        XCTAssertLessThanOrEqual(auTravers, 0.5, "rien du « + » avant ce bord : \(releve)", file: fichier, line: ligne)
        guard let premiere = images.first, let derniere = images.last else { return }
        XCTAssertLessThanOrEqual(
            premiere.plus.upperBound,
            premiere.decoupe + 0.5,
            "caché sous la pastille au départ",
            file: fichier,
            line: ligne
        )
        XCTAssertGreaterThan(
            derniere.plus.lowerBound,
            derniere.bordPastille,
            "sorti à droite de la pastille",
            file: fichier,
            line: ligne
        )
    }

    // MARK: - Barre qui s'étend au survol

    /// Les bureaux d'un autre écran révélés au début du survol : le « + » vient avec eux, dans le même glissement, et
    /// sort du bord de sa pastille, collé à elle. Arrivé après la pause, il relançait la barre qui ralentissait déjà.
    func testBureauxDUnAutreEcranRevelesAuSurvol_lePlusVientDansLeMemeGlissement() async throws {
        let banc = monterDeuxEcrans()
        let vue = try survoler(banc, bureau: 3)
        let temps = try Temps(vue)
        XCTAssertEqual(banc.mt.barres.barres["A"]?.contenus.map(\.bureau).prefix(4), [7, 8, 9, 1], "B arrivé à gauche")
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » vient avec eux, sans attendre la pause")
        let rangSuivi = try XCTUnwrap(vue.boutonAjout.place?.apres)
        XCTAssertEqual(banc.mt.barres.barres["A"]?.contenus[safe: rangSuivi]?.bureau, 4, "après les bureaux de A")
        let suivie = try XCTUnwrap(vue.calques(du: 4))
        let images = relever(vue, suivie: suivie, temps: temps)
        let bords = images.map(\.bordPastille)
        let course = (bords.max() ?? 0) - (bords.min() ?? 0)
        XCTAssertLessThanOrEqual(course, 0.5, "la pastille ne bouge pas à l'écran : \(bords)")
        verifierColle(images)
        // La pause passée, rien ne repart.
        let avant = Set(vue.rangee.animationKeys() ?? [])
        await banc.attente.avancer(OutilsBureaux.delaiAjoutParDefaut)
        XCTAssertEqual(Set(vue.rangee.animationKeys() ?? []).subtracting(avant), [], "aucun second glissement")
    }

    // MARK: - Loupe ouverte

    func testLoupeOuverte_lePlusSortDuBordEtireDeSaPastille() async throws {
        let banc = monterUnEcran()
        let vue = try survoler(banc, bureau: 1)
        let temps = try Temps(vue)
        let suivie = try XCTUnwrap(vue.calques(du: 3))
        XCTAssertGreaterThan(suivie.etendue?.decalage ?? 0, 1, "la loupe pousse la dernière pastille")
        await banc.attente.avancer(OutilsBureaux.delaiAjoutParDefaut)
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » est apparu")
        verifierColle(relever(vue, suivie: suivie, temps: temps))
    }

    // MARK: - Glissements repris

    func testGlissementsHorizontaux_bordGaucheOuDroitDuCalque() throws {
        let calque = CALayer()
        let position = CASpringAnimation(perceptualDuration: 0.2, bounce: 0)
        position.keyPath = "position"
        position.isAdditive = true
        position.fromValue = NSValue(point: NSPoint(x: -40, y: 3))
        position.toValue = NSValue(point: .zero)
        position.beginTime = 12
        position.duration = 0.3
        let taille = CABasicAnimation(keyPath: "bounds.size")
        taille.isAdditive = true
        taille.fromValue = NSValue(size: NSSize(width: -20, height: 0))
        taille.toValue = NSValue(size: .zero)
        let absolue = CABasicAnimation(keyPath: "position")
        absolue.fromValue = NSValue(point: NSPoint(x: 5, y: 0))
        let opacite = CABasicAnimation(keyPath: "opacity")
        opacite.isAdditive = true
        opacite.fromValue = 0.5
        calque.add(position, forKey: "glissement.position.a")
        calque.add(taille, forKey: "glissement.bounds.size.b")
        calque.add(absolue, forKey: "autre")
        calque.add(opacite, forKey: "opacity")

        let droit = GlissementAdditif.horizontaux(calque, largeur: 0.5)
        let ecarts = droit.compactMap { ($0.fromValue as? NSValue)?.pointValue }
        XCTAssertEqual(Set(ecarts.map(\.x)), [-40, -10], "position, puis moitié de la largeur ; rien d'autre")
        XCTAssertEqual(Set(ecarts.map(\.y)), [0], "seulement l'horizontale")
        XCTAssertTrue(droit.allSatisfy { $0.keyPath == "position" && $0.isAdditive })
        let ressort = try XCTUnwrap(droit.first { $0 is CASpringAnimation })
        XCTAssertEqual(ressort.beginTime, 12, "même départ")
        XCTAssertEqual(ressort.duration, 0.3, "même durée")
        let gauche = GlissementAdditif.horizontaux(calque, largeur: -0.5)
        XCTAssertEqual(Set(gauche.compactMap { ($0.fromValue as? NSValue)?.pointValue.x }), [-40, 10])
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
