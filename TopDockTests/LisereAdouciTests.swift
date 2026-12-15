import AppKit
import XCTest
@testable import TopDock

/// Liseré du verre de la barre adouci : un masque sur le conteneur de verre, plein sur le verre (barre et bosses),
/// à moitié autour, plein dans les plis où une bosse se fond dans la barre ; aucun masque en repli ni en mode
/// performance. Posé une fois pour toutes : ni retiré ni remplacé pendant la loupe ou quand le fond flou se cache.
@MainActor
final class LisereAdouciTests: XCTestCase {
    private let barre = CGRect(x: 100, y: 0, width: 300, height: 29.5)
    private let fusion = VerreVague.fusion
    private let aimant = VerreVague.aimantBout
    private let rayon: CGFloat = 8

    private func plis(_ bosse: CGRect) -> [CGRect] {
        LisereAdouci.plis(barre: barre, bosse: bosse, rayon: rayon, fusion: fusion, aimant: aimant)
    }

    // MARK: - Plis

    /// Bosse au milieu : un pli de chaque côté, du bas de la barre (un point dedans) à la distance de fusion dessous,
    /// de 7 pt avant son côté à la distance de fusion dedans.
    func testPlis_bosseAuMilieu_unDeChaqueCote() {
        let bosse = CGRect(x: 200, y: 23.5, width: 60, height: 23)
        XCTAssertEqual(plis(bosse), [
            CGRect(x: 193, y: 28.5, width: 17, height: 11),
            CGRect(x: 250, y: 28.5, width: 17, height: 11),
        ])
    }

    /// Bosse collée au bout gauche (même bord, haut de la barre) : un seul pli, du côté de la barre ; de même à droite.
    func testPlis_bosseAuBout_seulementCoteBarre() {
        let gauche = CGRect(x: barre.minX, y: barre.minY, width: 60, height: 46)
        XCTAssertEqual(plis(gauche).map(\.minX), [gauche.maxX - fusion])
        let droite = CGRect(x: barre.maxX - 60, y: barre.minY, width: 60, height: 46)
        XCTAssertEqual(plis(droite).map(\.maxX), [droite.minX + fusion])
    }

    /// Bosse aimantée au bout mais écartée de son bord de quelques points (pendant un glissement) : le coin du bas de
    /// la barre, entre son côté et celui de la bosse, que la fusion remplit, reste plein.
    func testPlis_bosseAuBoutEcartee_coinDeLaBarrePlein() {
        let gauche = CGRect(x: barre.minX + 3, y: barre.minY, width: 60, height: 46)
        let coteGauche = plis(gauche)
        XCTAssertEqual(coteGauche.count, 2)
        XCTAssertEqual(coteGauche.first, CGRect(
            x: barre.minX,
            y: barre.maxY - rayon,
            width: 3 + fusion,
            height: rayon + fusion
        ))
        let droite = CGRect(x: barre.maxX - 64, y: barre.minY, width: 60, height: 46)
        let coteDroit = plis(droite)
        XCTAssertEqual(coteDroit.count, 2)
        XCTAssertEqual(coteDroit.last, CGRect(
            x: droite.maxX - fusion,
            y: barre.maxY - rayon,
            width: 4 + fusion,
            height: rayon + fusion
        ))
    }

    /// Une bosse qui ne sort pas du bas de la barre (ou vide) n'a pas de pli.
    func testPlis_bosseDansLaBarre_aucun() {
        let dedans = CGRect(x: 200, y: 10, width: 60, height: 19.5)
        XCTAssertTrue(plis(dedans).isEmpty)
        XCTAssertTrue(plis(.zero).isEmpty)
    }

