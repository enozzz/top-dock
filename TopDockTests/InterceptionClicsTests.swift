import XCTest
@testable import TopDock

/// Décision d'avaler un clic, coupure par macOS et filet, sans CGEventTap réel.
final class FiltreClicsTests: XCTestCase {
    /// Numéro de la fenêtre d'une barre.
    private let barre = 42

    private func filtre() -> FiltreClics {
        var filtre = FiltreClics()
        filtre.zones = ZonesClic(
            cadres: [CGRect(x: 100, y: 0, width: 50, height: 24), CGRect(x: 150, y: 0, width: 50, height: 24)],
            fenetres: [barre]
        )
        return filtre
    }

    /// Événement sur la fenêtre d'une barre, sauf `fenetre` (décrite par `sous`).
    private func avaler(
        _ filtre: inout FiltreClics,
        _ evenement: EvenementClic,
        _ x: CGFloat,
        _ y: CGFloat,
        fenetre: Int? = nil,
        sous: FenetreSous = .autre("Dock, couche 20")
    ) -> Bool {
        filtre.avaler(evenement, en: CGPoint(x: x, y: y), fenetre: fenetre ?? barre) { _ in sous }
    }

    func testAppuiDansUneZone_avaleAvecSonRelachement() {
        var filtre = filtre()
        XCTAssertTrue(avaler(&filtre, .appui(.gauche), 120, 12))
        XCTAssertTrue(avaler(&filtre, .relache(.gauche), 400, 300), "relâché ailleurs : avalé aussi")
        XCTAssertFalse(avaler(&filtre, .relache(.gauche), 120, 12), "un seul relâchement par appui")
        XCTAssertEqual(
            filtre.dernierAppui,
            AppuiVu(point: CGPoint(x: 120, y: 12), fenetre: barre, sous: .notre, avale: true)
        )
    }

    func testAppuiHorsDesZones_laissePasser() {
        var filtre = filtre()
        XCTAssertFalse(avaler(&filtre, .appui(.gauche), 99, 12))
        XCTAssertFalse(avaler(&filtre, .appui(.gauche), 200, 12), "bord droit exclu")
        XCTAssertFalse(avaler(&filtre, .appui(.gauche), 120, 24), "sous la barre")
        XCTAssertFalse(avaler(&filtre, .relache(.gauche), 120, 12))
        XCTAssertNil(filtre.dernierAppui, "seuls les appuis dans une zone sont notés")
    }

    func testBordHautDeLEcran_compris() {
        var filtre = filtre()
        XCTAssertTrue(avaler(&filtre, .appui(.gauche), 120, 0))
        XCTAssertTrue(avaler(&filtre, .relache(.gauche), 120, 0))
        XCTAssertTrue(avaler(&filtre, .appui(.droit), 150, 0), "entre deux pastilles : pas de trou")
    }

    func testAppuiSurUneAutreFenetre_laissePasser() {
        var filtre = filtre()
        // Mission Control, capture d'écran, menu d'une autre app : au-dessus de la barre.
        XCTAssertFalse(avaler(&filtre, .appui(.gauche), 120, 0, fenetre: 7))
        XCTAssertFalse(avaler(&filtre, .relache(.gauche), 120, 0, fenetre: 7))
        XCTAssertEqual(
            filtre.dernierAppui,
            AppuiVu(point: CGPoint(x: 120, y: 0), fenetre: 7, sous: .autre("Dock, couche 20"), avale: false)
        )
    }

    func testAppuiSurLaBarreDeMenus_avale() {
        var filtre = filtre()
        // Repli : tout en haut, macOS peut voir la barre de menus sous la souris plutôt que la nôtre.
        XCTAssertTrue(avaler(&filtre, .appui(.gauche), 120, 0, fenetre: 3, sous: .barreDeMenus))
        XCTAssertFalse(avaler(&filtre, .appui(.gauche), 120, 0, fenetre: 0, sous: .inconnue), "aucune fenêtre trouvée")
    }

    func testBoutonsIndependants() {
        var filtre = filtre()
        XCTAssertTrue(avaler(&filtre, .appui(.droit), 120, 12))
        XCTAssertFalse(avaler(&filtre, .relache(.gauche), 120, 12))
        XCTAssertTrue(avaler(&filtre, .relache(.droit), 120, 12))
    }

