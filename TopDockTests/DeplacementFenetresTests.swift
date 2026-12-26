import XCTest
@testable import TopDock

/// Envoi par le pont de macOS : seule la lecture des bureaux de chaque fenêtre dit qu'elle est arrivée ;
/// seulement d'un bureau numéroté vers un autre. Zones des pastilles visées pendant un geste.
final class DeplacementFenetresTests: XCTestCase {
    private func espaces(_ fenetres: [CGWindowID: [UInt64]]) -> EspacesFactices {
        EspacesFactices(
            ecrans: [
                BureauxEcran(
                    identifiant: "A",
                    tous: [
                        Bureau(id: 1, genre: .utilisateur),
                        Bureau(id: 2, genre: .utilisateur),
                        Bureau(id: 5, genre: .pleinEcran),
                    ],
                    actif: 1
                ),
                Fabrique.bureaux("B", [7], actif: 7),
            ],
            bureauxDesFenetres: fenetres
        )
    }

    /// Un pont qui fait arriver chaque fenêtre demandée (sauf `retenues`).
    private func pont(_ espaces: EspacesFactices, retenues: Set<CGWindowID> = []) -> PontFactice {
        PontFactice { fenetres, bureau in
            for fenetre in fenetres where !retenues.contains(fenetre) {
                espaces.placer(fenetre: Int(fenetre), sur: [bureau])
            }
        }
    }

    private func deplacement(_ espaces: EspacesFactices, pont: PontFactice) -> DeplacementParPont {
        var deplacement = DeplacementParPont(pont: pont, espaces: espaces)
        deplacement.attendre = { _ in }
        return deplacement
    }

    func testFenetresArrivees_deplaceesDansLOrdreDemande() async {
        let espaces = espaces([10: [1], 11: [1]])
        let pont = pont(espaces)
        let bilan = await deplacement(espaces, pont: pont).deplacer([11, 10, 11], vers: 2)
        XCTAssertEqual(bilan, BilanDeplacement(deplacees: [11, 10]))
        XCTAssertTrue(bilan.complet)
        XCTAssertEqual(pont.demandes.map(\.fenetres), [[11, 10]], "une seule demande, sans doublon")
        XCTAssertEqual(pont.demandes.first?.bureau, 2)
    }

    func testVersUnAutreEcran() async {
        let espaces = espaces([10: [1]])
        let bilan = await deplacement(espaces, pont: pont(espaces)).deplacer([10], vers: 7)
        XCTAssertEqual(bilan.deplacees, [10])
    }

    func testDejaLa_rienDemande() async {
        let espaces = espaces([10: [2]])
        let pont = pont(espaces)
        let bilan = await deplacement(espaces, pont: pont).deplacer([10], vers: 2)
        XCTAssertEqual(bilan, BilanDeplacement(dejaLa: [10]))
        XCTAssertTrue(pont.demandes.isEmpty)
    }

    func testTousLesBureauxPleinEcranOuInconnue_ecartees() async {
        let espaces = espaces([10: [1, 2], 11: [5], 12: [1]])
        let pont = pont(espaces)
        let bilan = await deplacement(espaces, pont: pont).deplacer([10, 11, 13, 12], vers: 2)
        XCTAssertEqual(bilan.ecartees, [10, 11, 13], "sur deux bureaux, en plein écran, sur aucun")
        XCTAssertEqual(bilan.deplacees, [12])
        XCTAssertEqual(bilan.restees, 3)
    }

    func testVersUnBureauPleinEcran_ecartee() async {
        let espaces = espaces([10: [1]])
        let pont = pont(espaces)
        let bilan = await deplacement(espaces, pont: pont).deplacer([10], vers: 5)
        XCTAssertEqual(bilan.ecartees, [10])
        XCTAssertTrue(pont.demandes.isEmpty)
    }

    func testPasArriveeATemps_echoueeApresLeDelai() async {
        let espaces = espaces([10: [1], 11: [1]])
        let pont = pont(espaces, retenues: [11])
        var deplacement = deplacement(espaces, pont: pont)
        let attentes = Compteur()
        deplacement.attendre = { _ in attentes.ajouter() }
        let bilan = await deplacement.deplacer([10, 11], vers: 2)
        XCTAssertEqual(bilan.deplacees, [10])
        XCTAssertEqual(bilan.echouees, [11])
        XCTAssertFalse(bilan.complet)
        XCTAssertEqual(attentes.valeur, Int(deplacement.delaiConfirmation / deplacement.pas), "un pas après l'autre")
    }

