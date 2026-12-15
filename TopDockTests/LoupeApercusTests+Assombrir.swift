import XCTest
@testable import TopDock

/// Assombrissement des bureaux côte à côte au passage de la barre aux aperçus, et retour : le bureau visé ne
/// change qu'à l'arrivée sur un autre bureau, jamais un instant en chemin (clignotement).
extension LoupeApercusTests {
    /// Bureaux 2 (pastille, fenêtres 10 à 12) et 3 (fenêtre 30) côte à côte ; les autres bureaux s'assombrissent
    /// sur la barre comme sur les aperçus.
    private func monterAssombris(
        _ portee: ReglagesApercus.PorteeAssombrissement = .autresBureaux,
        _ reglage: (inout ReglagesApercus) -> Void = { _ in }
    ) throws -> (MontageApercus, ApercusVue) {
        let mt = try monter(cases: true) {
            $0.assombrir = .toujours
            $0.porteeAssombrissement = portee
            reglage(&$0)
        }
        return try (mt, vue(mt))
    }

    /// Un point du panneau sur aucun bureau (au-dessus ou entre les cases), là où la souris entre en venant de la
    /// barre.
    private func pointHorsDesBureaux(_ vue: ApercusVue) throws -> NSPoint {
        let frise = vue.cadreFrise
        var trouve: NSPoint?
        for y in stride(from: frise.minY + 1, to: frise.maxY, by: 2) where trouve == nil {
            for x in stride(from: frise.minX + 1, to: frise.maxX, by: 2) {
                let point = NSPoint(x: x, y: y)
                if vue.bureau(a: point) == nil, vue.rang(a: point) == nil, vue.languettes.cote(a: point) == nil {
                    trouve = point
                    break
                }
            }
        }
        // Un échec, pas un test sauté : ces tests ne vaudraient plus rien sans ce point.
        return try XCTUnwrap(trouve, "aucun point du panneau hors des bureaux")
    }

