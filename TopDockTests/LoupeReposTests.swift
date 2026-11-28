import XCTest
@testable import TopDock

/// Souris immobile sur un logo : la loupe ne bouge plus d'une image à l'autre (constaté :
/// un appui lu sur un cadre puis envoyé ailleurs prenait le voisin ; la recherche du point visé ne doit
/// pas osciller au repos).
extension LoupeSurLaBarreTests {
    /// Un outil externe vise un logo au centre de son cadre au repos (lignes `Repos` de `--diagnostic`) :
    /// loupe ouverte, la souris là, c'est bien lui qui est sous elle, et la prise le prend.
    func testCentreDuCadreAuRepos_leLogoEstSousLaSouris() async throws {
        for nombre in [5, 12] {
            let mt = monter(logos: [1: nombre, 2: 4, 3: 2], largeurEcran: 1920)
            try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
            let barre = try XCTUnwrap(mt.barres.barres["E0"])
            let vue = barre.panel.vue
            let calques = try XCTUnwrap(vue.calques(du: 1))
            let couche = try XCTUnwrap(vue.contenu.layer)
            let origine = mt.barres.origineHaut(barre)
            XCTAssertEqual(
                mt.barres.descriptionReposLogos().count,
                mt.barres.descriptionLogos().count,
                "une ligne Repos par logo montré"
            )
            for (fenetre, _) in calques.montrees {
                let repos = try XCTUnwrap(vue.cadreReposLogo(fenetre.id, bureau: 1))
                let point = CGPoint(x: repos.midX, y: 12)
                vue.suivre(point: point)
                vue.suivre(point: point)
                let local = calques.fond.convert(point, from: couche)
                let sous = calques.fenetre(a: CGPoint(x: local.x, y: 12), hauteurEntiere: true)
                XCTAssertEqual(sous, fenetre.id, "\(nombre) logos : logo \(fenetre.id) sous la souris")
                if case let .logo(_, _, _, prise) = mt.barres.prise(en: CGPoint(
                    x: point.x + origine.x,
                    y: 12 + origine.y
                )) {
                    XCTAssertEqual(prise.id, fenetre.id, "\(nombre) logos : la prise")
                } else {
                    XCTFail("\(nombre) logos : pas de prise")
                }
            }
            mt.sourisAilleurs()
            vue.suivre(point: NSPoint(x: -500, y: 200))
        }
    }

    func testSourisImmobile_leLogoSousLaSourisEtLesCadresNeChangentPas() async throws {
        for largeur in [CGFloat(2560), 1920] {
            for nombre in [5, 12] {
                let mt = monter(logos: [1: nombre, 2: 4, 3: 2], largeurEcran: largeur)
                try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
                let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
                let calques = try XCTUnwrap(vue.calques(du: 1))
                let couche = try XCTUnwrap(vue.contenu.layer)
                let montrees = calques.montrees
                for rang in [0, montrees.count / 2, montrees.count - 1] {
                    // Au centre et près des bords du logo : là où la recherche du point visé travaille le plus.
                    for part in [CGFloat(0.5), 0.15, 0.85] {
                        let visee = montrees[rang].cadre
                        let x = visee.minX + visee.width * part
                        let point = couche.convert(CGPoint(x: x, y: 12), from: calques.fond)
                        vue.suivre(point: point)
                        let contexte = "\(Int(largeur)), \(nombre) logos, logo \(rang + 1) à \(part)"
                        var precedents: [UInt32: CGRect]?
                        var sousPrecedent: UInt32?
                        for image in 0 ..< 8 {
                            vue.suivre(point: point)
                            let cadres = calques.logos.mapValues(\.frame)
                            let local = calques.fond.convert(point, from: couche)
                            let sous = calques.fenetre(a: CGPoint(x: local.x, y: 12), hauteurEntiere: true)
                            XCTAssertNotNil(sous, "\(contexte), image \(image) : un logo sous la souris")
                            if let precedents {
                                XCTAssertEqual(sous, sousPrecedent, "\(contexte), image \(image) : même logo")
                                for (id, cadre) in cadres {
                                    let avant = try XCTUnwrap(precedents[id])
                                    XCTAssertEqual(
                                        cadre.minX,
                                        avant.minX,
                                        accuracy: 0.01,
                                        "\(contexte), image \(image)"
                                    )
                                    XCTAssertEqual(
                                        cadre.width,
                                        avant.width,
                                        accuracy: 0.01,
                                        "\(contexte), image \(image)"
                                    )
                                }
                            }
                            precedents = cadres
                            sousPrecedent = sous
                        }
                    }
                }
                mt.sourisAilleurs()
                vue.suivre(point: NSPoint(x: -500, y: 200))
            }
        }
    }
}
