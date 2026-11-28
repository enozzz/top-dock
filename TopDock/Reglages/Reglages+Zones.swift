import Foundation

// MARK: - Ordre d'importance et côtés de la barre de menus

extension Reglages {
    /// Ce qui peut demander de la place à un côté de la barre de menus, dans l'ordre d'importance : les
    /// éléments placés avant ce côté (`menusVisibles` ou `iconesVisibles`).
    func avantCote(_ cote: ElementImportance) -> Set<ElementImportance> {
        let demandeurs: Set<ElementImportance> = [
            .iconesBureauCourant, .autresBureaux, .ecransAutres, .iconesPlacees, .appsSansFenetre,
        ]
        return Set(importance.prefix { $0 != cote }).intersection(demandeurs)
    }

    /// Ce qui recule en premier quand les deux côtés peuvent être recouverts : le moins important.
    var coteCedantEnPremier: CoteBarre {
        plusImportant(.menusVisibles, que: .iconesVisibles) ? .droite : .gauche
    }

    /// Phrases de l'ordre d'importance pour les côtés de la barre de menus.
    func arbitragesZones(_ actifs: Set<ElementImportance>) -> [String] {
        var phrases: [String] = []
        if actifs.contains(.menusVisibles) {
            phrases.append(phraseCote(.menusVisibles, actifs: actifs))
        }
        if actifs.contains(.iconesVisibles) {
            phrases.append(phraseCote(.iconesVisibles, actifs: actifs))
        }
        if actifs.isSuperset(of: [.menusVisibles, .iconesVisibles]) {
            phrases.append(coteCedantEnPremier == .gauche
                ? String(localized: "Les menus sont recouverts avant les icônes de la barre de menus.")
                : String(localized: "Les icônes de la barre de menus sont recouvertes avant les menus."))
        }
        return phrases
    }

    private func phraseCote(_ cote: ElementImportance, actifs: Set<ElementImportance>) -> String {
        let avant = importance.filter { avantCote(cote).contains($0) && actifs.contains($0) }.map(\.titre)
        guard !avant.isEmpty else {
            return cote == .menusVisibles
                ? String(localized: "Menus visibles : Top Dock ne passe dessus que s'il ne tiendrait plus du tout.")
                : String(localized: """
                Icônes de la barre de menus visibles : Top Dock ne passe dessus que s'il ne tiendrait plus du tout.
                """)
        }
        let liste = ListFormatter.localizedString(byJoining: avant)
        return cote == .menusVisibles
            ? String(localized: """
            Quand la place manque, Top Dock passe sur les menus pour montrer : \(liste). Ce qui vient après se \
            réduit d'abord.
            """, comment: "Importance order; %@: list of element names")
            : String(localized: """
            Quand la place manque, Top Dock passe sur les icônes de la barre de menus pour montrer : \(liste). Ce \
            qui vient après se réduit d'abord.
            """, comment: "Importance order; %@: list of element names")
    }
}
