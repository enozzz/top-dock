import XCTest
@testable import TopDock

/// Banc des essais de la loupe sur une barre (souris sur les logos, loupe ouverte) : `LoupeReposTests` et
/// `LoupeSousLaSourisTests` en sont des extensions.
@MainActor
final class LoupeSurLaBarreTests: XCTestCase {
    /// `etroite` : peu de place libre, les pastilles ont juste la largeur de leurs logos ; sinon elles ont
    /// jusqu'à 240 pt.
    func monter(
        logos nombres: [UInt64: Int],
        actif: UInt64 = 1,
        etroite: Bool = true,
        reserve: CGFloat? = nil,
        largeurEcran: CGFloat = 2560,
        sourisLoupe: SourisMouvements? = nil,
        voisin: Bool = false
    ) -> Montage {
        // `voisin` : un second écran, E1, et sa barre.
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("E0", x: 50000, largeur: largeurEcran)]
                + (voisin ? [Fabrique.ecran("E1", x: 60000, largeur: largeurEcran)] : []),
            bureaux: [Fabrique.bureaux("E0", [1, 2, 3], actif: actif)]
                + (voisin ? [Fabrique.bureaux("E1", [7], actif: 7)] : []),
            sourisLoupe: sourisLoupe
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let reserve: CGFloat = reserve ?? (etroite ? (largeurEcran - 560) / 2 : 600)
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: largeurEcran, finMenus: reserve, debutIcones: reserve)
        mt.barres.reglages.extensionAuSurvol = false
        for (bureau, nombre) in nombres {
            mt.index.fenetresParBureau[bureau] = (0 ..< nombre).map {
                Fenetre(id: CGWindowID(Int(bureau) * 100 + $0), pid: pid_t(40 + $0), bundle: "app\($0)")
            }
        }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("E0")
        return mt
    }

    /// La souris entre sur le premier logo de la pastille : la loupe s'ouvre ; on laisse finir les
    /// glissements (barre et ressorts des calques).
    func entrerDansLaLoupe(_ mt: Montage, ecran: String, bureau: UInt64) async throws {
        let vue = try XCTUnwrap(mt.barres.barres[ecran]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: bureau))
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre(ecran)
        let premier = try XCTUnwrap(calques.montrees.first?.cadre)
        vue.suivre(point: couche.convert(CGPoint(x: premier.midX, y: 12), from: calques.fond))
        XCTAssertTrue(vue.loupeActive, "\(ecran), bureau \(bureau) : loupe ouverte")
        mt.barres.finirGlissement(ecran)
        try await Task.sleep(for: .milliseconds(450))
    }
}
