import Foundation
import os

/// Garde-fou du masquage : une barre affichée ne se cache pour manque de place (ou bureaux illisibles)
/// que si deux mesures de suite le disent ; entre les deux, elle garde sa dernière bonne disposition et
/// une seconde mesure est demandée 0,5 s plus tard (une sonde qui se trompe un instant, une app qui change
/// ses menus, le retour de Mission Control ne la font plus clignoter). Un bureau en plein écran la cache
/// aussitôt. Chaque masquage et chaque apparition est journalisé avec sa raison (`log stream --predicate
/// 'subsystem == "io.github.enozzz.topdock" AND category == "barres"'`).
struct GardeMasquage {
    enum Raison: String {
        case pleinEcran = "bureau en plein écran"
        case bureauxIllisibles = "bureaux de l'écran illisibles"
        case placeManquante = "pas assez de place"
        case barreMenusCachee = "barre de menus cachée"
        case zoneDegagee = "zone de la barre de menus dégagée"

        /// Une seule mesure suffit.
        var immediate: Bool {
            self == .pleinEcran || self == .barreMenusCachee || self == .zoneDegagee
        }
    }

    static let journal = Logger(subsystem: "io.github.enozzz.topdock", category: "barres")
    static let delaiConfirmation: Duration = .milliseconds(500)

    /// Mesures de suite qui demandaient de cacher la barre, par écran.
    var manques: [String: Int] = [:]
    var confirmation: Task<Void, Never>?
}

extension BarresController {
    /// Pourquoi la barre de cet écran doit se cacher, avant même de chercher sa place.
    func raisonDeCacher(_ ecran: Ecran, bureaux: BureauxEcran?) -> GardeMasquage.Raison? {
        guard let bureaux else { return .bureauxIllisibles }
        if bureaux.actifEstPleinEcran {
            return .pleinEcran
        }
        let suit = reglages(de: ecran.identifiant).suivreBarreMenus
        return suit && barresMenusCachees.contains(ecran.identifiant) ? .barreMenusCachee : nil
    }

    /// Une disposition est trouvée pour l'écran : plus rien à confirmer.
    func placeTrouvee(_ identifiant: String) {
        gardeMasquage.manques[identifiant] = nil
    }

    /// Cache la barre de `ecran`, tout de suite si elle n'est pas affichée ou si la raison ne demande
    /// qu'une mesure ; sinon à la seconde mesure de suite (la dernière bonne disposition reste d'ici là).
    func masquerBarre(_ ecran: Ecran, raison: GardeMasquage.Raison) {
        let identifiant = ecran.identifiant
        guard let barre = barres[identifiant], barre.visible else { return }
        let manques = gardeMasquage.manques[identifiant, default: 0] + 1
        guard raison.immediate || manques >= 2 else {
            gardeMasquage.manques[identifiant] = manques
            GardeMasquage.journal.notice(
                "Barre \(identifiant, privacy: .public) gardée : \(raison.rawValue, privacy: .public), à confirmer"
            )
            confirmerMasquage()
            return
        }
        gardeMasquage.manques[identifiant] = nil
        GardeMasquage.journal.notice(
            "Barre \(identifiant, privacy: .public) cachée : \(raison.rawValue, privacy: .public)"
        )
        cacherBarre(de: ecran, fondu: raison != .barreMenusCachee)
    }

    /// Les barres glissent avec la barre de menus de leur écran, tout d'un bloc : la fenêtre entière, sans
    /// redisposer ni publier les zones à chaque image (elles sont republiées une fois revenues en place).
    func suivreBarreMenus(_ decalages: [String: CGFloat]) {
        let suivis = decalages.filter { reglages(de: $0.key).suivreBarreMenus }
        let arrivees = decalagesBarreMenus.filter { ($0.value > 0) && (suivis[$0.key] ?? 0) == 0 }
        decalagesBarreMenus = suivis
        for barre in barres.values where barre.visible {
            // Seulement en hauteur : déplacée de côté sans sa rangée (`placerFenetre`), la barre paraîtrait coupée.
            barre.panel.setFrameOrigin(NSPoint(x: barre.panel.frame.minX, y: cadreFenetre(barre).minY))
        }
        if !arrivees.isEmpty {
            demanderZones()
        }
    }

    /// Disposition figée : une barre de menus cachée ailleurs que sous la souris cache quand même sa barre.
    func cacherSansBarreMenus(_ ecrans: [Ecran]) {
        let souris = dependances.ecrans.souris
        for ecran in ecrans where barresMenusCachees.contains(ecran.identifiant)
            && reglages(de: ecran.identifiant).suivreBarreMenus && !Self.contient(ecran.cadre, souris)
        {
            masquerBarre(ecran, raison: .barreMenusCachee)
        }
    }

    /// « Clic seulement » : pendant le survol, macOS peut changer de bureau (clavier) ; c'est le bureau affiché.
    func suivreBureauSansBascule(_ espaces: [BureauxEcran]) {
        guard let actuel = survol, !actuel.bascule, let actif = espaces.pour(actuel.ecran)?.actif else { return }
        survol?.origine = actif
        survol?.vu = actif
    }

    /// Seconde mesure, 0,5 s plus tard (une seule attente à la fois).
    private func confirmerMasquage() {
        guard gardeMasquage.confirmation == nil else { return }
        gardeMasquage.confirmation = Task { @MainActor [weak self] in
            try? await Task.sleep(for: GardeMasquage.delaiConfirmation)
            guard let self, !Task.isCancelled else { return }
            gardeMasquage.confirmation = nil
            rafraichir(force: true)
        }
    }

    func cacherBarre(de ecran: Ecran, fondu: Bool = true) {
        guard var barre = barres[ecran.identifiant] else { return }
        barre.ecran = ecran
        cacher(&barre, fondu: fondu)
        barres[ecran.identifiant] = barre
    }
}
