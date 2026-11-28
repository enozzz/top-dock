import XCTest
@testable import TopDock

/// La barre glissait encore vers la gauche quand la souris passait des
/// pastilles de l'autre écran à celles de l'écran de la barre. Réglages : position manuelle (bord gauche à
/// 820 pt), places posées pour les bureaux et l'étagère, mode fondu, « clic seulement », bureaux unifiés.
@MainActor
final class SurvolEntreEcransTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()
    private let gestion = GestionBureauxFactice()

    /// A (2560 pt) avec B (1920 pt) à sa gauche : quatre bureaux sur A, trois sur B, des logos et une
    /// étagère de dix apps.
    private func monter(reduites: Bool = true, bADroite: Bool = false) -> (Montage, AttenteFactice) {
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: bADroite ? 2560 : -1920)],
            bureaux: [Fabrique.bureaux("A", [1, 6, 7, 8], actif: 1), Fabrique.bureaux("B", [205, 15, 16], actif: 16)],
            attente: attente,
            gestionBureaux: gestion,
            apps: donnees,
            appsOuvertes: source
        )
        gestion.espaces = mt.espaces
        mt.apparence.animationsReduites = reduites
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 489, debutIcones: 833)
        mt.index.fenetresParBureau = [
            1: [
                Fenetre(id: 10, pid: 4, bundle: "app.a"), Fenetre(id: 11, pid: 5, bundle: "app.b"),
                Fenetre(id: 12, pid: 7, bundle: "app.c"), Fenetre(id: 16, pid: 8, bundle: "app.d"),
            ],
            7: [Fenetre(id: 13, pid: 4, bundle: "app.a")],
            205: [Fenetre(id: 20, pid: 4, bundle: "app.a"), Fenetre(id: 21, pid: 5, bundle: "app.b")],
            16: (30 ..< 36).map { Fenetre(id: CGWindowID($0), pid: pid_t($0), bundle: "app.\($0)") },
        ]
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "app.b", pid: 5),
            AppOuverte(bundle: "app.c", pid: 7), AppOuverte(bundle: "app.d", pid: 8),
        ] + (30 ..< 36).map { AppOuverte(bundle: "app.\($0)", pid: pid_t($0)) }
            + (40 ..< 50).map { AppOuverte(bundle: "etagere.\($0)", pid: pid_t($0)) }
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        reglages.logosAutresBureauxActifs = true
        reglages.margeReduite = 20
        reglages.zones.chevauchement = .fondu
        var surcharges = SurchargesEcran()
        surcharges.parties = PlacesParties(bureaux: 724, etagere: 254)
        surcharges.position = PositionBarre(cible: .manuelle, reference: .tout, alignement: .gauche, valeur: 820)
        reglages.surchargesEcrans["A"] = surcharges
        mt.barres.reglages = reglages
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return (mt, attente)
    }

    /// La souris à l'abscisse d'écran `x`, montrée au contrôleur puis à la vue (dans son repère, qui suit la fenêtre).
    private func souris(_ mt: Montage, ecran x: CGFloat) throws {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        mt.ecrans.souris = CGPoint(x: x, y: barre.cadre.midY)
        barre.panel.vue.suivre(point: NSPoint(x: x - barre.panel.frame.minX, y: barre.panel.vue.hauteurBarre / 2))
        mt.barres.finirGlissement("A")
    }

    /// Centre de la pastille du bureau `bureau` à l'écran.
    private func centre(_ mt: Montage, bureau: UInt64) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        let pastille = try XCTUnwrap(barre.disposition?.pastilles[safe: rang])
        return barre.cadre.minX + pastille.x + pastille.largeur / 2
    }

    /// Bureau sous la souris à l'abscisse d'écran `x`, tel que la barre est disposée.
    private func bureauSous(_ mt: Montage, ecran x: CGFloat) -> UInt64? {
        guard let barre = mt.barres.barres["A"], let disposition = barre.disposition else { return nil }
        let rang = disposition.pastilles.firstIndex {
            x >= barre.cadre.minX + $0.x && x < barre.cadre.minX + $0.x + $0.largeur
        }
        return rang.flatMap { barre.contenus[safe: $0]?.bureau }
    }

    /// Bord gauche de la barre à chaque pas : ses sauts, et le plus grand déplacement de l'élément visé (`Ancrage`).
    private struct Trajet {
        var bord: CGFloat
        var sauts: [String] = []

        @MainActor
        mutating func noter(_ mt: Montage, x: CGFloat) throws {
            let nouveau = try XCTUnwrap(mt.barres.barres["A"]?.cadre.minX)
            guard nouveau != bord else { return }
            // Seul le « + » qui passe d'un écran à l'autre la décale, de sa place (~30 pt), la première fois : ensuite
            // il la laisse vide en partant et la reprend en revenant.
            if abs(nouveau - bord) > 34 {
                sauts.append("x \(x) : bord \(bord) → \(nouveau)")
            }
            bord = nouveau
        }
    }

    /// Bord gauche à l'écran des pastilles des bureaux (l'étagère, au bout de la rangée, suit le « + » de A).
    private func bords(_ mt: Montage) throws -> [CGFloat] {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        return zip(barre.contenus, disposition.pastilles).filter { !$0.0.etagere }.map { barre.cadre.minX + $0.1.x }
    }

    /// Bureau de la pastille que le « + » suit.
    private func suiviParLePlus(_ mt: Montage) -> UInt64? {
        guard let barre = mt.barres.barres["A"], let bouton = barre.disposition?.boutonAjout else { return nil }
        return barre.contenus[safe: bouton.apres]?.bureau
    }

    private func verifier(_ mt: Montage, _ trajet: Trajet, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(trajet.sauts, [], "la barre ne saute pas", file: file, line: line)
        let vise = try XCTUnwrap(mt.barres.suiviVise.parEcran["A"], file: file, line: line)
        XCTAssertGreaterThan(vise.nombre, 0, "des dispositions pendant le survol", file: file, line: line)
        XCTAssertLessThanOrEqual(vise.max, 0.5, "l'élément visé ne bouge pas", file: file, line: line)
    }

    /// La souris s'arrête : la loupe adoucie la rejoint, image après image, et le « + » en attente suit la pastille.
    private func rattraper(_ vue: BarreVue, _ mt: Montage, _ trajet: inout Trajet, x: CGFloat) throws {
        for _ in 0 ..< 60 {
            try souris(mt, ecran: x)
            vue.continuerLoupe()
            try trajet.noter(mt, x: x)
        }
    }

    func testDeLAutreEcranAuxBureauxDeLEcran_laBarreNeGlissePas() async throws {
        let (mt, attente) = monter()
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        try souris(mt, ecran: x)
        let ordre = try XCTUnwrap(mt.barres.barres["A"]?.contenus.map(\.bureau))
        XCTAssertEqual(Array(ordre.prefix(4)), [205, 15, 16, 1], "les bureaux de B à gauche")
        // Jusqu'au milieu de la première pastille de B, puis retour jusqu'à la dernière de A.
        var trajet = try Trajet(bord: XCTUnwrap(mt.barres.barres["A"]?.cadre.minX))
        let premiere = try centre(mt, bureau: 205)
        while x > premiere {
            x -= 1
            try souris(mt, ecran: x)
            try trajet.noter(mt, x: x)
        }
        XCTAssertEqual(suiviParLePlus(mt), 16, "sur les bureaux de B, le « + » les suit")
        let derniere = try centre(mt, bureau: 8)
        while x < derniere {
            x += 1
            try souris(mt, ecran: x)
            try trajet.noter(mt, x: x)
        }
        XCTAssertEqual(bureauSous(mt, ecran: x), 8)
        XCTAssertEqual(suiviParLePlus(mt), 8, "de retour sur ceux de A, il les suit")
        try verifier(mt, trajet)
    }

    /// Loupe adoucie (elle suit la souris avec un temps de retard) et souris rapide, de la
    /// dernière pastille de B jusqu'à la dernière de A, et retour. En retard, la loupe montrait la souris sur le
    /// « + » (entre les bureaux de B et ceux de A) quand, au repos, elle était déjà sur la première pastille de A :
    /// le « + » partait au bout des bureaux de A, et la barre le suivait jusqu'au bord gauche de l'écran.
    func testLoupeAdoucie_sourisRapide_laBarreNeGlissePas() async throws {
        let (mt, attente) = monter()
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        try souris(mt, ecran: x)
        let seize = try centre(mt, bureau: 16)
        while x > seize {
            x -= 1
            try souris(mt, ecran: x)
        }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        mt.apparence.animationsReduites = false
        vue.ressorts.animationsReduites = false
        vue.loupeLissee = true
        var trajet = try Trajet(bord: XCTUnwrap(mt.barres.barres["A"]?.cadre.minX))
        for pas in [8, 12, 16, 20] {
            var essai = x
            let fin = try centre(mt, bureau: 8)
            while essai < fin {
                essai += CGFloat(pas)
                try souris(mt, ecran: essai)
                vue.continuerLoupe()
                try trajet.noter(mt, x: essai)
            }
            try rattraper(vue, mt, &trajet, x: essai)
            XCTAssertEqual(suiviParLePlus(mt), 8, "pas \(pas) : arrivé sur A, le « + » suit ses bureaux")
            while essai > x {
                essai -= CGFloat(pas)
                try souris(mt, ecran: essai)
                vue.continuerLoupe()
                try trajet.noter(mt, x: essai)
            }
            try rattraper(vue, mt, &trajet, x: essai)
            XCTAssertEqual(suiviParLePlus(mt), 16, "pas \(pas) : revenu sur B, le « + » suit ses bureaux")
        }
        try verifier(mt, trajet)
    }

    /// À chaque aller-retour entre les pastilles de B et celles de A, le « + »
    /// poussait celles de A en venant derrière B, puis tirait celles de B vers la souris en les quittant : la barre
    /// avançait de sa largeur à chaque fois, et les aperçus n'étaient plus sous leurs pastilles. Après son premier
    /// passage sur B, plus aucune pastille de bureau ne bouge : chaque groupe garde son « + » (une place vide faisait
    /// un trou), et les zones vont des pastilles aux « + » sans trou.
    func testAllersRetoursEntreLesEcrans_laBarreNeDerivePas() async throws {
        let (mt, attente) = monter()
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        try souris(mt, ecran: x)
        var immobiles: [CGFloat]?
        for aller in 1 ... 5 {
            while try x > centre(mt, bureau: 16) {
                x -= 1
                try souris(mt, ecran: x)
            }
            XCTAssertEqual(suiviParLePlus(mt), 16, "aller \(aller) : le « + » suit les bureaux de B")
            let surB = try bords(mt)
            XCTAssertEqual(surB, immobiles ?? surB, "aller \(aller) : les pastilles n'ont pas bougé")
            immobiles = surB
            while try x < centre(mt, bureau: 1) {
                x += 1
                try souris(mt, ecran: x)
            }
            XCTAssertEqual(suiviParLePlus(mt), 8, "retour \(aller) : le « + » suit les bureaux de A")
            XCTAssertEqual(try bords(mt), surB, "retour \(aller) : les pastilles n'ont pas bougé")
        }
        // Sur A : le « + » de B affiché entre 16 et 1, sa zone entre les leurs, sans trou (telles que la loupe les
        // montre).
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == 16 })
        XCTAssertEqual(disposition.placesAjoutGardees, [rang])
        let vue = barre.panel.vue
        XCTAssertEqual(vue.plusGardes.visibles.map(\.suivie), [16], "le « + » de B reste affiché")
        XCTAssertEqual(vue.plusGardes.visibles.first?.texte.hasPrefix("Nouveau bureau sur l'écran"), true)
        let zonePlus = try XCTUnwrap(vue.plusGardes.zones(hauteur: vue.hauteurBarre).first)
        let zones = vue.zonesVisees
        XCTAssertEqual(zones[rang].upperBound, zonePlus.minX, accuracy: 0.01, "16 jusqu'au « + » de B")
        XCTAssertEqual(zonePlus.maxX, zones[rang + 1].lowerBound, accuracy: 0.01, "puis 1 : sans trou")
    }

    /// L'autre écran à droite : les bureaux de B après ceux de A, puis l'étagère, où le « + » suit les
    /// bureaux de A. Entre B et l'étagère, la place du « + » après B se refermait vers la souris : la barre avançait
    /// encore à chaque aller-retour.
    func testAutreEcranADroite_allersRetoursJusquALEtagere_laBarreNeDerivePas() async throws {
        let (mt, attente) = monter(bADroite: true)
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        try souris(mt, ecran: x)
        let contenus = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertEqual(contenus.filter { !$0.etagere }.map(\.bureau), [1, 6, 7, 8, 205, 15, 16], "B à droite de A")
        let etagere = try XCTUnwrap(contenus.first { $0.etagere }?.bureau)
        XCTAssertGreaterThan(try XCTUnwrap(contenus.firstIndex { $0.etagere }), 6, "l'étagère au bout")
        let aller = { (bureau: UInt64) throws in
            let cible = try self.centre(mt, bureau: bureau)
            let pas: CGFloat = cible > x ? 1 : -1
            while (cible - x) * pas > 0 {
                x += pas
                try self.souris(mt, ecran: x)
            }
        }
        var immobiles: [CGFloat]?
        for tour in 1 ... 4 {
            try aller(205)
            XCTAssertEqual(suiviParLePlus(mt), 16, "tour \(tour) : sur B, le « + » suit ses bureaux")
            let surB = try bords(mt)
            XCTAssertEqual(surB, immobiles ?? surB, "tour \(tour) : sur B, rien n'a bougé")
            immobiles = surB
            try aller(etagere)
            XCTAssertEqual(suiviParLePlus(mt), 8, "tour \(tour) : sur l'étagère, le « + » suit les bureaux de A")
            XCTAssertEqual(try bords(mt), immobiles, "tour \(tour) : sur l'étagère, rien n'a bougé")
        }
        try aller(1)
        XCTAssertEqual(try bords(mt), immobiles, "de retour sur A, rien n'a bougé")
        // Fin du survol, la souris partie : plus aucun « + » gardé.
        mt.ecrans.souris = CGPoint(x: 1280, y: 700)
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.disposition?.placesAjoutGardees, [])
        XCTAssertEqual(barre.panel.vue.plusGardes.visibles.count, 0, "plus aucun « + » gardé")
    }
}

