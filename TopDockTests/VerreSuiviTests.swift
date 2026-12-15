import QuartzCore
import XCTest
@testable import TopDock

/// Le verre qui suit la rangée, au-delà du « + » : cibles du geste, fin du survol ; horloges d'images
/// arrêtées quand la barre disparaît pendant un glissement ; activation et bornes de la mesure.
@MainActor
final class VerreSuiviTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let attente: AttenteFactice
    }

    /// Barre A, trois fenêtres sur le bureau 2, création des bureaux disponible.
    private func monterBarre() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(attente: attente, gestionBureaux: gestion)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.index
            .fenetresParBureau = [2: (0 ..< 3).map { Fenetre(id: CGWindowID(200 + $0), pid: 1, bundle: "app\($0)") }]
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, attente: attente)
    }

    /// Images de la barre A pendant 0,45 s, le verre suivi comme par l'horloge d'images (elle ne tourne
    /// pas sur les écrans factices des tests).
    private func relever(_ mt: Montage) async throws -> [MesureApparitionPlus.Image] {
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        var images: [MesureApparitionPlus.Image] = try [XCTUnwrap(mt.barres.imageMesurePlus("A"))]
        for _ in 0 ..< 15 {
            try await Task.sleep(for: .milliseconds(30))
            let maintenant = CACurrentMediaTime()
            vue.fond.suivreImage(maintenant: maintenant, vise: maintenant + 1.0 / 60)
            try images.append(XCTUnwrap(mt.barres.imageMesurePlus("A")))
        }
        return images
    }

    /// Le verre reste sur les deux bords de la rangée affichée, un pixel en dedans (à une image de déplacement
    /// près), sans masque, et finit exactement là.
    private func verifierVerreSurLaRangee(
        _ images: [MesureApparitionPlus.Image],
        fond: FondFlou,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        XCTAssertFalse(images.contains(where: \.cadres.masque), "aucun masque", file: file, line: line)
        for (avant, image) in zip(images, images.dropFirst()) {
            let pas = abs(image.cadres.rangee.minX - avant.cadres.rangee.minX)
            XCTAssertLessThanOrEqual(
                abs(image.cadres.verre.minX - (image.cadres.rangee.minX + image.cadres.retraitVerre)) - pas,
                0.5,
                file: file,
                line: line
            )
        }
        XCTAssertLessThanOrEqual(MesureApparitionPlus.ecartBordDroit(images), 0.5, file: file, line: line)
        let derniere = try XCTUnwrap(images.last)
        let voulu = derniere.cadres.rangee.insetBy(dx: derniere.cadres.retraitVerre, dy: 0)
        XCTAssertEqual(derniere.cadres.verre.minX, voulu.minX, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(derniere.cadres.verre.maxX, voulu.maxX, accuracy: 0.5, file: file, line: line)
        XCTAssertFalse(fond.glissementEnCours, "verre au repos", file: file, line: line)
        XCTAssertNil(fond.lienImages, file: file, line: line)
    }

    // MARK: - Autres glissements

    func testCiblesDuGeste_leVerreSuitLaPastilleElargie() async throws {
        let banc = monterBarre()
        let mt = banc.mt
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let ouverte = try XCTUnwrap(mt.miseEnPage.parametres.ouvrirCibles(
            disposition,
            pastille: 1,
            gauche: 1,
            droite: 2,
            largeurEcran: barre.ecran.cadre.width
        ))
        mt.barres.appliquerExtension(ouverte, identifiant: "A")
        let vue = barre.panel.vue
        XCTAssertTrue(vue.fond.glissementEnCours, "le verre glisse avec la pastille qui ouvre ses cibles")
        XCTAssertNil(vue.fond.layer?.mask)
        try await verifierVerreSurLaRangee(relever(mt), fond: vue.fond)
    }

    func testFinDuSurvol_leVerreSuitLeRetraitDuPlus() async throws {
        let banc = monterBarre()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        await banc.attente.avancer(.milliseconds(300))
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertTrue(vue.boutonAjout.visible)
        _ = try await relever(mt)
        mt.barres.finirGlissement("A")

        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertFalse(vue.boutonAjout.visible, "le « + » s'en va à la fin du survol")
        XCTAssertTrue(vue.fond.glissementEnCours, "le verre se retire avec la rangée")
        try await verifierVerreSurLaRangee(relever(mt), fond: vue.fond)
    }

    // MARK: - Barre qui disparaît pendant un glissement

    /// Le « + » vient d'apparaître : le verre glisse, son horloge tourne.
    private func plusEnCours(_ banc: Banc) async throws -> BarreVue {
        try banc.mt.sourisSurLaBarre("A")
        banc.mt.barres.entrer(identifiant: "A", index: 1)
        banc.mt.barres.finirGlissement("A")
        banc.mt.barres.mesurePlus.active = true
        await banc.attente.avancer(.milliseconds(300))
        let vue = try XCTUnwrap(banc.mt.barres.barres["A"]?.panel.vue)
        XCTAssertNotNil(vue.fond.lienImages)
        XCTAssertNotNil(banc.mt.barres.mesurePlus.releves["A"])
        return vue
    }

    func testBarresMasqueesPendantUnGlissement_horlogesArretees() async throws {
        let banc = monterBarre()
        let vue = try await plusEnCours(banc)
        banc.mt.barres.masquer()
        XCTAssertNil(vue.fond.lienImages, "l'horloge ne retient plus le verre")
        XCTAssertFalse(vue.fond.glissementEnCours)
        XCTAssertEqual(banc.mt.barres.mesurePlus.releves["A"]?.fini, true)
    }

    func testEcranDebranchePendantUnGlissement_horlogesArretees() async throws {
        let banc = monterBarre()
        let vue = try await plusEnCours(banc)
        banc.mt.ecrans.ecrans = [banc.mt.ecranB]
        banc.mt.barres.rafraichir()
        XCTAssertNil(banc.mt.barres.barres["A"])
        XCTAssertNil(vue.fond.lienImages)
        XCTAssertEqual(banc.mt.barres.mesurePlus.releves["A"]?.fini, true, "relevé de l'écran débranché arrêté")
    }

    func testPanneauRemplacePendantUnGlissement_horlogesArretees() async throws {
        let banc = monterBarre()
        let vue = try await plusEnCours(banc)
        banc.mt.barres.remplacerPanneau("A", espaces: banc.mt.espaces.ecrans)
        XCTAssertFalse(banc.mt.barres.barres["A"]?.panel.vue === vue, "nouvelle fenêtre")
        XCTAssertNil(vue.fond.lienImages, "l'ancien verre n'est plus retenu")
        XCTAssertEqual(banc.mt.barres.mesurePlus.releves["A"]?.fini, true)
    }

    func testVerreRetireDeSaFenetre_horlogeArretee() throws {
        guard #available(macOS 26, *) else { throw XCTSkip("Liquid Glass demande macOS 26") }
        let ressorts = Ressorts()
        let fenetre = NSWindow(
            contentRect: NSRect(x: -10000, y: -10000, width: 400, height: 30),
            styleMask: .borderless,
            backing: .buffered,
            defer: true
        )
        fenetre.isReleasedWhenClosed = false
        let fond = FondFlou(
            masque: CALayer(),
            version: OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0),
            arguments: []
        )
        fenetre.contentView?.addSubview(fond)
        let rangee = CALayer.barre(ressorts)
        let depart = CGRect(x: 10, y: 3, width: 200, height: 18)
        changerCalques(anime: false) { rangee.frame = depart }
        fond.calqueSuivi = rangee
        fond.placer(depart, anime: false)
        changerCalques(anime: true) { rangee.frame = depart.insetBy(dx: -20, dy: 0) }
        fond.placer(rangee.frame, anime: true)
        XCTAssertNotNil(fond.lienImages)
        fond.removeFromSuperview()
        XCTAssertNil(fond.lienImages, "retiré de sa fenêtre : horloge arrêtée")
        XCTAssertFalse(fond.glissementEnCours)
        XCTAssertEqual(fond.effet.frame, rangee.frame)
    }

    // MARK: - Activation et bornes de la mesure

    func testActivation_ouiActiveToutLeResteCoupe() {
        XCTAssertTrue(Diagnostic.activeMesurePlus("oui"))
        for objet: Any? in ["non", "Oui", "", nil, 1] {
            XCTAssertFalse(Diagnostic.activeMesurePlus(objet))
        }
        let centre = NotificationCenter()
        let etats = EtatsRecus()
        let observateur = Diagnostic.ecouterMesurePlus(centre) { etats.liste.append($0) }
        defer { observateur.map(centre.removeObserver) }
        for objet in ["oui", "non", "oui", "autre"] {
            centre.post(name: Diagnostic.mesurerPlus, object: objet)
        }
        centre.post(name: Diagnostic.mesurerPlus, object: nil)
        XCTAssertEqual(etats.liste, [true, false, true, false, false])
    }

    func testActivationEtCoupure_videntLesReleves() async throws {
        let banc = monterBarre()
        _ = try await plusEnCours(banc)
        let mesure = banc.mt.barres.mesurePlus
        mesure.active = false
        XCTAssertTrue(mesure.releves.isEmpty, "coupée : plus rien à lire")
        mesure.active = true
        XCTAssertTrue(mesure.releves.isEmpty)
    }

    func testBornes_dureeEtNombreDImages() {
        var lues = 0
        let image = MesureApparitionPlus.Image(fenetre: .zero, cadres: CadresAffiches())
        let mesure = MesureApparitionPlus()
        mesure.active = true
        mesure.commencer(ecran: "A", seul: true, vue: NSView()) {
            lues += 1
            return image
        }
        let debut = CACurrentMediaTime()
        for _ in 0 ..< 200 {
            mesure.relever(maintenant: debut)
        }
        XCTAssertEqual(mesure.releves["A"]?.images.count, MesureApparitionPlus.maxImages)
        XCTAssertEqual(mesure.releves["A"]?.fini, true)
        XCTAssertEqual(lues, MesureApparitionPlus.maxImages, "plus aucune lecture après la borne")

        mesure.commencer(ecran: "A", seul: true, vue: NSView()) { image }
        mesure.relever(maintenant: debut)
        XCTAssertEqual(mesure.releves["A"]?.fini, false)
        mesure.relever(maintenant: CACurrentMediaTime() + MesureApparitionPlus.duree)
        XCTAssertEqual(mesure.releves["A"]?.fini, true, "arrêtée après sa durée")
        XCTAssertEqual(mesure.releves["A"]?.images.count, 3)
    }
}

@MainActor
private final class EtatsRecus {
    var liste: [Bool] = []
}
