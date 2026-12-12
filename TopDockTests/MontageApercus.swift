import XCTest
@testable import TopDock

/// Barres et aperçus reliés à des doublures (écrans factices loin de l'écran réel).
@MainActor
final class MontageApercus {
    let ecranA = Fabrique.ecran("A", x: 50000)
    let ecranB = Fabrique.ecran("B", x: 60000)
    let espaces = EspacesFactices(ecrans: [
        Fabrique.bureaux("A", [1, 2, 3], actif: 1),
        Fabrique.bureaux("B", [7, 8], actif: 7),
    ])
    let ecrans: EcransFactices
    let bascule = BasculeFactice()
    let index = IndexFactice()
    let fenetres = FenetresFactices()
    let actions = ActionsFactices()
    let captureur = CaptureurFactice()
    let horloge = HorlogeFactice()
    let captures: CapturesEnCache
    let interception: InterceptionFactice?
    let barres: BarresController
    var autorise = true
    /// Délais demandés aux aperçus (dans l'ordre).
    private(set) var attentes: [Duration] = []

    /// Bureau 2 de A : deux fenêtres de « app » (10, 11) et une d'« autre » (12) ; bureau 3 : une de
    /// « app » (30) ; bureau 8 de B : une de « app » (80).
    /// `attente` : délais pilotés à la main (filet de la souris et aperçus) ; sinon, en temps réel. `sourisPassage` :
    /// mouvements de la souris entre la barre et les aperçus (sans lui, seul le filet la voit).
    init(
        interception: InterceptionFactice? = nil,
        attente: AttenteFactice? = nil,
        groupes: ServiceGroupes? = nil,
        depot: DependancesDepot? = nil,
        sourisPassage: SourisMouvements? = nil
    ) {
        self.interception = interception
        ecrans = EcransFactices(ecrans: [ecranA, ecranB])
        Self.remplir(index: index, fenetres: fenetres, captureur: captureur)
        var autoriseLu: (() -> Bool)?
        let horloge = horloge
        captures = CapturesEnCache(
            captureur: captureur,
            autorise: { autoriseLu?() ?? false },
            horloge: { horloge.maintenant }
        )
        var dependances = DependancesBarres(
            miseEnPage: MiseEnPageFactice(),
            bascule: bascule,
            index: index,
            apparence: ApparenceFactice(),
            espaces: espaces,
            ecrans: ecrans,
            fenetres: fenetres,
            actions: actions,
            focaliseur: Focaliseur(
                espaces: espaces,
                fenetres: fenetres,
                actions: actions,
                accessibilite: AccessibiliteFactice(),
                monPid: 99
            ),
            interception: interception,
            rattachement: RattachementFactice(),
            captures: captures
        )
        if let attente {
            dependances.attendre = { try await attente.attendre($0) }
        }
        dependances.groupes = groupes
        dependances.depot = depot
        // Jamais la vraie souris.
        dependances.sourisLoupe = nil
        dependances.sourisPassage = sourisPassage
        barres = BarresController(dependances: dependances)
        autoriseLu = { [weak self] in self?.autorise ?? false }
        brancherApercus(attente: attente)
        var reglages = Reglages.standard
        reglages.delaiApercus = 0
        barres.reglages = reglages
        barres.afficher()
    }

    /// Attente et horloge injectées dans les aperçus : les délais demandés sont notés.
    private func brancherApercus(attente: AttenteFactice?) {
        guard var dependances = barres.dependancesApercus() else { return }
        let horloge = horloge
        dependances.attendre = { [weak self] duree in
            self?.attentes.append(duree)
            if let attente {
                try await attente.attendre(duree)
            } else {
                try await Task.sleep(for: duree)
            }
        }
        dependances.maintenant = { horloge.maintenant }
        barres.brancherApercus(dependances)
    }

    /// Fenêtres des bureaux, leurs descriptions et leurs images.
    private static func remplir(index: IndexFactice, fenetres: FenetresFactices, captureur: CaptureurFactice) {
        let app = { (id: CGWindowID, pid: pid_t, bundle: String) in Fenetre(id: id, pid: pid, bundle: bundle) }
        index.fenetresParBureau = [
            2: [app(10, 1, "app"), app(12, 2, "autre"), app(11, 1, "app")],
            3: [app(30, 1, "app")],
            8: [app(80, 1, "app")],
        ]
        fenetres.descriptions = [
            Fabrique.description(10, pid: 1, cadre: CGRect(x: 50100, y: 100, width: 800, height: 500)),
            Fabrique.description(11, pid: 1, cadre: CGRect(x: 50200, y: 150, width: 400, height: 600)),
            Fabrique.description(12, pid: 2),
            Fabrique.description(30, pid: 1),
            Fabrique.description(80, pid: 1, cadre: CGRect(x: 60100, y: 100, width: 800, height: 500)),
        ]
        fenetres.titresConnus = [10: "Document 1", 11: ""]
        let image = CaptureurFactice.image()
        captureur.images = [10: image, 11: image, 12: image, 30: image, 80: image].compactMapValues { $0 }
    }

