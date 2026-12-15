import XCTest
@testable import TopDock

/// Loupe des fenêtres d'un bureau en miniature : la visée grossie à sa place, ses voisines qui lui font de la place,
/// la souris qui passe de l'une à l'autre, la rangée et les icônes posées qui la suivent.
@MainActor
extension LoupeApercusTests {
    func testLoupe_lesAutresFenetresSeResserrentDansLeBureau() throws {
        let mt = try monter { $0.loupeFenetres = true }
        let vue = try vue(mt)
        let visee = try rang(vue, 10)
        let zone = try XCTUnwrap(vue.disposition?.cadreCommun)
        let images = try XCTUnwrap(vue.disposition?.images)
        let point = try XCTUnwrap(pointSur(vue) { $0 == visee }, "la fenêtre 10 sous la souris")
        try mt.sourisSurLePanneau()
        vue.entrer(point: point)
        XCTAssertEqual(Set(vue.visees.cadres.keys), Set(images.indices), "tout le bureau")
        let grossie = try XCTUnwrap(vue.calquesMiniatures[visee].cadreGrossi)
        XCTAssertTrue(zone.contains(grossie), "\(grossie) reste dans le bureau")
        XCTAssertGreaterThan(grossie.width, images[visee].width)
        for rang in images.indices where rang != visee {
            let affiche = try XCTUnwrap(vue.calquesMiniatures[rang].cadreAffiche)
            let frame = vue.calquesMiniatures[rang].cadre.frame
            XCTAssertEqual(frame.minX, affiche.minX, accuracy: 0.001)
            XCTAssertEqual(frame.minY, affiche.minY, accuracy: 0.001)
            XCTAssertEqual(frame.width, affiche.width, accuracy: 0.001)
            XCTAssertTrue(
                images[rang].insetBy(dx: -0.01, dy: -0.01).contains(affiche),
                "jamais plus grande ni ailleurs (\(rang))"
            )
        }
        mt.sourisAilleurs()
        vue.sortir()
        XCTAssertTrue(vue.visees.cadres.isEmpty, "plus rien de grossi")
        for (rang, image) in images.enumerated() {
            XCTAssertEqual(vue.calquesMiniatures[rang].cadre.frame, image, "revenue à sa place (\(rang))")
        }
    }

