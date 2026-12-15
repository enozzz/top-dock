import AppKit
import XCTest
@testable import TopDock

/// Fond flou de la barre : Liquid Glass ou repli selon la version de macOS, forme, accessibilité,
/// aucune teinte ajoutée, couleurs des pastilles recalées sur le fond.
@MainActor
final class FondFlouTests: XCTestCase {
    private let sonoma = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
    private let sequoia = OperatingSystemVersion(majorVersion: 15, minorVersion: 7, patchVersion: 0)
    private let tahoe = OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
    private let suivante = OperatingSystemVersion(majorVersion: 27, minorVersion: 1, patchVersion: 0)
    private let reduite = AccessibiliteAffichage(transparenceReduite: true)
    private let contraste = AccessibiliteAffichage(contrasteAugmente: true)

    private func verre(arguments: [String] = []) throws -> FondFlou {
        guard #available(macOS 26, *) else { throw XCTSkip("Liquid Glass demande macOS 26") }
        return FondFlou(masque: CALayer(), version: tahoe, arguments: arguments)
    }

    private func repli() -> FondFlou {
        FondFlou(masque: CALayer(), version: sonoma, arguments: [])
    }

    // MARK: - Choix de la variante

    func testVariante_selonLaVersionDeMacOS() {
        for version in [sonoma, sequoia] {
            XCTAssertEqual(
                VarianteFond.choisir(version: version, arguments: [], accessibilite: .standard),
                .effetVisuel
            )
        }
        for version in [tahoe, suivante] {
            XCTAssertEqual(
                VarianteFond.choisir(version: version, arguments: [], accessibilite: .standard),
                .verreLiquide
            )
        }
    }

    func testOptionDeLancement_forceLeRepli() throws {
        let arguments = ["TopDock", VarianteFond.optionRepli]
        XCTAssertEqual(
            VarianteFond.choisir(version: suivante, arguments: arguments, accessibilite: .standard),
            .effetVisuel
        )
        XCTAssertEqual(try verre(arguments: arguments).variante, .effetVisuel)
    }

    func testVue_creeLaVarianteChoisie() throws {
        XCTAssertTrue(repli().effet is NSVisualEffectView)
        XCTAssertEqual(repli().variante, .effetVisuel)
        let fond = try verre()
        guard #available(macOS 26, *) else { return }
        let effet = try XCTUnwrap(fond.effet as? NSGlassEffectView)
        XCTAssertEqual(fond.variante, .verreLiquide)
        XCTAssertEqual(effet.style, .regular, "verre standard : givré par macOS selon le contenu dessous")
    }

    func testRepli_materiauDesMenusDerriereLaFenetre() throws {
        let effet = try XCTUnwrap(repli().effet as? NSVisualEffectView)
        XCTAssertEqual(effet.material, .menu)
        XCTAssertEqual(effet.blendingMode, .behindWindow)
        XCTAssertEqual(effet.state, .active, "flou aussi quand l'app n'est pas au premier plan")
    }

    // MARK: - Aucune teinte ajoutée

    func testAucuneTeinte() throws {
        for fond in try [repli(), verre()] {
            XCTAssertNil(fond.layer?.backgroundColor, "aucune couleur de fond sous le flou")
            XCTAssertNil(fond.effet.layer?.backgroundColor)
        }
        guard #available(macOS 26, *) else { return }
        let effet = try XCTUnwrap(try verre().effet as? NSGlassEffectView)
        XCTAssertNil(effet.tintColor, "le flou seul, comme la barre de menus")
        let fond = try verre()
        fond.accessibilite = reduite
        fond.accessibilite = .standard
        let retour = try XCTUnwrap(fond.effet as? NSGlassEffectView)
        XCTAssertNil(retour.tintColor, "aucune teinte non plus au retour du verre")
    }

    // MARK: - Forme du verre

    func testVerre_auRepos_formeDeLaRangeeSansMasque() throws {
        let fond = try verre()
        guard #available(macOS 26, *) else { return }
        let cadre = CGRect(x: 40, y: 3, width: 200, height: 18)
        fond.placer(cadre, anime: false)
        let effet = try XCTUnwrap(fond.effet as? NSGlassEffectView)
        XCTAssertEqual(effet.frame, cadre, "le verre a le cadre de la rangée")
        XCTAssertEqual(effet.cornerRadius, FondFlou.rayon, "liseré, réfraction et ombre de Liquid Glass")
        XCTAssertNil(fond.layer?.mask, "pas de masque au repos")
        XCTAssertFalse(fond.glissementEnCours)
    }