    func testAppuiLaissePasse_oublieUnRelachementManque() {
        var filtre = filtre()
        XCTAssertTrue(avaler(&filtre, .appui(.gauche), 120, 12))
        // Relâchement jamais vu (interception coupée), puis un clic ailleurs : rien n'est avalé.
        XCTAssertFalse(avaler(&filtre, .appui(.gauche), 900, 500))
        XCTAssertFalse(avaler(&filtre, .relache(.gauche), 900, 500))
    }

    func testZonesVidees_leRelachementDroitRevientAuMenu() {
        var filtre = filtre()
        XCTAssertTrue(avaler(&filtre, .appui(.droit), 120, 12))
        // Le menu contextuel s'ouvre : plus de zone, il doit recevoir le relâchement.
        filtre.zones = .aucune
        XCTAssertFalse(avaler(&filtre, .relache(.droit), 120, 12))
    }

    func testSansZone_rienNEstAvale() {
        var filtre = FiltreClics()
        XCTAssertFalse(avaler(&filtre, .appui(.gauche), 120, 0))
    }

    func testTypesDeMacOS() {
        XCTAssertEqual(EvenementClic(.leftMouseDown), .appui(.gauche))
        XCTAssertEqual(EvenementClic(.leftMouseUp), .relache(.gauche))
        XCTAssertEqual(EvenementClic(.rightMouseDown), .appui(.droit))
        XCTAssertEqual(EvenementClic(.rightMouseUp), .relache(.droit))
        XCTAssertNil(EvenementClic(.mouseMoved))
    }

    func testBarreDeMenusDeMacOS() {
        XCTAssertTrue(PortCGEventTap.estBarreDeMenus(couche: 24, proprietaire: "Window Server"))
        XCTAssertTrue(PortCGEventTap.estBarreDeMenus(couche: 25, proprietaire: "Window Server"))
        XCTAssertFalse(PortCGEventTap.estBarreDeMenus(couche: 20, proprietaire: "Dock"))
        XCTAssertFalse(PortCGEventTap.estBarreDeMenus(couche: 24, proprietaire: "screencaptureui"))
    }
}

/// Clics rendus par le fil de l'interception.
private final class ClicsRecus: @unchecked Sendable {
    private let verrou = NSLock()
    private var _clics: [ClicIntercepte] = []

    var clics: [ClicIntercepte] {
        verrou.withLock { _clics }
    }

    func ajouter(_ clic: ClicIntercepte) {
        verrou.withLock { _clics.append(clic) }
    }
}

final class EtatInterceptionTests: XCTestCase {
    private let zones = ZonesClic(cadres: [CGRect(x: 0, y: 0, width: 100, height: 24)], fenetres: [42])

    /// Le bouton du milieu est avalé et rendu ; un bouton latéral (« Précédent ») passe, sans rien fermer.
    func testBoutonDuMilieuSeul_lesBoutonsLaterauxPassent() {
        let recus = ClicsRecus()
        let etat = EtatInterception { recus.ajouter($0) }
        etat.zones = zones
        let point = CGPoint(x: 10, y: 0)
        XCTAssertFalse(etat.traiter(.otherMouseDown, en: point, fenetre: 42, numeroBouton: 3))
        XCTAssertFalse(etat.traiter(.otherMouseUp, en: point, fenetre: 42, numeroBouton: 3))
        XCTAssertTrue(recus.clics.isEmpty)
        XCTAssertTrue(etat.traiter(.otherMouseDown, en: point, fenetre: 42, numeroBouton: 2))
        XCTAssertEqual(recus.clics, [ClicIntercepte(bouton: .milieu, point: point)])
    }

