import AppKit

// MARK: - Repères de la sélection

/// Repères des éléments sélectionnés : un cadre neutre partagé par chaque série d'éléments contigus
/// (`StyleCadreSelection`), et un petit tremblement (`Tremblement`) qui les distingue d'un groupe et de
/// la fenêtre au premier plan ; les logos choisis sont à pleine opacité, même sur un bureau non affiché.
/// Les cadres sont posés sans animation et absents des copies du fantôme ; plus marqués avec
/// « Augmenter le contraste ».
extension BarreVue {
    static let nomRepere = "selection"

    /// Pose ou retire les repères : `fenetres` et `bureaux` sont les éléments sélectionnés (ceux des
    /// autres barres sont ignorés). Les logos non sélectionnés reprennent l'opacité de leur pastille.
    func marquerSelection(fenetres: Set<CGWindowID>, bureaux: Set<UInt64>, contraste: Bool) {
        let style = StyleCadreSelection.pour(sombre: fond.sombre, contraste: contraste)
        let tremble = !ressorts.animationsReduites && !ressorts.modePerformance
        changerCalques(anime: false) {
            for bureau in ordre {
                guard let calques = calques(du: bureau) else { continue }
                let ids = calques.montrees.map(\.fenetre.id)
                calques.poserCadresSelection(StyleCadreSelection.suites(ids, choisis: fenetres), style: style)
                calques.trembler(fenetres, actif: tremble)
                calques.mettreEnAvant(fenetres)
            }
            poserCadresBureaux(StyleCadreSelection.suites(ordre, choisis: bureaux), style: style)
            tremblerPastilles(bureaux, actif: tremble)
        }
    }

    /// Cadre qui englobe la pastille d'un bureau, ou un logo (tests).
    func repere(bureau: UInt64) -> CALayer? {
        cadresBureaux.values.first { $0.bureaux.contains(bureau) }?.calque
    }

    func repere(logo id: CGWindowID, bureau: UInt64) -> CALayer? {
        calques(du: bureau)?.cadreSelection(de: id)
    }
}

// MARK: - VoiceOver

/// L'état sélectionné (`isAccessibilitySelected`, « sélectionné » dans le libellé) et les actions
/// « Sélectionner » et « Désélectionner » des logos et des pastilles. « Affiché » reste dans le
/// libellé d'une pastille, distinct de la sélection.
extension BarreVue {
    /// Un élément de la barre vient d'entrer dans la sélection ou d'en sortir : VoiceOver relit son
    /// libellé et la sélection de la barre. Rien si aucun client ne lit la barre ou si VoiceOver est
    /// éteint.
    func signalerSelectionAccessible(_ changes: Set<ElementSelection>) {
        guard !changes.isEmpty, accessibilite.demandee, !accessibilite.retiree, accessibilite.voiceOverActif() else {
            return
        }
        var touches = false
        for element in changes {
            let cible: NSAccessibilityElement? = switch element {
            case let .bureau(bureau): accessibilite.pastilles[bureau]
            case let .fenetre(id): accessibilite.logos[id]
            }
            guard let cible else { continue }
            touches = true
            accessibilite.poster(cible, .titleChanged)
        }
        if touches {
            accessibilite.poster(self, .selectedChildrenChanged)
        }
    }

    /// Les éléments sélectionnés de cette barre (pastilles et logos), dans l'ordre de lecture.
    override func accessibilitySelectedChildren() -> [Any]? {
        (accessibilityChildren() ?? []).filter { enfant in
            switch enfant {
            case let pastille as ElementPastille: accessibilite.selectionne(pastille.bureau, nil)
            case let logo as ElementLogo: accessibilite.selectionne(logo.bureau, logo.fenetre)
            default: false
            }
        }
    }

    /// Aide de la barre : comment choisir plusieurs éléments.
    override func accessibilityHelp() -> String? {
        String(
            localized: "⌘ + clic, ou l'action « Sélectionner », pour choisir plusieurs fenêtres ou bureaux",
            comment: "VoiceOver help of the bar; « Sélectionner » is the name of the VoiceOver action"
        )
    }

    /// Actions personnalisées d'un élément : « Désélectionner » s'il est sélectionné, sinon
    /// « Sélectionner ».
    func actionsSelection(bureau: UInt64, fenetre: CGWindowID?) -> [NSAccessibilityCustomAction] {
        guard accessibilite.basculerSelection != nil else { return [] }
        let choisi = accessibilite.selectionne(bureau, fenetre)
        let nom = choisi
            ? String(localized: "Désélectionner", comment: "VoiceOver action")
            : String(localized: "Sélectionner", comment: "VoiceOver action")
        let action = NSAccessibilityCustomAction(name: nom) { [weak self] in
            MainActor.assumeIsolated {
                self?.accessibilite.basculerSelection?(bureau, fenetre, !choisi) ?? false
            }
        }
        return [action]
    }
}

// Les actions (non `Sendable`) sortent de `assumeIsolated` par une variable, comme le test de cible
// de la barre : AppKit les demande sur le fil principal.

extension ElementPastille {
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        let (vue, bureau) = (vue, bureau)
        nonisolated(unsafe) var actions: [NSAccessibilityCustomAction]?
        MainActor.assumeIsolated {
            actions = vue?.actionsSelection(bureau: bureau, fenetre: nil)
        }
        return actions
    }
}

extension ElementLogo {
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        let (vue, bureau, fenetre) = (vue, bureau, fenetre)
        nonisolated(unsafe) var actions: [NSAccessibilityCustomAction]?
        MainActor.assumeIsolated {
            actions = vue.map { vue in
                vue.actionsSelection(bureau: bureau, fenetre: fenetre) + vue.actionsGroupe(fenetre: fenetre)
            }
        }
        return actions
    }

    override func isAccessibilitySelected() -> Bool {
        let (vue, bureau, fenetre) = (vue, bureau, fenetre)
        return MainActor.assumeIsolated { vue?.accessibilite.selectionne(bureau, fenetre) ?? false }
    }
}