    func testVerre_basUnPixelAuDessusDuBasDeLaBarre() throws {
        let fond = try verre()
        guard #available(macOS 26, *) else { return }
        fond.frame = NSRect(x: 0, y: 0, width: 400, height: 30)
        fond.placer(CGRect(x: 40, y: 0, width: 200, height: 30), anime: false)
        // Fenêtre agrandie par la loupe : le liseré du verre ne passe pas sous la barre de menus.
        XCTAssertEqual(fond.effet.frame, CGRect(x: 40, y: 0, width: 200, height: 29.5))
        XCTAssertEqual(fond.cadre.height, 30, "la rangée garde sa place")
    }

    /// Rangée plus haute que la barre de menus : le verre de la barre va du haut de l'écran à un pixel du bas de la
    /// barre de menus, quelle que soit la hauteur de la rangée, un pixel en dedans de chaque bout de la rangée (son
    /// liseré reste dans la fenêtre, qui a au repos la largeur de la rangée). Hors fenêtre, un pixel vaut 0,5 pt.
    func testVerre_rangeePlusHaute_hauteurDeLaBarre_unPixelEnDedans() throws {
        let fond = try verre()
        fond.frame = NSRect(x: 0, y: 0, width: 400, height: 30)
        fond.verticale = 0 ... 29.5
        fond.placer(CGRect(x: 40, y: -2, width: 200, height: 34), anime: false)
        XCTAssertEqual(fond.effet.frame, CGRect(x: 40.5, y: 0, width: 199, height: 29.5))
        XCTAssertEqual(fond.cadre, CGRect(x: 40, y: -2, width: 200, height: 34), "la rangée garde sa place")
    }

    /// Le même verre en repli : le masque découpe l'effet dans le repère de la rangée (effet retourné), pas à l'envers,
    /// sur toute sa largeur (le repli n'a pas de liseré à garder dans la fenêtre).
    func testRepli_rangeePlusHaute_masqueDansLeRepereDeLaRangee() {
        let fond = repli()
        fond.frame = NSRect(x: 0, y: 0, width: 400, height: 30)
        fond.verticale = 2 ... 29.5
        fond.placer(CGRect(x: 40, y: -2, width: 200, height: 34), anime: false)
        XCTAssertTrue(fond.effet.isFlipped)
        XCTAssertEqual(fond.retraitCotes, 0)
        XCTAssertEqual(fond.convert(fond.masque.frame, from: fond.effet), CGRect(x: 40, y: 2, width: 200, height: 27.5))
        XCTAssertEqual(fond.cadreAffiche, CGRect(x: 40, y: 2, width: 200, height: 27.5))
    }

