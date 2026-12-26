import Carbon.HIToolbox
import SwiftUI

// MARK: - Actions et raccourcis

extension PreferencesVue {
    var sectionActionsSouris: some View {
        Section {
            gestes("Sur l'icône d'une fenêtre", logo: true)
            gestes("Sur la pastille d'un bureau", logo: false)
            Toggle(isOn: $modele.reglages.margeHautBureau) {
                Text("Clic tout en haut de la barre : aller au bureau")
                Text("Souris collée au bord de l'écran, le clic vise la pastille, même au-dessus d'une icône.")
            }
            Toggle(isOn: $modele.reglages.margeHautSaufCourant) {
                Text("Sauf sur le bureau courant")
                Text("Sur le bureau courant, ce clic vise l'icône sous la souris.")
            }
            .disabled(!modele.reglages.margeHautBureau)
            if modele.reglages.unClicFerme {
                Picker(selection: $modele.reglages.momentFermeture) {
                    ForEach(Reglages.MomentFermeture.allCases, id: \.self) { moment in
                        Text(Self.titre(moment)).tag(moment)
                    }
                } label: {
                    Text("Moment de la fermeture")
                    Text(Self.explication(modele.reglages.momentFermeture))
                }
            }
        } header: {
            Text("Clics de la souris")
        } footer: {
            aide("""
            Le clic droit ouvre toujours le menu (Ctrl + clic aussi). Par défaut, le clic du milieu ferme, comme \
            un onglet : la fenêtre d'une icône (ou d'une miniature des aperçus), le bureau d'une pastille s'il \
            n'a aucune fenêtre. Sur une icône de l'étagère, il quitte l'app.
            """)
        }
    }

    @ViewBuilder
    private func gestes(_ titre: LocalizedStringKey, logo: Bool) -> some View {
        LabeledContent(titre) { EmptyView() }
            .font(.headline)
        ForEach(Reglages.GesteSouris.allCases, id: \.self) { geste in
            if logo {
                Picker(Self.titre(geste), selection: actionLogo(geste)) {
                    ForEach(Reglages.ActionLogo.allCases, id: \.self) { action in
                        Text(Self.titre(action)).tag(action)
                    }
                }
            } else {
                Picker(Self.titre(geste), selection: actionPastille(geste)) {
                    ForEach(Reglages.ActionPastille.offertes(pour: geste), id: \.self) { action in
                        Text(Self.titre(action)).tag(action)
                    }
                }
            }
        }
    }

    private static func cheminLogo(_ geste: Reglages.GesteSouris) -> WritableKeyPath<Reglages, Reglages.ActionLogo> {
        switch geste {
        case .clic: \.actionClicLogo
        case .optionClic: \.actionOptionClicLogo
        case .clicMilieu: \.actionClicMilieuLogo
        }
    }

    private static func cheminPastille(
        _ geste: Reglages.GesteSouris
    ) -> WritableKeyPath<Reglages, Reglages.ActionPastille> {
        switch geste {
        case .clic: \.actionClicPastille
        case .optionClic: \.actionOptionClicPastille
        case .clicMilieu: \.actionClicMilieuPastille
        }
    }

    private func actionLogo(_ geste: Reglages.GesteSouris) -> Binding<Reglages.ActionLogo> {
        let chemin = Self.cheminLogo(geste)
        return Binding(get: { modele.reglages[keyPath: chemin] }, set: { modele.reglages[keyPath: chemin] = $0 })
    }

    private func actionPastille(_ geste: Reglages.GesteSouris) -> Binding<Reglages.ActionPastille> {
        let chemin = Self.cheminPastille(geste)
        return Binding(get: { modele.reglages[keyPath: chemin] }, set: { modele.reglages[keyPath: chemin] = $0 })
    }

