import ApplicationServices
import XCTest
@testable import TopDock

/// Sonde de la barre de menus tombée sur un élément de Top Dock lui-même.
final class SondeTopDockTests: XCTestCase {
    private let pid: pid_t = 42

    private func barre(_ barre: BarreDeTopDock) -> MaillonAX {
        MaillonAX(role: kAXMenuBarRole, barre: barre)
    }

    private let menu = MaillonAX(role: kAXMenuBarItemRole)

    /// Réglages de Top Dock au premier plan : la place libre de la barre de menus est le fond de sa barre
    /// d'app. Avant le correctif, elle comptait comme une icône : la sonde courait jusqu'à la barre de
    /// pastilles et la faisait reculer à chaque mesure (barre comprimée au maximum, collée à gauche).
    func testFondDeLaBarreDeMenusDeTopDock_pasUneIcone() {
        XCTAssertEqual(SondeTopDock.classer([barre(.principale)], pid: pid, auPremierPlan: true), .element(pid))
        XCTAssertEqual(
            SondeTopDock.classer([barre(.inconnue)], pid: pid, auPremierPlan: true),
            .element(pid),
            "barre non reconnue, Top Dock au premier plan : son fond"
        )
    }

    func testMenuDeTopDock_unMenuPasUneIcone() {
        XCTAssertEqual(SondeTopDock.classer([menu, barre(.principale)], pid: pid, auPremierPlan: true), .menu(pid))
        XCTAssertEqual(SondeTopDock.classer([menu, barre(.inconnue)], pid: pid, auPremierPlan: true), .menu(pid))
        let titre = MaillonAX(role: kAXStaticTextRole)
        XCTAssertEqual(SondeTopDock.classer([titre, menu], pid: pid, auPremierPlan: true), .menu(pid), "chaîne coupée")
    }

    /// L'icône de Top Dock reste une icône comme les autres, qu'il soit au
    /// premier plan ou non.
    func testIconeDeTopDock_resteUneIcone() {
        let bouton = MaillonAX(role: kAXButtonRole)
        let extra = MaillonAX(role: kAXMenuBarItemRole, sousRole: "AXMenuExtra")
        for devant in [false, true] {
            XCTAssertEqual(SondeTopDock.classer([extra], pid: pid, auPremierPlan: devant), .icone)
            XCTAssertEqual(
                SondeTopDock.classer([bouton, extra, barre(.icones)], pid: pid, auPremierPlan: devant),
                .icone
            )
            XCTAssertEqual(SondeTopDock.classer([bouton, barre(.icones)], pid: pid, auPremierPlan: devant), .icone)
        }
        XCTAssertEqual(SondeTopDock.classer([bouton, menu, barre(.inconnue)], pid: pid, auPremierPlan: false), .icone)
        XCTAssertEqual(SondeTopDock.classer([bouton, menu], pid: pid, auPremierPlan: false), .icone)
    }

    func testFenetreDeTopDock_cacheCeQuiEstDessous() {
        let calque = MaillonAX(role: kAXGroupRole)
        let fenetre = MaillonAX(role: kAXWindowRole)
        for devant in [false, true] {
            XCTAssertEqual(SondeTopDock.classer([calque, fenetre], pid: pid, auPremierPlan: devant), .notrePanneau)
            XCTAssertEqual(SondeTopDock.classer([calque], pid: pid, auPremierPlan: devant), .notrePanneau)
            XCTAssertEqual(SondeTopDock.classer([], pid: pid, auPremierPlan: devant), .notrePanneau)
        }
    }
}

