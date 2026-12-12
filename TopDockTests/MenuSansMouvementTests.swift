import XCTest
@testable import TopDock

/// Clic droit sur une icône, puis sur une autre : le second referme le premier menu et en ouvre un autre. Rien ne
/// bouge entre les deux tant que la souris ne bouge pas ; l'icône du menu ouvert est assombrie, comme dans le Dock.
extension LoupeSurLaBarreTests {
    private func cadresLogos(_ vue: BarreVue) -> [CGRect] {
        [100, 101, 102].compactMap { vue.cadreLogo($0, bureau: 1) }
    }

    /// Constaté : la souris sur le bas d'une icône agrandie (sous la bande de la barre), la loupe rejoignait la
    /// souris à la fermeture du menu, avant que le clic droit suivant n'ouvre le sien ; sur le haut, non.
    func testClicsDroitsRepetes_rienNeBougeTantQueLaSourisNeBougePas() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        let pointLoupe = try XCTUnwrap(vue.pointLoupe)
        let avant = cadresLogos(vue)
        // Le troisième logo tel qu'il s'affiche, sur le bas de la pastille descendue, sous la bande de la barre.
        let logo = try XCTUnwrap(vue.cadreLogo(102, bureau: 1))
        let bas = try XCTUnwrap(vue.basPastille(bureau: 1))
        XCTAssertGreaterThan(bas, vue.hauteurBarre, "pastille descendue par la loupe")
        let point = NSPoint(x: logo.midX, y: (vue.hauteurBarre + bas) / 2)
        XCTAssertEqual(vue.pastille(a: point), 0)
        let ecran = barre.panel.convertPoint(toScreen: vue.convert(point, to: nil))
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(point, panel: barre.panel))
        // Pendant le menu, la souris va sur le troisième logo, où un clic droit referme le menu.
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.ecrans.souris = ecran }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertNotNil(vue.pointApresMenu, "menu refermé la souris sur la pastille")
        XCTAssertEqual(vue.pointLoupe, pointLoupe, "la loupe n'a pas rejoint la souris")
        XCTAssertEqual(cadresLogos(vue), avant)

        // Le tremblement d'un clic droit au trackpad, puis le filet : toujours rien.
        vue.suivre(point: NSPoint(x: point.x + 2, y: point.y + 1))
        mt.barres.verifierSouris()
        XCTAssertEqual(vue.pointLoupe, pointLoupe)
        XCTAssertEqual(cadresLogos(vue), avant)

        // Le menu suivant s'ouvre et se ferme : rien ne bouge non plus.
        mt.barres.ouvrirMenuContextuel = { _, _, _ in }
        vue.cliquerDroit(a: point, evenement: evenement)
        XCTAssertEqual(vue.pointLoupe, pointLoupe)
        XCTAssertEqual(cadresLogos(vue), avant)

        // La souris bouge vraiment : la loupe la suit.
        vue.suivre(point: NSPoint(x: point.x + BarreVue.seuilApresMenu + 1, y: point.y))
        XCTAssertNil(vue.pointApresMenu)
        XCTAssertNotEqual(vue.pointLoupe, pointLoupe)
        XCTAssertNotEqual(cadresLogos(vue), avant)
    }

    /// Le second clic droit tombe sur l'icône telle qu'elle s'affichait pendant le premier menu, et l'assombrit.
    func testSecondClicDroit_surLIconeAffichee() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        let pointLoupe = try XCTUnwrap(vue.pointLoupe)
        let avant = cadresLogos(vue)
        let logo = try XCTUnwrap(vue.cadreLogo(102, bureau: 1))
        // Une image, pour que le voile ait une forme (les logos des tests n'en ont pas).
        vue.calques(du: 1)?.logos[102]?.contents = NSImage(size: NSSize(width: 26, height: 26))
        let point = NSPoint(x: logo.midX, y: logo.midY)
        let ecran = barre.panel.convertPoint(toScreen: vue.convert(point, to: nil))
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(point, panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.ecrans.souris = ecran }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        vue.suivre(point: point)
        var assombri: CGWindowID?
        mt.barres.ouvrirMenuContextuel = { _, _, _ in assombri = vue.assombri?.id }
        vue.cliquerDroit(a: point, evenement: evenement)
        XCTAssertEqual(assombri, 102)
        XCTAssertEqual(vue.pointLoupe, pointLoupe)
        XCTAssertEqual(cadresLogos(vue), avant)
    }

    /// Sous la bande de la barre, la fenêtre est transparente : seul le filet voit la souris. Un tremblement n'y
    /// change rien ; un vrai mouvement lève la retenue et la loupe suit (refermée, ou passée à la voisine) ; la
    /// souris partie de la barre, la retenue part avec la loupe.
    func testRetenueApresMenu_leveeParLeFilet() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        let pointLoupe = try XCTUnwrap(vue.pointLoupe)
        let avant = cadresLogos(vue)
        let logo = try XCTUnwrap(vue.cadreLogo(102, bureau: 1))
        let bas = try XCTUnwrap(vue.basPastille(bureau: 1))
        let point = NSPoint(x: logo.midX, y: (vue.hauteurBarre + bas) / 2)
        let ecran = barre.panel.convertPoint(toScreen: vue.convert(point, to: nil))
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(point, panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.ecrans.souris = ecran }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertNotNil(vue.pointApresMenu)

        mt.ecrans.souris = NSPoint(x: ecran.x + 2, y: ecran.y)
        mt.barres.verifierSouris()
        XCTAssertNotNil(vue.pointApresMenu, "tremblement : toujours retenue")
        XCTAssertEqual(vue.pointLoupe, pointLoupe)
        XCTAssertEqual(cadresLogos(vue), avant)

        // Hors de la pastille étendue, toujours sous la bande et dans la fenêtre.
        let forme = try XCTUnwrap(vue.zonesVague.first { $0.contains(point) })
        let cote = NSPoint(x: forme.maxX + 3, y: point.y)
        XCTAssertNil(vue.pastilleEtendue(sous: cote))
        let ecranCote = barre.panel.convertPoint(toScreen: vue.convert(cote, to: nil))
        XCTAssertTrue(barre.panel.frame.contains(ecranCote))
        mt.ecrans.souris = ecranCote
        mt.barres.verifierSouris()
        XCTAssertNil(vue.pointApresMenu, "vrai mouvement vu par le filet")
        XCTAssertNotEqual(cadresLogos(vue), avant, "la loupe a suivi la souris")
    }

    /// Souris partie de la barre (le filet referme la loupe) ou barre cachée par le masquage automatique : plus
    /// rien n'est retenu, la barre suivra la souris dès son retour.
    func testRetenueApresMenu_oublieeQuandLaSourisPartOuLaBarreSeCache() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        let logo = try XCTUnwrap(vue.cadreLogo(101, bureau: 1))
        let point = NSPoint(x: logo.midX, y: vue.hauteurBarre / 2)
        let ecran = barre.panel.convertPoint(toScreen: vue.convert(point, to: nil))
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(point, panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.ecrans.souris = ecran }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 101, evenement: evenement)
        XCTAssertNotNil(vue.pointApresMenu)
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        XCTAssertNil(vue.pointApresMenu, "loupe refermée par le filet")

        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 101, evenement: evenement)
        XCTAssertNotNil(vue.pointApresMenu)
        mt.barres.disparaitre("E0")
        XCTAssertNil(vue.pointApresMenu, "barre cachée")
    }

    /// Menu d'une icône de E0 refermé la souris sur une pastille de E1 : E1 est retenue, pas E0, dont la loupe se
    /// referme. Un clic sur E1 sans autre mouvement (aucune entrée sur E1) ramène E0 au bureau d'où son survol
    /// était parti, comme l'aurait fait l'entrée.
    func testMenuFermeSurUnAutreEcran_clicSurLAutreRameneLePremier() async throws {
        let mt = monter(logos: [1: 3], actif: 2, voisin: true)
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        XCTAssertEqual(mt.barres.survol?.ecran, "E0")
        XCTAssertEqual(mt.barres.survol?.origine, 2)
        let barre0 = try XCTUnwrap(mt.barres.barres["E0"])
        let barre1 = try XCTUnwrap(mt.barres.barres["E1"])
        let vue1 = barre1.panel.vue
        let zone = try XCTUnwrap(vue1.zonesPastilles.first)
        let point = NSPoint(x: zone.midX, y: zone.midY)
        let ecran = barre1.panel.convertPoint(toScreen: vue1.convert(point, to: nil))
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre0.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.ecrans.souris = ecran }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertNotNil(vue1.pointApresMenu, "E1 retenue")
        XCTAssertNil(barre0.panel.vue.pointApresMenu)
        XCTAssertFalse(barre0.panel.vue.loupeActive, "loupe de E0 refermée")

        vue1.suivre(point: NSPoint(x: point.x + 2, y: point.y + 1))
        XCTAssertEqual(mt.barres.survol?.ecran, "E0", "aucune entrée sur E1 sans mouvement")
        mt.barres.cliquer(identifiant: "E1", index: 0)
        XCTAssertTrue(mt.bascule.demandes.contains { $0 == (2, "E0") }, "E0 revenu à son bureau de départ")
        XCTAssertNil(mt.barres.survol)
    }

    /// La fenêtre de la barre change de cadre entre la fermeture du menu et le mouvement suivant (une
    /// redisposition) : la souris est jugée en points de l'écran, pas de la vue.
    func testRetenueApresMenu_jugeeEnPointsDeLEcran() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        let logo = try XCTUnwrap(vue.cadreLogo(101, bureau: 1))
        let point = NSPoint(x: logo.midX, y: min(logo.midY, vue.hauteurBarre / 2))
        let ecran = barre.panel.convertPoint(toScreen: vue.convert(point, to: nil))
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(point, panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.ecrans.souris = ecran }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 101, evenement: evenement)
        XCTAssertNotNil(vue.pointApresMenu)
        let decalage: CGFloat = 30
        barre.panel.setFrameOrigin(NSPoint(x: barre.panel.frame.minX + decalage, y: barre.panel.frame.minY))
        XCTAssertTrue(
            vue.retenueApresMenu(NSPoint(x: point.x - decalage, y: point.y)),
            "même point de l'écran : la souris n'a pas bougé"
        )
        XCTAssertFalse(vue.retenueApresMenu(point), "même point de la vue, ailleurs sur l'écran : elle a bougé")
        XCTAssertNil(vue.pointApresMenu)
    }

    /// Menu refermé la souris hors de toute pastille : la barre suit la souris comme avant.
    func testMenuFermeSourisHorsDesPastilles_rienNestRetenu() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.sourisAilleurs() }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertNil(barre.panel.vue.pointApresMenu)
    }

    /// Comme dans le Dock, l'icône cliquée s'assombrit légèrement tant que son menu est ouvert, à sa forme ; le
    /// voile part à la fermeture.
    func testMenuDUneIcone_lIconeSAssombritLeTempsDuMenu() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        let logo = try XCTUnwrap(vue.calques(du: 1)?.logos[100])
        logo.contents = NSImage(size: NSSize(width: 26, height: 26), flipped: false) { cadre in
            NSColor.red.setFill()
            NSBezierPath(ovalIn: cadre).fill()
            return true
        }
        let sousCalques = logo.sublayers?.count ?? 0
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        var pendant: (id: CGWindowID, voile: CALayer)?
        var surLeLogo = false
        var suitLeLogo = false
        mt.barres.ouvrirMenuContextuel = { _, _, _ in
            guard let assombri = vue.assombri else { return }
            pendant = assombri
            surLeLogo = assombri.voile.superlayer === logo
            logo.frame = logo.frame.insetBy(dx: -2, dy: -2)
            suitLeLogo = assombri.voile.frame == logo.bounds
        }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        let assombri = try XCTUnwrap(pendant)
        XCTAssertEqual(assombri.id, 100)
        XCTAssertTrue(surLeLogo)
        XCTAssertEqual(assombri.voile.opacity, BarreVue.opaciteVoile)
        XCTAssertNotNil(assombri.voile.contents, "à la forme de l'icône")
        XCTAssertTrue(suitLeLogo, "le voile garde la taille du logo")
        XCTAssertNil(vue.assombri)
        XCTAssertNil(assombri.voile.superlayer, "retiré à la fermeture")
        XCTAssertEqual(logo.sublayers?.count ?? 0, sousCalques)
    }

    /// Rien d'assombri pour le menu d'une pastille (pas d'icône) ni pour une miniature des aperçus (ce n'est pas
    /// l'icône de la barre qu'on a cliquée).
    func testMenuSansIcone_rienNestAssombri() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        vue.calques(du: 1)?.logos[100]?.contents = NSImage(size: NSSize(width: 26, height: 26))
        var assombris: [CGWindowID?] = []
        mt.barres.ouvrirMenuContextuel = { _, _, _ in assombris.append(vue.assombri?.id) }
        let fond = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: nil, evenement: fond)
        let dessous = NSPoint(x: 20, y: vue.hauteurBarre + 120)
        let miniature = try XCTUnwrap(BarresController.evenementClicDroit(dessous, panel: barre.panel))
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: miniature)
        XCTAssertEqual(assombris, [nil, nil])
    }
}
