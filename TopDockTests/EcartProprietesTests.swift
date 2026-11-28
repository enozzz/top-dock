import XCTest
@testable import TopDock

/// Écartement d'un bureau en miniature, cas limites : la fenêtre visée avec d'autres fenêtres de son app, ou
/// qui déborde du bureau, les petits bureaux, et des bureaux tirés au hasard (graine fixe) où chaque règle
/// est vérifiée. Logique pure.
final class EcartProprietesTests: XCTestCase {
    /// Cadre d'un bureau en miniature (un écran 1920 × 1080 réduit), et trois fenêtres qui se recouvrent.
    private let zone = CGRect(x: 10, y: 40, width: 480, height: 270)
    private let grande = CGRect(x: 60, y: 70, width: 300, height: 200)
    private let gauche = CGRect(x: 40, y: 100, width: 160, height: 120)
    private let droite = CGRect(x: 280, y: 90, width: 180, height: 140)

    // MARK: Fenêtre visée

    func testFenetreVisee_avecUneFenetreDeSonApp_toutResteDansLeBureau() {
        let premier = [gauche, droite, grande]
        let second = [
            CGRect(x: 320, y: 90, width: 170, height: 220),
            CGRect(x: 250, y: 50, width: 130, height: 210),
            CGRect(x: 290, y: 120, width: 130, height: 60),
            CGRect(x: 30, y: 170, width: 260, height: 60),
        ]
        let cas = [
            (premier, ContexteDeploiement(apps: ["finder", "finder", "notes"], ancre: 1)),
            (second, ContexteDeploiement(apps: ["notes", "finder", "safari", "notes"], ancre: 3)),
        ]
        for (numero, (origine, contexte)) in cas.enumerated() {
            let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
            verifier(origine, cadres, contexte, "cas \(numero)")
            XCTAssertNotEqual(cadres, origine, "cas \(numero) : elles s'écartent")
        }
    }

    func testFenetreVisee_quiDebordeEnBas_lesAutresNeSeRecouvrentPas() {
        let origine = [gauche, droite, grande, CGRect(x: 20, y: 150, width: 200, height: 210)]
        let contexte = ContexteDeploiement(apps: ["a", "b", "c", "d"], ancre: 3)
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
        verifier(origine, cadres, contexte)
    }

