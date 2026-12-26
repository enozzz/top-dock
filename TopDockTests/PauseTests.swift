import Carbon.HIToolbox
import XCTest
@testable import TopDock

@MainActor
final class RaccourcisFactices: RaccourcisGlobaux {
    var refuses: Set<String> = []
    private(set) var enregistres: [String: Reglages.Raccourci] = [:]
    private(set) var action: (@MainActor (String) -> Void)?

    func enregistrer(_ raccourcis: [String: Reglages.Raccourci], action: @escaping @MainActor (String) -> Void) {
        enregistres = raccourcis
        self.action = action
    }
}

/// « Pause » arrête tout ce que Top Dock fait, dans la barre et ailleurs, et la reprise rend tout.
@MainActor
final class PauseTests: XCTestCase {
    private let raccourcis = RaccourcisFactices()

    private func combinaison(_ code: Int) -> Reglages.Raccourci {
        Reglages.Raccourci(code: UInt32(code), modificateurs: UInt32(controlKey | optionKey))
    }

    private var complets: Reglages {
        var reglages = Reglages.standard
        reglages.focusEntreEcrans = true
        reglages.iconesMissionControl = true
        reglages.raccourcis = [
            "bureau1": combinaison(kVK_ANSI_1),
            "montrerCacher": combinaison(kVK_ANSI_P),
            "rapport": combinaison(kVK_ANSI_R),
        ]
        return reglages
    }

    private func monter(_ reglages: Reglages) -> Coordinateur {
        let coordinateur = Coordinateur(adaptateurs: AdaptateursSysteme(
            espaces: EspacesFactices(),
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: []),
            accessibilite: AccessibiliteFactice(),
            actions: ActionsFactices(),
            commutateur: CommutateurFactice(),
            autorisations: AutorisationsAccordees(),
            magasin: MagasinMemoire(reglages),
            lancement: LancementFactice(),
            ecransNommes: { [] },
            notificationsEspace: NotificationCenter(),
            raccourcisGlobaux: raccourcis
        ))
        addTeardownBlock { @MainActor in coordinateur.arreter() }
        return coordinateur
    }

    func testReglagesEnPause_rienHorsDeLaBarre() {
        let pause = complets.enPause
        XCTAssertFalse(pause.focusEntreEcrans)
        XCTAssertFalse(pause.iconesMissionControl)
        XCTAssertEqual(Set(pause.raccourcis.keys), ["montrerCacher", "rapport"], "de quoi reprendre")
    }

    func testPause_rendLesRaccourcisDesBureaux_puisLesReprend() {
        var reglages = Reglages.standard
        reglages.raccourcis = complets.raccourcis
        let coordinateur = monter(reglages)
        coordinateur.lancer()
        coordinateur.appliquerModulesSysteme()
        XCTAssertEqual(raccourcis.enregistres.count, 3)
        coordinateur.basculerPause()
        XCTAssertNil(raccourcis.enregistres["bureau1"])
        XCTAssertEqual(coordinateur.reglages.raccourcis.count, 3, "les réglages gardés ne changent pas")
        raccourcis.action?("montrerCacher")
        XCTAssertFalse(coordinateur.enPause, "le raccourci qui a mis en pause reprend")
        XCTAssertEqual(raccourcis.enregistres.count, 3)
    }

    /// Un réglage changé pendant la pause ne rallume rien avant la reprise.
    func testReglageChangePendantLaPause() {
        let coordinateur = monter(.standard)
        coordinateur.lancer()
        coordinateur.basculerPause()
        var reglages = Reglages.standard
        reglages.raccourcis = complets.raccourcis
        coordinateur.appliquer(reglages)
        XCTAssertNil(raccourcis.enregistres["bureau1"])
        coordinateur.basculerPause()
        XCTAssertNotNil(raccourcis.enregistres["bureau1"])
    }

    /// Un raccourci garde son numéro quand les autres partent ou reviennent.
    func testNumerosDesRaccourcis_unParAction() {
        let numeros = Reglages.ActionRaccourci.allCases.map { RaccourcisCarbon.numero($0.rawValue) }
        XCTAssertFalse(numeros.contains(nil))
        XCTAssertEqual(Set(numeros).count, Reglages.ActionRaccourci.allCases.count)
        XCTAssertNil(RaccourcisCarbon.numero("inconnu"))
    }
}
