import AppKit

// MARK: - Masquage automatique : clic droit et diagnostic

extension BarresController {
    // MARK: Clic droit

    /// Libellé de l'élément du clic droit : celui du Dock de macOS dans chaque langue.
    static func libelleMasquage(actif: Bool) -> String {
        actif
            ? String(
                localized: "Désactiver le masquage",
                comment: "Right-click menu, under a « Top Dock » header: the Dock's Turn Hiding Off"
            )
            : String(
                localized: "Activer le masquage",
                comment: "Right-click menu, under a « Top Dock » header: the Dock's Turn Hiding On"
            )
    }

    /// En-tête de la section du masquage : dans le menu d'une app, « Activer le masquage » se lirait comme une action
    /// sur elle (juste après « Masquer Safari »). Nom de l'app, non traduit.
    static let enTeteMasquage = "Top Dock"

    /// Derniers éléments de tous les menus du clic droit de la barre de l'écran `identifiant` : un séparateur, la
    /// section « Top Dock » et l'élément du masquage.
    func ajouterElementMasquage(_ menu: NSMenu, ecran identifiant: String) {
        if let dernier = menu.items.last, !dernier.isSeparatorItem {
            menu.addItem(.separator())
        }
        menu.addItem(.sectionHeader(title: Self.enTeteMasquage))
        menu.addItem(ElementMenuBureaux(Self.libelleMasquage(actif: reglages.masquageAutomatique)) { [weak self] in
            self?.basculerMasquage(ecran: identifiant)
        })
    }

    /// Le même réglage que les Préférences, qui le montrent aussitôt (`retenirReglages`). Activé, une bulle brève dit
    /// comment faire revenir Top Dock ; la barre reste le temps de la lire (`Retenues.bulle`), puis se cache. Suspendu
    /// (VoiceOver, barre de menus masquée par macOS), la barre ne se cache pas : pas de bulle.
    func basculerMasquage(ecran identifiant: String) {
        let actif = !reglages.masquageAutomatique
        noter(.menu, actif ? "clic droit : activer le masquage" : "clic droit : désactiver le masquage")
        if let retenirReglages {
            retenirReglages { $0.masquageAutomatique = actif }
        } else {
            reglages.masquageAutomatique = actif
        }
        guard actif, suspensionMasquage(identifiant) == nil else { return }
        let texte = String(
            localized: "Top Dock revient quand la souris s'arrête en haut de l'écran.",
            comment: "Brief bubble under the bar right after turning hiding on from the right-click menu"
        )
        montrerBulle(Signalement(ecran: identifiant, texte: texte, reglages: false, breve: true))
    }

    // MARK: Diagnostic

    /// Lignes de `--diagnostic` : `Masquage automatique <écran> : caché | affiché | apparition | disparition`, suivi de
    /// ` (suspendu : <raison>)` ; seulement le réglage allumé.
    func lignesMasquage() -> [String] {
        guard reglages.masquageAutomatique else { return [] }
        return barres.keys.sorted().map { identifiant in
            let suspension = suspensionMasquage(identifiant).map { " (suspendu : \($0))" } ?? ""
            return "Masquage automatique \(identifiant) : \(phaseMasquage(identifiant).rawValue)\(suspension)"
        }
    }
}
