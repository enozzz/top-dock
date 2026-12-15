import XCTest
@testable import TopDock

/// Fond d'un aperçu de bureau : un clic y va, une pause le retient (mode sans clic) ou y emmène l'écran le
/// temps de l'aperçu (taille réelle).
@MainActor
final class ApercusFondBureauTests: XCTestCase {
    private var fenetresCliquees: [CGWindowID] = []

    /// Bureau 2 de l'écran A en miniature, seul ; la souris sur son aperçu.
    func monterSeul(_ reglage: (inout Reglages) -> Void = { _ in }) throws -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.survol = .clicSeulement
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusCourant.tailleReelle = false
            $0.apercusAutres.tailleReelle = false
            reglage(&$0)
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        return mt
    }

    /// Bureaux de l'écran A côte à côte.
    func monterCases(_ reglage: (inout Reglages) -> Void = { _ in }) throws -> MontageApercus {
        try monterSeul {
            $0.apercusCourant.ou = .bureauxDeLEcran
            $0.apercusAutres.ou = .bureauxDeLEcran
            $0.bureauxMontres = .tous
            $0.iconesDe = .tousLesBureaux
            reglage(&$0)
        }
    }

    /// Un point du fond de ce bureau, hors de ses fenêtres (coordonnées de la vue). Cherché depuis le bord
    /// gauche : la marge que l'écart laisse au bord du cadre (5 pt au moins) reste du fond après l'entrée.
    func fond(_ mt: MontageApercus, bureau: UInt64? = nil) throws -> NSPoint {
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let disposition = try XCTUnwrap(vue.disposition)
        let cadre: CGRect = if let bureau {
            try XCTUnwrap(disposition.groupesInclus.first { $0.bureau == bureau }?.cadre)
        } else {
            try XCTUnwrap(disposition.cadreCommun)
        }
        for x in stride(from: cadre.minX + 1, to: cadre.maxX, by: 3) {
            for y in stride(from: cadre.minY + 1, to: cadre.maxY, by: 3) {
                let point = NSPoint(x: x, y: y)
                if vue.rang(a: point) == nil {
                    return point
                }
            }
        }
        throw XCTSkip("aucun fond libre dans ce cadre")
    }

    // MARK: Clic

    func testClicSurLeFond_vaSurCeBureau_etRienSurUneFenetre() throws {
        let mt = try monterSeul()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.cliquer(a: fond(mt))
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2, "comme un clic sur la pastille")
        XCTAssertFalse(apercus.ouvert, "l'aperçu se referme")
    }

    func testClicSurUneFenetre_laMetDevant_pasLeFond() throws {
        let mt = try monterSeul()
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.clic = { [weak self] fenetre, _, _ in self?.fenetresCliquees.append(fenetre.id) }
        apercus.clicBureau = { _, _ in XCTFail("une fenêtre n'est pas le fond") }
        let cellule = try XCTUnwrap(apercus.panel.vue.disposition?.cellules.last)
        apercus.panel.vue.cliquer(a: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertEqual(fenetresCliquees.count, 1)
    }

    func testCoteACote_chaqueCaseVaSurSonBureau() throws {
        let mt = try monterCases()
        let apercus = try XCTUnwrap(mt.apercus)
        var choisis: [CaseBureau] = []
        apercus.clicBureau = { place, _ in choisis.append(place) }
        let cases = apercus.panel.vue.disposition?.groupesInclus.compactMap(\.bureau) ?? []
        XCTAssertTrue(cases.contains(3), "le bureau 3 a sa case : \(cases)")
        try apercus.panel.vue.cliquer(a: fond(mt, bureau: 3))
        XCTAssertEqual(choisis, [CaseBureau(bureau: 3, ecran: "A")])
    }

    func testVoiceOver_unBoutonParBureau() throws {
        let mt = try monterSeul()
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        XCTAssertEqual(vue.fonds.boutons.count, 1)
        XCTAssertTrue(vue.fonds.boutons[0].titre.contains("2"))
        XCTAssertTrue(vue.fonds.boutons[0].accessibilityPerformPress())
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2)
    }

    // MARK: Mode sans clic

    func testSansClic_pauseSurLeFond_retientLeBureau_sortieVersLeBas() throws {
        let mt = try monterSeul {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.dureeSansClic = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt))
        XCTAssertNil(vue.bureauArmeVisible, "pas avant la pause")
        mt.attendre(self, "bureau retenu") { vue.bureauArmeVisible == 2 }
        let panneau = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        vue.sortir()
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2)
        XCTAssertFalse(apercus.ouvert)
    }

    func testSansClic_sansLOption_leFondNeRetientRien() throws {
        let mt = try monterSeul {
            $0.modeSansClic = true
            $0.dureeSansClic = 0.05
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt))
        XCTAssertNil(apercus.bureauEnAttente, "l'option est coupée")
        XCTAssertNil(vue.bureauArmeVisible)
    }

    func testSansClic_versLaBarre_rien() throws {
        let mt = try monterSeul {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.dureeSansClic = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt))
        mt.attendre(self, "bureau retenu") { vue.bureauArmeVisible == 2 }
        let avant = mt.bascule.demandes.count
        let panneau = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.maxY + 5)
        vue.sortir()
        XCTAssertEqual(mt.bascule.demandes.count, avant, "retour vers la barre : rien")
    }

    func testSansClic_uneFenetreRetenueRemplaceLeBureau() throws {
        let mt = try monterSeul {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.dureeSansClic = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt))
        mt.attendre(self, "bureau retenu") { vue.bureauArmeVisible == 2 }
        let cellule = try XCTUnwrap(vue.disposition?.cellules.last)
        vue.suivre(point: NSPoint(x: cellule.midX, y: cellule.midY))
        mt.attendre(self, "fenêtre retenue") { vue.miniatureArmee != nil }
        XCTAssertNil(vue.bureauArmeVisible, "une seule chose retenue à la fois")
    }

    // MARK: Taille réelle

    func testTailleReelle_pauseSurLeFond_visite_puisRetourALaSortie() throws {
        let mt = try monterCases {
            $0.apercusCourant.bureauTailleReelle = true
            $0.apercusAutres.bureauTailleReelle = true
            $0.delaiTailleReelle = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let depart = mt.bascule.demandes.count
        try vue.entrer(point: fond(mt, bureau: 3))
        XCTAssertEqual(mt.bascule.demandes.count, depart, "pas avant la pause")
        mt.attendre(self, "écran sur le bureau 3") { mt.bascule.demandes.last?.0 == 3 }
        XCTAssertEqual(apercus.bureauVisite, CaseBureau(bureau: 3, ecran: "A"))
        let panneau = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        vue.sortir()
        XCTAssertNil(apercus.bureauVisite)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 1, "l'écran revient d'où il vient")
    }

    func testTailleReelle_clicPendantLaVisite_yReste() throws {
        let mt = try monterCases {
            $0.apercusCourant.bureauTailleReelle = true
            $0.apercusAutres.bureauTailleReelle = true
            $0.delaiTailleReelle = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let point = try fond(mt, bureau: 3)
        vue.entrer(point: point)
        mt.attendre(self, "écran sur le bureau 3") { mt.bascule.demandes.last?.0 == 3 }
        vue.cliquer(a: point)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 3, "le clic y reste")
        XCTAssertFalse(mt.bascule.demandes.suffix(2).contains { $0.0 == 1 }, "pas d'aller-retour")
    }

    func testTailleReelle_laVisiteTientSurLesFenetresDeCeBureau() throws {
        let mt = try monterCases {
            $0.apercusCourant.bureauTailleReelle = true
            $0.apercusAutres.bureauTailleReelle = true
            $0.delaiTailleReelle = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt, bureau: 3))
        mt.attendre(self, "écran sur le bureau 3") { mt.bascule.demandes.last?.0 == 3 }
        let rangs = try XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 3 }?.rangs)
        let cellule = try XCTUnwrap(rangs.first.flatMap { vue.disposition?.cellules[$0] })
        let demandes = mt.bascule.demandes.count
        vue.suivre(point: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertNotNil(apercus.bureauVisite, "toujours sur son bureau")
        XCTAssertEqual(mt.bascule.demandes.count, demandes)
    }

    /// Fenêtres de l'icône en miniatures simples, les autres bureaux en cases.
    func testTailleReelle_rangeeMelee_uneFenetreDAilleursFinitLaVisite() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.survol = .clicSeulement
            $0.bureauxMontres = .tous
            $0.iconesDe = .tousLesBureaux
            for profil in [\Reglages.apercusCourant, \.apercusAutres] {
                $0[keyPath: profil].ou = .bureauxDeLEcran
                $0[keyPath: profil].ailleurs = .bureau
                $0[keyPath: profil].tailleReelle = false
                $0[keyPath: profil].bureauTailleReelle = true
            }
            $0.delaiTailleReelle = 0.1
            $0.delaiVoisineReelle = 0.05
        }
        try mt.survolerLogo(10)
        mt.attendre(self, "aperçus ouverts") { mt.apercus?.ouvert == true }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt, bureau: 3))
        mt.attendre(self, "écran sur le bureau 3") { apercus.bureauVisite?.bureau == 3 }
        let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == 10 })
        let cellule = try XCTUnwrap(vue.disposition?.cellules[rang])
        vue.suivre(point: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertNotNil(apercus.bureauVisite, "un court arrêt d'abord")
        mt.attendre(self, "visite finie") { apercus.bureauVisite == nil }
        try vue.suivre(point: fond(mt, bureau: 3))
        mt.attendre(self, "nouvelle visite") { apercus.bureauVisite?.bureau == 3 }
    }

    func testOptions_coupeesParDefaut() {
        XCTAssertFalse(ReglagesApercus.standard.bureauTailleReelle)
        XCTAssertFalse(Reglages.standard.sansClicBureau)
        XCTAssertFalse(Reglages.standard.sansClicBureauSeul)
    }

    func testBureauxEnApercus_seulementSiUnBureauSeMontre() {
        var reglages = Reglages.standard
        XCTAssertFalse(reglages.bureauxEnApercus, "fenêtres de l'icône seules : aucun fond à viser")
        reglages.apercusDistincts = true
        reglages.apercusAutres.mode = .bureau
        XCTAssertTrue(reglages.bureauxEnApercus)
        reglages.apercus = false
        XCTAssertFalse(reglages.bureauxEnApercus)
    }

    func testBureauxEnApercus_pasDeMiniatureEnIconesSeules() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusAutres.mode = .bureau
        reglages.contenu = .iconesSeules
        XCTAssertFalse(reglages.bureauxEnApercus)
        reglages.apercusAutres.ou = .bureauxDeLEcran
        XCTAssertTrue(reglages.bureauxEnApercus, "côte à côte, les bureaux restent montrés")
    }

    func testVisiteBureauPossible() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusAutres.mode = .bureau
        XCTAssertFalse(reglages.visiteBureauPossible(courant: false, ecrans: ["A"]), "le survol y est déjà")
        var propres = SurchargesEcran()
        propres.survol = .clicSeulement
        reglages.surchargesEcrans["A"] = propres
        XCTAssertTrue(reglages.visiteBureauPossible(courant: false, ecrans: ["A"]), "clic seulement sur cet écran")
        XCTAssertFalse(reglages.visiteBureauPossible(courant: false, ecrans: ["B"]))
        reglages.surchargesEcrans = [:]
        reglages.survol = .clicSeulement
        XCTAssertTrue(reglages.visiteBureauPossible(courant: false, ecrans: []))
        XCTAssertFalse(
            reglages.visiteBureauPossible(courant: true, ecrans: []),
            "bureau courant : pas d'aperçu de bureau"
        )
        reglages.apercusCourant.mode = .bureau
        XCTAssertFalse(reglages.visiteBureauPossible(courant: true, ecrans: []), "bureau courant seul : déjà affiché")
        reglages.apercusCourant.ou = .bureauxDeLEcran
        XCTAssertTrue(reglages.visiteBureauPossible(courant: true, ecrans: []))
        reglages.apercusCourant.ou = .bureauxAffiches
        XCTAssertFalse(reglages.visiteBureauPossible(courant: true, ecrans: []), "tous déjà affichés")
    }

    func testReglages_seRelisent() throws {
        var reglages = Reglages.standard
        reglages.sansClicBureau = true
        reglages.sansClicBureauSeul = true
        reglages.apercusDistincts = true
        reglages.apercusAutres.bureauTailleReelle = true
        let lus = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertTrue(lus.sansClicBureau)
        XCTAssertTrue(lus.sansClicBureauSeul)
        XCTAssertTrue(lus.apercusAutres.bureauTailleReelle)
        XCTAssertFalse(lus.apercusCourant.bureauTailleReelle)
    }
}