    func testDemandeRefuseeOuPontAbsent_echouees() async {
        let espaces = espaces([10: [1]])
        let refuse = PontFactice(accepte: false) { _, _ in }
        let absent = PontFactice(disponible: false) { _, _ in }
        let bilanRefuse = await deplacement(espaces, pont: refuse).deplacer([10], vers: 2)
        XCTAssertEqual(bilanRefuse.echouees, [10])
        XCTAssertFalse(DeplacementParPont(pont: absent, espaces: espaces).disponible)
        let bilanAbsent = await deplacement(espaces, pont: absent).deplacer([10], vers: 2)
        XCTAssertEqual(bilanAbsent.echouees, [10])
        XCTAssertTrue(absent.demandes.isEmpty)
    }

    // MARK: - Coupure quand macOS ignore les demandes

    func testDeuxEnvoisSansAucuneArrivee_coupentLEnvoi() async {
        let espaces = espaces([10: [1], 11: [1]])
        let deplacement = deplacement(espaces, pont: pont(espaces, retenues: [10, 11]))
        let premier = await deplacement.deplacer([10], vers: 2)
        XCTAssertFalse(premier.coupe)
        XCTAssertTrue(deplacement.disponible, "un échec seul ne coupe rien")
        let second = await deplacement.deplacer([11], vers: 2)
        XCTAssertTrue(second.coupe)
        XCTAssertEqual(second.echouees, [11])
        XCTAssertFalse(deplacement.disponible)
        XCTAssertEqual(deplacement.indisponibilite, "demandes sans effet, refusées par macOS")
        let apres = await deplacement.deplacer([10], vers: 2)
        XCTAssertEqual(apres.echouees, [10])
        XCTAssertFalse(apres.coupe, "coupé une seule fois")
    }

    func testUneArrivee_remetLeCompteAZero() async {
        let espaces = espaces([10: [1], 11: [1], 12: [1]])
        let deplacement = deplacement(espaces, pont: pont(espaces, retenues: [10, 12]))
        _ = await deplacement.deplacer([10], vers: 2)
        _ = await deplacement.deplacer([11], vers: 2)
        let troisieme = await deplacement.deplacer([12], vers: 2)
        XCTAssertFalse(troisieme.coupe)
        XCTAssertTrue(deplacement.disponible)
    }

    func testDemandesRefusees_coupentAussi() async {
        let espaces = espaces([10: [1]])
        let deplacement = deplacement(espaces, pont: PontFactice(accepte: false) { _, _ in })
        _ = await deplacement.deplacer([10], vers: 2)
        let second = await deplacement.deplacer([10], vers: 2)
        XCTAssertTrue(second.coupe)
        XCTAssertFalse(deplacement.disponible)
    }

    /// Attente interrompue (barres masquées, app qui quitte) : les fenêtres pas encore vues sont en route,
    /// pas en échec, et rien n'est compté contre le pont.
    func testAttenteInterrompue_enRouteSansEchec() async {
        let espaces = espaces([10: [1], 11: [1]])
        var deplacement = deplacement(espaces, pont: pont(espaces, retenues: [11]))
        deplacement.attendre = { _ in withUnsafeCurrentTask { $0?.cancel() } }
        let envoi = deplacement
        let bilan = await Task { await envoi.deplacer([10, 11], vers: 2) }.value
        XCTAssertEqual(bilan.deplacees, [10])
        XCTAssertEqual(bilan.enRoute, [11])
        XCTAssertTrue(bilan.echouees.isEmpty)
        XCTAssertFalse(bilan.complet)
        XCTAssertEqual(bilan.restees, 0)
        _ = await Task { await envoi.deplacer([11], vers: 1) }.value
        XCTAssertTrue(envoi.disponible, "deux attentes interrompues ne coupent rien")
    }

    // MARK: - Pont de SkyLight et symboles

