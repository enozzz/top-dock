import QuartzCore
import XCTest
@testable import TopDock

/// Au début d'un survol, tout ce qui bouge forme un seul mouvement : la loupe qui étire la rangée et ce que l'entrée
/// fait glisser (bureaux d'un autre écran révélés, « + », étagère poussée). La loupe montait en ligne droite et
/// s'arrêtait net, les glissements partaient plus doucement et finissaient seuls : l'étagère, poussée par les deux,
/// filait puis freinait d'un coup, et la barre paraissait réagir en deux fois. Loupe adoucie comprise, image par
/// image (horloges des calques et de la loupe avancées ensemble).
@MainActor
final class DebutSurvolUnMouvementTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    /// A (2560 pt) avec B à sa gauche : quatre bureaux sur A, trois sur B, une étagère de six apps ; places posées,
    /// position manuelle, fondu, « clic seulement », bureaux unifiés, autres écrans au survol.
    private func monter() -> Montage {
        let gestion = GestionBureauxFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            bureaux: [Fabrique.bureaux("A", [1, 5, 6, 7], actif: 1), Fabrique.bureaux("B", [105, 8, 9], actif: 105)],
            attente: AttenteFactice(),
            gestionBureaux: gestion,
            apps: donnees,
            appsOuvertes: source
        )
        gestion.espaces = mt.espaces
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 489, debutIcones: 882)
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 177, pid: 4, bundle: "app.a"), Fenetre(id: 143, pid: 5, bundle: "app.b")],
            6: [Fenetre(id: 123, pid: 4, bundle: "app.a"), Fenetre(id: 124, pid: 6, bundle: "app.c")],
            7: [Fenetre(id: 369, pid: 7, bundle: "app.d")],
            105: [
                Fenetre(id: 86, pid: 4, bundle: "app.a"), Fenetre(id: 142, pid: 5, bundle: "app.b"),
                Fenetre(id: 263, pid: 8, bundle: "app.e"),
            ],
            8: [Fenetre(id: 144, pid: 4, bundle: "app.a"), Fenetre(id: 138, pid: 6, bundle: "app.c")],
            9: [Fenetre(id: 125, pid: 9, bundle: "app.f")],
        ]
        source.apps = zip("abcdef", 4 ... 9).map { AppOuverte(bundle: "app.\($0)", pid: $1) }
            + (40 ..< 46).map { AppOuverte(bundle: "etagere.\($0)", pid: pid_t($0)) }
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        reglages.logosAutresBureauxActifs = true
        reglages.margeReduite = 20
        reglages.zones.chevauchement = .fondu
        reglages.zones.recouvrirIcones = true
        reglages.zones.recouvrirMenus = true
        var surcharges = SurchargesEcran()
        surcharges.parties = PlacesParties(bureaux: 768, ecrans: 473, etagere: 277)
        surcharges.position = PositionBarre(cible: .manuelle, reference: .tout, alignement: .gauche, valeur: 823)
        reglages.surchargesEcrans["A"] = surcharges
        mt.barres.reglages = reglages
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        mt.apparence.animationsReduites = false
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private static func affiche(_ calque: CALayer) -> CGRect {
        (calque.presentation() ?? calque).frame
    }

    /// Bord gauche affiché à l'écran de la pastille du bureau `bureau`.
    private static func bordGauche(_ vue: BarreVue, bureau: UInt64) -> CGFloat? {
        guard let calques = vue.calques(du: bureau), let fenetre = vue.window else { return nil }
        return fenetre.frame.minX + affiche(vue.rangee).minX + affiche(calques.fond).minX + affiche(calques.forme).minX
    }

    /// La souris arrive sur le premier logo du bureau `bureau` (l'étagère sans bureau) et s'y arrête : bord gauche
    /// de l'étagère et des bureaux de B à l'écran, image par image pendant 0,4 s.
    private func relever(bureau: UInt64?) throws -> (etagere: [CGFloat], autreEcran: [CGFloat]) {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        vue.loupeLissee = true
        var horloge: CFTimeInterval = 1000
        vue.horlogeLoupe = { horloge }
        let couche = try XCTUnwrap(vue.contenu.layer)
        let etagere = try XCTUnwrap(barre.contenus.first(where: \.etagere)?.bureau)
        let visee = try XCTUnwrap(vue.calques(du: bureau ?? etagere))
        let logo = try XCTUnwrap(visee.montrees.first?.cadre)
        let point = couche.convert(CGPoint(x: logo.midX, y: logo.midY), from: visee.fond)
        mt.ecrans.souris = CGPoint(x: barre.panel.frame.minX + point.x, y: 12)
        vue.suivre(point: point)
        XCTAssertTrue(vue.loupeActive, "loupe ouverte")
        // Temps des calques suspendu dans la transaction du survol (voir `ApparitionPlusSurvolTests.Temps`).
        let debut = couche.convertTime(CACurrentMediaTime(), from: nil)
        changerCalques(anime: false) {
            couche.speed = 0
            couche.timeOffset = debut
        }
        var releve: (etagere: [CGFloat], autreEcran: [CGFloat]) = ([], [])
        for image in 1 ... 24 {
            CATransaction.flush()
            try releve.etagere.append(XCTUnwrap(Self.bordGauche(vue, bureau: etagere)))
            try releve.autreEcran.append(XCTUnwrap(Self.bordGauche(vue, bureau: 105)))
            horloge += 1.0 / 60
            vue.continuerLoupe()
            CATransaction.flush()
            changerCalques(anime: false) { couche.timeOffset = debut + Double(image) / 60 }
        }
        return releve
    }

    /// Un seul mouvement : la vitesse monte, puis redescend sans jamais repartir, et sans freiner d'un coup
    /// (moins de la moitié de l'image précédente) tant qu'elle compte (plus d'un point par image).
    private func verifierUnSeulMouvement(
        _ bords: [CGFloat],
        _ nom: String,
        fichier: StaticString = #filePath,
        ligne: UInt = #line
    ) {
        let pas = zip(bords.dropFirst(), bords).map { abs($0 - $1) }
        let releve = pas.map { String(format: "%.1f", $0) }.joined(separator: ", ")
        guard let pic = pas.indices.max(by: { pas[$0] < pas[$1] }) else { return }
        XCTAssertGreaterThan(pas[pic], 3, "\(nom) bouge : \(releve)", file: fichier, line: ligne)
        for rang in pas.indices.dropFirst(pic + 1) {
            XCTAssertLessThanOrEqual(
                pas[rang],
                pas[rang - 1] + 0.5,
                "\(nom) repart à l'image \(rang) : \(releve)",
                file: fichier,
                line: ligne
            )
            if pas[rang - 1] > 1 {
                XCTAssertGreaterThanOrEqual(
                    pas[rang],
                    pas[rang - 1] * 0.5,
                    "\(nom) freine d'un coup à l'image \(rang) : \(releve)",
                    file: fichier,
                    line: ligne
                )
            }
        }
    }

    /// Survol commencé sur une pastille : la loupe pousse l'étagère, le « + » aussi ; les bureaux de B arrivent.
    func testDepuisUnePastille_lEtagereEtLesBureauxRevelesEnUnSeulMouvement() throws {
        let releve = try relever(bureau: 6)
        verifierUnSeulMouvement(releve.etagere, "l'étagère")
        verifierUnSeulMouvement(releve.autreEcran, "les bureaux de B")
    }

    /// Survol commencé sur l'étagère : elle reste sous la souris, le reste glisse à gauche.
    func testDepuisLEtagere_lesBureauxRevelesEnUnSeulMouvement() throws {
        let releve = try relever(bureau: nil)
        verifierUnSeulMouvement(releve.autreEcran, "les bureaux de B")
    }
}