    func testAppuiAvale_renduSansAttendre() {
        let recus = ClicsRecus()
        let etat = EtatInterception { recus.ajouter($0) }
        etat.zones = zones
        XCTAssertTrue(etat.traiter(.leftMouseDown, en: CGPoint(x: 10, y: 0), fenetre: 42))
        XCTAssertTrue(etat.traiter(.leftMouseUp, en: CGPoint(x: 10, y: 0), fenetre: 42))
        XCTAssertFalse(etat.traiter(.rightMouseDown, en: CGPoint(x: 10, y: 50), fenetre: 42))
        XCTAssertFalse(etat.traiter(.mouseMoved, en: CGPoint(x: 10, y: 0), fenetre: 42))
        // Le relâchement aussi (glisser-déposer dans la barre).
        XCTAssertEqual(recus.clics, [
            ClicIntercepte(bouton: .gauche, point: CGPoint(x: 10, y: 0)),
            ClicIntercepte(bouton: .gauche, point: CGPoint(x: 10, y: 0), phase: .relache),
        ])
    }

    func testCtrlClic_valeClicDroitEtSonRelachementEstAvale() {
        let recus = ClicsRecus()
        let etat = EtatInterception { recus.ajouter($0) }
        etat.zones = zones
        XCTAssertTrue(etat.traiter(.leftMouseDown, en: CGPoint(x: 10, y: 5), fenetre: 42, controle: true))
        XCTAssertTrue(etat.traiter(.leftMouseUp, en: CGPoint(x: 10, y: 5), fenetre: 42))
        XCTAssertEqual(recus.clics, [
            ClicIntercepte(bouton: .droit, point: CGPoint(x: 10, y: 5)),
            // Rendu tel quel : aucun glisser-déposer n'attend un clic droit, il est ignoré.
            ClicIntercepte(bouton: .gauche, point: CGPoint(x: 10, y: 5), phase: .relache),
        ])
    }

    /// Appui dans un passage (sous la barre, aperçus ouverts) : jamais avalé, ni son relâchement, mais signalé ;
    /// une zone qui le recouvre (pastille étendue) l'emporte.
    func testAppuiDansUnPassage_laissePasseEtSignale() {
        let recus = ClicsRecus()
        let etat = EtatInterception { recus.ajouter($0) }
        var zones = zones
        zones.passages = [CGRect(x: 0, y: 24, width: 300, height: 40)]
        etat.zones = zones
        XCTAssertFalse(etat.traiter(.leftMouseDown, en: CGPoint(x: 200, y: 30), fenetre: 9))
        XCTAssertFalse(etat.traiter(.leftMouseDragged, en: CGPoint(x: 220, y: 300), fenetre: 9))
        XCTAssertFalse(etat.traiter(.leftMouseUp, en: CGPoint(x: 220, y: 300), fenetre: 9))
        XCTAssertFalse(etat.traiter(.rightMouseDown, en: CGPoint(x: 250, y: 60), fenetre: 42), "même sur la barre")
        XCTAssertFalse(etat.traiter(.leftMouseDown, en: CGPoint(x: 200, y: 70), fenetre: 9), "sous le passage")
        XCTAssertEqual(recus.clics, [
            ClicIntercepte(bouton: .gauche, point: CGPoint(x: 200, y: 30), phase: .passage),
            ClicIntercepte(bouton: .droit, point: CGPoint(x: 250, y: 60), phase: .passage),
        ])
        zones.cadres.append(CGRect(x: 180, y: 24, width: 40, height: 20))
        XCTAssertTrue(zones.contient(CGPoint(x: 200, y: 30)))
        XCTAssertFalse(zones.traverse(CGPoint(x: 200, y: 30)), "la pastille étendue reste une pastille")
        XCTAssertTrue(zones.traverse(CGPoint(x: 100, y: 30)))
    }

    func testAutreFenetre_decriteEtLaisseePasser() {
        let recus = ClicsRecus()
        let etat = EtatInterception(
            decrire: { numero, _, _ in .autre("fenêtre \(numero)") },
            rappel: { recus.ajouter($0) }
        )
        etat.zones = zones
        XCTAssertFalse(etat.traiter(.leftMouseDown, en: CGPoint(x: 10, y: 0), fenetre: 9))
        XCTAssertTrue(recus.clics.isEmpty)
        XCTAssertEqual(
            etat.dernierAppui?.description,
            "x 10.0 y 0.0, fenêtre 9 (autre : fenêtre 9), laissé passer"
        )
    }