    /// Sur macOS 26.4 et plus, le pont est trouvé (classe, initialiseur, exécution) : un changement de
    /// SkyLight se voit ici avant de se voir chez l'utilisateur.
    func testPontSkyLight_trouveSurCeMacOS() throws {
        let version = OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0)
        try XCTSkipUnless(ProcessInfo.processInfo.isOperatingSystemAtLeast(version), "pont apparu avec macOS 26.4")
        let pont = PontSkyLight()
        XCTAssertTrue(pont.disponible, pont.indisponibilite ?? "")
        XCTAssertNil(pont.indisponibilite)
    }

    /// Le repli, la fonction interne cherchée dans la table des symboles de SkyLight, est trouvé lui aussi.
    func testFonctionInterneDuPont_trouveeSurCeMacOS() throws {
        let version = OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0)
        try XCTSkipUnless(ProcessInfo.processInfo.isOperatingSystemAtLeast(version), "pont apparu avec macOS 26.4")
        XCTAssertNotNil(ResolutionPont.fonctionInterne())
    }

    /// Un symbole cherché dans la table de son image chargée : la même adresse que celle de l'éditeur de
    /// liens.
    func testSymboleDUneImageChargee_memeAdresseQueDlsym() throws {
        let attendu = try XCTUnwrap(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "topdock_essai_symbole_local"))
        XCTAssertEqual(
            SymboleLocal.chercher("_topdock_essai_symbole_local", dansImageDe: UnsafeRawPointer(attendu)),
            attendu
        )
        XCTAssertNil(SymboleLocal.chercher("_topdock_essai_symbole_absent", dansImageDe: UnsafeRawPointer(attendu)))
    }

    /// Le symbole cherché dans une image absente : rien, sans plantage.
    func testSymboleDansUneImageAbsente_nil() {
        XCTAssertNil(SymboleLocal.chercher("_rien", dansImage: "/ImageQuiNExistePas"))
    }

    // MARK: - Zones des pastilles visées

    func testZoneBureau_duHautDeLEcranJusquA10ptSousLaPastille() {
        let pastille = CGRect(x: 100, y: 4, width: 60, height: 22)
        XCTAssertEqual(
            ChoixCible.zoneBureau(pastille, hautEcran: 0),
            CGRect(x: 100, y: 0, width: 60, height: 36)
        )
    }

    /// L'écart entre deux pastilles où envoyer se partage en son milieu ; celui qui borde une pastille sans envoi
    /// (`nil` : celle d'origine, l'étagère) ne vise rien.
    func testJointives_lEcartEntreDeuxPastillesSePartage() {
        func zone(_ bureau: UInt64, _ debut: CGFloat, _ fin: CGFloat) -> GeometrieGeste.ZoneBureau {
            .init(barre: "A", bureau: bureau, zone: CGRect(x: debut, y: 0, width: fin - debut, height: 40))
        }
        let zones = [zone(1, 0, 50), nil, zone(3, 110, 150), zone(4, 156, 200), zone(5, 220, 260), nil]
        XCTAssertEqual(
            ChoixCible.jointives(zones),
            [zone(1, 0, 50), zone(3, 110, 153), zone(4, 153, 210), zone(5, 210, 260)]
        )
        XCTAssertEqual(ChoixCible.jointives([]), [])
        let chevauchees = [zone(1, 0, 50), zone(2, 40, 90)]
        XCTAssertEqual(ChoixCible.jointives(chevauchees), chevauchees, "sans écart, rien ne change")
    }

    func testBureauSous_pasDansLaPastilleDOrigine() {
        let origine = CGRect(x: 0, y: 0, width: 100, height: 30)
        var geometrie = GeometrieGeste(pastille: origine, cibles: [], logos: [])
        geometrie.bureaux = [
            .init(barre: "A", bureau: 2, zone: CGRect(x: 90, y: 0, width: 60, height: 40)),
            .init(barre: "A", bureau: 3, zone: CGRect(x: 150, y: 0, width: 60, height: 40)),
        ]
        XCTAssertNil(geometrie.bureau(sous: CGPoint(x: 95, y: 10)), "encore dans la pastille d'origine")
        XCTAssertEqual(geometrie.bureau(sous: CGPoint(x: 120, y: 10))?.bureau, 2)
        XCTAssertEqual(geometrie.bureau(sous: CGPoint(x: 150, y: 40))?.bureau, 3, "bord gauche et bas compris")
        XCTAssertNil(geometrie.bureau(sous: CGPoint(x: 210, y: 10)), "bord droit exclu")
        XCTAssertNil(geometrie.bureau(sous: CGPoint(x: 120, y: 41)))
    }
}

/// Symbole C exporté par l'image des tests, cherché par `SymboleLocal`.
@_cdecl("topdock_essai_symbole_local")
public func topdockEssaiSymboleLocal() -> Int32 {
    42
}

private final class Compteur: @unchecked Sendable {
    private let verrou = NSLock()
    private var _valeur = 0

    var valeur: Int {
        verrou.withLock { _valeur }
    }

    func ajouter() {
        verrou.withLock { _valeur += 1 }
    }
}