// MARK: - « + » gardés

extension SurvolEntreEcransTests {
    /// La souris passe des bureaux de A au « + » de B, gardé entre les deux groupes : le « + » de la barre vient à sa
    /// place, sans que rien ne bouge, s'éclaircit sous la souris, et un clic crée le bureau sur B. Le « + » de A reste
    /// après ses bureaux.
    func testPlusGardeDeB_laSourisLeReprendSansRienBougerEtYCreeLeBureau() async throws {
        let (mt, attente) = monter()
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        try souris(mt, ecran: x)
        while try x > centre(mt, bureau: 16) {
            x -= 1
            try souris(mt, ecran: x)
        }
        while try x < centre(mt, bureau: 1) {
            x += 1
            try souris(mt, ecran: x)
        }
        XCTAssertEqual(suiviParLePlus(mt), 8, "le « + » de la barre après les bureaux de A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(vue.plusGardes.visibles.map(\.suivie), [16])
        let immobiles = try bords(mt)
        let bord = try XCTUnwrap(mt.barres.barres["A"]?.cadre.minX)
        // Vers la gauche, jusqu'au milieu du « + » de B (le premier gardé, à l'écran).
        let milieuDuPremier = { () throws -> CGFloat in
            let zone = try XCTUnwrap(vue.plusGardes.zones(hauteur: vue.hauteurBarre).first)
            return try XCTUnwrap(mt.barres.barres["A"]?.panel.frame.minX) + zone.midX
        }
        while try x > milieuDuPremier() {
            x -= 1
            try souris(mt, ecran: x)
        }
        XCTAssertEqual(suiviParLePlus(mt), 16, "le « + » de la barre est venu à sa place")
        XCTAssertEqual(vue.plusGardes.visibles.map(\.suivie), [8], "et celui de A reste après ses bureaux")
        XCTAssertTrue(vue.boutonAjout.survole, "éclairci sous la souris")
        XCTAssertEqual(try bords(mt), immobiles, "aucune pastille n'a bougé")
        XCTAssertEqual(mt.barres.barres["A"]?.cadre.minX, bord, "ni la barre")
        XCTAssertEqual(mt.barres.ecranDuBouton("A"), "B")
        let gardes = vue.enfantsAccessibles.compactMap { $0 as? ElementAjout }.compactMap(\.garde)
        XCTAssertEqual(gardes, [8], "VoiceOver voit le « + » gardé de A")
        // Clic sur le « + » de A, sans mouvement avant : il crée le bureau sur A.
        let plusA = try XCTUnwrap(vue.plusGardes.zones(hauteur: vue.hauteurBarre).first)
        vue.cliquer(a: NSPoint(x: plusA.midX, y: vue.hauteurBarre / 2))
        await attendreQue("bureau créé sur A") { self.gestion.creations == ["A"] }
    }

    /// Au premier passage sur B, à gauche, le « + » arrive après B et les pastilles de A glissent de sa
    /// largeur. Celui qu'il laisse à A glisse avec elles (il partait déjà arrivé, en avance sur sa pastille).
    func testPremierPassageSurB_lePlusDeAGlisseAvecSaPastille() async throws {
        let (mt, attente) = monter()
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        try souris(mt, ecran: x)
        XCTAssertEqual(suiviParLePlus(mt), 8)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        // Les glissements, une fois le « + » de A apparu (comme `testLoupeAdoucie…`).
        mt.apparence.animationsReduites = false
        vue.ressorts.animationsReduites = false
        let glisse = { (calque: CALayer?) in calque?.animationKeys()?.contains { $0.hasPrefix("glissement.") } == true }
        let huit = try XCTUnwrap(vue.calques(du: 8)?.fond)
        while suiviParLePlus(mt) != 16 {
            guard try x > centre(mt, bureau: 205) else {
                XCTFail("le « + » n'a jamais suivi les bureaux de B")
                return
            }
            huit.removeAllAnimations()
            x -= 1
            try souris(mt, ecran: x)
        }
        let plusA = try XCTUnwrap(vue.plusGardes.visibles.first { $0.suivie == 8 }, "le « + » de A reste")
        XCTAssertTrue(glisse(huit), "la pastille 8 glisse")
        XCTAssertTrue(glisse(plusA.decoupe), "son « + » glisse avec elle")
    }

    /// La souris sur le « + » de A file sur les bureaux de B, déjà visités : le « + » de la barre y prend
    /// la place du leur sans la teinte du survol (elle s'allumait puis s'éteignait).
    func testDuPlusSurvoleAuxBureauxDeB_pasDeTeinteQuiClignote() async throws {
        let (mt, attente) = monter()
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        while try x > centre(mt, bureau: 16) {
            x -= 1
            try souris(mt, ecran: x)
        }
        while try x < centre(mt, bureau: 8) {
            x += 1
            try souris(mt, ecran: x)
        }
        XCTAssertEqual(suiviParLePlus(mt), 8)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        // Vers la droite jusqu'au « + » de A.
        while !vue.boutonAjout.survole {
            guard try x < centre(mt, bureau: 8) + 200 else {
                XCTFail("jamais sur le « + » de A")
                return
            }
            x += 1
            try souris(mt, ecran: x)
        }
        // La souris le quitte (sa teinte s'éteint en fondu), puis file vers B, par-dessus le « + » gardé de B.
        while vue.boutonAjout.survole {
            x -= 1
            try souris(mt, ecran: x)
        }
        XCTAssertNotNil(vue.boutonAjout.fond.animation(forKey: "backgroundColor"), "le fondu du survol quitté")
        try souris(mt, ecran: centre(mt, bureau: 205))
        XCTAssertEqual(suiviParLePlus(mt), 16, "le « + » de la barre est passé aux bureaux de B")
        XCTAssertFalse(vue.boutonAjout.survole)
        XCTAssertNil(vue.boutonAjout.fond.animation(forKey: "backgroundColor"), "aucune teinte qui s'éteint")
    }

    /// Un « + » gardé dont le bureau n'est plus dans la barre est retiré, une fois effacé.
    func testPlusGardeDUnBureauParti_retire() async throws {
        let (mt, attente) = monter()
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        while try x > centre(mt, bureau: 16) {
            x -= 1
            try souris(mt, ecran: x)
        }
        while try x < centre(mt, bureau: 1) {
            x += 1
            try souris(mt, ecran: x)
        }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(Set(vue.plusGardes.boutons.keys), [16, 8], "un « + » par groupe visité, celui de A caché")
        let calque = try XCTUnwrap(vue.plusGardes.boutons[16]?.decoupe)
        // Fin du survol : les bureaux de B quittent la barre, leur « + » s'efface.
        mt.ecrans.souris = CGPoint(x: 1280, y: 700)
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        XCTAssertEqual(vue.plusGardes.visibles.count, 0)
        // La disposition suivante le retire ; celui de A, dont la pastille reste, attend le prochain survol.
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        try vue.plusGardes.placer(
            XCTUnwrap(barre.disposition),
            contenus: barre.contenus,
            parametres: mt.barres.parametresMiseEnPage(de: "A"),
            anime: false,
            ancien: nil
        )
        XCTAssertEqual(Set(vue.plusGardes.boutons.keys), [8], "plus de « + » en mémoire pour B")
        XCTAssertNil(calque.superlayer, "ni dans la rangée")
    }
}