    func testCoupureParMacOS_relanceeAussitot() {
        let etat = EtatInterception { _ in }
        let port = PortFactice()
        etat.port = port
        port.actif = false
        XCTAssertFalse(etat.traiter(.tapDisabledByTimeout, en: .zero, fenetre: 0))
        XCTAssertEqual(port.activations, 1)
        XCTAssertTrue(port.actif)
        port.actif = false
        XCTAssertFalse(etat.traiter(.tapDisabledByUserInput, en: .zero, fenetre: 0))
        XCTAssertEqual(port.activations, 2)
    }
}

/// Le fil d'un port se termine à sa fermeture (vrai port Mach, sans Accessibilité).
final class FilPortTests: XCTestCase {
    private final class Retenu {}

    func testFermeture_leFilSeTermineEtRelacheCeQuIlRetient() throws {
        let port = try XCTUnwrap(CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil))
        weak var faible: Retenu?
        var fil: FilPort?
        do {
            let retenu = Retenu()
            faible = retenu
            fil = FilPort(port: port, retenu: retenu)
        }
        let enMarche = try XCTUnwrap(fil)
        XCTAssertFalse(enMarche.attendreFin(0.05), "le fil tourne tant que le port est ouvert")
        XCTAssertNotNil(faible, "retenu par le fil")
        enMarche.fermer()
        XCTAssertTrue(enMarche.attendreFin(1), "plus de fil après la fermeture (pause, veille)")
        fil = nil
        for _ in 0 ..< 100 where faible != nil {
            Thread.sleep(forTimeInterval: 0.01)
        }
        XCTAssertNil(faible, "relâché à la fin du fil")
    }
}

@MainActor
final class InterceptionCGEventTapTests: XCTestCase {
    private var ports: [PortFactice] = []
    private var etats: [EtatInterception] = []
    private var autorise = true

    private func interception() -> InterceptionCGEventTap {
        let interception = InterceptionCGEventTap(
            autorise: { [unowned self] in autorise },
            decrire: { _, _, _ in .autre("?") },
            creerPort: { [unowned self] etat in
                let port = PortFactice()
                ports.append(port)
                etats.append(etat)
                return port
            }
        )
        addTeardownBlock { @MainActor in interception.arreter() }
        return interception
    }

    private let zones = ZonesClic(cadres: [CGRect(x: 0, y: 0, width: 100, height: 24)], fenetres: [1])

    func testSansAccessibilite_rienNEstIntercepte() {
        autorise = false
        let interception = interception()
        interception.demarrer()
        XCTAssertFalse(interception.active, "les fenêtres des barres gardent leurs clics")
        XCTAssertTrue(ports.isEmpty)
        XCTAssertTrue(interception.filetEnMarche, "le filet attend l'Accessibilité")
        // Accessibilité accordée en route : installée au passage suivant du filet.
        autorise = true
        interception.verifier()
        XCTAssertTrue(interception.active)
        XCTAssertEqual(ports.count, 1)
    }

    func testAccessibiliteRetiree_lInterceptionEstRetiree() throws {
        let interception = interception()
        interception.demarrer()
        autorise = false
        interception.verifier()
        XCTAssertEqual(try XCTUnwrap(ports.first).fermetures, 1)
        XCTAssertFalse(interception.active, "les fenêtres des barres reprennent les clics")
        autorise = true
        interception.verifier()
        XCTAssertEqual(ports.count, 2)
        XCTAssertTrue(interception.active)
    }

    func testFilet_relanceUneInterceptionCoupee() throws {
        let interception = interception()
        interception.demarrer()
        let port = try XCTUnwrap(ports.first)
        port.actif = false
        XCTAssertFalse(interception.active, "coupée : les fenêtres reprennent les clics en attendant")
        interception.verifier()
        XCTAssertEqual(port.activations, 1)
        XCTAssertTrue(interception.active)
        interception.verifier()
        XCTAssertEqual(port.activations, 1, "rien à faire si elle marche")
        XCTAssertEqual(ports.count, 1, "jamais deux interceptions")
    }