    /// Fondu d'un pli : opaque au centre, transparent aux bords, à l'échelle de l'écran.
    func testFondu_opaqueAuCentre_transparentAuxBords() throws {
        let image = try XCTUnwrap(LisereAdouci.fondu(flou: 4, echelle: 2))
        XCTAssertEqual(image.width, 17)
        XCTAssertEqual(image.height, 17)
        let octets = try XCTUnwrap(image.dataProvider?.data as Data?)
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            octets[y * image.bytesPerRow + x * 2 + 1]
        }
        XCTAssertEqual(alpha(8, 8), 255)
        XCTAssertEqual(alpha(0, 8), 0)
        XCTAssertEqual(alpha(16, 8), 0)
        XCTAssertEqual(alpha(8, 0), 0)
        XCTAssertGreaterThan(alpha(4, 8), alpha(2, 8), "de plus en plus opaque vers le centre")
        XCTAssertEqual(LisereAdouci.fondu(flou: 4, echelle: 1)?.width, 9, "un écran ×1 : moitié moins de pixels")
    }

    /// Masque posé seul (sans barre) : rien de réécrit pour les mêmes entrées, et le fondu des plis suit l'échelle.
    func testPoser_echelleSuivie_aucuneAnimation() throws {
        let lisere = LisereAdouci()
        let pli = CGRect(x: 50, y: 28, width: 17, height: 11)
        let verres = [LisereAdouci.Forme(cadre: barre, rayon: rayon)]
        changerCalques(anime: true) {
            lisere.poser(
                taille: CGSize(width: 500, height: 60),
                verres: verres,
                plis: [pli],
                retourne: true,
                echelle: 1
            )
        }
        let halo = try XCTUnwrap(lisere.halos.first)
        XCTAssertNotNil(halo.contents)
        XCTAssertEqual(halo.contentsScale, 1)
        // Seul le pixel central s'étire : un neuvième de l'image à ×1 (fondu de 4 px de chaque côté).
        XCTAssertEqual(halo.contentsCenter.width, 1.0 / 9, accuracy: 1e-9)
        for calque in [lisere.masque] + lisere.formes + lisere.halos {
            XCTAssertNil(calque.animationKeys(), "aucune animation implicite")
        }
        lisere.poser(taille: CGSize(width: 500, height: 60), verres: verres, plis: [pli], retourne: true, echelle: 2)
        XCTAssertEqual(halo.contentsScale, 2)
        XCTAssertEqual(halo.contentsCenter.width, 1.0 / 17, accuracy: 1e-9)
    }

    // MARK: - Barre

    /// Trois bureaux de deux fenêtres, icônes de 26 pt, barre de menus de 30 pt, sans glissement.
    private func monter() -> Montage {
        let cadre = CGRect(x: 50000, y: 0, width: 2560, height: 1440)
        let mt = Montage(
            autresEcrans: [Ecran(identifiant: "E0", cadre: cadre, cadreHaut: cadre, hauteurBarreMenus: 30)],
            bureaux: [Fabrique.bureaux("E0", [1, 2, 3], actif: 1)]
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var reglages = Reglages()
        reglages.tailleLogo = 26
        mt.miseEnPage.parametres = reglages.parametres
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 600, debutIcones: 600)
        mt.barres.reglages.extensionAuSurvol = false
        mt.apparence.animationsReduites = true
        for bureau in [1, 2, 3] as [UInt64] {
            mt.index.fenetresParBureau[bureau] = (0 ..< 2).map {
                Fenetre(id: CGWindowID(Int(bureau) * 100 + $0), pid: pid_t(40 + $0), bundle: "app\($0)")
            }
        }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("E0")
        return mt
    }

    /// Verre de la barre à l'arrivée, et le masque posé sur le conteneur de verre.
    private func verreEtMasque(_ vue: BarreVue) throws -> (verre: CGRect, masque: CALayer) {
        vue.fond.arreterGlissement()
        vue.verre.actualiser()
        let verre = vue.fond.effet.frame.offsetBy(dx: vue.fond.frame.minX, dy: vue.fond.frame.minY)
        let masque = try XCTUnwrap(vue.verre.vue.layer?.mask, "masque posé sur le conteneur")
        return (verre, masque)
    }

    /// Formes et plis visibles du masque.
    private func visibles(_ lisere: LisereAdouci) -> (formes: [CALayer], halos: [CALayer]) {
        (lisere.formes.filter { !$0.isHidden }, lisere.halos.filter { !$0.isHidden })
    }

    private func verreLiquide(_ vue: BarreVue) throws {
        guard #available(macOS 26, *), vue.verre.vue !== vue.fond.superview,
              vue.fond.variante == .verreLiquide
        else { throw XCTSkip("Liquid Glass demande macOS 26") }
    }

    /// Au repos : le masque couvre le conteneur, à moitié opaque (le liseré) ; seule forme pleine, le verre de la
    /// barre, à son cadre et à son rayon ; aucun pli. Ses calques sont dans le repère du contenu (retourné).
    func testRepos_verreDeLaBarrePlein_lisereAMoitie() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        try verreLiquide(vue)
        let (verre, masque) = try verreEtMasque(vue)
        let lisere = vue.verre.lisere
        XCTAssertTrue(masque === lisere.masque)
        XCTAssertEqual(masque.frame, vue.verre.vue.bounds)
        XCTAssertEqual(masque.backgroundColor?.alpha ?? 0, LisereAdouci.opacite, accuracy: 0.001)
        XCTAssertEqual(masque.isGeometryFlipped, !vue.verre.vue.isFlipped)
        let (formes, halos) = visibles(lisere)
        XCTAssertEqual(formes.map(\.frame), [verre])
        XCTAssertEqual(formes.first?.cornerRadius, vue.fond.rayonCoins)
        XCTAssertEqual(formes.first?.backgroundColor?.alpha, 1)
        XCTAssertTrue(halos.isEmpty)
    }

    /// Loupe sur la pastille du milieu : sa bosse est pleine à son cadre et à son rayon, et les deux plis où elle se
    /// fond dans la barre aussi (fondus) ; refermée, la bosse et ses plis quittent le masque.
    func testLoupe_bosseEtPlisPleins_puisRetires() async throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        try verreLiquide(vue)
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("E0")
        let logo = try XCTUnwrap(calques.montrees.first?.cadre)
        vue.suivre(point: couche.convert(CGPoint(x: logo.midX, y: 12), from: calques.fond))
        XCTAssertTrue(vue.loupeActive)
        mt.barres.finirGlissement("E0")
        try await Task.sleep(for: .milliseconds(450))

        let (verre, _) = try verreEtMasque(vue)
        let bosseVue = try XCTUnwrap(vue.verre.bosses[2])
        let bosse = bosseVue.effet.frame.offsetBy(dx: bosseVue.frame.minX, dy: bosseVue.frame.minY)
        let (formes, halos) = visibles(vue.verre.lisere)
        XCTAssertEqual(formes.map(\.frame), [verre, bosse])
        XCTAssertEqual(formes.last?.cornerRadius, VerreVague.rayon)
        let masque = vue.verre.vue.layer?.mask
        let plis = LisereAdouci.plis(
            barre: verre,
            bosse: bosse,
            rayon: vue.fond.rayonCoins,
            fusion: fusion,
            aimant: aimant
        )
        XCTAssertEqual(plis.count, 2, "la pastille du milieu a un pli de chaque côté")
        XCTAssertEqual(halos.map(\.frame), plis.map { $0.insetBy(dx: -LisereAdouci.flou, dy: -LisereAdouci.flou) })
        XCTAssertTrue(halos
            .allSatisfy { $0.contents != nil && $0.contentsScale == (vue.window?.backingScaleFactor ?? 2) })

        vue.fermerLoupe()
        mt.barres.finirGlissement("E0")
        try await Task.sleep(for: .milliseconds(450))
        let (repos, _) = try verreEtMasque(vue)
        let apres = visibles(vue.verre.lisere)
        XCTAssertEqual(apres.formes.map(\.frame), [repos])
        XCTAssertTrue(apres.halos.isEmpty)
        XCTAssertTrue(vue.verre.vue.layer?.mask === masque, "le même masque du début à la fin")
    }

    /// Le verre glisse avec la rangée (décalage de la fenêtre) : sa forme dans le masque le suit.
    func testDecalage_formeSuitLeVerre() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        try verreLiquide(vue)
        let (avant, _) = try verreEtMasque(vue)
        vue.decaler(12)
        let forme = try XCTUnwrap(visibles(vue.verre.lisere).formes.first)
        XCTAssertEqual(forme.frame, avant.offsetBy(dx: 12, dy: 0))
        XCTAssertEqual(forme.frame, vue.fond.effet.frame.offsetBy(dx: vue.fond.frame.minX, dy: vue.fond.frame.minY))
    }

    /// Fond flou caché (fond « au chevauchement », qui va et vient pendant un déplacement de la barre) : le masque
    /// reste, le même ; en repli (transparence réduite : pas de liseré) ou en mode performance (rendu hors écran
    /// évité), aucun masque ; il revient avec le verre.
    func testFondCache_masqueGarde_repliEtPerformance_aucun() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        try verreLiquide(vue)
        let masque = try XCTUnwrap(vue.verre.vue.layer?.mask)
        vue.fondVisible = false
        XCTAssertTrue(vue.verre.vue.layer?.mask === masque, "fond caché : le masque reste")
        vue.fondVisible = true
        XCTAssertTrue(vue.verre.vue.layer?.mask === masque)
        vue.fond.accessibilite = AccessibiliteAffichage(transparenceReduite: true)
        XCTAssertNil(vue.verre.vue.layer?.mask, "repli")
        vue.fond.accessibilite = .standard
        XCTAssertTrue(vue.verre.vue.layer?.mask === masque)
        var reglages = mt.barres.reglages
        reglages.modePerformance = true
        mt.barres.reglages = reglages
        XCTAssertNil(vue.verre.vue.layer?.mask, "mode performance")
        reglages.modePerformance = false
        mt.barres.reglages = reglages
        XCTAssertTrue(vue.verre.vue.layer?.mask === masque)
    }
}
