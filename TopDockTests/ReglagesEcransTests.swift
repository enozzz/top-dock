import XCTest
@testable import TopDock

/// Réglages par écran : surcharges, décodage tolérant, modèle des Préférences et barres.
@MainActor
final class ReglagesEcransTests: XCTestCase {
    private func json(_ reglages: Reglages) throws -> Reglages {
        try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
    }

    private func modele(
        _ reglages: Reglages = .standard,
        ecrans: [EcranNomme] = [EcranNomme(id: "A", nom: "Studio"), EcranNomme(id: "B", nom: "LG")]
    ) -> ModelePreferences {
        ModelePreferences(
            reglages: reglages,
            ecrans: ecrans,
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in }
        )
    }

    func testUnEcranSansSurchargesSuitLesReglagesGeneraux() {
        var reglages = Reglages.standard
        reglages.loupe = false
        reglages.surchargesEcrans["A"] = {
            var surcharges = SurchargesEcran()
            surcharges.contenu = .bureauxSeuls
            return surcharges
        }()
        XCTAssertEqual(reglages.pour(ecran: "B"), reglages)
        XCTAssertEqual(reglages.pour(ecran: "A").contenu, .bureauxSeuls)
        XCTAssertFalse(reglages.pour(ecran: "A").loupe, "le changement général s'applique aussi à l'écran personnalisé")
    }

    func testLaSurchargePasseAvantLeGeneralDansLesDeuxSens() {
        var reglages = Reglages.standard
        reglages.loupe = false
        var surcharges = SurchargesEcran()
        surcharges.loupe = true
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertTrue(reglages.pour(ecran: "A").loupe)
    }

    func testLesSurchargesSurviventAuRechargement() throws {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.nom = "Studio"
        surcharges.tailleLogo = 32
        surcharges.survol = .clicSeulement
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertEqual(try json(reglages), reglages)
    }

    func testDesReglagesAnciensNOntPasDeSurcharges() throws {
        let lus = try JSONDecoder().decode(Reglages.self, from: Data(#"{"loupe":false}"#.utf8))
        XCTAssertTrue(lus.surchargesEcrans.isEmpty)
        XCTAssertFalse(lus.loupe)
    }

    func testUneValeurInconnueNeFaitPerdreQueCetteSurcharge() throws {
        let texte = #"{"surchargesEcrans":{"A":{"contenu":"futur","tailleLogo":32}}}"#
        let lus = try JSONDecoder().decode(Reglages.self, from: Data(texte.utf8))
        XCTAssertNil(lus.surchargesEcrans["A"]?.contenu)
        XCTAssertEqual(lus.surchargesEcrans["A"]?.tailleLogo, 32)
    }

    func testLaTailleEstRameneeDansSesBornes() {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.tailleLogo = 500
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertEqual(
            reglages.bornes().surchargesEcrans["A"]?.tailleLogo,
            Reglages.bornesTailleLogo.upperBound
        )
        surcharges.tailleLogo = .nan
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertNil(reglages.bornes().surchargesEcrans["A"]?.tailleLogo)
    }

    func testRevenirAuGeneralEffaceLEcran() throws {
        let modele = modele()
        let ecran = try XCTUnwrap(modele.ecransPersonnalisables.first)
        modele.modifierSurcharges(de: ecran) { $0.loupe = false }
        XCTAssertEqual(modele.reglages.surchargesEcrans["A"]?.nom, "Studio")
        modele.modifierSurcharges(de: ecran) { $0.loupe = nil }
        XCTAssertNil(modele.reglages.surchargesEcrans["A"], "un écran sans choix propre ne garde rien")
    }

    func testUnEcranDebrancheResteListeAvecSonNom() {
        let modele = modele(ecrans: [EcranNomme(id: "B", nom: "LG")])
        XCTAssertEqual(modele.ecransPersonnalisables.map(\.id), ["B"])
        var surcharges = SurchargesEcran()
        surcharges.nom = "Studio"
        surcharges.apercus = false
        modele.reglages.surchargesEcrans["A"] = surcharges
        let liste = modele.ecransPersonnalisables
        XCTAssertEqual(liste.map(\.id), ["B", "A"])
        XCTAssertEqual(liste.last?.nom, "Studio")
        XCTAssertEqual(liste.last?.branche, false)
    }

    func testLEcranChoisiRevientAuPremierQuandIlDisparait() {
        let modele = modele()
        modele.ecranPersonnalise = "B"
        XCTAssertEqual(modele.ecranChoisi?.id, "B")
        modele.actualiserEcrans([EcranNomme(id: "A", nom: "Studio")])
        XCTAssertEqual(modele.ecranChoisi?.id, "A")
    }

    func testToutReinitialiserEffaceLesSurcharges() {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.loupe = false
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertTrue(Module.ecrans.reinitialiser(reglages).surchargesEcrans.isEmpty)
    }

    func testUnEcranAvecIconesGardeLesReglagesDesIconesActifs() {
        var reglages = Reglages.standard
        reglages.contenu = .bureauxSeuls
        XCTAssertNotNil(Module.etagere.raisonInactif(reglages))
        var surcharges = SurchargesEcran()
        surcharges.contenu = .bureauxEtIcones
        reglages.surchargesEcrans["B"] = surcharges
        XCTAssertNil(Module.etagere.raisonInactif(reglages))
        XCTAssertEqual(reglages.contenu, .bureauxSeuls)
    }

    func testLeBureauCourantSeulNestPartoutQueSiAucunEcranNeLeChange() {
        var reglages = Reglages.standard
        reglages.bureauxMontres = .courant
        XCTAssertTrue(reglages.bureauCourantPartout)
        var surcharges = SurchargesEcran()
        surcharges.bureauxMontres = .tous
        reglages.surchargesEcrans["B"] = surcharges
        XCTAssertFalse(reglages.bureauCourantPartout)
    }

    // MARK: Barres

    private func personnaliser(_ mt: Montage, ecran: String, _ changement: (inout SurchargesEcran) -> Void) {
        var reglages = mt.barres.reglages
        var surcharges = SurchargesEcran()
        changement(&surcharges)
        reglages.surchargesEcrans[ecran] = surcharges
        mt.barres.reglages = reglages
    }

    func testChaqueBarreMontreLeContenuDeSonEcran() {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 1, bundle: "app")],
            7: [Fenetre(id: 20, pid: 1, bundle: "app")],
        ]
        personnaliser(mt, ecran: "A") { $0.contenu = .bureauxSeuls }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.flatMap(\.fenetres).count, 0)
        XCTAssertEqual(mt.barres.barres["B"]?.contenus.flatMap(\.fenetres).map(\.id), [20])
    }

    func testChaqueBarreMontreSesPastilles() {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        personnaliser(mt, ecran: "A") { $0.bureauxMontres = .courant }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count, 1)
        XCTAssertEqual(mt.barres.barres["B"]?.contenus.count, 2)
    }

    func testLaTailleDesIconesEstPropreALEcran() {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        personnaliser(mt, ecran: "A") { $0.tailleLogo = 32 }
        XCTAssertEqual(mt.barres.parametresMiseEnPage(de: "A").tailleLogo, 32)
        XCTAssertEqual(mt.barres.parametresMiseEnPage(de: "B").tailleLogo, mt.miseEnPage.parametres.tailleLogo)
    }

    func testLOrdreDImportanceEstPropreALEcran() {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let ordre = ElementImportance.ordreStandard.filter { $0 != .autresBureaux }
        personnaliser(mt, ecran: "A") { $0.importance = [.autresBureaux] + ordre }
        XCTAssertTrue(mt.barres.reglages(de: "A").plusImportant(.autresBureaux, que: .iconesBureauCourant))
        XCTAssertFalse(mt.barres.reglages(de: "B").plusImportant(.autresBureaux, que: .iconesBureauCourant))
        XCTAssertTrue(mt.barres.reglages(de: "A").plusImportant(.autresBureaux, que: .groupes))
        XCTAssertFalse(mt.barres.reglages(de: "B").plusImportant(.autresBureaux, que: .groupes))
    }

    func testLaLoupeEstPropreALEcran() {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        personnaliser(mt, ecran: "A") { $0.loupe = false }
        XCTAssertFalse(mt.barres.loupeAutorisee("A"))
        XCTAssertTrue(mt.barres.loupeAutorisee("B"))
    }

    func testUnServiceCommunTourneSiUnSeulEcranEnABesoin() {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var reglages = mt.barres.reglages
        reglages.contenu = .bureauxSeuls
        var surcharges = SurchargesEcran()
        surcharges.contenu = .bureauxEtIcones
        reglages.surchargesEcrans["A"] = surcharges
        mt.barres.reglages = reglages
        XCTAssertTrue(mt.barres.quelquePart(\.logosAffiches))
        XCTAssertFalse(mt.barres.reglages(de: "B").logosAffiches)
    }
}