    /// Le milieu de la case de `bureau`, sur son fond.
    private func surLeFond(_ vue: ApercusVue, _ bureau: UInt64) throws -> NSPoint {
        let cadre = try XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == bureau }?.cadre)
        let point = NSPoint(x: cadre.midX, y: cadre.midY)
        XCTAssertEqual(vue.bureau(a: point), bureau)
        return point
    }

    private var bureau2Clair: [CGWindowID: Float] {
        [30: 0.4]
    }

    private var bureau3Clair: [CGWindowID: Float] {
        [10: 0.4, 11: 0.4, 12: 0.4]
    }

    func testAssombrir_entreeHorsDesBureaux_leBureauDeLaPastilleResteVise() throws {
        let (mt, vue) = try monterAssombris()
        XCTAssertEqual(voiles(vue), bureau2Clair, "sur la barre, le bureau de la pastille")
        try mt.sourisSurLePanneau()
        try vue.entrer(point: pointHorsDesBureaux(vue))
        XCTAssertEqual(voiles(vue), bureau2Clair, "rien ne s'éclaircit avant l'arrivée sur une case")
        XCTAssertEqual(vue.blocs.voilesBureaux[3], 0.4)
    }

    func testAssombrir_remonteeVersLaBarre_leBureauRegardeLeResteJusquALaBarre() throws {
        let (mt, vue) = try monterAssombris()
        try mt.sourisSurLePanneau()
        let surLe3 = try surLeFond(vue, 3)
        vue.entrer(point: surLe3)
        XCTAssertEqual(voiles(vue), bureau3Clair)
        // Sortie vers la barre : le bureau 3 reste visé dans le passage, jusqu'à la barre.
        try mt.sourisSurLaBarre()
        vue.sortir()
        XCTAssertEqual(voiles(vue), bureau3Clair, "dans le passage, rien ne change")
        vue.retrouverPastille()
        XCTAssertEqual(voiles(vue), bureau2Clair, "sur la barre, celui de la pastille")
        // Redescendue de la barre : hors de tout bureau, celui de la pastille, pas le bureau 3 regardé avant.
        try mt.sourisSurLePanneau()
        try vue.entrer(point: pointHorsDesBureaux(vue))
        XCTAssertEqual(voiles(vue), bureau2Clair, "l'ancien bureau regardé ne s'éclaire pas en chemin")
    }

    func testAssombrir_retourSurLesApercusSansLaBarre_leBureauRegardeLeReste() throws {
        let (mt, vue) = try monterAssombris()
        try mt.sourisSurLePanneau()
        let surLe3 = try surLeFond(vue, 3)
        vue.entrer(point: surLe3)
        mt.sourisAilleurs()
        vue.sortir()
        try mt.sourisSurLePanneau()
        try vue.entrer(point: pointHorsDesBureaux(vue))
        XCTAssertEqual(voiles(vue), bureau3Clair, "revenue sans passer par la barre, le dernier bureau regardé")
    }

    func testAssombrir_porteeHorsFenetre_entreeHorsDesBureaux_commeSurLaBarre() throws {
        let (mt, vue) = try monterAssombris(.horsFenetre)
        let surLaBarre = voiles(vue)
        try mt.sourisSurLePanneau()
        let surLe3 = try surLeFond(vue, 3)
        vue.entrer(point: surLe3)
        let surTrois = voiles(vue)
        XCTAssertNotEqual(surTrois, surLaBarre, "le bureau 3 regardé")
        try mt.sourisSurLaBarre()
        vue.sortir()
        XCTAssertEqual(voiles(vue), surTrois, "dans le passage, rien ne change")
        vue.retrouverPastille()
        XCTAssertEqual(voiles(vue), surLaBarre)
        try mt.sourisSurLePanneau()
        try vue.entrer(point: pointHorsDesBureaux(vue))
        XCTAssertEqual(voiles(vue), surLaBarre, "à l'entrée hors des bureaux, comme sur la barre")
    }

    func testAssombrir_bureauxEcartesALEntree_laViseeNeReprendPasLAncienPoint() throws {
        // Tous les bureaux s'écartent à l'entrée : la visée est relue en chemin, avant le point d'entrée.
        let (mt, vue) = try monterAssombris {
            $0.ecarter = true
            $0.ecartPastilles = .aucun
            $0.ecartApercus = .tous
            $0.garderPlace = false
        }
        try mt.sourisSurLePanneau()
        let surLe3 = try surLeFond(vue, 3)
        vue.entrer(point: surLe3)
        XCTAssertEqual(voiles(vue), bureau3Clair)
        try mt.sourisSurLaBarre()
        vue.sortir()
        vue.retrouverPastille()
        // La barre quitte le logo : aucune fenêtre maintenue à l'entrée.
        vue.marquer(nil)
        try mt.sourisSurLePanneau()
        try vue.entrer(point: pointHorsDesBureaux(vue))
        XCTAssertEqual(voiles(vue), bureau2Clair, "l'ancien point, sur le bureau 3, ne vaut plus")
    }

    func testAssombrir_panneauRefaitSousLaSouris_leBureauRegardeLeReste() throws {
        let (mt, vue) = try monterAssombris()
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        try vue.entrer(point: surLeFond(vue, 3))
        try vue.suivre(point: pointHorsDesBureaux(vue))
        XCTAssertEqual(voiles(vue), bureau3Clair, "entre deux bureaux, le dernier regardé")
        // Aperçus élargis par une languette : le panneau est refait, la souris toujours dessus.
        try apercus.ouvrir(XCTUnwrap(apercus.ouverts))
        XCTAssertEqual(voiles(vue), bureau3Clair, "le bureau regardé ne s'éteint pas")
    }

    func testAssombrir_retourSurLaBarreParLeSuiviDuCurseur_leBureauDeLaPastille() throws {
        let (mt, vue) = try monterAssombris()
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        try vue.entrer(point: surLeFond(vue, 3))
        try mt.sourisSurLaBarre()
        vue.sortir()
        XCTAssertEqual(voiles(vue), bureau3Clair)
        // La souris de retour sur la pastille des aperçus : la rangée la suit, le bureau 3 n'est plus regardé.
        try apercus.suivreCurseur(XCTUnwrap(apercus.ouverts).ancre)
        XCTAssertEqual(voiles(vue), bureau2Clair)
    }
}