    /// Dans une fenêtre, les bouts du verre sont sur les pixels de l'écran, même quand la loupe pose la rangée entre
    /// deux : le liseré des bouts garde sa largeur pendant qu'elle s'étire.
    func testVerre_dansUneFenetre_boutsSurLesPixels() throws {
        let fond = try verre()
        let fenetre = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 30),
            styleMask: .borderless,
            backing: .buffered,
            defer: true
        )
        fenetre.contentView?.addSubview(fond)
        fond.frame = NSRect(x: 0, y: 0, width: 400, height: 30)
        fond.verticale = 0 ... 29.5
        let echelle = fenetre.backingScaleFactor
        for decalage in stride(from: CGFloat(0), through: 1, by: 0.1) {
            fond.placer(CGRect(x: 40 + decalage, y: 0, width: 200 + decalage, height: 30), anime: false)
            let verre = fond.effet.frame
            for bord in [verre.minX, verre.maxX] {
                XCTAssertEqual((bord * echelle).rounded(), bord * echelle, accuracy: 0.001, "décalage \(decalage)")
            }
            XCTAssertEqual(verre.minX, 40 + decalage + 1 / echelle, accuracy: 0.5 / echelle + 0.001)
            XCTAssertEqual(verre.maxX, 240 + 2 * decalage - 1 / echelle, accuracy: 0.5 / echelle + 0.001)
        }
    }

    func testRemplacement_nAppellePasLApparenceAuMilieuDeColorer() throws {
        let fond = try verre()
        var appels = 0
        fond.apparenceChangee = { appels += 1 }
        fond.accessibilite = reduite
        fond.accessibilite = .standard
        XCTAssertEqual(appels, 0, "colorer relit lui-même l'apparence du nouveau fond")
    }

    func testVerre_premiereMiseEnPlace_sansGlissementDepuisUnCadreVide() throws {
        let fond = try verre()
        let cadre = CGRect(x: 40, y: 3, width: 200, height: 18)
        fond.placer(cadre, anime: true)
        XCTAssertFalse(fond.glissementEnCours, "le verre ne grandit pas depuis le coin de la barre")
        XCTAssertEqual(fond.effet.frame, cadre)
    }

    func testRepli_masqueSurLEffetEnPermanence() throws {
        let fond = repli()
        let effet = try XCTUnwrap(fond.effet as? NSVisualEffectView)
        XCTAssertTrue(effet.layer?.mask === fond.masque, "comme avant Liquid Glass")
        fond.frame = NSRect(x: 0, y: 0, width: 400, height: 24)
        fond.placer(CGRect(x: 40, y: 3, width: 200, height: 18), anime: true)
        XCTAssertFalse(fond.glissementEnCours)
        XCTAssertEqual(effet.frame, fond.bounds, "l'effet couvre toute la barre")
        XCTAssertEqual(fond.masque.frame, CGRect(x: 40, y: 3, width: 200, height: 18))
    }

    func testBarre_fondSuitLaRangee() throws {
        let vue = BarreVue(ressorts: Ressorts())
        vue.frame = NSRect(x: 0, y: 0, width: 400, height: 24)
        vue.hauteurBarre = 24
        let parametres = ParametresMiseEnPage.standard
        let place = PlaceBarre(largeurEcran: 1000, finMenus: 200, debutIcones: 200)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [0, 0], place: place))
        vue.appliquer(
            disposition,
            contenus: [
                ContenuPastille(bureau: 1, numero: 1, fenetres: []),
                ContenuPastille(bureau: 2, numero: 2, fenetres: []),
            ],
            parametres: parametres,
            decalage: 20,
            anime: false
        )
        XCTAssertEqual(vue.fond.cadre.minX, 20, accuracy: 0.5)
        XCTAssertEqual(vue.fond.cadre.width, disposition.largeur, accuracy: 0.5)
        vue.decaler(10)
        XCTAssertEqual(vue.fond.cadre.minX, 30, accuracy: 0.5, "le fond suit la rangée décalée")
        XCTAssertEqual(vue.fond.masque.frame.minX, 30, accuracy: 0.5)
    }

    // MARK: - Accessibilité

    func testReduireLaTransparence_repliOpaqueDeMacOS() throws {
        XCTAssertEqual(VarianteFond.choisir(version: suivante, arguments: [], accessibilite: reduite), .effetVisuel)
        XCTAssertEqual(VarianteFond.choisir(version: suivante, arguments: [], accessibilite: contraste), .effetVisuel)
        let fond = try verre()
        fond.frame = NSRect(x: 0, y: 0, width: 400, height: 24)
        fond.placer(CGRect(x: 40, y: 3, width: 200, height: 18), anime: false)
        fond.accessibilite = reduite
        let effet = try XCTUnwrap(fond.effet as? NSVisualEffectView, "macOS le peint comme sa barre de menus opaque")
        XCTAssertEqual(effet.material, .menu)
        XCTAssertEqual(effet.state, .active)
        XCTAssertTrue(effet.layer?.mask === fond.masque, "arrondi conservé")
        XCTAssertNil(fond.layer?.mask)
        fond.accessibilite = .standard
        XCTAssertEqual(fond.variante, .verreLiquide, "retour au verre quand le réglage est retiré")
        XCTAssertEqual(fond.effet.frame, CGRect(x: 40, y: 3, width: 200, height: 18))
    }

    func testAccessibilite_transmiseParLesCouleurs() {
        let vue = BarreVue(ressorts: Ressorts())
        let attendue = vue.fond.variante
        var couleurs = Couleurs.sombre
        couleurs.accessibilite = reduite
        vue.colorer(EtatCouleurs(retenu: 1, vu: nil, attenuation: 1, couleurs: couleurs), anime: false)
        XCTAssertEqual(vue.fond.variante, .effetVisuel)
        couleurs.accessibilite = .standard
        vue.colorer(EtatCouleurs(retenu: 1, vu: nil, attenuation: 1, couleurs: couleurs), anime: false)
        XCTAssertEqual(vue.fond.variante, attendue)
    }

    // MARK: - « Augmenter le contraste »

    func testContrasteEleve_palette() {
        for sombre in [true, false] {
            let palette = Couleurs.palette(sombre: sombre, accessibilite: contraste)
            XCTAssertEqual(palette.blanc, sombre)
            XCTAssertEqual(palette.texte, 0.90)
            XCTAssertEqual(palette.texteActif, 1.0)
            XCTAssertEqual(palette.fond, 0.15)
            XCTAssertEqual(palette.bordure, 0.5)
            XCTAssertGreaterThanOrEqual(palette.retenu - palette.survol, 0.15, "bureau retenu nettement marqué")
            XCTAssertEqual(palette.attenuation(Couleurs.ecranInactif), 0.8, "écran sans focus peu atténué")
            XCTAssertEqual(palette.accessibilite, contraste)
        }
        XCTAssertEqual(Couleurs.palette(sombre: true), .sombre)
        XCTAssertEqual(Couleurs.palette(sombre: false), .clair)
        XCTAssertEqual(Couleurs.sombre.bordure, 0)
        XCTAssertEqual(Couleurs.sombre.attenuation(Couleurs.ecranInactif), Couleurs.ecranInactif)
    }

    func testContrasteEleve_bordureEtAttenuationDansLaBarre() throws {
        let vue = barreAvecPastilles()
        var couleurs = Couleurs.palette(sombre: true, accessibilite: contraste)
        vue.colorer(EtatCouleurs(retenu: 1, vu: nil, attenuation: 0.55, couleurs: couleurs), anime: false)
        let pastille = try XCTUnwrap(vue.calquesFond(bureau: 1))
        XCTAssertEqual(pastille.borderWidth, 1)
        XCTAssertEqual(pastille.borderColor?.alpha ?? 0, 0.5 * 0.8, accuracy: 0.001)
        XCTAssertEqual(pastille.backgroundColor?.alpha ?? 0, 0.50 * 0.8, accuracy: 0.001)

        couleurs = Couleurs.palette(sombre: true)
        vue.colorer(EtatCouleurs(retenu: 1, vu: nil, attenuation: 0.55, couleurs: couleurs), anime: false)
        XCTAssertEqual(pastille.borderWidth, 0, "aucune bordure sans le réglage")
        XCTAssertEqual(pastille.backgroundColor?.alpha ?? 0, 0.30 * 0.55, accuracy: 0.001)
    }

    // MARK: - Couleurs selon l'apparence réelle du fond

    func testCouleurs_suiventLApparenceDuFond() throws {
        let vue = barreAvecPastilles()
        vue.fond.vueApparence.appearance = NSAppearance(named: .darkAqua)
        vue.colorer(EtatCouleurs(retenu: 1, vu: nil, attenuation: 1, couleurs: .sombre), anime: false)
        XCTAssertEqual(vue.couleursAppliquees?.blanc, true)

        // Le fond devient clair (apparence injectée) : les pastilles passent au noir d'elles-mêmes.
        vue.fond.vueApparence.appearance = NSAppearance(named: .aqua)
        XCTAssertFalse(vue.fond.sombre)
        let recolore = expectation(description: "pastilles recolorées")
        attendre(recolore) { vue.couleursAppliquees?.blanc == false }
        wait(for: [recolore], timeout: 2)
        XCTAssertEqual(vue.couleursAppliquees?.retenu, Couleurs.clair.retenu)
        let pastille = try XCTUnwrap(vue.calquesFond(bureau: 1))
        let composantes = pastille.backgroundColor?.components ?? []
        XCTAssertEqual(composantes.first ?? 1, 0, accuracy: 0.001, "pastille noire sur un fond clair")
    }

    func testCouleurs_adapteesGardentLAccessibilite() {
        var sombre = Couleurs.palette(sombre: true, accessibilite: contraste)
        sombre.accessibilite = contraste
        let claire = sombre.adaptees(sombre: false)
        XCTAssertFalse(claire.blanc)
        XCTAssertEqual(claire.bordure, 0.5, "toujours en contraste élevé")
        XCTAssertEqual(claire.accessibilite, contraste)
        XCTAssertEqual(Couleurs.sombre.adaptees(sombre: true), .sombre)
        XCTAssertEqual(Couleurs.sombre.adaptees(sombre: false), .clair)
    }

    // MARK: - Outils

    private func barreAvecPastilles() -> BarreVue {
        let vue = BarreVue(ressorts: Ressorts())
        vue.frame = NSRect(x: 0, y: 0, width: 400, height: 24)
        vue.hauteurBarre = 24
        let parametres = ParametresMiseEnPage.standard
        let place = PlaceBarre(largeurEcran: 1000, finMenus: 200, debutIcones: 200)
        if let disposition = parametres.disposer(logos: [0, 0], place: place) {
            vue.appliquer(
                disposition,
                contenus: [
                    ContenuPastille(bureau: 1, numero: 1, fenetres: []),
                    ContenuPastille(bureau: 2, numero: 2, fenetres: []),
                ],
                parametres: parametres,
                decalage: 0,
                anime: false
            )
        }
        return vue
    }
}
