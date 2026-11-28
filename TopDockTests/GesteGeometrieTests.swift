import XCTest
@testable import TopDock

/// Ce qu'un utilisateur voit sous le fantôme est ce qui est visé : pendant un geste, les zones des logos
/// receveurs (`geste.geometrie`) sont celles des logos dessinés (lignes `Logo` de `--diagnostic`).
@MainActor
final class GesteGeometrieTests: BancGroupes {
    private func cadresDiagnostic(_ mt: Montage) -> [UInt64: CGRect] {
        var cadres: [UInt64: CGRect] = [:]
        for ligne in mt.barres.descriptionLogos() {
            let mots = ligne.split(separator: " ").map(String.init)
            guard mots.count == 13, let id = UInt64(mots[3]), let x = Double(mots[6]), let y = Double(mots[8]),
                  let largeur = Double(mots[10]), let hauteur = Double(mots[12]) else { continue }
            cadres[id] = CGRect(x: x, y: y, width: largeur, height: hauteur)
        }
        return cadres
    }

    private func comparer(_ mt: Montage, _ contexte: String, file: StaticString = #filePath, line: UInt = #line) {
        let diagnostic = cadresDiagnostic(mt)
        let zones = mt.barres.geste.geometrie?.logos ?? []
        XCTAssertFalse(zones.isEmpty, "\(contexte) : des receveurs", file: file, line: line)
        for zone in zones {
            guard let vu = diagnostic[UInt64(zone.id)] else {
                XCTFail("\(contexte) : logo \(zone.id) absent du diagnostic", file: file, line: line)
                continue
            }
            XCTAssertEqual(
                zone.cadre.minX,
                vu.minX,
                accuracy: 0.6,
                "\(contexte) : logo \(zone.id)",
                file: file,
                line: line
            )
            XCTAssertEqual(
                zone.cadre.width,
                vu.width,
                accuracy: 0.6,
                "\(contexte) : logo \(zone.id)",
                file: file,
                line: line
            )
        }
    }

    func testGesteDepuisLaLoupe_lesZonesDesReceveursSontLesLogosDessines() async throws {
        for (largeur, menus) in [(CGFloat(1920), true), (1920, false), (2560, true)] {
            let mt = try monterGroupes(menus: menus)
            mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: largeur, finMenus: 790, debutIcones: 790)
            mt.barres.reglages.extensionAuSurvol = false
            mt.barres.rafraichir(force: true)
            mt.barres.finirGlissement("A")
            let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
            let calques = try XCTUnwrap(vue.calques(du: 1))
            let couche = try XCTUnwrap(vue.contenu.layer)
            try mt.sourisSurLaBarre("A")
            let premier = try XCTUnwrap(calques.montrees.first?.cadre)
            vue.suivre(point: couche.convert(CGPoint(x: premier.midX, y: 12), from: calques.fond))
            XCTAssertTrue(vue.loupeActive)
            let depart = try logo(mt, "A", f10, bureau: 1)
            glisser([depart, vers(depart, dy: 6)])
            let contexte = "\(Int(largeur)), dupliquer \(menus)"
            comparer(mt, "\(contexte), début du geste")
            mt.barres.finirGlissement("A")
            comparer(mt, "\(contexte), glissement fini")
            // Un mouvement reçu par la vue pendant le geste (constaté : « aucun logo survolé » alors que
            // le fantôme était sur le logo lu) : la loupe ne se rouvre pas, les zones restent les logos.
            for fenetre in [f11, f12] {
                let cadre = try XCTUnwrap(vue.cadreLogo(fenetre.id, bureau: 1))
                vue.suivre(point: CGPoint(x: cadre.midX, y: cadre.midY))
                XCTAssertFalse(vue.loupeActive, "\(contexte) : pas de loupe pendant le geste")
                mt.barres.finirGlissement("A")
                comparer(mt, "\(contexte), mouvement sur le logo \(fenetre.id)")
            }
            let surF12 = try await glisserSur(mt, depart, logo: f12, bureau: 1)
            XCTAssertEqual(mt.barres.geste.cible, .logo(12), "\(contexte) : le dernier logo visé")
            relacher(surF12)
            for groupe in groupes.etat.groupes {
                groupes.dissoudre(groupe.id)
            }
        }
    }
}

/// Clic sur un logo groupé pendant la loupe, la souris restée sur la barre : la barre se redispose une
/// fois, puis les rafraîchissements suivants (une lecture de `--diagnostic` lance une copie de Top Dock,
/// l'index se relit) ne la font plus glisser, et ses logos restent lus.
@MainActor
final class LoupeApresClicTests: BancGroupes {
    func testClicSurUnLogoGroupe_lesRafraichissementsSuivantsNeFontPlusGlisser() async throws {
        for largeur in [CGFloat(1920), 2560] {
            let mt = try monterGroupes()
            try grouper([f10, f11])
            mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: largeur, finMenus: 790, debutIcones: 790)
            mt.barres.reglages.extensionAuSurvol = false
            mt.barres.rafraichir(force: true)
            mt.barres.finirGlissement("A")
            let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
            let calques = try XCTUnwrap(vue.calques(du: 1))
            let couche = try XCTUnwrap(vue.contenu.layer)
            try mt.sourisSurLaBarre("A")
            let dernier = try XCTUnwrap(calques.montrees.last?.cadre)
            vue.suivre(point: couche.convert(CGPoint(x: dernier.midX, y: 12), from: calques.fond))
            mt.barres.finirGlissement("A")
            try cliquer(logo(mt, "A", f11, bureau: 1))
            await attente.avancer(.milliseconds(400))
            try? await Task.sleep(for: .milliseconds(20))
            mt.barres.rafraichir(force: true)
            mt.barres.finirGlissement("A")
            // Le glissement du clic fini (horloge réelle de `enGlissement`).
            try await Task.sleep(for: .milliseconds(400))
            for essai in 1 ... 3 {
                mt.barres.rafraichir(force: essai == 2)
                let contexte = "\(Int(largeur)), rafraîchissement \(essai)"
                XCTAssertFalse(vue.enGlissement, "\(contexte) : pas de glissement")
                mt.barres.finirGlissement("A")
                let logos = mt.barres.descriptionLogos()
                XCTAssertTrue(logos.contains { $0.contains("fenêtre 10 ") }, "\(contexte) : logo 10 lu")
                XCTAssertTrue(logos.contains { $0.contains("fenêtre 11 ") }, "\(contexte) : logo 11 lu")
            }
            for groupe in groupes.etat.groupes {
                groupes.dissoudre(groupe.id)
            }
        }
    }
}