// MARK: - Page « Position dans la barre »

@MainActor
extension ReglagesEcransTests {
    func testPagePosition_blocPropre_partDuGeneral_etRevient() {
        let modele = modele()
        modele.reglages.zones.position = PositionBarre(cible: .centreEcran)
        modele.ecranPosition = "A"
        let propre = modele.blocPropre(\.zones.position, \.position)
        let bloc = modele.bloc(\.zones.position, \.position)
        XCTAssertFalse(propre.wrappedValue)
        XCTAssertFalse(modele.positionPropre)
        propre.wrappedValue = true
        XCTAssertEqual(modele.reglages.surchargesEcrans["A"]?.position?.cible, .centreEcran)
        XCTAssertEqual(modele.reglages.surchargesEcrans["A"]?.nom, "Studio")
        bloc.wrappedValue.cible = .placeDroite
        XCTAssertEqual(modele.reglages.zones.position.cible, .centreEcran, "le général ne bouge pas")
        XCTAssertEqual(bloc.wrappedValue.cible, .placeDroite)
        modele.oublierPosition()
        XCTAssertNil(modele.reglages.surchargesEcrans["A"], "plus rien de propre")
        XCTAssertEqual(bloc.wrappedValue.cible, .centreEcran)
    }

    func testPagePosition_unSeulEcran_reglageGeneral() {
        let modele = modele(ecrans: [EcranNomme(id: "A", nom: "Studio", largeur: 2560)])
        modele.ecranPosition = "A"
        XCTAssertNil(modele.ecranDePosition, "sans choix offert, la page ne reste pas sur un écran")
        XCTAssertEqual(modele.largeurPosition, 2560)
    }

