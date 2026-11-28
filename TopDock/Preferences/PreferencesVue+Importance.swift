import SwiftUI

// MARK: - Ordre d'importance

extension PreferencesVue {
    var sectionImportance: some View {
        let placees = modele.iconesPlaceesConcernees
        let actifs = modele.reglagesImportance.importanceActive(placees: placees)
        return Group {
            if modele.choixEcranPosition {
                Section {
                    choixPortee
                }
            }
            sectionOrdre(actifs, placees: placees)
            sectionCessions(actifs)
        }
    }

    private func sectionOrdre(_ actifs: [ElementImportance], placees: Bool) -> some View {
        Section {
            blocEcran("Ordre propre à cet écran", \.importance, \.importance) {
                LabeledContent {
                    Text("Pastille du bureau courant")
                        .foregroundStyle(.secondary)
                } label: {
                    Text(verbatim: "1")
                }
                ForEach(Array(actifs.enumerated()), id: \.element) { rang, element in
                    ligneOrdre(element, rang: rang, dernier: actifs.count - 1, placees: placees)
                }
            }
        } header: {
            Text("Ordre d'importance")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                let arbitrages = modele.reglagesImportance.arbitragesImportance(placees: placees)
                ForEach(arbitrages, id: \.self) { arbitrage in
                    Text(arbitrage).font(.footnote)
                }
                if arbitrages.isEmpty {
                    aide("Rien à arbitrer avec les préférences actuelles : un seul élément prend de la place.")
                }
                aide("""
                Quand la barre manque de place, le moins important cède le premier : d'abord sa place vide, \
                puis sa place utile. Seuls les éléments des modules actifs sont listés ; les autres gardent \
                leur rang pour quand vous les rallumerez.
                """)
                if modele.ecranDePosition != nil {
                    aide("Sans « Propre à cet écran », cet écran suit l'ordre de tous les écrans.")
                }
            }
        }
    }

    private func ligneOrdre(_ element: ElementImportance, rang: Int, dernier: Int, placees: Bool) -> some View {
        LabeledContent {
            HStack {
                Text(element.titre)
                Spacer()
                Button {
                    modele.deplacerImportance(element, vers: -1, placees: placees)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(rang == 0)
                .accessibilityLabel(Text("Monter \(element.titre)"))
                Button {
                    modele.deplacerImportance(element, vers: 1, placees: placees)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(rang == dernier)
                .accessibilityLabel(Text("Descendre \(element.titre)"))
            }
            .buttonStyle(.borderless)
        } label: {
            Text(verbatim: "\(rang + 2)")
        }
    }

    /// Ce que chaque élément peut céder, pour les éléments actifs qui en ont le choix.
    @ViewBuilder
    private func sectionCessions(_ actifs: [ElementImportance]) -> some View {
        if actifs.contains(.autresBureaux) || actifs.contains(.appsSansFenetre) {
            Section {
                if actifs.contains(.autresBureaux) {
                    Toggle(isOn: $modele.reglages.pastillesConfort) {
                        Text("Pastilles vides : garder la largeur d'une icône")
                        Text("Coupé : une pastille vide se réduit à son numéro, même quand la place ne manque pas.")
                    }
                }
                if actifs.contains(.appsSansFenetre) {
                    Toggle("Apps sans fenêtre : peuvent passer en « +n »", isOn: $modele.reglages.etagerePlusN)
                    Toggle("Apps sans fenêtre : peuvent se cacher", isOn: $modele.reglages.etagereSeCache)
                }
            } header: {
                Text("Ce qui peut céder")
            } footer: {
                if modele.ecranDePosition != nil {
                    aide("Ces choix valent pour tous les écrans.")
                }
            }
        }
    }
}
