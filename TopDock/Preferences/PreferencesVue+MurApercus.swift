import SwiftUI

// MARK: - Mur de la languette des aperçus

extension PreferencesVue {
    /// Force du mur de la languette : de « Sans mur » (la souris passe) à « Complet » (elle ne passe pas tant que des
    /// aperçus restent cachés), avec le repère et l'aimant de la valeur par défaut, comme les autres curseurs.
    var ligneForceMur: some View {
        let valeur = profil(\.forceMur)
        let bornes = ReglagesApercus.bornesForceMur
        let defaut = ReglagesApercus.standard.forceMur
        let pas: CGFloat = 0.05
        let aimante = Binding<CGFloat>(
            get: { valeur.wrappedValue },
            set: { valeur.wrappedValue = Defaut.aimanter($0, defaut: defaut, pas: pas, bornes: bornes) }
        )
        return LabeledContent {
            HStack {
                Slider(value: aimante, in: bornes, step: pas) { modele.enEdition = $0 }
                    .overlay(alignment: .bottomLeading) { Defaut.repere(defaut, bornes: bornes) }
                    .accessibilityLabel(Text("Mur de la languette"))
                    .accessibilityValue(Self.voixForceMur(valeur.wrappedValue))
                    .accessibilityHint(Text("Par défaut : \(Self.texteForceMur(defaut))"))
                // Large comme le plus long de ses textes : le curseur ne change pas de longueur en glissant.
                ZStack(alignment: .trailing) {
                    ForEach([0, 0.5, 1] as [CGFloat], id: \.self) { Text(Self.texteForceMur($0)).hidden() }
                    Text(Self.texteForceMur(valeur.wrappedValue))
                }
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 48, alignment: .trailing)
                .fixedSize()
                .accessibilityHidden(true)
            }
        } label: {
            Text("Mur de la languette")
            Text("Poussée contre le bord de l'écran, la souris s'y arrête ; lancée assez vite, elle passe.")
        }
    }

    /// Ce que veut dire la force du mur, sous la section.
    var aideForceMur: some View {
        aide(
            """
            « Mur de la languette » : plus il est fort, plus il faut lancer la souris vite pour passer sur l'écran \
            d'à côté, sans qu'elle soit retenue. « Complet » : elle ne passe pas tant que des aperçus restent \
            cachés ; « Sans mur » : elle passe, et les aperçus se ferment. Une fois tous les aperçus entrés, \
            le mur faiblit.
            """
        )
    }

    private static func texteForceMur(_ force: CGFloat) -> String {
        switch force {
        case ...0: String(localized: "Sans mur", comment: "Edge tab wall strength: no wall")
        case 1...: String(localized: "Complet", comment: "Edge tab wall strength: the pointer never passes")
        default: FormatValeur.pourcentage.texte(force)
        }
    }

    private static func voixForceMur(_ force: CGFloat) -> String {
        switch force {
        case ...0: String(localized: "Aucun mur", comment: "VoiceOver: edge tab wall strength, no wall")
        case 1...: String(localized: "Mur complet", comment: "VoiceOver: edge tab wall strength, full wall")
        default: FormatValeur.pourcentage.voix(force)
        }
    }
}