// MARK: - Icônes posées

extension ApercusFondBureauTests {
    func testEntreeSurLeFondDUnBureauSeul_lesIconesSePosent() throws {
        let mt = try monterSeul()
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        try apercus.panel.vue.entrer(point: fond(mt))
        XCTAssertEqual(Set(apercus.centresAlignes.keys), Set(apercus.fenetres.map(\.id)))
    }

    func testEntreeSurLeFondDUnAutreBureau_sesIconesSePosentSansAttendreUneFenetre() throws {
        let mt = try monterCases()
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt, bureau: 3))
        XCTAssertEqual(apercus.logosAlignes?.logo.contenu.bureau, 3)
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [30])
    }

    func testFondAFond_lesIconesChangentDeBureau() throws {
        let mt = try monterCases()
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt, bureau: 2))
        XCTAssertEqual(apercus.logosAlignes?.logo.contenu.bureau, 2)
        try vue.suivre(point: fond(mt, bureau: 3))
        XCTAssertEqual(apercus.logosAlignes?.logo.contenu.bureau, 3, "sans passer par une fenêtre")
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [30])
        try vue.suivre(point: fond(mt, bureau: 2))
        XCTAssertEqual(apercus.logosAlignes?.logo.contenu.bureau, 2)
    }

    func testFenetrePuisFondDUnAutreBureau_lesIconesSuivent() throws {
        let mt = try monterCases()
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == 10 })
        let cellule = try XCTUnwrap(vue.disposition?.cellules[rang])
        vue.entrer(point: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertEqual(apercus.logosAlignes?.logo.contenu.bureau, 2)
        try vue.suivre(point: fond(mt, bureau: 3))
        XCTAssertEqual(apercus.logosAlignes?.logo.contenu.bureau, 3)
    }

    func testPastille_suitLeBureauSousLaSouris_puisReprendSaTeinte() throws {
        let mt = try monterCases()
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let barre = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.entrer(point: fond(mt, bureau: 3))
        XCTAssertEqual(barre.dernierEtat?.vu, 3)
        try vue.suivre(point: fond(mt, bureau: 2))
        XCTAssertEqual(barre.dernierEtat?.vu, 2, "de fond en fond, sans passer par une fenêtre")
        let panneau = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        vue.sortir()
        XCTAssertNil(mt.barres.bureauApercus)
        XCTAssertNil(apercus.bureauDesigne)
    }

    func testPastille_laDesigneeLEmporteSurLeBureauVisite() throws {
        let mt = try monterCases()
        mt.quitterLogo()
        mt.barres.suivreBureauApercus(.init(ecran: "A", bureau: 3))
        let etat = mt.barres.etatCouleurs(
            identifiant: "A",
            actif: 1,
            ecranActif: "A",
            couleurs: mt.barres.dependances.apparence.couleurs
        )
        XCTAssertEqual(etat.vu, 3)
        let autre = mt.barres.etatCouleurs(
            identifiant: "B",
            actif: 7,
            ecranActif: "A",
            couleurs: mt.barres.dependances.apparence.couleurs
        )
        XCTAssertNotEqual(autre.vu, 3, "seulement sur son écran")
        mt.barres.suivreBureauApercus(.init(ecran: "A", bureau: 999))
        let sansPastille = mt.barres.etatCouleurs(
            identifiant: "A",
            actif: 1,
            ecranActif: "A",
            couleurs: mt.barres.dependances.apparence.couleurs
        )
        XCTAssertNotEqual(sansPastille.vu, 999, "sans pastille ici, la teinte reste où elle est")
    }
}