    /// Aperçu d'un bureau seul, fenêtres écartées, la souris au milieu de la fenêtre 10 (gardée à sa place), grossie,
    /// maintien fini ; rend la vue et le rang de la fenêtre 10.
    private func monterEcarte() throws -> (vue: ApercusVue, visee: Int) {
        let mt = try monter {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.5
            $0.ecarter = true
        }
        let vue = try vue(mt)
        let visee = try rang(vue, 10)
        let image = try XCTUnwrap(vue.disposition?.images[visee])
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: image.midX, y: image.midY))
        vue.relacher()
        XCTAssertNotNil(vue.calquesMiniatures[visee].cadreGrossi, "la fenêtre sous la souris grossit")
        return (vue, visee)
    }

    func testLoupe_sourisQuiBougeSurLaFenetre_rienNeBouge() throws {
        let (vue, visee) = try monterEcarte()
        let cadres = vue.visees.cadres
        let grossie = try XCTUnwrap(vue.calquesMiniatures[visee].cadreGrossi)
        let animations = vue.calquesMiniatures.map { $0.cadre.animationKeys()?.count ?? 0 }
        for point in [NSPoint(x: grossie.minX + 2, y: grossie.midY), NSPoint(
            x: grossie.maxX - 2,
            y: grossie.maxY - 2
        )] {
            vue.suivre(point: point)
            XCTAssertEqual(vue.survolee, visee, "toujours visée")
            XCTAssertEqual(vue.visees.cadres, cadres, "rien ne bouge")
        }
        XCTAssertEqual(vue.calquesMiniatures.map { $0.cadre.animationKeys()?.count ?? 0 }, animations, "rien ne glisse")
    }

    func testLoupe_quitteeVersUneVoisine_elleGrossitSousLaSourisPosee() throws {
        let (vue, visee) = try monterEcarte()
        let grossie = try XCTUnwrap(vue.calquesMiniatures[visee].cadreGrossi)
        let images = try XCTUnwrap(vue.disposition?.images)
        // Un point de la place d'une voisine, hors de la fenêtre grossie, de préférence là où la voisine, rétrécie,
        // n'est plus : quand la fenêtre grossie revient à sa place, c'est la voisine qui est sous la souris.
        struct Candidat {
            var rang: Int
            var point: NSPoint
            var libere: Bool
        }
        var candidats: [Candidat] = []
        for (rang, image) in images.enumerated() where rang != visee {
            let affichee = vue.calquesMiniatures[rang].cadreAffiche ?? image
            for x in stride(from: image.minX + 0.5, to: image.maxX, by: 2) {
                for y in stride(from: image.minY + 0.5, to: image.maxY, by: 2) {
                    let point = NSPoint(x: x, y: y)
                    if !grossie.contains(point), vue.rang(a: point) == rang {
                        candidats.append(Candidat(rang: rang, point: point, libere: !affichee.contains(point)))
                    }
                }
            }
        }
        let candidat = try XCTUnwrap(candidats.first(where: \.libere) ?? candidats.first)
        let (voisine, point) = (candidat.rang, candidat.point)
        vue.suivre(point: point)
        XCTAssertEqual(vue.survolee, voisine, "visée sans attendre un autre mouvement")
        let nouvelle = try XCTUnwrap(vue.calquesMiniatures[voisine].cadreGrossi)
        XCTAssertTrue(nouvelle.contains(point), "elle grossit sous la souris")
        XCTAssertNil(vue.calquesMiniatures[visee].cadreGrossi, "l'autre revient à sa place")
        XCTAssertEqual(vue.rang(a: point), voisine, "et le reste")
        XCTAssertGreaterThan(
            vue.calquesMiniatures[voisine].cadre.zPosition,
            vue.calquesMiniatures[visee].cadre.zPosition,
            "la nouvelle fenêtre grossie passe devant l'ancienne"
        )
    }

    func testLoupe_sourisSurLeFondDuBureau_toutRevientASaTaille() throws {
        let (vue, visee) = try monterEcarte()
        let cadres = vue.visees.cadres
        let zone = try XCTUnwrap(vue.disposition?.cadreCommun)
        let images = try XCTUnwrap(vue.disposition?.images)
        let grossie = try XCTUnwrap(vue.calquesMiniatures[visee].cadreGrossi)
        var fond: NSPoint?
        for x in stride(from: zone.minX + 1, to: zone.maxX, by: 2) where fond == nil {
            for y in stride(from: zone.minY + 1, to: zone.maxY, by: 2) {
                let point = NSPoint(x: x, y: y)
                if !grossie.contains(point), !images.contains(where: { $0.contains(point) }),
                   vue.rang(a: point) == nil
                {
                    fond = point
                    break
                }
            }
        }
        try vue.suivre(point: XCTUnwrap(fond, "un point du fond du bureau"))
        XCTAssertNil(vue.survolee)
        XCTAssertFalse(cadres.isEmpty)
        XCTAssertNil(vue.visees.effets.loupe, "sur aucune fenêtre, plus rien de grossi")
        XCTAssertTrue(vue.visees.cadres.isEmpty)
        for (rang, image) in images.enumerated() {
            XCTAssertEqual(vue.calquesMiniatures[rang].cadre.frame, image, "revenue à sa taille (\(rang))")
        }
    }

    /// La rangée défile sous la souris immobile : la loupe va à ce qui est désormais sous elle, et rien de grossi ne
    /// sort de son bureau (le glissement d'une fenêtre grossie avec son image :
    /// `testLoupe_cadreDeLaLoupe_suitLImageReposee`).
    func testLoupe_rangeeQuiDefile_laLoupeSuitCeQuiEstSousLaSouris() throws {
        let mt = try monter(cases: true, reduites: true) { $0.loupeFenetres = true }
        let vue = try vue(mt)
        let apercus = try XCTUnwrap(mt.apercus)
        let visee = try rang(vue, 10)
        let point = try XCTUnwrap(pointSur(vue) { $0 == visee }, "la fenêtre 10 sous la souris")
        try mt.sourisSurLePanneau()
        vue.entrer(point: point)
        XCTAssertEqual(vue.visees.effets.loupe?.rang, visee)
        let caseDu2 = { vue.disposition?.groupesInclus.first { $0.bureau == 2 }.map { vue.cadreEcran($0.cadre) } }
        let caseAvant = try XCTUnwrap(caseDu2())
        apercus.defiler(-40)
        if caseDu2() == caseAvant {
            apercus.defiler(40)
        }
        XCTAssertNotEqual(caseDu2(), caseAvant, "la rangée a défilé")
        XCTAssertEqual(vue.visees.effets.loupe?.rang, vue.survolee, "la loupe est sur ce qui est sous la souris")
        for groupe in vue.disposition?.groupesInclus ?? [] {
            for rang in groupe.rangs {
                if let grossie = vue.calquesMiniatures[rang].cadreGrossi {
                    XCTAssertTrue(groupe.cadre.contains(grossie), "\(grossie) reste dans son bureau")
                }
            }
        }
    }

    func testLoupe_traverseeVite_chaqueFenetreSousLaSourisGrossitAussitot() throws {
        let mt = try monter {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.5
        }
        let vue = try vue(mt)
        let visee = try rang(vue, 10)
        let cible = try XCTUnwrap(pointSur(vue) { $0 == visee }, "la fenêtre 10 sous la souris")
        let zone = try XCTUnwrap(vue.disposition?.cadreCommun)
        // De la marge du haut du bureau à la fenêtre, puis au-delà jusqu'au bas du bureau, à 1500 points par seconde.
        let haut = vue.isFlipped ? zone.minY + 1 : zone.maxY - 1
        let bas = vue.isFlipped ? zone.maxY - 1 : zone.minY + 1
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: cible.x, y: haut))
        var grossies: Set<Int> = []
        let pas = max(1, Int(abs(bas - haut) / 12))
        for index in 1 ... pas {
            mt.horloge.avancer(0.008)
            let point = NSPoint(x: cible.x, y: haut + (bas - haut) * CGFloat(index) / CGFloat(pas))
            let sousLaSouris = vue.rangIcone?(point, false) ?? vue.rang(a: point)
            vue.suivre(point: point)
            XCTAssertEqual(vue.visees.effets.loupe?.rang, sousLaSouris, "la fenêtre sous la souris, sans attendre")
            if let rang = vue.visees.effets.loupe?.rang {
                grossies.insert(rang)
            }
        }
        XCTAssertTrue(grossies.contains(visee), "traversée vite, elle grossit quand même au passage (\(grossies))")
        // Retour sur la fenêtre : elle grossit aussitôt.
        mt.horloge.avancer(0.008)
        vue.suivre(point: cible)
        XCTAssertEqual(vue.visees.effets.loupe?.rang, visee)
    }

    func testLoupe_cadreDeLaLoupe_suitLImageReposee() {
        let miniature = CalquesMiniature(ressorts: Ressorts(), echelle: 2, sombre: true)
        let image = CGRect(x: 100, y: 50, width: 80, height: 40)
        miniature.placer(cellule: image, image: image, superposee: true)
        let grossie = CGRect(x: 90, y: 45, width: 100, height: 50)
        miniature.deformer(grossie, grossie: true)
        XCTAssertEqual(miniature.cadre.frame, grossie)
        // La bande défile : l'image reposée 30 points plus loin, la fenêtre grossie la suit.
        miniature.poser(cellule: image.offsetBy(dx: 30, dy: 0), image: image.offsetBy(dx: 30, dy: 0), superposee: true)
        XCTAssertEqual(miniature.cadreGrossi, grossie.offsetBy(dx: 30, dy: 0))
        XCTAssertEqual(miniature.cadre.frame, grossie.offsetBy(dx: 30, dy: 0))
        miniature.deformer(nil, grossie: false)
        XCTAssertNil(miniature.cadreGrossi)
        XCTAssertEqual(miniature.cadre.frame, image.offsetBy(dx: 30, dy: 0), "revenue à sa place")
    }

    func testLoupe_lesIconesPoseesSuiventLesFenetres() throws {
        let mt = try monter {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.6
            $0.ecarter = true
        }
        let vue = try vue(mt)
        let apercus = try XCTUnwrap(mt.apercus)
        let visee = try rang(vue, 10)
        // Au milieu de la fenêtre 10, la plus en avant : elle garde sa place quand les autres s'écartent.
        let image = try XCTUnwrap(vue.disposition?.images[visee])
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: image.midX, y: image.midY))
        XCTAssertNotNil(vue.calquesMiniatures[visee].cadreGrossi, "la fenêtre sous la souris grossit")
        let base = try XCTUnwrap(apercus.panneauDeBase)
        for (rang, fenetre) in vue.fenetresMontrees.enumerated() {
            guard let centre = apercus.centresAlignes[fenetre],
                  let affiche = vue.calquesMiniatures[rang].cadreAffiche else { continue }
            XCTAssertEqual(centre.x, (base.minX + affiche.midX).rounded(), accuracy: 1, "icône de \(fenetre)")
            XCTAssertEqual(centre.y, (base.maxY - affiche.minY).rounded(), accuracy: 1, "icône de \(fenetre)")
        }
        XCTAssertNotNil(apercus.centresAlignes[10], "l'icône de la fenêtre grossie est posée")
    }

    func testLoupe_laFenetreSousLaSourisGrossitAussitot() throws {
        let mt = try monter {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.5
        }
        let vue = try vue(mt)
        let visee = try rang(vue, 10)
        let point = try XCTUnwrap(pointSur(vue) { $0 == visee }, "la fenêtre 10 sous la souris")
        try mt.sourisSurLePanneau()
        vue.entrer(point: point)
        XCTAssertEqual(vue.visees.effets.loupe?.rang, visee, "grossie dès que la souris la survole, sans attendre")
        // D'une fenêtre à l'autre, sans attendre non plus.
        let autre = try XCTUnwrap(pointSur(vue) { $0 != visee }, "une autre fenêtre")
        let rangAutre = try XCTUnwrap(vue.rang(a: autre))
        vue.suivre(point: autre)
        XCTAssertEqual(vue.visees.effets.loupe?.rang, rangAutre)
        mt.sourisAilleurs()
        vue.sortir()
        XCTAssertNil(vue.visees.effets.loupe, "plus rien de grossi à la sortie")
    }

    func testLoupeCoupee_sourisSurUneFenetre_rienNeGrossit() throws {
        let mt = try monter { $0.loupeFenetres = false }
        let vue = try vue(mt)
        let point = try XCTUnwrap(pointSur(vue) { _ in true })
        try mt.sourisSurLePanneau()
        vue.entrer(point: point)
        XCTAssertNil(vue.visees.effets.loupe)
        XCTAssertNil(vue.visees.intention.retenue)
    }

    func testLoupe_panneauRefaitSousLaSouris_laFenetreGrossieLeReste() throws {
        let mt = try monter {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.5
        }
        let vue = try vue(mt)
        let point = try XCTUnwrap(pointSur(vue) { $0 == (try? self.rang(vue, 10)) }, "la fenêtre 10 sous la souris")
        try mt.sourisSurLePanneau()
        vue.entrer(point: point)
        XCTAssertEqual(vue.visees.effets.loupe?.rang, try rang(vue, 10))
        mt.ecrans.souris = vue.cadreEcran(CGRect(origin: point, size: .zero)).origin
        let apercus = try XCTUnwrap(mt.apercus)
        try apercus.elargir(XCTUnwrap(apercus.ouverts))
        XCTAssertEqual(vue.visees.effets.loupe?.rang, try rang(vue, 10), "grossie sans nouvel arrêt")
        XCTAssertNotNil(try vue.calquesMiniatures[rang(vue, 10)].cadreGrossi)
    }

    func testLoupe_iconeEnRouteSousLaSouris_saFenetreNeGrossitQuUneFoisPosee() throws {
        // Fenêtres écartées : leurs icônes se posent dessus.
        let mt = try monter {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.5
            $0.ecarter = true
        }
        let vue = try vue(mt)
        let apercus = try XCTUnwrap(mt.apercus)
        let visee = try rang(vue, 10)
        // Arrivée par la marge du haut du bureau, sur aucune fenêtre : les copies sortent de leurs logos.
        let zone = try XCTUnwrap(vue.disposition?.cadreCommun)
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: zone.midX, y: vue.isFlipped ? zone.minY + 1 : zone.maxY - 1))
        XCTAssertNil(vue.visees.effets.loupe)
        // Le haut de la copie de la fenêtre 10, à sa place d'arrivée, au-dessus de sa fenêtre.
        let cadre = try XCTUnwrap(apercus.iconesAlignees.cadreModele(10))
        let fenetre = try XCTUnwrap(vue.window)
        let point = vue.convert(fenetre.convertPoint(fromScreen: CGPoint(x: cadre.midX, y: cadre.maxY - 1)), from: nil)
        XCTAssertNotEqual(vue.rang(a: point), visee, "hors de la fenêtre 10")
        mt.horloge.avancer(0.05)
        vue.suivre(point: point)
        XCTAssertNotEqual(vue.visees.effets.loupe?.rang, visee, "copie en route : sa fenêtre ne grossit pas")
        mt.horloge.avancer(TrajetIcone.duree + 0.01)
        vue.suivre(point: point)
        XCTAssertEqual(vue.visees.effets.loupe?.rang, visee, "copie posée : son survol vaut celui de sa fenêtre")
    }

    func testLoupe_aLArriveeDesIcones_laSourisEstRelue() async throws {
        let attente = AttenteFactice()
        let mt = try monter(attente: attente) {
            $0.loupeFenetres = true
            $0.grossissementFenetres = 1.5
            $0.ecarter = true
        }
        let vue = try vue(mt)
        let visee = try rang(vue, 10)
        let zone = try XCTUnwrap(vue.disposition?.cadreCommun)
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: zone.midX, y: vue.isFlipped ? zone.minY + 1 : zone.maxY - 1))
        // Le maintien de la fenêtre du logo passe ; les copies, à l'horloge des aperçus, restent en route.
        await attente.avancer(.milliseconds(300))
        XCTAssertNil(vue.visees.effets.loupe)
        // La souris est sur la fenêtre 10 sans que la vue l'ait vue bouger (une copie qui s'y pose, en vrai).
        let image = try XCTUnwrap(vue.disposition?.images[visee])
        mt.ecrans.souris = vue.cadreEcran(CGRect(origin: NSPoint(x: image.midX, y: image.midY), size: .zero)).origin
        await attente.avancer(.milliseconds(50))
        XCTAssertNil(vue.visees.effets.loupe, "rien de relu avant l'arrivée des copies")
        // Les copies arrivent : la souris est relue, et la fenêtre sous elle grossit sans attendre de mouvement. Leurs
        // trajets retirés : la boucle a tourné, et leur place affichée suivrait le temps réel, pas celui du test.
        mt.horloge.avancer(TrajetIcone.duree)
        for fenetre in vue.fenetresMontrees {
            mt.apercus?.iconesAlignees.calqueIcone(fenetre)?.removeAllAnimations()
        }
        await attente.avancer(.milliseconds(100))
        XCTAssertEqual(vue.visees.effets.loupe?.rang, visee)
    }
}