    func testFenetreVisee_dansUnGroupe_sonCentreGarde_leGroupeRigide() {
        let origine = [
            CGRect(x: 50, y: 60, width: 200, height: 150),
            CGRect(x: 150, y: 120, width: 220, height: 160),
            CGRect(x: 100, y: 80, width: 250, height: 170),
        ]
        for ancre in 0 ..< 2 {
            let contexte = ContexteDeploiement(apps: ["a", "b", "c"], groupes: [4, 4, nil], ancre: ancre)
            verifier(origine, DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte), contexte)
        }
    }

    /// Deux bureaux tirés au hasard où la visée, dans un groupe ou avec des fenêtres de son app, n'a de place
    /// qu'avec ses membres dans le bureau (`sesMembresDansLaZone`) et ses voisines bornées (`placer`) : figés
    /// ici pour ne pas dépendre de la graine du tirage.
    func testFenetreVisee_casFiges_sonCentreGarde() {
        let cas = [
            (
                [
                    CGRect(x: 216, y: 275, width: 458, height: 39),
                    CGRect(x: 164, y: 40, width: 202, height: 249),
                    CGRect(x: 0, y: 146, width: 308, height: 87),
                ],
                ContexteDeploiement(apps: ["a", "b", "c"], groupes: [7, 7, nil], ancre: 1)
            ),
            (
                [
                    CGRect(x: 96, y: 135, width: 242, height: 296),
                    CGRect(x: -17, y: 177, width: 353, height: 186),
                    CGRect(x: 111, y: 197, width: 93, height: 194),
                    CGRect(x: 224, y: 183, width: 373, height: 177),
                ],
                ContexteDeploiement(apps: ["a", "b", "a", "a"], groupes: [7, 7, nil, nil], ancre: 1)
            ),
        ]
        for (numero, (origine, contexte)) in cas.enumerated() {
            verifier(
                origine,
                DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte),
                contexte,
                "cas \(numero)"
            )
        }
    }

    /// La visée empilée avec une fenêtre de son app au coin du bureau n'a nulle part où garder son centre : le
    /// rangement est refait sans elle (repli), plutôt que de rendre le bureau tel quel, fenêtre cachée.
    func testFenetreVisee_sansPlace_rangeeSansElle() {
        let empilee = CGRect(x: 400, y: 250, width: 160, height: 100)
        let origine = [empilee, empilee]
        let contexte = ContexteDeploiement(apps: ["a", "a"], ancre: 0)
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
        XCTAssertNotEqual(cadres, origine, "rangées")
        XCTAssertFalse(DeploiementApercus.seRecouvrent(cadres), "\(cadres)")
        let dedans = zone.insetBy(dx: -0.5, dy: -0.5)
        XCTAssertTrue(cadres.allSatisfy(dedans.contains), "dans le bureau : \(cadres)")
    }

    // MARK: Petits bureaux

    func testUneFenetre_ouUnSeulGroupe_rienNeBouge() {
        XCTAssertEqual(DeploiementApercus.ecarter([grande], dans: zone), [grande])
        let groupe = [gauche, grande]
        let contexte = ContexteDeploiement(apps: ["a", "a"], groupes: [1, 1])
        XCTAssertEqual(DeploiementApercus.ecarter(groupe, dans: zone, contexte: contexte), groupe, "un seul bloc")
    }

    func testGroupePlusGrandQueLeBureau_reduitRigideDansLeBureau() {
        let origine = [
            CGRect(x: 0, y: 30, width: 400, height: 260),
            CGRect(x: 200, y: 120, width: 320, height: 240),
            CGRect(x: 150, y: 100, width: 200, height: 150),
        ]
        let contexte = ContexteDeploiement(apps: ["a", "b", "c"], groupes: [2, 2, nil])
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
        verifier(origine, cadres, contexte)
        XCTAssertLessThan(cadres[0].width, origine[0].width * 0.8, "réduit")
    }

    func testGroupeDUneApp_neFaitPasPartieDeSaGrappe() {
        let origine = [
            CGRect(x: 40, y: 60, width: 180, height: 120),
            CGRect(x: 90, y: 90, width: 180, height: 120),
            CGRect(x: 200, y: 80, width: 180, height: 130),
            CGRect(x: 250, y: 110, width: 180, height: 130),
            CGRect(x: 150, y: 150, width: 200, height: 140),
        ]
        let contexte = ContexteDeploiement(apps: ["a", "a", "a", "a", "b"], groupes: [3, 3, nil, nil, nil])
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
        verifier(origine, cadres, contexte)
        let espace = DeploiementApercus.espace(pour: zone)
        XCTAssertLessThanOrEqual(ecart(cadres[2], cadres[3]), DeploiementApercus.espaceApp(espace) + 1, "grappe")
        let groupe = cadres[0].union(cadres[1])
        XCTAssertGreaterThanOrEqual(min(ecart(groupe, cadres[2]), ecart(groupe, cadres[3])), espace - 1, "à part")
    }

    // MARK: Au hasard

    /// Deux cents bureaux de 2 à 10 fenêtres, tirés à graine fixe : dans le bureau ou qui en débordent, apps
    /// partagées ou non, parfois un groupe, parfois une fenêtre visée. Toutes les règles tiennent.
    func testBureauxAuHasard_toutesLesReglesTiennent() {
        var tirage = Tirage(etat: 20_261_123)
        for numero in 0 ..< 200 {
            let nombre = 2 + tirage.entier(9)
            let debordent = numero % 2 == 1
            let origine = (0 ..< nombre).map { _ in cadreAuHasard(&tirage, debordent: debordent) }
            let partagees = tirage.entier(2) == 0
            let apps = (0 ..< nombre)
                .map { rang in partagees ? "app\(tirage.entier(max(1, nombre / 2)))" : "app\(rang)" }
            var groupes = [Int?](repeating: nil, count: nombre)
            if nombre >= 3, tirage.entier(3) == 0 {
                groupes[0] = 7
                groupes[1] = 7
            }
            let ancre = tirage.entier(4) == 0 ? nil : tirage.entier(nombre)
            let contexte = ContexteDeploiement(apps: apps, groupes: groupes, ancre: ancre)
            let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte)
            verifier(origine, cadres, contexte, "bureau \(numero)")
        }
    }

    // MARK: Outils

    /// Générateur pseudo-aléatoire à graine fixe (congruentiel) : les mêmes bureaux à chaque lancement.
    private struct Tirage {
        var etat: UInt64

        mutating func suivant() -> UInt64 {
            etat = etat &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return etat >> 33
        }

        mutating func reel(_ bas: CGFloat, _ haut: CGFloat) -> CGFloat {
            bas + (haut - bas) * CGFloat(suivant() % 10000) / 10000
        }

        mutating func entier(_ borne: Int) -> Int {
            Int(suivant() % UInt64(borne))
        }
    }

    /// Une fenêtre dans le bureau, ou centrée dans le bureau mais plus haute ou plus large que lui.
    private func cadreAuHasard(_ tirage: inout Tirage, debordent: Bool) -> CGRect {
        let largeur = tirage.reel(40, 470)
        guard debordent else {
            let hauteur = tirage.reel(30, 260)
            return CGRect(
                x: tirage.reel(zone.minX, zone.maxX - largeur),
                y: tirage.reel(zone.minY, zone.maxY - hauteur),
                width: largeur,
                height: hauteur
            )
        }
        let hauteur = tirage.reel(30, 400)
        let centre = CGPoint(
            x: tirage.reel(zone.minX + 10, zone.maxX - 10),
            y: tirage.reel(zone.minY + 10, zone.maxY - 10)
        )
        return CGRect(
            x: centre.x - largeur / 2,
            y: max(zone.minY, centre.y - hauteur / 2),
            width: largeur,
            height: hauteur
        )
    }

    /// Les règles : des blocs (un groupe, ou une fenêtre seule) qui ne se recouvraient pas restent
    /// en place ; sinon plus aucun recouvrement, tout dans le bureau sauf la fenêtre visée, dont le centre ne
    /// bouge pas ; aucune fenêtre agrandie, et les fenêtres d'un groupe à une même échelle, à leur place
    /// relative.
    private func verifier(
        _ origine: [CGRect],
        _ cadres: [CGRect],
        _ contexte: ContexteDeploiement,
        _ nom: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let blocs = Self.blocs(origine.count, groupes: contexte.groupes)
        let union = { (rangs: [Int], dans: [CGRect]) in
            rangs.dropFirst().reduce(dans[rangs[0]]) { $0.union(dans[$1]) }
        }
        guard DeploiementApercus.seRecouvrent(blocs.map { union($0, origine) }) else {
            XCTAssertEqual(cadres, origine, "\(nom) : rien ne se recouvre, rien ne bouge", file: file, line: line)
            return
        }
        let unions = blocs.map { union($0, cadres) }
        XCTAssertFalse(
            DeploiementApercus.seRecouvrent(unions),
            "\(nom) : recouvrement \(unions)",
            file: file,
            line: line
        )
        let dedans = zone.insetBy(dx: -0.5, dy: -0.5)
        for rang in origine.indices where rang != contexte.ancre {
            XCTAssertTrue(dedans.contains(cadres[rang]), "\(nom) : \(rang) hors du bureau", file: file, line: line)
        }
        for rang in origine.indices {
            XCTAssertLessThanOrEqual(
                cadres[rang].width,
                origine[rang].width + 1,
                "\(nom) : agrandie",
                file: file,
                line: line
            )
        }
        if let ancre = contexte.ancre {
            let centre = CGPoint(x: cadres[ancre].midX, y: cadres[ancre].midY)
            let voulu = CGPoint(x: origine[ancre].midX, y: origine[ancre].midY)
            XCTAssertLessThanOrEqual(
                max(abs(centre.x - voulu.x), abs(centre.y - voulu.y)),
                1,
                "\(nom) : visée, centre \(centre) au lieu de \(voulu)",
                file: file,
                line: line
            )
        }
        for bloc in blocs where bloc.count > 1 {
            let detail = "de \(bloc.map { origine[$0] }) à \(bloc.map { cadres[$0] })"
            XCTAssertTrue(
                Self.rigide(bloc, origine, cadres),
                "\(nom) : groupe déformé, \(detail)",
                file: file,
                line: line
            )
        }
    }

    /// Les fenêtres du groupe à une même échelle, tailles comprises, à leur place relative (1,5 pt près, arrondis
    /// compris).
    private static func rigide(_ bloc: [Int], _ origine: [CGRect], _ cadres: [CGRect]) -> Bool {
        // Échelle lue sur la plus large (l'arrondi au point y pèse le moins), écarts comptés depuis elle.
        guard let base = bloc.max(by: { origine[$0].width < origine[$1].width }) else { return true }
        let echelle = cadres[base].width / origine[base].width
        let proche = { (lu: CGFloat, attendu: CGFloat) in abs(lu - attendu) <= 1.5 }
        return bloc.allSatisfy { rang in
            proche(cadres[rang].width, origine[rang].width * echelle)
                && proche(cadres[rang].height, origine[rang].height * echelle)
                && proche(cadres[rang].minX - cadres[base].minX, (origine[rang].minX - origine[base].minX) * echelle)
                && proche(cadres[rang].minY - cadres[base].minY, (origine[rang].minY - origine[base].minY) * echelle)
        }
    }

    /// Les blocs : chaque groupe, et chaque fenêtre seule.
    private static func blocs(_ nombre: Int, groupes: [Int?]) -> [[Int]] {
        var parGroupe: [Int: [Int]] = [:]
        var blocs: [[Int]] = []
        for rang in 0 ..< nombre {
            guard let groupe = groupes[safe: rang].flatMap(\.self) else {
                blocs.append([rang])
                continue
            }
            parGroupe[groupe, default: []].append(rang)
        }
        return blocs + parGroupe.keys.sorted().compactMap { parGroupe[$0] }
    }

    /// Plus petit écart entre deux cadres qui ne se recouvrent pas (horizontal ou vertical).
    private func ecart(_ un: CGRect, _ autre: CGRect) -> CGFloat {
        max(autre.minX - un.maxX, un.minX - autre.maxX, autre.minY - un.maxY, un.minY - autre.maxY)
    }
}