    func testPagePosition_ecranSeulAvecUnBlocPropre_resteReglable() {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.position = PositionBarre(cible: .centreEcran)
        reglages.surchargesEcrans["A"] = surcharges
        let modele = modele(reglages, ecrans: [EcranNomme(id: "A", nom: "Studio")])
        modele.ecranPosition = "A"
        XCTAssertTrue(modele.choixEcranPosition)
        XCTAssertEqual(modele.ecranDePosition?.id, "A")
    }

    // MARK: Ordre d'importance

    func testPageImportance_ordrePropre_partDuGeneral_etNeChangeQueCetEcran() throws {
        let modele = modele()
        modele.ecranPosition = "A"
        modele.blocPropre(\.importance, \.importance).wrappedValue = true
        modele.deplacerImportance(.autresBureaux, vers: -1, placees: false)
        XCTAssertEqual(modele.reglages.importance, ElementImportance.ordreStandard, "le général ne bouge pas")
        let propre = try XCTUnwrap(modele.reglages.surchargesEcrans["A"]?.importance)
        XCTAssertNotEqual(propre, ElementImportance.ordreStandard)
        XCTAssertEqual(modele.reglages.pour(ecran: "A").importance, propre)
        XCTAssertEqual(modele.reglages.pour(ecran: "B").importance, ElementImportance.ordreStandard)
        modele.blocPropre(\.importance, \.importance).wrappedValue = false
        XCTAssertNil(modele.reglages.surchargesEcrans["A"], "plus rien de propre")
    }

    func testPageImportance_tousLesEcrans_changeLeGeneral() {
        let modele = modele()
        modele.deplacerImportance(.iconesBureauCourant, vers: 1, placees: false)
        XCTAssertNotEqual(modele.reglages.importance, ElementImportance.ordreStandard)
    }

