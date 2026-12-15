import XCTest
@testable import TopDock

/// Loupe des bureaux côte à côte, cas limites : réglages différents d'une pastille à l'autre, case bornée à
/// l'écran, sortie sous la frise, une seule horloge d'images, interception des appuis, fenêtres écartées.
@MainActor
final class LoupeBureauxSuitesTests: XCTestCase {
    /// Bureaux 1 (courant, fenêtre 40), 2 (10, 12, 11) et 3 (30) de l'écran A côte à côte, grossis de 1,5 ;
    /// `reglage` après les réglages communs. Ouverts depuis le logo `fenetre` de la pastille `pastille`.
    private func monter(
        anime: Bool = false,
        pastille: Int = 1,
        fenetre: CGWindowID = 10,
        reglage: (inout Reglages) -> Void = { _ in }
    ) throws -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        if !anime {
            let apparence = try XCTUnwrap(mt.barres.dependances.apparence as? ApparenceFactice)
            apparence.animationsReduites = true
            mt.barres.ressorts.animationsReduites = true
        }
        mt.index.fenetresParBureau[1] = [Fenetre(id: 40, pid: 1, bundle: "app")]
        // Toutes les fenêtres sur l'écran A (12 et 30 recouvrent la fenêtre 10 ou s'écartent à côté d'elle).
        let surA: [CGWindowID: DescriptionFenetre] = [
            12: Fabrique.description(12, pid: 2, cadre: CGRect(x: 50300, y: 250, width: 900, height: 600)),
            30: Fabrique.description(30, pid: 1, cadre: CGRect(x: 50500, y: 300, width: 800, height: 600)),
            40: Fabrique.description(40, pid: 1, cadre: CGRect(x: 50100, y: 100, width: 800, height: 500)),
        ]
        mt.fenetres.descriptions = mt.fenetres.descriptions.map { surA[$0.id] ?? $0 } + [surA[40]].compactMap(\.self)
        mt.captureur.images[40] = CaptureurFactice.image()
        mt.regler {
            $0.survol = .clicSeulement
            $0.bureauxMontres = .tous
            $0.iconesDe = .tousLesBureaux
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].mode = .bureau
                $0[keyPath: chemin].ou = .bureauxDeLEcran
                $0[keyPath: chemin].tailleReelle = false
                $0[keyPath: chemin].ecarter = false
                $0[keyPath: chemin].loupeBureaux = true
                $0[keyPath: chemin].grossissementBureaux = 1.5
            }
            reglage(&$0)
        }
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(fenetre, pastille: pastille)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        return mt
    }

    private func cases(_ vue: ApercusVue) -> [UInt64: CGRect] {
        Dictionary(
            (vue.disposition?.groupesInclus ?? []).compactMap { inclus in inclus.bureau.map { ($0, inclus.cadre) } }
        ) { premier, _ in premier }
    }

    private func milieu(_ cadre: CGRect?) throws -> NSPoint {
        let cadre = try XCTUnwrap(cadre)
        return NSPoint(x: cadre.midX, y: cadre.midY)
    }

    // MARK: Réglages différents d'une pastille à l'autre

    func testReglagesDistincts_versUnBureauSansLoupe_rienNeResteGrossi() throws {
        let mt = try monter(pastille: 0, fenetre: 40) {
            $0.apercusDistincts = true
            $0.apercusAutres.loupeBureaux = false
        }
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        XCTAssertEqual(Array(vue.encoches.keys), [1], "le bureau courant a la loupe")
        let profondeur = vue.profondeurEncoches
        XCTAssertGreaterThan(profondeur, 0)

        try mt.survolerLogo(10, pastille: 1)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2)
        XCTAssertEqual(apercus.casesGrossies, .aucune, "plus rien de grossi")
        XCTAssertTrue(vue.encoches.isEmpty)
        XCTAssertEqual(vue.profondeurEncoches, profondeur, accuracy: 0.01, "la fenêtre garde sa profondeur")
        let frise = try XCTUnwrap(vue.hauteurFrise)
        for (bureau, cadre) in cases(vue) {
            XCTAssertLessThanOrEqual(cadre.maxY, frise + 0.01, "la case du bureau \(bureau) dans la frise")
        }
    }

    func testReglagesDistincts_versLeBureauAvecLoupe_laFenetreAvaitDejaLaProfondeur() throws {
        let mt = try monter {
            $0.apercusDistincts = true
            $0.apercusAutres.loupeBureaux = false
        }
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        XCTAssertTrue(vue.encoches.isEmpty, "les autres bureaux n'ont pas la loupe")
        XCTAssertGreaterThan(vue.profondeurEncoches, 0, "la profondeur de la loupe du bureau courant")
        let fenetre = apercus.panel.frame

        try mt.survolerLogo(40, pastille: 0)
        XCTAssertEqual(Array(vue.encoches.keys), [1])
        XCTAssertEqual(apercus.panel.frame, fenetre, "la fenêtre n'a pas changé")
        XCTAssertLessThanOrEqual(fenetre.minY, apercus.panel.corps.minY + 0.5, "l'encoche tient dans la fenêtre")
    }

    // MARK: Écran

    func testPeuDePlaceSousLePanneau_laCaseGrossitMoinsEtResteALEcran() throws {
        let mt = try monter { reglages in
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                reglages[keyPath: chemin].grossissementBureaux = 2
            }
        }
        let apercus = try XCTUnwrap(mt.apercus)
        let ouverts = try XCTUnwrap(apercus.ouverts)
        let rangee = try XCTUnwrap(apercus.rangee)
        let hauteur = try XCTUnwrap(rangee.groupesInclus.filter { $0.bureau != nil }.map(\.cadre.height).max())
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus())
        let ecran = dependances.cadreVisible(ouverts.ecran)
        // Sous le panneau, un quart de case avant le bord de l'écran.
        let bas = ouverts.haut - rangee.panneau.height - DispositionApercus.Parametres.standard.bordEcran
            - hauteur / 4
        let visible = CGRect(x: ecran.minX, y: bas, width: ecran.width, height: ecran.maxY - bas)
        apercus.fermer()
        dependances.cadreVisible = { _ in visible }
        mt.barres.brancherApercus(dependances)
        try mt.survolerLogo(10)

        let rouverts = try XCTUnwrap(mt.apercus)
        let vue = rouverts.panel.vue
        let grossie = try XCTUnwrap(cases(vue)[2])
        let autre = try XCTUnwrap(cases(vue)[3])
        XCTAssertGreaterThan(grossie.height, autre.height * 1.05, "elle grossit quand même")
        XCTAssertLessThan(grossie.height, autre.height * 1.5, "moins que le réglage")
        XCTAssertGreaterThanOrEqual(
            rouverts.panel.corps.minY,
            visible.minY + DispositionApercus.Parametres.standard.bordEcran - 0.5,
            "l'encoche reste à l'écran"
        )
    }

    // MARK: Souris

    func testSortieSousLaFrise_leFiletLaMontreALaVue() throws {
        let mt = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let formes = vue.formeEcran
        XCTAssertEqual(formes.count, 2, "la frise et une encoche")
        let frise = formes[0]
        let encoche = formes[1]
        let x = try XCTUnwrap([frise.minX + 2, frise.maxX - 2].first { $0 < encoche.minX || $0 > encoche.maxX })
        let dansLaFrise = CGPoint(x: x, y: frise.midY)
        mt.ecrans.souris = dansLaFrise
        vue.entrer(point: vue.convert(apercus.panel.convertPoint(fromScreen: dansLaFrise), from: nil))
        XCTAssertTrue(vue.sourisDedans)

        // Sous la frise, hors de l'encoche : la fenêtre transparente ne montre pas la sortie à la vue.
        mt.ecrans.souris = CGPoint(x: x, y: apercus.panel.corps.minY + 1)
        mt.barres.verifierSouris()
        XCTAssertFalse(vue.sourisDedans, "la prochaine ouverture ne la croit pas sur le panneau")
        XCTAssertEqual(apercus.ouvert, false)
    }

    /// Mode sans clic, la fenêtre 10 retenue dans la case grossie ; ses clics notés dans `clics`.
    private func retenirDansLaCaseGrossie() throws -> (MontageApercus, Apercus) {
        let mt = try monter {
            $0.modeSansClic = true
            $0.dureeSansClic = 0.2
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        apercus.clic = { [weak self] fenetre, _, _ in self?.clics.append(fenetre.id) }
        let rang = try XCTUnwrap(vue.fenetresMontrees.firstIndex(of: 10))
        let cellule = try XCTUnwrap(vue.disposition?.cellules[safe: rang])
        XCTAssertTrue(try XCTUnwrap(cases(vue)[2]).contains(cellule), "dans la case grossie")
        try vue.entrer(point: milieu(cellule))
        mt.attendre(self, "fenêtre retenue") { vue.miniatureArmee == rang }
        // Partie en biais par le côté de l'encoche, déjà sous la fenêtre du panneau au tour du filet.
        mt.ecrans.souris = CGPoint(x: apercus.panel.corps.midX, y: apercus.panel.frame.minY - 20)
        return (mt, apercus)
    }

    private var clics: [CGWindowID] = []

    func testSortieSousLaFrise_fenetreRetenueSansClic_passeAuPremierPlan() throws {
        let (mt, apercus) = try retenirDansLaCaseGrossie()
        mt.barres.verifierSouris()
        XCTAssertFalse(apercus.panel.vue.sourisDedans)
        XCTAssertEqual(clics, [10], "la fenêtre retenue passe devant, comme à une sortie vue")
        XCTAssertEqual(apercus.ouvert, false)
    }

    func testSousLaFrise_menuOuvert_rienNeSeFerme() throws {
        let (mt, apercus) = try retenirDansLaCaseGrossie()
        // Un menu ouvert depuis les aperçus pend sous la frise, la souris sur lui.
        mt.barres.menuOuvert = true
        mt.barres.verifierSouris()
        mt.barres.sourisDansLePassage()
        XCTAssertTrue(apercus.panel.vue.sourisDedans)
        XCTAssertTrue(clics.isEmpty, "rien ne passe devant sous un menu")
        XCTAssertEqual(apercus.ouvert, true)
        mt.barres.menuOuvert = false
    }

    // MARK: VoiceOver

    func testVoiceOver_lePanneauEstSaFrise() throws {
        let mt = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let formes = vue.formeEcran
        XCTAssertEqual(formes.count, 2, "la frise et une encoche")
        let frise = formes[0]
        let encoche = formes[1]
        XCTAssertEqual(vue.accessibilityFrame(), frise, "sans la bande transparente")
        let x = try XCTUnwrap([frise.minX + 2, frise.maxX - 2].first { $0 < encoche.minX || $0 > encoche.maxX })
        XCTAssertNil(vue.accessibilityHitTest(NSPoint(x: x, y: apercus.panel.corps.minY + 1)), "ce qui est dessous")
        XCTAssertNotNil(vue.accessibilityHitTest(NSPoint(x: encoche.midX, y: encoche.midY)))
        XCTAssertNotNil(vue.accessibilityHitTest(NSPoint(x: x, y: frise.midY)))
    }

    // MARK: Horloge d'images

    func testAnime_uneSeuleHorloge_lInterceptionSuitALArrivee() throws {
        let mt = try monter(anime: true)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        XCTAssertTrue(apercus.panel.isVisible)
        avancer(apercus)
        XCTAssertNil(apercus.horlogeSuivi, "rien ne tourne au repos")
        mt.quitterLogo()
        try vue.entrer(point: milieu(cases(vue)[3]))
        XCTAssertNotNil(apercus.horlogeSuivi, "le grossissement passe d'une case à l'autre en douceur")
        var changements = 0
        let suite = apercus.changement
        apercus.changement = {
            changements += 1
            suite?()
        }

        apercus.avancerSuivi(1.0 / 60)
        XCTAssertEqual(Set(apercus.casesGrossies.facteurs.keys), [2, 3], "l'une rend ce que l'autre prend")
        XCTAssertEqual(changements, 0)
        let images = avancer(apercus)
        XCTAssertGreaterThan(images, 3, "amorti")
        XCTAssertNil(apercus.horlogeSuivi, "arrivé, plus rien ne tourne")
        XCTAssertEqual(changements, 1, "les zones de l'interception, une fois, à l'arrivée")
        XCTAssertEqual(apercus.casesGrossies, LoupeCases(facteurs: [3: 1.5]))
        XCTAssertEqual(Array(vue.encoches.keys), [3])
    }

    func testAnime_panneauFermeEnRoute_lHorlogeSArrete() throws {
        let mt = try monter(anime: true)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        avancer(apercus)
        mt.quitterLogo()
        try vue.entrer(point: milieu(cases(vue)[3]))
        apercus.avancerSuivi(1.0 / 60)
        XCTAssertNotNil(apercus.horlogeSuivi)
        apercus.fermer()
        XCTAssertNil(apercus.horlogeSuivi)
        XCTAssertEqual(apercus.casesGrossies, .aucune)
    }

    /// Images de l'horloge jusqu'à l'arrivée (300 au plus) ; leur nombre.
    @discardableResult
    private func avancer(_ apercus: Apercus) -> Int {
        var images = 0
        while apercus.horlogeSuivi != nil, images < 300 {
            apercus.avancerSuivi(1.0 / 60)
            images += 1
        }
        return images
    }

    func testReduireLesAnimations_lInterceptionSuitLEncoche() throws {
        let mt = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        mt.quitterLogo()
        try vue.entrer(point: milieu(cases(vue)[3]))
        XCTAssertEqual(Array(vue.encoches.keys), [3])
        var changements = 0
        let suite = apercus.changement
        apercus.changement = {
            changements += 1
            suite?()
        }
        try vue.suivre(point: milieu(cases(vue)[2]))
        XCTAssertEqual(Array(vue.encoches.keys), [2])
        XCTAssertGreaterThanOrEqual(changements, 1, "les zones de l'interception suivent l'encoche")
    }

    // MARK: Fenêtres écartées

    func testFenetresEcartees_restentDansLeurCaseQuiChangeDeTaille() throws {
        let mt = try monter { reglages in
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                reglages[keyPath: chemin].ecarter = true
                reglages[keyPath: chemin].ecartPastilles = .sonBureau
                reglages[keyPath: chemin].ecartApercus = .tous
            }
        }
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2], "le bureau de la pastille, grossi")
        try verifierDansLeurCase(vue)

        mt.quitterLogo()
        try vue.entrer(point: milieu(cases(vue)[3]))
        XCTAssertEqual(Array(vue.encoches.keys), [3])
        XCTAssertTrue(vue.casesEcartees.keys.contains(2), "toujours écarté, revenu à sa taille")
        try verifierDansLeurCase(vue)
    }

    /// Chaque fenêtre montrée dans la case de son bureau.
    private func verifierDansLeurCase(_ vue: ApercusVue, ligne: UInt = #line) throws {
        let disposition = try XCTUnwrap(vue.disposition)
        for inclus in disposition.groupesInclus where inclus.bureau != nil {
            for rang in inclus.rangs {
                let image = disposition.images[rang]
                guard image.width >= 1 else { continue }
                XCTAssertTrue(
                    inclus.cadre.insetBy(dx: -1, dy: -1).contains(image),
                    "fenêtre \(rang) \(image) hors de la case \(inclus.cadre)",
                    line: ligne
                )
            }
        }
    }
}