    var apercus: Apercus? {
        barres.apercus
    }

    /// Souris au milieu de la bande de la barre (la fenêtre, agrandie sous elle pour la pastille étendue
    /// au-dessus des aperçus, descend plus bas).
    func sourisSurLaBarre(_ identifiant: String = "A") throws {
        let barre = try XCTUnwrap(barres.barres[identifiant])
        ecrans.souris = CGPoint(x: barre.panel.frame.midX, y: barre.cadre.midY)
    }

    func sourisSurLePanneau() throws {
        let cadre = try XCTUnwrap(apercus?.panel.corps)
        ecrans.souris = CGPoint(x: cadre.midX, y: cadre.midY)
    }

    func sourisAilleurs() {
        ecrans.souris = CGPoint(x: -10000, y: -10000)
    }

    func regler(_ changement: (inout Reglages) -> Void) {
        var reglages = barres.reglages
        changement(&reglages)
        barres.reglages = reglages
    }

    /// Survol de la pastille du bureau 2, puis du logo de la fenêtre `fenetre`.
    func survolerLogo(_ fenetre: CGWindowID = 10, pastille: Int = 1, ecran: String = "A") throws {
        try sourisSurLaBarre(ecran)
        barres.entrer(identifiant: ecran, index: pastille)
        barres.survolerLogo(identifiant: ecran, index: pastille, fenetre: fenetre)
    }

    func quitterLogo(_ ecran: String = "A") {
        barres.survolerLogo(identifiant: ecran, index: nil, fenetre: nil)
    }

    /// Logo de la barre A pour un appel direct des aperçus.
    func logo(pastille: Int = 1, rang: Int = 0, haut: CGFloat? = nil) throws -> LogoSurvole {
        let barre = try XCTUnwrap(barres.barres["A"])
        return LogoSurvole(
            ecran: ecranA,
            contenu: barre.contenus[pastille],
            fenetre: barre.contenus[pastille].fenetres[rang],
            ancre: barre.panel.frame.midX,
            haut: haut ?? barre.panel.frame.minY,
            pont: barre.cadre.minY
        )
    }

    /// Attend la fin de la file des captures.
    func attendreCaptures(_ test: XCTestCase) {
        let attente = test.expectation(description: "captures")
        test.attendre(attente) { [captures] in !captures.occupee }
        test.wait(for: [attente], timeout: 10)
    }

    /// Attend la fin de la file des captures, depuis un test asynchrone (le fil principal reste libre).
    func finirCaptures() async throws {
        for _ in 0 ..< 2000 where captures.occupee {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(captures.occupee)
    }

    /// Attend qu'une condition devienne vraie.
    func attendre(_ test: XCTestCase, _ description: String, _ condition: @escaping @MainActor () -> Bool) {
        let attente = test.expectation(description: description)
        test.attendre(attente, condition)
        test.wait(for: [attente], timeout: 10)
    }
}

/// Réglage de portée donné aux deux genres de bureaux d'un coup (la plupart des essais n'en distinguent pas).
extension Reglages {
    var apercusQuoi: QuoiApercus {
        get { apercusCourant.quoi }
        set {
            apercusCourant.quoi = newValue
            apercusAutres.quoi = newValue
        }
    }

    var apercusOu: OuApercus {
        get { apercusCourant.ou }
        set {
            apercusCourant.ou = newValue
            apercusAutres.ou = newValue
        }
    }

    var apercusGroupes: ApercuDesGroupes {
        get { apercusCourant.groupes }
        set {
            apercusCourant.groupes = newValue
            apercusAutres.groupes = newValue
        }
    }

    var apercusIconesAlignees: Bool {
        get { apercusCourant.iconesAlignees }
        set {
            apercusCourant.iconesAlignees = newValue
            apercusAutres.iconesAlignees = newValue
        }
    }
}
