import SwiftUI

// MARK: - Page « Position dans la barre »

/// La page montre les réglages généraux, ou ceux d'un écran : les mêmes blocs, chacun propre à l'écran ou suivant le
/// réglage général (`SurchargesEcran`).
extension ModelePreferences {
    /// Le choix de l'écran est offert : plusieurs écrans, ou un seul qui garde ses propres blocs, sans quoi la page
    /// réglerait le général sans effet sur lui. Choix commun aux pages « Position dans la barre » et « Ordre
    /// d'importance ».
    var choixEcranPosition: Bool {
        ecransPersonnalisables.count > 1
            || reglages.surchargesEcrans.values.contains {
                $0.blocsPosition != BlocsPosition() || $0.importance != nil
            }
    }

    /// Écran réglé par la page, s'il existe encore et si le choix est offert.
    var ecranDePosition: EcranPersonnalisable? {
        choixEcranPosition ? ecransPersonnalisables.first { $0.id == ecranPosition } : nil
    }

    /// Largeur de l'écran réglé ; pour tous les écrans ou un écran débranché, celle du plus large.
    var largeurPosition: CGFloat {
        ecrans.first { $0.id == ecranDePosition?.id }?.largeur ?? ecrans.map(\.largeur).max() ?? 1920
    }

    /// Valeur d'un bloc pour la portée de la page : celle de l'écran s'il a la sienne, sinon la générale.
    func bloc<Valeur>(
        _ general: WritableKeyPath<Reglages, Valeur>,
        _ propre: WritableKeyPath<SurchargesEcran, Valeur?>
    ) -> Binding<Valeur> {
        Binding(
            get: { [self] in
                ecranDePosition.flatMap { reglages.surchargesEcrans[$0.id]?[keyPath: propre] }
                    ?? reglages[keyPath: general]
            },
            set: { [self] valeur in
                if let ecran = ecranDePosition {
                    modifierSurcharges(de: ecran) { $0[keyPath: propre] = valeur }
                } else {
                    reglages[keyPath: general] = valeur
                }
            }
        )
    }

    /// « Propre à cet écran » : allumé, le bloc part de la valeur générale ; coupé, il la suit de nouveau.
    func blocPropre<Valeur>(
        _ general: WritableKeyPath<Reglages, Valeur>,
        _ propre: WritableKeyPath<SurchargesEcran, Valeur?>
    ) -> Binding<Bool> {
        Binding(
            get: { [self] in
                ecranDePosition.flatMap { reglages.surchargesEcrans[$0.id]?[keyPath: propre] } != nil
            },
            set: { [self] allume in
                guard let ecran = ecranDePosition else { return }
                let valeur = allume ? reglages[keyPath: general] : nil
                modifierSurcharges(de: ecran) { $0[keyPath: propre] = valeur }
            }
        )
    }

    /// L'écran réglé a au moins un bloc propre sur cette page.
    var positionPropre: Bool {
        guard let id = ecranDePosition?.id, let surcharges = reglages.surchargesEcrans[id] else { return false }
        return surcharges.position != nil || surcharges.recouvrement != nil || surcharges.marges != nil
            || surcharges.parties != nil
    }

    /// « Remettre comme les autres écrans », pour cette page seulement.
    func oublierPosition() {
        guard let ecran = ecranDePosition else { return }
        modifierSurcharges(de: ecran) { surcharges in
            surcharges.position = nil
            surcharges.recouvrement = nil
            surcharges.marges = nil
            surcharges.parties = nil
        }
    }

    // MARK: Ordre d'importance

    /// Réglages que la page « Ordre d'importance » juge : ceux de tous les écrans, ou ceux de l'écran réglé seul
    /// (ses éléments actifs, sans ce que recouvre un autre écran ni l'étagère unifiée, posée sur l'écran principal).
    var reglagesImportance: Reglages {
        guard let ecran = ecranDePosition else { return reglages }
        var propres = reglages.pour(ecran: ecran.id)
        propres.surchargesEcrans = [:]
        if reglages.porteeEtagere == .unifie, let principal = ecrans.first(where: \.principal),
           principal.id != ecran.id
        {
            propres.appsSansFenetre = .non
        }
        return propres
    }

    /// Des icônes placées comptent sur la page : celles de l'écran réglé et des groupes ; toutes pour tous les écrans
    /// ou si les pastilles des autres écrans les montrent.
    var iconesPlaceesConcernees: Bool {
        let placees = apps?.placees ?? []
        return Self.iconesConcernees(placees, ecran: reglages.porteeBureaux == .unifie ? nil : ecranDePosition?.id)
    }

    static func iconesConcernees(_ placees: [IconePlacee], ecran: String?) -> Bool {
        placees.contains { icone in
            guard let ecran, case let .bureau(lieu, _) = icone.lieu else { return true }
            return lieu == ecran
        }
    }

    /// Monte ou descend un élément de l'ordre réglé par la page.
    func deplacerImportance(_ element: ElementImportance, vers sens: Int, placees: Bool) {
        var propres = reglagesImportance
        propres.deplacerImportance(element, vers: sens, placees: placees)
        bloc(\.importance, \.importance).wrappedValue = propres.importance
    }
}
