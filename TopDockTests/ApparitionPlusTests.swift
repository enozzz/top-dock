import QuartzCore
import XCTest
@testable import TopDock

/// « + » sans spasme : quand il apparaît au survol, la fin de la barre s'étend vers la droite et rien de
/// ce qui était déjà affiché ne bouge (fenêtre, pastilles, logos, en coordonnées de l'écran, lus sur les
/// couches de présentation à mi-animation) ; le verre suit la rangée sans masque.
@MainActor
final class ApparitionPlusTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let attente: AttenteFactice
    }

    /// Barre A, `logos` fenêtres sur chaque bureau donné, création des bureaux disponible.
    private func monterBarre(_ logos: [UInt64: Int] = [2: 3]) -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(attente: attente, gestionBureaux: gestion)
        gestion.espaces = mt.espaces
        // La loupe s'ouvre sur la pastille du bureau visité (bureau 2) : ses logos doivent être actifs.
        mt.barres.reglages.logosAutresBureauxActifs = true
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.index.fenetresParBureau = [:]
        for (bureau, nombre) in logos {
            mt.index.fenetresParBureau[bureau] = (0 ..< nombre).map {
                Fenetre(id: CGWindowID(Int(bureau) * 100 + $0), pid: 1, bundle: "app\($0)")
            }
        }
        // Les pastilles prennent leur largeur sans animation : seule l'apparition du « + » reste à lire.
        mt.apparence.animationsReduites = true
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        mt.apparence.animationsReduites = false
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, attente: attente)
    }

    /// Temps des calques de la rangée de A suspendu à son instant actuel (`speed` 0 sur la couche de
    /// `contenu`, dans la fenêtre de la barre : ses animations y restent) : ce qui est en cours s'arrête où
    /// il en est, ce qui est ajouté ensuite (l'apparition) commence là, quel que soit le moment de sa
    /// validation ; le temps n'avance que par `avancer`. Sous la charge, 30 ms de `Task.sleep` duraient
    /// parfois plus que les glissements : aucune image lue en route (« présentation lue pendant le
    /// glissement du « + » », 7 passes sur 20).
    @MainActor
    private final class TempsSuspendu {
        let couche: CALayer
        private let debut: CFTimeInterval
        private(set) var ecoule: CFTimeInterval = 0

        init(_ vue: BarreVue) throws {
            couche = try XCTUnwrap(vue.contenu.layer)
            CATransaction.flush()
            debut = couche.convertTime(CACurrentMediaTime(), from: nil)
            changerCalques(anime: false) {
                couche.speed = 0
                couche.timeOffset = debut
            }
            CATransaction.flush()
        }

        /// `duree` de plus pour les calques (les changements en attente validés avant : une animation encore
        /// non validée prendrait le nouvel instant pour début).
        func avancer(_ duree: CFTimeInterval) {
            CATransaction.flush()
            ecoule += duree
            changerCalques(anime: false) { couche.timeOffset = debut + ecoule }
            CATransaction.flush()
        }

        /// Temps rendu au temps réel, là où il en est : les animations finies sont retirées.
        func reprendre() {
            CATransaction.flush()
            let parent = couche.superlayer?.convertTime(CACurrentMediaTime(), from: nil) ?? CACurrentMediaTime()
            changerCalques(anime: false) {
                couche.speed = 1
                couche.beginTime = parent
                couche.timeOffset = debut + ecoule
            }
            CATransaction.flush()
        }
    }

    /// Images de la barre A pendant l'apparition, toutes les 30 ms pendant 0,45 s du temps suspendu
    /// (posées, pas attendues), le verre suivi comme par l'horloge d'images de la barre (elle ne tourne pas
    /// sur les écrans factices des tests), à des instants de la même horloge ; puis une dernière image, le
    /// temps repris et les glissements finis retirés.
    private func relever(_ mt: Montage, _ temps: TempsSuspendu) throws -> [MesureApparitionPlus.Image] {
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        var images: [MesureApparitionPlus.Image] = try [XCTUnwrap(mt.barres.imageMesurePlus("A"))]
        let depart = CACurrentMediaTime()
        for _ in 0 ..< 15 {
            temps.avancer(0.03)
            let maintenant = depart + temps.ecoule
            vue.fond.suivreImage(maintenant: maintenant, vise: maintenant + 1.0 / 60)
            try images.append(XCTUnwrap(mt.barres.imageMesurePlus("A")))
        }
        temps.reprendre()
        laisserRetirerGlissements(vue.rangee)
        let maintenant = max(CACurrentMediaTime(), depart + temps.ecoule + 0.03)
        vue.fond.suivreImage(maintenant: maintenant, vise: maintenant + 1.0 / 60)
        try images.append(XCTUnwrap(mt.barres.imageMesurePlus("A")))
        return images
    }

    /// Core Animation retire une animation finie à son propre rythme, pas à la validation qui la rend finie :
    /// selon l'ordre des tests, elle était encore là à la dernière image. La boucle tourne le temps qu'il faut.
    private func laisserRetirerGlissements(_ calque: CALayer) {
        let limite = Date(timeIntervalSinceNow: 1)
        while calque.animationKeys()?.contains(where: { $0.hasPrefix("glissement.") }) == true, Date() < limite {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
    }

    // MARK: - Rien ne bouge

    func testApparitionDuPlus_rienDeCeQuiEstAfficheNeBouge() async throws {
        let banc = monterBarre()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let temps = try TempsSuspendu(vue)
        let avant = try XCTUnwrap(mt.barres.imageMesurePlus("A"))
        XCTAssertNil(avant.cadres.plus)

        await banc.attente.avancer(.milliseconds(300))
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » est apparu")
        let images = try [avant] + relever(mt, temps)

        let ecarts = MesureApparitionPlus.ecartsMax(images)
        print(
            "Apparition + : cadres existants \(ecarts.existants) pt, bord gauche du verre \(ecarts.bordGaucheVerre) pt"
        )
        XCTAssertLessThanOrEqual(ecarts.existants, 0.01, "fenêtre, pastilles et logos restent en place à l'écran")
        XCTAssertLessThanOrEqual(ecarts.bordGaucheVerre, 0.01, "le verre ne s'étend que vers la droite")
        XCTAssertFalse(images.contains(where: \.cadres.masque), "aucun masque sur l'ancêtre du verre")
        XCTAssertLessThanOrEqual(MesureApparitionPlus.ecartBordDroit(images), 0.5, "bord droit du verre sur la rangée")
        for (precedente, image) in zip(images, images.dropFirst()) {
            XCTAssertGreaterThanOrEqual(
                image.fenetre.width,
                precedente.fenetre.width,
                "fenêtre élargie à droite seulement"
            )
            XCTAssertGreaterThanOrEqual(
                image.cadres.verre.maxX,
                precedente.cadres.verre.maxX - 0.01,
                "verre qui s'étend"
            )
        }

        // Lu à mi-animation : le « + » affiché est passé par d'autres places que la sienne.
        let plusFinal = try XCTUnwrap(images.last?.cadres.plus)
        let enRoute = images.compactMap(\.cadres.plus).filter { abs($0.minX - plusFinal.minX) > 0.5 }
        XCTAssertFalse(enRoute.isEmpty, "présentation lue pendant le glissement du « + »")

        // À la fin, le verre a la place de la rangée, « + » compris, un pixel en dedans.
        let derniere = try XCTUnwrap(images.last)
        let origine = derniere.fenetre.origin
        let retrait = derniere.cadres.retraitVerre
        XCTAssertEqual(derniere.cadres.verre.minX, origine.x + vue.cadreRangee.minX + retrait, accuracy: 0.5)
        XCTAssertEqual(derniere.cadres.verre.maxX, origine.x + vue.cadreRangee.maxX - retrait, accuracy: 0.5)
        XCTAssertGreaterThan(plusFinal.minX, try XCTUnwrap(avant.cadres.pastilles.last?.cadre.maxX))
        XCTAssertLessThanOrEqual(plusFinal.maxX, derniere.cadres.verre.maxX + 0.01, "le « + » est sur le verre")
        XCTAssertFalse(vue.fond.glissementEnCours, "verre au repos, horloge d'images arrêtée")
        XCTAssertNil(vue.fond.lienImages)
    }

    /// Ce que Core Animation dessine vraiment, sur tout le chemin de l'apparition (survol, pause, disposition
    /// étendue, fenêtre élargie, glissements de la barre) : la rangée rendue hors écran (`CARenderer`) à la
    /// première image du « + » est superposable à celle d'avant (corrélation des colonnes). La mesure par
    /// la présentation ne le voyait pas : sur une vidéo réelle, tout le contenu à +21 pt puis revenu.
    func testApparitionDuPlus_renduReel_rienNeSaute() async throws {
        let banc = monterBarre([1: 2, 2: 3])
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.finirGlissement("A")
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let vue = panel.vue
        // `CARenderer` ne dessine rien d'un calque déjà confié à la fenêtre : la rangée (pastilles, numéros,
        // logos, « + ») passe sous une racine hors écran de même cadre et même sens que `contenu`. Le
        // contrôleur, la fenêtre et la vue font le même chemin ; la vue garde sa rangée (`vue.rangee`).
        // Seul le verre (vue sœur) n'est pas rendu : il suit la présentation de la rangée.
        // Racine confiée au rendu, temps figé avant l'apparition : ses animations commencent à l'instant
        // figé, quel que soit le moment de leur validation, et l'image rendue est leur première image, pas
        // celle du temps réel écoulé (sous la charge, plus loin, voire finies et retirées).
        let contenu = try XCTUnwrap(vue.contenu.layer)
        let racine = CALayer()
        changerCalques(anime: false) {
            racine.frame = contenu.bounds
            racine.isGeometryFlipped = contenu.isGeometryFlipped
        }
        let rendu = try RenduHorsEcran(racine)
        changerCalques(anime: false) { racine.addSublayer(vue.rangee) }
        // Couleurs du survol posées (leurs ressorts finis) : seule l'apparition peut changer l'image.
        RenduHorsEcran.retirerAnimations(vue.rangee)
        let rangee = vue.cadreRangee
        let colonnes = Int(rangee.minX.rounded(.up)) ..< Int(rangee.maxX.rounded(.down))
        let avant = try rendu.rendre()
        XCTAssertGreaterThan(
            Set(avant.profil(colonnes: colonnes)).count,
            3,
            "pastilles et numéros dessinés (repère utilisable)"
        )

        await banc.attente.avancer(.milliseconds(300))
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » est apparu")
        XCTAssertEqual(vue.cadreRangee.minX, rangee.minX, "la rangée garde son bord gauche")
        CATransaction.flush()
        let glissements = RenduHorsEcran.animations(vue.rangee).filter { $0.cle.hasPrefix("glissement.") }
        XCTAssertFalse(glissements.isEmpty, "glissements de l'apparition gardés jusqu'au rendu")
        XCTAssertEqual(Set(glissements.map(\.debut)), [RenduHorsEcran.tempsFige], "début au temps figé")
        let premiere = try rendu.rendre()
        let decalage = premiere.decalage(depuis: avant, colonnes: colonnes)
        XCTAssertEqual(decalage, 0, "rangée dessinée à \(decalage) pt de sa place à la première image du « + »")
    }

    func testApparitionSousLaLoupeAuBordDroit_lesLogosAgrandisNeSautentPas() async throws {
        // Logos coupés sans « Étendre au survol » : ils vont jusqu'au bout de la dernière pastille, et le
        // « + » vient seul, après la pause du survol.
        let banc = monterBarre([3: 14])
        let mt = banc.mt
        mt.barres.reglages.extensionAuSurvol = false
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertFalse(vue.boutonAjout.visible, "pas encore de « + »")
        let calques = try XCTUnwrap(vue.calques(du: 3))
        // Souris sur le dernier logo, au bord droit de la barre : la fenêtre s'élargit à l'ouverture de la loupe,
        // la souris s'y décale avec la rangée.
        let dernier = try XCTUnwrap(calques.montrees.last?.cadre)
        let couche = try XCTUnwrap(vue.contenu.layer)
        let point = couche.convert(CGPoint(x: dernier.maxX - 1, y: dernier.midY), from: calques.fond)
        vue.suivre(point: point)
        vue.suivre(depuisLaBarre: point.x + 0.5, y: point.y)
        XCTAssertTrue(vue.loupeActive)
        calques.logos.values.forEach { $0.removeAllAnimations() }
        let temps = try TempsSuspendu(vue)
        let avant = try XCTUnwrap(mt.barres.imageMesurePlus("A"))
        let fenetre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        let agrandis = try XCTUnwrap(avant.cadres.logos.last?.cadre)
        let forme = couche.convert(calques.cadreForme, from: calques.fond)
        XCTAssertLessThanOrEqual(
            forme.maxX + VerreVague.marge,
            vue.bounds.maxX + 0.5,
            "pastille étendue dans la fenêtre élargie, son verre compris"
        )
        let id = try XCTUnwrap(calques.montrees.last?.fenetre.id)
        let pointe = try XCTUnwrap(vue.cadreLogo(id, bureau: 3))
        let souris = vue.pointDepuisLaBarre(point.x + 0.5, y: 0).x
        XCTAssertTrue(pointe.minX ... pointe.maxX ~= souris, "la souris reste sur le dernier logo, agrandi")
        XCTAssertLessThan(agrandis.maxX, fenetre.maxX - VerreVague.marge, "le logo agrandi reste dans sa pastille")

        await banc.attente.avancer(.milliseconds(300))
        XCTAssertTrue(vue.boutonAjout.visible)
        let images = try [avant] + relever(mt, temps)
        let ecarts = MesureApparitionPlus.ecartsMax(images)
        XCTAssertLessThanOrEqual(ecarts.existants, 0.01, "logos agrandis immobiles quand la fenêtre s'élargit")
        XCTAssertTrue(vue.loupeActive)
    }

    func testReduireLesAnimations_verrePoseAussitotSansMasque() async throws {
        let banc = monterBarre()
        let mt = banc.mt
        mt.barres.ressorts.animationsReduites = true
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let avant = try XCTUnwrap(mt.barres.imageMesurePlus("A"))
        await banc.attente.avancer(.milliseconds(300))
        let apres = try XCTUnwrap(mt.barres.imageMesurePlus("A"))
        XCTAssertFalse(vue.fond.glissementEnCours, "aucun glissement du verre")
        XCTAssertFalse(apres.cadres.masque)
        XCTAssertEqual(
            apres.cadres.verre.maxX,
            apres.fenetre.minX + vue.cadreRangee.maxX - apres.cadres.retraitVerre,
            accuracy: 0.5
        )
        XCTAssertLessThanOrEqual(MesureApparitionPlus.ecartsMax([avant, apres]).existants, 0.01)
    }

    // MARK: - Mesure du diagnostic

    func testMesureCoupee_rienNEstReleve() async throws {
        let banc = monterBarre()
        try banc.mt.sourisSurLaBarre("A")
        banc.mt.barres.entrer(identifiant: "A", index: 1)
        await banc.attente.avancer(.milliseconds(300))
        XCTAssertTrue(banc.mt.barres.mesurePlus.releves.isEmpty)
        XCTAssertEqual(banc.mt.barres.mesurePlus.lignes(), ["Apparition + : mesure inactive"])
    }

    func testMesureActive_lignesDuDiagnostic() async throws {
        let banc = monterBarre()
        let mt = banc.mt
        mt.barres.mesurePlus.active = true
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.finirGlissement("A")
        await banc.attente.avancer(.milliseconds(300))
        // L'horloge d'images ne tourne pas sur les écrans factices : images relevées à la main.
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        for _ in 0 ..< 5 {
            try await Task.sleep(for: .milliseconds(30))
            let maintenant = CACurrentMediaTime()
            vue.fond.suivreImage(maintenant: maintenant, vise: maintenant + 1.0 / 60)
            mt.barres.mesurePlus.relever(maintenant: maintenant)
        }
        mt.barres.mesurePlus.arreter()
        let releve = try XCTUnwrap(mt.barres.mesurePlus.releves["A"])
        XCTAssertTrue(releve.seul)
        XCTAssertTrue(releve.fini)
        XCTAssertEqual(releve.images.count, 6)

        let lignes = mt.barres.lignesDiagnostic().filter { $0.hasPrefix("Apparition +") }
        XCTAssertEqual(lignes.first, "Apparition + : mesure active")
        let image0 = try XCTUnwrap(lignes.first { $0.hasPrefix("Apparition + A image 0 : ") })
        XCTAssertTrue(image0.contains(" : fenêtre x "), image0)
        XCTAssertTrue(image0.contains(" ; pastille 1 x "), image0)
        XCTAssertTrue(image0.contains(" ; logo 200 x "), image0)
        XCTAssertTrue(image0.hasSuffix(" masque non"), image0)
        XCTAssertFalse(image0.contains(" ; plus x "), "pas encore de « + » à l'image 0")
        XCTAssertTrue(lignes.contains { $0.hasPrefix("Apparition + A image 5 : ") && $0.contains(" ; plus x ") })
        let synthese = try XCTUnwrap(lignes.last)
        XCTAssertTrue(
            synthese.hasPrefix("Apparition + A : décalage max des cadres existants 0.0 pt (6 images, + seul ; "),
            synthese
        )
        XCTAssertTrue(
            synthese.hasSuffix(" ; verre : bord gauche 0.0 pt, bord droit à 0.0 pt de la rangée, masque sur 0 images)"),
            synthese
        )

        mt.barres.mesurePlus.active = false
        XCTAssertEqual(mt.barres.mesurePlus.lignes().first, "Apparition + : mesure inactive")
    }

    func testEcartsMax_comptentLesCadresExistantsPasLaLargeurDeLaFenetre() {
        var cadres = CadresAffiches()
        cadres.pastilles = [(0, CGRect(x: 10, y: 2, width: 40, height: 20))]
        cadres.logos = [(7, CGRect(x: 20, y: 4, width: 16, height: 16))]
        cadres.verre = CGRect(x: 8, y: 0, width: 60, height: 24)
        let avant = MesureApparitionPlus.Image(fenetre: CGRect(x: 100, y: 0, width: 70, height: 24), cadres: cadres)
        var elargie = avant
        elargie.fenetre.size.width += 30
        elargie.cadres.verre.size.width += 30
        XCTAssertEqual(MesureApparitionPlus.ecartsMax([avant, elargie]).existants, 0)
        XCTAssertEqual(MesureApparitionPlus.ecartsMax([avant, elargie]).bordGaucheVerre, 0)
        var bougee = elargie
        bougee.cadres.logos[0].cadre.origin.x += 1.5
        bougee.cadres.verre.origin.x -= 2
        XCTAssertEqual(MesureApparitionPlus.ecartsMax([avant, elargie, bougee]).existants, 1.5)
        XCTAssertEqual(MesureApparitionPlus.ecartsMax([avant, elargie, bougee]).bordGaucheVerre, 2)
        var deplacee = elargie
        deplacee.fenetre.origin.x -= 4
        XCTAssertEqual(MesureApparitionPlus.ecartsMax([avant, deplacee]).existants, 4, "origine de la fenêtre")
    }
}
