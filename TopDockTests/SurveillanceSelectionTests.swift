import CoreGraphics
import os
import XCTest
@testable import TopDock

/// Échap pendant une sélection : avalé seulement sur les zones données, jamais avec ⌘, ⌥ ou ⌃ (aussi
/// pendant un geste), relâchement avalé avec son appui même si la surveillance s'arrête entre les deux.
final class SurveillanceSelectionTests: XCTestCase {
    private let barre = [CGRect(x: 0, y: 0, width: 200, height: 24)]

    func testZones_avaleSurLaBarre_signaleSansAvalerAilleurs() {
        var filtre = FiltreSurveillance()
        let dessus = filtre.traiter(.keyDown, touche: 53, point: CGPoint(x: 10, y: 0), zones: barre)
        XCTAssertTrue(dessus.avaler)
        XCTAssertEqual(dessus.signal, .echap)
        XCTAssertTrue(filtre.traiter(.keyUp, touche: 53).avaler, "son relâchement aussi")
        let ailleurs = filtre.traiter(.keyDown, touche: 53, point: CGPoint(x: 10, y: 400), zones: barre)
        XCTAssertFalse(ailleurs.avaler, "l'app au premier plan le reçoit")
        XCTAssertEqual(ailleurs.signal, .echap, "et la sélection se vide quand même")
        XCTAssertFalse(filtre.traiter(.keyUp, touche: 53).avaler)
        XCTAssertTrue(
            filtre.traiter(.keyDown, touche: 53, point: CGPoint(x: 10, y: 400)).avaler,
            "sans zones (geste, rangement) : partout"
        )
    }

    func testModificateurs_jamaisAvaleNiSignale() {
        for drapeaux: CGEventFlags in [.maskCommand, [.maskCommand, .maskAlternate], .maskControl, .maskAlternate] {
            var filtre = FiltreSurveillance()
            let appui = filtre.traiter(.keyDown, touche: 53, drapeaux: drapeaux)
            XCTAssertFalse(appui.avaler, "⌥⌘Échap (Forcer à quitter) passe")
            XCTAssertNil(appui.signal)
            XCTAssertFalse(filtre.traiter(.keyUp, touche: 53, drapeaux: drapeaux).avaler)
        }
        var filtre = FiltreSurveillance()
        XCTAssertTrue(
            filtre.traiter(.keyDown, touche: 53, drapeaux: .maskShift).avaler,
            "⇧ ne compte pas"
        )
    }

    /// Arrêt demandé entre l'appui et le relâchement d'un Échap avalé : le tap attend le relâchement,
    /// l'avale, puis se coupe ; aucune app ne reçoit un relâchement seul.
    func testArretEntreAppuiEtRelachement_coupureDifferee() {
        let etat = EtatSurveillance()
        etat.definir { _ in }
        XCTAssertFalse(etat.apresEvenement(echapAvale: true), "appui avalé : on continue")
        etat.definir(nil)
        XCTAssertFalse(etat.couperMaintenant(), "relâchement attendu")
        XCTAssertTrue(etat.apresEvenement(echapAvale: false), "relâchement vu : coupure")
        XCTAssertFalse(etat.apresEvenement(echapAvale: false), "une seule fois")
        XCTAssertTrue(etat.couperMaintenant(), "rien d'attendu : tout de suite")
    }

    func testRedemarrage_annuleLaCoupureDifferee() {
        let etat = EtatSurveillance()
        etat.definir { _ in }
        _ = etat.apresEvenement(echapAvale: true)
        etat.definir(nil)
        XCTAssertFalse(etat.couperMaintenant())
        etat.reprendre()
        etat.definir { _ in }
        XCTAssertFalse(etat.apresEvenement(echapAvale: false), "redémarrée : le tap reste actif")
    }

    /// Redémarrée entre l'appui et le relâchement d'un Échap avalé : le relâchement est toujours
    /// attendu (il sera avalé), un arrêt demandé ensuite attend encore lui.
    func testRedemarrage_garderLeRelachementAttendu() {
        let etat = EtatSurveillance()
        etat.definir { _ in }
        _ = etat.apresEvenement(echapAvale: true)
        etat.reprendre()
        XCTAssertFalse(etat.couperMaintenant())
    }

    /// Le signal d'un Échap avalé part après que son relâchement est noté comme attendu : un arrêt
    /// demandé en réponse diffère la coupure (le relâchement est avalé, aucune app ne le reçoit seul).
    func testSignalApresLeRelachementAttendu() throws {
        let etat = EtatSurveillance()
        let coupureImmediate = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        etat.definir { _ in coupureImmediate.withLock { $0 = etat.couperMaintenant() } }
        let echap = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true))
        let proxy = try XCTUnwrap(OpaquePointer(bitPattern: 1))
        let rendu = rappelSurveillance(
            proxy,
            type: .keyDown,
            evenement: echap,
            reference: Unmanaged.passUnretained(etat).toOpaque()
        )
        XCTAssertNil(rendu, "Échap avalé")
        XCTAssertEqual(coupureImmediate.withLock { $0 }, false, "le relâchement est attendu au moment du signal")
    }

    // MARK: - Génération (tap injecté)

    /// Un signal livré après `arreter` (ou d'un démarrage précédent) n'atteint pas le rappel.
    @MainActor
    func testSignalLivreApresLArret_jete() {
        var etat: EtatSurveillance?
        var activations: [Bool] = []
        let surveillance = EchapCGEventTap { cree in
            etat = cree
            return TapSurveillance(activer: { activations.append($0) }, actif: { true }, fermer: {})
        }
        var recus: [EvenementSurveille] = []
        surveillance.demarrer { recus.append($0) }
        etat?.signaler(.echap)
        surveillance.arreter()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(recus.isEmpty, "signal d'avant l'arrêt jeté")
        surveillance.demarrer { recus.append($0) }
        etat?.signaler(.echap)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(recus, [.echap], "le nouveau démarrage livre")
        XCTAssertEqual(activations, [true, false, true])
        surveillance.arreter()
    }

    /// Tap invalidé par macOS entre deux gestes : refait au suivant, une seule fois, et l'ancien est retiré.
    @MainActor
    func testTapInvalide_refaitAuGesteSuivant() {
        var etats: [EtatSurveillance] = []
        var vivants: [Bool] = []
        var fermes: [Int] = []
        let surveillance = EchapCGEventTap { cree in
            let rang = etats.count
            etats.append(cree)
            vivants.append(true)
            return TapSurveillance(activer: { _ in }, actif: { vivants[rang] }, fermer: { fermes.append(rang) })
        }
        let zones = [CGRect(x: 0, y: 0, width: 10, height: 10)]
        surveillance.definirZones(zones)
        surveillance.demarrer { _ in }
        surveillance.arreter()
        surveillance.demarrer { _ in }
        surveillance.arreter()
        XCTAssertEqual(etats.count, 1, "vivant : gardé d'un geste à l'autre")

        vivants[0] = false
        var recus: [EvenementSurveille] = []
        surveillance.demarrer { recus.append($0) }
        XCTAssertEqual(etats.count, 2)
        XCTAssertEqual(fermes, [0])
        XCTAssertTrue(surveillance.active)
        XCTAssertEqual(etats.last?.zones, zones, "les zones suivent")
        etats.last?.signaler(.echap)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(recus, [.echap])
        surveillance.arreter()
    }
}
