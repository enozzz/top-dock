import XCTest
@testable import TopDock

@MainActor
final class GardePremierPlanTests: XCTestCase {
    private static let ecran = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private let preferences = Fabrique.description(5, pid: 99)
    private let mail = Fabrique.description(20, pid: 2)

    private var maintenant = Date(timeIntervalSince1970: 1000)
    private var affichees: [DescriptionFenetre] = []
    private var ouvertes: Set<CGWindowID> = [5]
    private var cle = false
    private var enVisite = false
    private var demandes: UInt64 = 0
    private var levees: [CGWindowID] = []
    private var ramenees: [CGWindowID] = []
    private var enAttente: [@MainActor () -> Void] = []
    private var delais: [TimeInterval] = []

    private func garde() -> GardePremierPlan {
        GardePremierPlan(GardePremierPlan.Dependances(
            mesFenetres: { [unowned self] in ouvertes },
            fenetres: { [unowned self] in affichees },
            ecrans: { [Self.ecran] },
            monPid: 99,
            estCle: { [unowned self] _ in cle },
            enVisite: { [unowned self] in enVisite },
            demandes: { [unowned self] in demandes },
            lever: { [unowned self] id in
                levees.append(id)
                affichees = affichees.filter { $0.id == id } + affichees.filter { $0.id != id }
            },
            ramener: { [unowned self] in ramenees.append($0) },
            horloge: { [unowned self] in maintenant },
            apres: { [unowned self] delai, action in
                delais.append(delai)
                enAttente.append(action)
            }
        ))
    }

    /// Les Préférences devant Mail sur le bureau, puis le bureau quitté et retrouvé, Mail devant.
    private func allerRetour(_ garde: GardePremierPlan) {
        affichees = [preferences, mail]
        garde.relever()
        affichees = [Fabrique.description(30, pid: 3)]
        garde.relever()
        affichees = [mail, preferences]
        cle = false
    }

    func testRetourSurLeBureau_remetLesPreferencesDevantSansPrendreLeClavier() {
        let garde = garde()
        allerRetour(garde)
        garde.relever()
        XCTAssertEqual(levees, [5], "Mail a gardé le clavier : il continue de recevoir la frappe")
        XCTAssertEqual(ramenees, [])
        XCTAssertEqual(delais, GardePremierPlan.relectures)
    }

    func testRetourSurLeBureau_rendLeClavierAuxPreferencesQuiLAvaient() {
        let garde = garde()
        cle = true
        allerRetour(garde)
        garde.relever()
        XCTAssertEqual(ramenees, [5])
        garde.relever()
        XCTAssertEqual(ramenees, [5], "une seule fois : un second appel bloquerait l'activation en cours")
    }

    func testBureauMontreAuSurvol_lesPreferencesNePrennentPasLeClavier() {
        let garde = garde()
        cle = true
        allerRetour(garde)
        enVisite = true
        garde.relever()
        XCTAssertEqual(ramenees, [], "on écrit dans une autre app, on ne fait que regarder ce bureau")
        XCTAssertEqual(levees, [5])
    }

    func testAppLeveeApresLArrivee_lesPreferencesRepassentDevant() {
        let garde = garde()
        allerRetour(garde)
        affichees = [preferences, mail]
        garde.relever()
        XCTAssertEqual(levees, [])
        affichees = [mail, preferences]
        maintenant += GardePremierPlan.dureeRetour / 2
        enAttente.forEach { $0() }
        XCTAssertEqual(levees, [5])
    }

    func testPreferencesDerriere_enPartant_restentDerriere() {
        let garde = garde()
        affichees = [mail, preferences]
        garde.relever()
        affichees = [Fabrique.description(30, pid: 3)]
        garde.relever()
        affichees = [mail, preferences]
        garde.relever()
        XCTAssertEqual(levees, [])
    }

    func testFenetreChoisieSurLaBarre_lEmporteSurLesPreferences() {
        let garde = garde()
        allerRetour(garde)
        demandes += 1
        garde.relever()
        XCTAssertEqual(levees, [], "clic sur le logo d'une fenêtre de ce bureau")
    }

    func testDemandeApresLArrivee_coupeLeRetour() {
        let garde = garde()
        allerRetour(garde)
        garde.relever()
        levees = []
        affichees = [mail, preferences]
        demandes += 1
        garde.relever()
        XCTAssertEqual(levees, [], "le logo cliqué agit un peu après l'arrivée")
    }

    func testApresLeRetour_uneAppChoisieResteDevant() {
        let garde = garde()
        allerRetour(garde)
        garde.relever()
        levees = []
        maintenant += GardePremierPlan.dureeRetour
        affichees = [mail, preferences]
        garde.relever()
        XCTAssertEqual(levees, [], "un clic sur Mail, ensuite, reste le choix de l'utilisateur")
    }

    func testFenetreSurUnAutreEcran_neCompteQueSonEcran() {
        let autreEcran = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let ailleurs = DescriptionFenetre(
            id: 40,
            pid: 4,
            couche: 0,
            cadre: CGRect(x: -1500, y: 200, width: 400, height: 300),
            opacite: 1
        )
        XCTAssertTrue(GardePremierPlan.estDevant(
            preferences,
            parmi: [ailleurs, preferences],
            ecrans: [Self.ecran, autreEcran]
        ))
    }

    func testFenetreFermee_oubliee() {
        let garde = garde()
        affichees = [preferences, mail]
        garde.relever()
        ouvertes = []
        garde.relever()
        ouvertes = [5]
        affichees = [mail, preferences]
        garde.relever()
        XCTAssertEqual(levees, [])
    }
}
