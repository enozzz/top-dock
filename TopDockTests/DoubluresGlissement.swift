import AppKit
@testable import TopDock

// Doublures du glissement d'une fenêtre sur les pastilles.

/// Écoute des glissements sans CGEventTap : les étapes sont rendues à la main.
@MainActor
final class GlissementsFactice: GlissementsFenetres {
    var active = true
    var evenement: ((EvenementGlissement) -> Void)?
    var fenetreTenue: CGWindowID?
    private(set) var bandes: [CGRect] = []
    private(set) var envois = 0
    private(set) var demarrages = 0
    private(set) var arrets = 0

    func definirBandes(_ bandes: [CGRect]) {
        envois += 1
        self.bandes = bandes
    }

    func demarrer() {
        demarrages += 1
    }

    func arreter() {
        arrets += 1
    }

    func simuler(_ etape: EvenementGlissement) {
        evenement?(etape)
    }
}

/// Bascule qui emporte la fenêtre tenue : les demandes sont notées.
@MainActor
final class BasculeEmporteeFactice: ServiceBasculeEmportee {
    var demandes: [(UInt64, String)] = []
    var arrets = 0
    var disponible = true
    var fin: ((FinEmportee) -> Void)?
    var ligneDiagnostic = "Raccourcis des bureaux voisins : factices"
    var dernierConstat: String?

    func aller(vers cible: UInt64, ecran: String) {
        demandes.append((cible, ecran))
    }

    func arreter() {
        arrets += 1
    }
}

/// Fenêtres lues pendant un glissement : la fenêtre tenue et son cadre, que le test déplace.
final class LecteurFenetresFactice: LecteurFenetres, @unchecked Sendable {
    private let verrou = NSLock()
    private var _tenue: CadreFenetre?
    private var _cadre: CGRect?
    private var _lecturesTenue = 0
    private var _lecturesCadre = 0

    init(tenue: CadreFenetre? = CadreFenetre(numero: 42, cadre: CGRect(x: 100, y: 300, width: 600, height: 400))) {
        _tenue = tenue
        _cadre = tenue?.cadre
    }

    /// Cadre actuel de la fenêtre tenue.
    var cadre: CGRect? {
        get { verrou.withLock { _cadre } }
        set { verrou.withLock { _cadre = newValue } }
    }

    var lecturesTenue: Int {
        verrou.withLock { _lecturesTenue }
    }

    var lecturesCadre: Int {
        verrou.withLock { _lecturesCadre }
    }

    func lireTenue(numero _: Int, en _: CGPoint) -> (CadreFenetre?, refus: String?) {
        verrou.withLock {
            _lecturesTenue += 1
            return (_tenue, _tenue == nil ? "pas une fenêtre d'app" : nil)
        }
    }

    func cadre(de _: Int) -> CGRect? {
        verrou.withLock {
            _lecturesCadre += 1
            return _cadre
        }
    }
}

/// Raccourcis des bureaux et touches envoyées, sans clavier.
@MainActor
final class ClavierFactice: ClavierBureaux {
    var lus = RaccourcisEspaces.parDefaut
    private(set) var envoyes: [Raccourci] = []
    /// Appelé à chaque envoi (pour simuler l'arrivée sur le bureau voisin).
    var apresEnvoi: ((Raccourci) -> Void)?

    /// Relectures du disque demandées.
    private(set) var relectures = 0

    func raccourcis() -> RaccourcisEspaces {
        lus
    }

    func relire() {
        relectures += 1
    }

    func envoyer(_ raccourci: Raccourci) {
        envoyes.append(raccourci)
        apresEnvoi?(raccourci)
    }
}