    var sectionRaccourcis: some View {
        let conflits = modele.reglages.raccourcisEnConflit.union(modele.raccourcisRefuses())
        return Section {
            ForEach(Reglages.ActionRaccourci.allCases, id: \.self) { action in
                LabeledContent {
                    EnregistreurRaccourci(raccourci: Binding(
                        get: { modele.reglages.raccourcis[action.rawValue] },
                        set: { modele.reglages.raccourcis[action.rawValue] = $0 }
                    ), arme: Binding(
                        get: { modele.raccourciArme == action },
                        set: { modele.armer(action, $0) }
                    ))
                } label: {
                    Text(Self.titre(action))
                    if conflits.contains(action.rawValue) {
                        Text("Déjà pris : ce raccourci ne marche pas").foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text("Raccourcis clavier")
        } footer: {
            aide("""
            Aucun par défaut. Cliquez sur un champ, puis tapez la combinaison (avec ⌃, ⌥ ou ⌘) ; Échap \
            annule, ⌫ efface. « Aller au bureau N » vaut pour l'écran sous la souris.
            """)
        }
    }

    static func titre(_ geste: Reglages.GesteSouris) -> LocalizedStringKey {
        switch geste {
        case .clic: "Clic"
        case .optionClic: "⌥ + clic"
        case .clicMilieu: "Clic du milieu"
        }
    }

    static func titre(_ moment: Reglages.MomentFermeture) -> LocalizedStringKey {
        switch moment {
        case .finDuSurvol: "À la fin du survol"
        case .aussitot: "Tout de suite"
        }
    }

    static func explication(_ moment: Reglages.MomentFermeture) -> LocalizedStringKey {
        switch moment {
        case .finDuSurvol:
            """
            Ce qui va se fermer s'estompe, et se ferme quand la souris quitte la barre et les aperçus. D'ici là, \
            un autre clic dessus l'annule.
            """
        case .aussitot: "Le clic ferme aussitôt, et retire ce qu'il ferme de la barre et des aperçus."
        }
    }

    static func titre(_ action: Reglages.ActionLogo) -> LocalizedStringKey {
        switch action {
        case .premierPlan: "Mettre au premier plan"
        case .nouvelleFenetre: "Nouvelle fenêtre"
        case .fermerFenetre: "Fermer la fenêtre"
        case .masquerApp: "Masquer l'app"
        case .rien: "Rien"
        }
    }

    static func titre(_ action: Reglages.ActionPastille) -> LocalizedStringKey {
        switch action {
        case .allerAuBureau: "Aller au bureau"
        case .fermerSiVide: "Fermer le bureau s'il est vide"
        case .rien: "Rien"
        }
    }

    static func titre(_ action: Reglages.ActionRaccourci) -> LocalizedStringKey {
        if let numero = action.numeroBureau {
            return "Aller au bureau \(numero)"
        }
        switch action {
        case .montrerCacher: return "Montrer ou cacher la barre"
        case .rapport: return "Enregistrer un rapport"
        default: return "Ouvrir les Préférences"
        }
    }
}

/// Champ qui enregistre une combinaison de touches : un clic l'arme, la combinaison suivante est gardée
/// (Échap annule, ⌫ efface). Désarmé par un autre champ armé, ou quand la fenêtre n'a plus le clavier.
struct EnregistreurRaccourci: View {
    @Binding var raccourci: Reglages.Raccourci?
    @Binding var arme: Bool
    @State private var ecoute: Any?

    var body: some View {
        Button {
            arme.toggle()
        } label: {
            if arme {
                Text("Tapez la combinaison…")
            } else if let raccourci {
                Text(verbatim: raccourci.texte)
            } else {
                Text("Aucun")
            }
        }
        .onChange(of: arme) { _, arme in
            arme ? ecouter() : cesserDEcouter()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            arme = false
        }
        .onDisappear {
            arme = false
            cesserDEcouter()
        }
    }

    private func ecouter() {
        cesserDEcouter()
        ecoute = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { evenement in
            switch Int(evenement.keyCode) {
            case kVK_Escape:
                arme = false
            case kVK_Delete, kVK_ForwardDelete:
                raccourci = nil
                arme = false
            default:
                let lu = Reglages.Raccourci(
                    code: UInt32(evenement.keyCode),
                    modificateurs: Self.carbon(evenement.modifierFlags)
                )
                guard lu.valide else { return nil }
                raccourci = lu
                arme = false
            }
            return nil
        }
    }

    private func cesserDEcouter() {
        ecoute.map(NSEvent.removeMonitor)
        ecoute = nil
    }

    /// Modificateurs d'AppKit au format de Carbon.
    static func carbon(_ drapeaux: NSEvent.ModifierFlags) -> UInt32 {
        var resultat: UInt32 = 0
        if drapeaux.contains(.command) {
            resultat |= UInt32(cmdKey)
        }
        if drapeaux.contains(.option) {
            resultat |= UInt32(optionKey)
        }
        if drapeaux.contains(.control) {
            resultat |= UInt32(controlKey)
        }
        if drapeaux.contains(.shift) {
            resultat |= UInt32(shiftKey)
        }
        return resultat
    }
}
