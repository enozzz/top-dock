import XCTest
@testable import TopDock

/// Fenêtre « Modifier le groupe » : clavier donné après la fin du menu, invite et niveau selon le
/// clavier, VoiceOver, fermeture quand son groupe disparaît.
@MainActor
final class RenommageGroupeTests: BancGroupes {
    private var demandes: [DemandeNomFactice] = []

    private func brancherRenommage(_ mt: Montage) {
        mt.barres.groupesBarres.demanderNom = { [unowned self] groupe, actuel, _, reponse in
            let demande = DemandeNomFactice(groupe: groupe, actuel: actuel, reponse: reponse)
            demandes.append(demande)
            return demande
        }
    }

    // MARK: - Clavier après le menu

    func testRenommer_depuisLeMenu_leClavierApresLaFinDuMenu() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        brancherRenommage(mt)
        var pendantLeMenu: Int?
        mt.barres.ouvrirMenuContextuel = { [unowned self] menu, _, _ in
            try? choisir(mt, menu, BarresController.texteRenommerGroupe)
            pendantLeMenu = demandes.last?.ramenee
        }
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: logo(mt, "A", f10, bureau: 1)))
        XCTAssertEqual(pendantLeMenu, 0, "pendant le suivi du menu, le clavier ne tiendrait pas")
        XCTAssertEqual(demandes.last?.ramenee, 0, "pas encore : au tour qui suit la fin du menu")
        await avancer(jusqua: "clavier donné après le menu") { self.demandes.last?.ramenee == 1 }
        XCTAssertFalse(mt.barres.groupesBarres.clavierApresMenu)
    }

    func testRenommer_horsDUnMenu_leClavierToutDeSuite() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        XCTAssertEqual(demandes.last?.ramenee, 1)
    }

    func testRenommer_fermeeAvantLaFinDuMenu_rienNEstRamene() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        brancherRenommage(mt)
        mt.barres.ouvrirMenuContextuel = { [unowned self] menu, _, _ in
            try? choisir(mt, menu, BarresController.texteRenommerGroupe)
            demandes.last?.finir(nil)
        }
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: logo(mt, "A", f10, bureau: 1)))
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        XCTAssertEqual(demandes.last?.ramenee, 0)
        XCTAssertNil(mt.barres.groupesBarres.renommage)
    }

    // MARK: - Groupe disparu

    func testRenommer_fermeeQuandSonGroupeEstDissous() throws {
        let mt = try monterGroupes()
        let premier = try grouper([f10, f11])
        let second = try grouper([f12, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(premier.id, identifiant: "A")
        mt.barres.dissoudreGroupe(second.id)
        XCTAssertTrue(demandes.first?.finie == nil, "un autre groupe dissous : elle reste ouverte")
        XCTAssertEqual(mt.barres.groupesBarres.renommage?.groupe, premier.id)
        mt.barres.dissoudreGroupe(premier.id)
        XCTAssertEqual(demandes.first?.finie, .some(nil), "son groupe dissous : fermée sans rien changer")
        XCTAssertNil(mt.barres.groupesBarres.renommage)
    }

    func testRenommer_fermeeQuandSonGroupeEstNettoye() throws {
        let mt = try monterGroupes()
        let premier = try grouper([f10, f11])
        let second = try grouper([f12, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(second.id, identifiant: "A")
        groupes.nettoyer { $0.id != 11 }
        XCTAssertNotNil(groupes.etat.groupe(id: second.id))
        XCTAssertNil(groupes.etat.groupe(id: premier.id))
        XCTAssertTrue(demandes.first?.finie == nil, "un autre groupe nettoyé : elle reste ouverte")
        groupes.nettoyer { $0.id != 20 }
        XCTAssertEqual(demandes.first?.finie, .some(nil), "sa fenêtre fermée, le groupe dissous : fermée")
        XCTAssertNil(mt.barres.groupesBarres.renommage)
    }

    func testRenommer_fermeeQuandSonGroupeEstAbsorbe() throws {
        let mt = try monterGroupes()
        let premier = try grouper([f10, f11])
        let second = try grouper([f12, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(second.id, identifiant: "A")
        // Le premier groupe, contenu tout entier, absorbe f12 : le second n'a plus qu'une fenêtre.
        _ = groupes.grouper([f10, f11, f12])
        XCTAssertEqual(groupes.etat.groupe(de: f12.id)?.id, premier.id)
        XCTAssertNil(groupes.etat.groupe(id: second.id))
        XCTAssertEqual(demandes.first?.finie, .some(nil))
        XCTAssertNil(mt.barres.groupesBarres.renommage)
    }

    // MARK: - Couleur

    func testCouleur_choisieAussitot_gardeeSiValidee() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        let demande = try XCTUnwrap(demandes.last)
        XCTAssertEqual(demande.couleurProposee, .automatique)
        demande.choisirCouleur?(.orange)
        XCTAssertEqual(groupes.etat.groupe(id: groupe.id)?.couleur, .orange, "le fond change aussitôt")
        demande.finir("Groupe 1")
        XCTAssertEqual(groupes.etat.groupe(id: groupe.id)?.couleur, .orange, "nom inchangé : la couleur reste")
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains { $0.hasSuffix("; couleur orange") })
    }

    func testCouleur_annulee_remiseCommeAvant() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        groupes.colorer(groupe.id, en: .vert)
        brancherRenommage(mt)
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        let demande = try XCTUnwrap(demandes.last)
        XCTAssertEqual(demande.couleurProposee, .vert)
        demande.choisirCouleur?(.rose)
        demande.finir(nil)
        XCTAssertEqual(groupes.etat.groupe(id: groupe.id)?.couleur, .vert)
    }

    func testCouleur_puisAutreGroupeDemande_remiseCommeAvant() throws {
        let mt = try monterGroupes()
        let premier = try grouper([f10, f11])
        let second = try grouper([f12, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(premier.id, identifiant: "A")
        demandes.last?.choisirCouleur?(.violet)
        XCTAssertEqual(groupes.etat.groupe(id: premier.id)?.couleur, .violet)
        mt.barres.renommerGroupe(second.id, identifiant: "A")
        XCTAssertEqual(groupes.etat.groupe(id: premier.id)?.couleur, .automatique, "fermée sans OK : remise")
        XCTAssertEqual(demandes.count, 2)
        XCTAssertEqual(demandes.last?.couleurProposee, .automatique)
    }

    func testCouleur_puisGroupeDissous_fermeeSansRienRemettre() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        demandes.last?.choisirCouleur?(.rouge)
        mt.barres.dissoudreGroupe(groupe.id)
        XCTAssertNil(groupes.etat.groupe(id: groupe.id))
        XCTAssertEqual(demandes.last?.finie, .some(nil), "fermée avec son groupe")
        XCTAssertNil(mt.barres.groupesBarres.couleurAvantRenommage)
        XCTAssertTrue(groupes.etat.estVide, "rien n'est recréé")
    }

    func testPalette_uneCouleurParBouton_accessible() {
        var recu: [CouleurGroupe] = []
        let fenetre = RenommageGroupe(groupe: UUID(), "Groupe 1") { _ in }
        fenetre.annoncer = { _ in }
        XCTAssertTrue(fenetre.palette.isHidden, "rien tant qu'aucune couleur n'est proposée")
        fenetre.proposerCouleurs(.bleu) { recu.append($0) }
        XCTAssertFalse(fenetre.palette.isHidden)
        XCTAssertEqual(fenetre.palette.boutons.count, CouleurGroupe.allCases.count)
        XCTAssertEqual(fenetre.palette.accessibilityRole(), .radioGroup)
        XCTAssertEqual(fenetre.palette.boutons[.bleu]?.accessibilityValue() as? Int, 1, "cochée")
        XCTAssertEqual(fenetre.palette.boutons[.rouge]?.accessibilityLabel(), "Rouge")
        fenetre.palette.cliquer(.rouge)
        XCTAssertEqual(recu, [.rouge])
        XCTAssertEqual(fenetre.palette.boutons[.rouge]?.accessibilityValue() as? Int, 1)
        XCTAssertEqual(fenetre.palette.boutons[.bleu]?.accessibilityValue() as? Int, 0)
        fenetre.finir(nil)
        fenetre.palette.cliquer(.vert)
        XCTAssertEqual(recu, [.rouge], "fermée : plus de choix")
    }

    // MARK: - La fenêtre elle-même

    func testFenetre_uneReponseBorneeEtGardeeEnPerdantLeClavier() {
        var recu: [String?] = []
        let fenetre = RenommageGroupe(groupe: UUID(), String(repeating: "a", count: 80)) { recu.append($0) }
        fenetre.annoncer = { _ in }
        XCTAssertEqual(fenetre.champ.stringValue.count, EtatGroupes.longueurNom, "borné dès l'ouverture")
        fenetre.champ.stringValue = String(repeating: "b", count: 70)
        fenetre.borner()
        XCTAssertEqual(fenetre.champ.stringValue.count, EtatGroupes.longueurNom)
        fenetre.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        fenetre.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        XCTAssertTrue(recu.isEmpty, "perdre le clavier ne valide ni ne ferme")
        fenetre.finir("Travail")
        fenetre.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        XCTAssertEqual(recu, ["Travail"], "une seule réponse")
    }

    func testFenetre_inviteNiveauEtVoiceOverSelonLeClavier() {
        var annonces: [String] = []
        let fenetre = RenommageGroupe(groupe: UUID(), "Groupe 1") { _ in }
        fenetre.annoncer = { annonces.append($0) }
        XCTAssertFalse(fenetre.invite.isHidden, "sans le clavier : l'invite")
        XCTAssertEqual(fenetre.invite.stringValue, "Cliquez dans le champ pour taper")
        XCTAssertTrue(annonces.isEmpty, "rien n'est annoncé avant le clavier")
        fenetre.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        XCTAssertTrue(fenetre.invite.isHidden)
        XCTAssertEqual(fenetre.niveau, .floating)
        XCTAssertEqual(annonces, [RenommageGroupe.annonce], "VoiceOver conduit au champ une fois au clavier")
        fenetre.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        XCTAssertFalse(fenetre.invite.isHidden)
        XCTAssertEqual(fenetre.niveau, .normal, "elle ne couvre plus l'app où l'on est allé")
        fenetre.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        XCTAssertEqual(fenetre.niveau, .floating)
        XCTAssertEqual(annonces.count, 1, "un clic dans le champ ne répète pas l'annonce")
        fenetre.finir(nil)
    }

    /// La fin de l'édition (clavier perdu à la fermeture du menu) validait le nom actuel sans geste
    /// (constaté sur macOS 27 : « fermé : nom « Groupe 1 » donné ») : seul Retour valide.
    func testFenetre_finDEditionNeValidePas_RetourValide() {
        var recu: [String?] = []
        let fenetre = RenommageGroupe(groupe: UUID(), "Groupe 1") { recu.append($0) }
        fenetre.annoncer = { _ in }
        let champ = fenetre.champ
        XCTAssertNil(champ.action, "aucune action envoyée par le champ")
        XCTAssertEqual(champ.cell?.sendsActionOnEndEditing, false)
        champ.sendAction(champ.action, to: champ.target)
        champ.abortEditing()
        champ.validateEditing()
        fenetre.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: champ)
        XCTAssertTrue(recu.isEmpty, "fin d'édition, clavier perdu : rien n'est validé")
        let editeur = NSTextView()
        XCTAssertFalse(
            fenetre.control(champ, textView: editeur, doCommandBy: #selector(NSResponder.moveLeft(_:))),
            "les autres commandes suivent leur cours"
        )
        XCTAssertTrue(recu.isEmpty)
        XCTAssertTrue(fenetre.control(champ, textView: editeur, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(recu, ["Groupe 1"], "Retour valide")
    }

    // MARK: - Bureaux et placement

    /// Montré sans activer Top Dock, un panneau `.moveToActiveSpace` restait sur le bureau de l'app et
    /// jamais à l'écran (constaté sur macOS 27) : comme les autres panneaux, il est sur tous les
    /// bureaux.
    func testFenetre_surTousLesBureaux() {
        let fenetre = RenommageGroupe(groupe: UUID(), "Groupe 1") { _ in }
        XCTAssertTrue(fenetre.comportementPanneau.contains(.canJoinAllSpaces))
        XCTAssertFalse(fenetre.comportementPanneau.contains(.moveToActiveSpace))
        XCTAssertTrue(fenetre.comportementPanneau.contains(.fullScreenAuxiliary))
        fenetre.finir(nil)
    }

    func testFenetre_demandeeEstAffichee() throws {
        let principal = try XCTUnwrap(NSScreen.screens.first?.frame)
        let ecran = Ecran(identifiant: "A", cadre: principal, cadreHaut: principal, hauteurBarreMenus: 24)
        let demande = try XCTUnwrap(RenommageGroupe.demander(UUID(), "Groupe 1", ecran: ecran) { _ in })
        let fenetre = try XCTUnwrap(demande as? RenommageGroupe)
        XCTAssertTrue(fenetre.visible)
        XCTAssertNotNil(fenetre.numeroFenetre)
        XCTAssertTrue(fenetre.etat.hasPrefix("panneau à l'écran x "), fenetre.etat)
        XCTAssertTrue(fenetre.etat.hasSuffix("sur le bureau affiché oui"), fenetre.etat)
        fenetre.finir(nil)
        XCTAssertFalse(fenetre.visible)
        XCTAssertEqual(fenetre.etat, "panneau PAS à l'écran (fini)")
    }

    func testFenetre_placeeDansSonEcran_memeAGaucheDuPrincipal() {
        let ecrans = [
            CGRect(x: 0, y: 0, width: 2560, height: 1440),
            CGRect(x: -1920, y: 200, width: 1920, height: 1080),
            CGRect(x: 2560, y: -1080, width: 1920, height: 1080),
        ]
        for cadre in ecrans {
            let origine = RenommageGroupe.origine(dans: cadre, barreMenus: 24)
            let taille = CGSize(width: RenommageGroupe.largeur, height: RenommageGroupe.hauteur)
            let panneau = CGRect(origin: origine, size: taille)
            XCTAssertTrue(cadre.contains(panneau), "\(panneau) hors de \(cadre)")
            XCTAssertLessThanOrEqual(panneau.maxY, cadre.maxY - 24, "sous la barre de menus")
        }
    }

    // MARK: - Diagnostic

    func testDiagnostic_ligneRenommageSuitLaDemande() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        brancherRenommage(mt)
        XCTAssertTrue(mt.barres.lignesGroupes().contains("Renommage : jamais demandé"))
        mt.barres.renommerGroupe(UUID(), identifiant: "A")
        XCTAssertEqual(mt.barres.ligneRenommage(), "Renommage : refusé : groupe introuvable")
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        XCTAssertEqual(mt.barres.ligneRenommage(), "Renommage : demandé pour « \(groupe.nom) » → fenêtre factice")
        demandes.last?.finir("Travail")
        XCTAssertEqual(mt.barres.ligneRenommage(), "Renommage : fermé : nom « Travail » donné")
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        demandes.last?.finir(nil)
        XCTAssertEqual(mt.barres.ligneRenommage(), "Renommage : fermé : annulé")
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        mt.barres.dissoudreGroupe(groupe.id)
        XCTAssertEqual(mt.barres.ligneRenommage(), "Renommage : fermé : groupe disparu")
        XCTAssertEqual(demandes.last?.finie, .some(nil))
    }

    func testDiagnostic_autreGroupeDemandeFermeLaPremiere() throws {
        let mt = try monterGroupes()
        let premier = try grouper([f10, f11])
        let second = try grouper([f12, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(premier.id, identifiant: "A")
        mt.barres.renommerGroupe(second.id, identifiant: "A")
        XCTAssertEqual(demandes.first?.finie, .some(nil))
        XCTAssertEqual(mt.barres.groupesBarres.renommage?.groupe, second.id, "la seconde reste gardée")
        XCTAssertEqual(mt.barres.ligneRenommage(), "Renommage : demandé pour « \(second.nom) » → fenêtre factice")
    }
}