/// Défaut corrigé, de bout en bout : réglages de Top Dock (ou d'une app sans Dock) au premier plan.
@MainActor
final class ReglagesAuPremierPlanTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)
    private let petit = Fabrique.ecran("PETIT", x: 2560, largeur: 1920)
    private let topDock: pid_t = 99

    private func menus(_ largeur: CGFloat) -> [CGRect] {
        [CGRect(x: 10, y: 0, width: 34, height: 24), CGRect(x: 44, y: 0, width: largeur - 44, height: 24)]
    }

    /// Safari au premier plan, la barre posée ; puis `passerDevant` (réglages de Top Dock ouverts) et huit
    /// mesures complètes, la barre reposée après chacune. Rend la place d'avant, les places d'après (`nil` :
    /// barre cachée) et le service.
    private struct Issue {
        var avant: CGFloat?
        var apres: [CGFloat?]
        var service: MiseEnPage
    }

    private func scenario(
        _ passerDevant: (AccessibiliteFactice) -> Void,
        puis: ((AccessibiliteFactice) -> Void)? = nil
    ) -> Issue {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(150)
        accessibilite.menus[topDock] = menus(150)
        accessibilite.icones = 1900 ... 2560
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
        service.pidTopDock = topDock
        var barre = CGRect.zero
        accessibilite.nosFenetres = { [barre.minX ... barre.maxX] }
        service.cadresBarres = { [barre] }
        func mesurerEtDisposer() -> CGFloat? {
            service.mesurerTout()
            for _ in 0 ..< 5 where service.icones.incomplete {
                service.mesurerIcones()
            }
            let place = service.place(pour: grand)
            guard let disposition = ParametresMiseEnPage.standard.disposer(logos: [3, 2, 4], place: place)
            else {
                return nil
            }
            barre = CGRect(x: disposition.x, y: 0, width: disposition.largeur, height: 24)
            return disposition.x
        }
        let avant = mesurerEtDisposer()
        passerDevant(accessibilite)
        if let puis {
            _ = mesurerEtDisposer()
            puis(accessibilite)
        }
        let apres = (0 ..< 8).map { _ in mesurerEtDisposer() }
        return Issue(avant: avant, apres: apres, service: service)
    }

    /// La place libre de la barre de menus est alors le fond de la barre d'app de Top Dock ; prise pour une
    /// icône, la sonde courait jusqu'à la barre de pastilles, supposait des icônes dessous et la faisait
    /// reculer : comprimée au maximum, collée à gauche (x = 211 au lieu de 913), puis cachée. La barre doit
    /// garder sa place, mesure après mesure.
    func testReglagesDeTopDockAuPremierPlan_barreGardeSaPlace() {
        let issue = scenario { accessibilite in
            accessibilite.appDevant = AppInfo(pid: topDock, nom: "Top Dock")
            accessibilite.fondDeTopDock = (0 ... 2560, topDock)
        }
        XCTAssertNotNil(issue.avant)
        XCTAssertEqual(issue.service.place(pour: grand).finMenus, 150)
        XCTAssertEqual(issue.service.place(pour: grand).debutIcones, 670, accuracy: 4, "les vraies icônes seulement")
        XCTAssertEqual(issue.apres, Array(repeating: issue.avant, count: 8), "la barre ne recule pas")
        // Bilan de --diagnostic : le fond de Top Dock (e99) arrête la sonde au vrai bord.
        let ligne = issue.service.lignesSonde.first { $0.hasPrefix("Sonde des icônes GRAND : ") }
        XCTAssertEqual(ligne?.contains("fin bord trouvé ; fonds 99 ; vu i"), true, ligne ?? "aucune ligne")
        XCTAssertEqual(ligne?.contains("e99"), true, ligne ?? "aucune ligne")
    }

    /// Même cas si la place libre ne répond pas du tout (Top Dock n'a pas de menus : sa barre peut n'avoir
    /// aucun élément lisible) : sur l'écran de ses menus, un point illisible n'est pas une icône. Avant le
    /// correctif, la barre reculait de quelques sondes à chaque mesure, jusqu'à x = 211, puis se cachait.
    func testReglagesDeTopDockAuPremierPlan_placeIllisible_barreGardeSaPlace() {
        let issue = scenario { accessibilite in
            accessibilite.appDevant = AppInfo(pid: topDock, nom: "Top Dock")
            accessibilite.rien = 0 ... 1899
        }
        XCTAssertNotNil(issue.avant)
        XCTAssertEqual(issue.service.place(pour: grand).debutIcones, 670, accuracy: 4, "les vraies icônes seulement")
        XCTAssertEqual(issue.apres, Array(repeating: issue.avant, count: 8), "la barre ne recule pas")
    }

    /// Réglages de Top Dock devant, puis clavier parti sur un autre Mac : Contrôle universel passe au premier
    /// plan, mais la barre d'app de Top Dock reste affichée et ne compte toujours pas comme des icônes.
    func testReglagesDevant_clavierSurUnAutreMac_barreGardeSaPlace() {
        let issue = scenario { accessibilite in
            accessibilite.appDevant = AppInfo(pid: topDock, nom: "Top Dock")
            accessibilite.apps[topDock] = AppInfo(pid: topDock, nom: "Top Dock")
            accessibilite.rien = 0 ... 1899
        } puis: { accessibilite in
            accessibilite.appDevant = AppInfo(pid: 2, nom: "Contrôle universel")
            accessibilite.clavierSurAutreMac = true
        }
        XCTAssertNotNil(issue.avant)
        XCTAssertEqual(issue.apres, Array(repeating: issue.avant, count: 8), "la barre ne recule pas")
    }

    /// Second écran : réglages ouverts sur le grand écran, la barre d'app de Top Dock peut aussi être illisible sur
    /// le petit écran (sans focus). Les points illisibles y restent comptés comme des icônes (de vraies icônes n'y
    /// répondent pas), mais six de suite au plus, même après une vraie icône et d'une mesure à l'autre :
    /// sans cette borne, la barre du petit écran reculait jusqu'à se cacher.
    func testReglagesDeTopDockAuPremierPlan_secondEcranIllisible_barreGardeSaPlace() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(150)
        accessibilite.menus[topDock] = menus(150)
        accessibilite.icones = 1900 ... 2560
        accessibilite.pidFond = 5
        accessibilite.iconesCommeFond = 4100 ... 4480
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
        service.pidTopDock = topDock
        var barres: [String: CGRect] = [:]
        accessibilite.nosFenetres = { barres.values.map { $0.minX ... $0.maxX } }
        service.cadresBarres = { Array(barres.values) }
        func mesurerEtDisposer() -> CGFloat? {
            service.mesurerTout()
            for _ in 0 ..< 5 where service.icones.incomplete {
                service.mesurerIcones()
            }
            for ecran in [grand, petit] {
                let place = service.place(pour: ecran)
                let disposition = ParametresMiseEnPage.standard.disposer(logos: [3, 2, 4], place: place)
                barres[ecran.identifiant] = disposition.map {
                    CGRect(x: ecran.cadreHaut.minX + $0.x, y: 0, width: $0.largeur, height: 24)
                }
            }
            return barres["PETIT"]?.minX
        }
        let avant = mesurerEtDisposer()
        XCTAssertNotNil(avant)
        let iconesAvant = service.place(pour: petit).debutIcones

        accessibilite.appDevant = AppInfo(pid: topDock, nom: "Top Dock")
        accessibilite.fondDeTopDock = (0 ... 2560, topDock)
        accessibilite.rien = 2560 ... 4099
        let apres = (0 ..< 8).map { _ in mesurerEtDisposer() }
        let reservee = service.place(pour: petit).debutIcones
        XCTAssertGreaterThanOrEqual(reservee, iconesAvant, "jamais moins que les vraies icônes")
        XCTAssertLessThanOrEqual(reservee, iconesAvant + CGFloat(MesureIcones.rienMax + 1) * 16, "six au plus")
        XCTAssertEqual(apres, Array(repeating: avant, count: 8), "la barre du petit écran ne recule pas")
    }

    /// Une autre app au premier plan : des icônes qui ne répondent pas restent des icônes, comme avant
    /// (seul Top Dock au premier plan change la règle).
    func testAutreAppAuPremierPlan_iconesIllisiblesComptees() {
        let issue = scenario { accessibilite in
            accessibilite.rien = 1700 ... 1899
        }
        XCTAssertGreaterThanOrEqual(issue.service.place(pour: grand).debutIcones, 2560 - 1700, "illisibles comptées")
    }
}