    /// macOS refuse le tap malgré l'Accessibilité : les essais s'espacent (1, 3, 7… tours du filet), puis
    /// une installation réussie remet le rythme normal.
    func testInstallationRefusee_essaisDePlusEnPlusEspaces() {
        var refuse = true
        var crees = 0
        let interception = InterceptionCGEventTap(
            autorise: { true },
            decrire: { _, _, _ in .autre("?") },
            creerPort: { _ in
                crees += 1
                return refuse ? nil : PortFactice()
            }
        )
        addTeardownBlock { @MainActor in interception.arreter() }
        interception.demarrer()
        XCTAssertEqual(crees, 1)
        for _ in 0 ..< 14 {
            interception.verifier()
        }
        XCTAssertEqual(crees, 4, "essais aux tours 2, 6 et 14 seulement")
        refuse = false
        // Quinze tours passés, l'essai suivant réussit.
        for _ in 0 ..< 16 {
            interception.verifier()
        }
        XCTAssertTrue(interception.active)
        XCTAssertEqual(crees, 5)
    }

    func testFilet_portInvalide_remplaceParUneInterceptionNeuve() throws {
        let interception = interception()
        interception.demarrer()
        let port = try XCTUnwrap(ports.first)
        port.invalide = true
        port.actif = false
        interception.verifier()
        XCTAssertEqual(port.fermetures, 1, "l'ancien port est retiré")
        XCTAssertEqual(ports.count, 2)
        XCTAssertTrue(interception.active)
    }

    /// Un clic avalé par une interception retirée depuis, livré après coup, ne va pas aux barres.
    func testClicDUneInterceptionRetiree_jete() throws {
        let interception = interception()
        var recus: [ClicIntercepte] = []
        interception.clic = { recus.append($0) }
        interception.demarrer()
        interception.definirZones(zones)
        let ancien = try XCTUnwrap(etats.first)
        XCTAssertTrue(ancien.traiter(.leftMouseDown, en: CGPoint(x: 10, y: 5), fenetre: 1))
        interception.arreter()
        interception.demarrer()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(recus.isEmpty, "livré après le retrait : jeté")
        let neuf = try XCTUnwrap(etats.last)
        _ = neuf.traiter(.leftMouseUp, en: CGPoint(x: 10, y: 5), fenetre: 1)
        XCTAssertTrue(neuf.traiter(.leftMouseDown, en: CGPoint(x: 10, y: 5), fenetre: 1))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(recus.count, 1, "la nouvelle interception livre")
    }

    func testArret_fermeLePortEtLeFilet() throws {
        let interception = interception()
        interception.demarrer()
        interception.demarrer()
        XCTAssertEqual(ports.count, 1)
        interception.arreter()
        XCTAssertEqual(try XCTUnwrap(ports.first).fermetures, 1)
        XCTAssertFalse(interception.active)
        XCTAssertFalse(interception.filetEnMarche)
        // Reprise : une nouvelle interception, sans relâchement attendu de l'ancienne.
        interception.demarrer()
        XCTAssertEqual(ports.count, 2)
        XCTAssertTrue(interception.active)
    }

    func testZones_transmisesAuFilEtGardeesPourLaProchaineInstallation() throws {
        let interception = interception()
        interception.definirZones(zones)
        interception.demarrer()
        XCTAssertEqual(try XCTUnwrap(etats.first).zones, zones)
        let autres = ZonesClic(cadres: [CGRect(x: 200, y: 0, width: 40, height: 24)], fenetres: [1])
        interception.definirZones(autres)
        XCTAssertEqual(try XCTUnwrap(etats.first).zones, autres)
        interception.arreter()
        interception.demarrer()
        XCTAssertEqual(try XCTUnwrap(etats.last).zones, autres)
    }

    func testClicRenduSurLeFilPrincipal() async throws {
        let interception = interception()
        var recus: [ClicIntercepte] = []
        interception.clic = { recus.append($0) }
        interception.definirZones(zones)
        interception.demarrer()
        let etat = try XCTUnwrap(etats.first)
        // Sur le fil de l'interception : réponse immédiate, le clic arrive ensuite sur le fil principal.
        let avale = await Task.detached { etat.traiter(.leftMouseDown, en: CGPoint(x: 5, y: 0), fenetre: 1) }.value
        XCTAssertTrue(avale)
        await attendreQue("clic reçu") { !recus.isEmpty }
        XCTAssertEqual(recus, [ClicIntercepte(bouton: .gauche, point: CGPoint(x: 5, y: 0))])
        XCTAssertEqual(interception.dernierAppui?.avale, true)
    }
}
