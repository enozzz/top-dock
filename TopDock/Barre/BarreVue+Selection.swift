import AppKit

// MARK: - Repères de la sélection

/// Repères des éléments sélectionnés : un cadre neutre partagé par chaque série d'éléments contigus
/// (`StyleCadreSelection`), et un petit tremblement (`Tremblement`) qui les distingue d'un groupe et de
/// la fenêtre au premier plan ; les logos choisis sont à pleine opacité, même sur un bureau non affiché.
/// Les cadres apparaissent et disparaissent sans animation (celui des pastilles glisse ensuite avec leurs formes,
/// `CalquesContour`) et sont absents des copies du fantôme ; plus marqués avec « Augmenter le contraste ».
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
            poserCadresBureaux(suitesBureaux(bureaux), style: style)
            tremblerPastilles(bureaux, actif: tremble)
        }
    }

    /// Séries de pastilles choisies qui se suivent ; le bloc emmené avec ⌘ (`blocRange`) en est une seule, ses
    /// pastilles serrées ou non.
    func suitesBureaux(_ bureaux: Set<UInt64>) -> [[UInt64]] {
        // Dans l'ordre de la barre, de gauche à droite : après un rangement en partie, celui de l'ordre lu.
        let bloc = ordre.filter { blocRange.contains($0) && bureaux.contains($0) }
        let autres = StyleCadreSelection.suites(ordre, choisis: bureaux.subtracting(bloc))
        return bloc.isEmpty ? autres : autres + [bloc]
    }

    /// Cadre qui englobe la pastille d'un bureau, ou un logo (tests).
    func repere(bureau: UInt64) -> CALayer? {
        contour(bureau: bureau)?.calque
    }

    /// Contour de la série où est la pastille d'un bureau (tests).
    func contour(bureau: UInt64) -> CalquesContour? {
        cadresBureaux.values.first { $0.bureaux.contains(bureau) }?.contour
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

    /// Actions VoiceOver « Déplacer à gauche » et « Déplacer à droite » d'une pastille, puis « Déplacer N bureaux … »
    /// pour une pastille d'un bloc sélectionné, seulement celles qui sont possibles (pas au bout de la rangée).
    func actionsRangement(bureau: UInt64) -> [NSAccessibilityCustomAction] {
        guard accessibilite.ranger != nil else { return [] }
        return accessibilite.rangement(bureau).flatMap { cotes in
            let offerts = (cotes.gauche ? [CoteRangement.gauche] : []) + (cotes.droite ? [.droite] : [])
            let bloc = cotes.bloc > 1
            return offerts.map { cote in
                let nom = if bloc {
                    BarresController.texteDeplacerBureaux(cotes.bloc, vers: cote)
                } else {
                    cote == .gauche ? BarresController.texteDeplacerAGauche : BarresController.texteDeplacerADroite
                }
                return NSAccessibilityCustomAction(name: nom) { [weak self] in
                    MainActor.assumeIsolated {
                        self?.accessibilite.ranger?(bureau, cote, bloc) ?? false
                    }
                }
            }
        }
    }
}

// Les actions (non `Sendable`) sortent de `assumeIsolated` par une variable, comme le test de cible
// de la barre : AppKit les demande sur le fil principal.

extension ElementPastille {
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        let (vue, bureau) = (vue, bureau)
        nonisolated(unsafe) var actions: [NSAccessibilityCustomAction]?
        MainActor.assumeIsolated {
            actions = vue.map { vue in
                vue.actionsSelection(bureau: bureau, fenetre: nil) + vue.actionsRangement(bureau: bureau)
            }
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
