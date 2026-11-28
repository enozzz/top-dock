import AppKit

/// Rend sa place à une fenêtre de Top Dock (Préférences, Autorisations) quand on revient sur son bureau.
///
/// Une app active sur l'autre bureau reste au premier plan au retour si
/// elle a aussi une fenêtre sur ce bureau-ci, et cette fenêtre repasse devant les Préférences. Quand la
/// bascule est finie, la lecture du focus ne voit plus rien à faire (`ChoixFocus` : le focus est déjà sur
/// ce bureau) et l'ordre d'avant est perdu : il faut donc l'avoir retenu tant que la fenêtre était
/// affichée. macOS ne dit pas quel ordre un bureau avait en le quittant.
///
/// La place est relevée à chaque lecture des fenêtres et à chaque changement de bureau, tant qu'une
/// fenêtre de Top Dock est ouverte (rien à lire sinon, aucune minuterie). Une fenêtre qui réapparaît
/// alors qu'elle était devant de son écran revient devant, pendant `dureeRetour` (une app peut se lever
/// un peu après l'arrivée). Elle reprend le clavier seulement si elle l'avait, et jamais pour un bureau
/// simplement montré au survol (`enVisite`) : l'app où l'on écrit garde la frappe.
///
/// Une mise au premier plan demandée à Top Dock (clic sur un logo, focus entre écrans) passe avant.
/// Limites connues : macOS ne distingue pas ⌘-Tab, un clic dans le Dock ou dans Mission Control vers une
/// fenêtre de ce bureau du retour ordinaire : les Préférences repassent alors devant une fois, et
/// reprennent le clavier si elles l'avaient. La place relevée peut dater de la dernière lecture des
/// fenêtres : un clic sur l'app déjà active, juste avant de partir, peut ne pas être vu.
@MainActor
final class GardePremierPlan {
    struct Dependances {
        /// Fenêtres de Top Dock ouvertes (`IndexFenetres.fenetresDeTopDock`).
        var mesFenetres: () -> Set<CGWindowID>
        /// Fenêtres affichées, de la plus en avant à la plus en arrière.
        var fenetres: () -> [DescriptionFenetre]
        /// Cadres des écrans (coordonnées globales, origine en haut à gauche).
        var ecrans: () -> [CGRect]
        var monPid: pid_t
        /// La fenêtre a le clavier (Top Dock actif, fenêtre clé).
        var estCle: (CGWindowID) -> Bool
        /// Bureau montré le temps d'un survol, hors du bureau de départ : on ne fait que regarder.
        var enVisite: () -> Bool = { false }
        /// Compteur des mises au premier plan demandées à Top Dock (`ActionsFenetres.demandesPremierPlan`).
        var demandes: () -> UInt64
        /// Devant, sans prendre le clavier.
        var lever: (CGWindowID) -> Void
        /// Devant, avec le clavier.
        var ramener: (CGWindowID) -> Void
        var noter: (String) -> Void = { _ in }
        var horloge: () -> Date = Date.init
        var apres: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delai, action in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Int(delai * 1000)))
                action()
            }
        }
    }

    /// Relectures après l'arrivée, comme le focus après un clic sur une pastille.
    static let relectures: [TimeInterval] = [0.15, 0.45]
    static let dureeRetour: TimeInterval = 0.6

    private struct Place {
        var devant: Bool
        var cle: Bool
        var affichee: Bool
    }

    private struct Retour {
        /// Le clavier reste à lui rendre.
        var cle: Bool
        let jusqua: Date
        let demandes: UInt64
    }

    private let dependances: Dependances
    private var places: [CGWindowID: Place] = [:]
    private var retours: [CGWindowID: Retour] = [:]
    private var demandesVues: UInt64 = 0

    init(_ dependances: Dependances) {
        self.dependances = dependances
    }

    /// À chaque lecture des fenêtres et à chaque changement de bureau.
    func relever() {
        let miennes = dependances.mesFenetres()
        places = places.filter { miennes.contains($0.key) }
        retours = retours.filter { miennes.contains($0.key) }
        guard !miennes.isEmpty else { return }
        let demandes = dependances.demandes()
        let candidates = dependances.fenetres().filter {
            $0.recoitLeFocus(monPid: dependances.monPid, miennes: miennes)
        }
        let ecrans = dependances.ecrans()
        let enRetour = retours.count
        for id in miennes {
            regarder(id, parmi: candidates, ecrans: ecrans, demandes: demandes)
        }
        demandesVues = demandes
        if retours.count > enRetour {
            for delai in Self.relectures {
                dependances.apres(delai) { [weak self] in self?.relever() }
            }
        }
    }

    private func regarder(
        _ id: CGWindowID,
        parmi candidates: [DescriptionFenetre],
        ecrans: [CGRect],
        demandes: UInt64
    ) {
        guard let fenetre = candidates.first(where: { $0.id == id }) else {
            places[id]?.affichee = false
            retours[id] = nil
            return
        }
        let devant = Self.estDevant(fenetre, parmi: candidates, ecrans: ecrans)
        if let place = places[id], !place.affichee, place.devant, demandes == demandesVues {
            retours[id] = Retour(
                cle: place.cle && !dependances.enVisite(),
                jusqua: dependances.horloge().addingTimeInterval(Self.dureeRetour),
                demandes: demandes
            )
        }
        if let retour = retours[id] {
            if dependances.horloge() < retour.jusqua, retour.demandes == demandes {
                reprendre(id, devant: devant, retour: retour)
                places[id]?.affichee = true
                return
            }
            retours[id] = nil
        }
        places[id] = Place(devant: devant, cle: dependances.estCle(id), affichee: true)
    }

    private func reprendre(_ id: CGWindowID, devant: Bool, retour: Retour) {
        if retour.cle {
            retours[id]?.cle = false
            guard !devant || !dependances.estCle(id) else { return }
            dependances.noter("retour sur le bureau : fenêtre de Top Dock \(id) ramenée, avec le clavier")
            dependances.ramener(id)
        } else if !devant {
            dependances.noter("retour sur le bureau : fenêtre de Top Dock \(id) remise devant")
            dependances.lever(id)
        }
    }

    /// Aucune fenêtre d'app devant elle sur son écran. Pur.
    nonisolated static func estDevant(
        _ fenetre: DescriptionFenetre,
        parmi fenetres: [DescriptionFenetre],
        ecrans: [CGRect]
    ) -> Bool {
        let centre = CGPoint(x: fenetre.cadre.midX, y: fenetre.cadre.midY)
        let ecran = ecrans.first { $0.contains(centre) } ?? fenetre.cadre
        return FocusEntreEcrans.fenetreDevant(fenetres, sur: ecran, souris: centre)?.id == fenetre.id
    }
}