    /// Le côté que seul un autre écran recouvre n'a pas de sens dans l'ordre de cet écran.
    func testPageImportance_actifsDeLEcranSeul() {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.recouvrement = RecouvrementZones(recouvrirMenus: true)
        reglages.surchargesEcrans["B"] = surcharges
        let modele = modele(reglages)
        XCTAssertTrue(modele.reglagesImportance.importanceActive.contains(.menusVisibles), "général")
        modele.ecranPosition = "A"
        XCTAssertFalse(modele.reglagesImportance.importanceActive.contains(.menusVisibles))
        modele.ecranPosition = "B"
        XCTAssertTrue(modele.reglagesImportance.importanceActive.contains(.menusVisibles))
    }

    func testPageImportance_ecranSeulAvecSonOrdre_resteReglable() {
        var reglages = Reglages.standard
        var surcharges = SurchargesEcran()
        surcharges.importance = ElementImportance.ordreStandard.reversed()
        reglages.surchargesEcrans["A"] = surcharges
        let modele = modele(reglages, ecrans: [EcranNomme(id: "A", nom: "Studio")])
        XCTAssertTrue(modele.choixEcranPosition)
    }

    func testOrdreDUnEcran_changeSaDisposition() {
        var surcharges = SurchargesEcran()
        XCTAssertFalse(surcharges.changeDisposition)
        surcharges.importance = ElementImportance.ordreStandard
        XCTAssertTrue(surcharges.changeDisposition)
        var reglages = Reglages.standard
        var ordre = reglages.importance
        ordre.removeAll { $0 == .autresBureaux }
        surcharges.importance = [.autresBureaux] + ordre
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertTrue(reglages.pour(ecran: "A").plusImportant(.autresBureaux, que: .iconesBureauCourant))
        XCTAssertFalse(reglages.plusImportant(.autresBureaux, que: .iconesBureauCourant))
    }

    func testOrdreDUnEcran_completeEtRelu() throws {
        var surcharges = SurchargesEcran()
        surcharges.importance = [.groupes, .groupes]
        XCTAssertEqual(surcharges.bornees().importance?.count, ElementImportance.ordreStandard.count)
        let texte = #"{"surchargesEcrans":{"A":{"importance":["groupes","futur"],"tailleLogo":32}}}"#
        let lus = try JSONDecoder().decode(Reglages.self, from: Data(texte.utf8))
        XCTAssertNil(lus.surchargesEcrans["A"]?.importance, "illisible : suit le général")
        XCTAssertEqual(lus.surchargesEcrans["A"]?.tailleLogo, 32)
        let ancien = #"{"surchargesEcrans":{"A":{"importance":["groupes"]}}}"#
        let relus = try JSONDecoder().decode(Reglages.self, from: Data(ancien.utf8))
        XCTAssertEqual(
            relus.surchargesEcrans["A"]?.importance?.count,
            ElementImportance.ordreStandard.count,
            "un ordre enregistré avant l'ajout d'un élément est complété à la lecture"
        )
    }

    func testPageImportance_etagereUnifiee_seulementSurLEcranPrincipal() {
        var reglages = Reglages.standard
        reglages.porteeEtagere = .unifie
        reglages.appsSansFenetre = .ouvertes
        let modele = modele(reglages, ecrans: [
            EcranNomme(id: "A", nom: "Studio", principal: true), EcranNomme(id: "B", nom: "LG"),
        ])
        XCTAssertTrue(modele.reglagesImportance.importanceActive.contains(.appsSansFenetre), "général")
        modele.ecranPosition = "A"
        XCTAssertTrue(modele.reglagesImportance.importanceActive.contains(.appsSansFenetre))
        modele.ecranPosition = "B"
        XCTAssertFalse(modele.reglagesImportance.importanceActive.contains(.appsSansFenetre))
    }

    func testPageImportance_iconesPlaceesDeLEcranEtDesGroupes() {
        let surB = IconePlacee(bundle: "app", lieu: .bureau(ecran: "B", numero: 1))
        let enGroupe = IconePlacee(bundle: "app", lieu: .groupe(UUID()))
        XCTAssertFalse(ModelePreferences.iconesConcernees([surB], ecran: "A"))
        XCTAssertTrue(ModelePreferences.iconesConcernees([surB], ecran: "B"))
        XCTAssertTrue(ModelePreferences.iconesConcernees([surB], ecran: nil))
        XCTAssertTrue(ModelePreferences.iconesConcernees([enGroupe], ecran: "A"))
        XCTAssertFalse(ModelePreferences.iconesConcernees([], ecran: nil))
    }
}
