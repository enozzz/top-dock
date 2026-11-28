import AppKit

// MARK: - Fond commun des groupes

/// Repère des logos d'un groupe, à la manière des dossiers d'iOS : un fond arrondi commun qui englobe
/// les logos contigus du groupe (ils sont côte à côte dans la pastille), de la couleur du groupe à
/// opacité douce (« automatique » : gris neutre, blanc sur le verre sombre, noir sur le clair), bordé
/// de 1 pt avec « Augmenter le contraste ». Il se distingue du cadre de la sélection, qui peut
/// l'entourer. Sous-calque du fond de la pastille, pas des logos : l'opacité réduite des logos d'un
/// bureau non affiché ne le rend pas illisible. Recalé sur les cadres des logos à chaque disposition et
/// à chaque pas de la loupe (`CalquesPastille.ajusterReperes`), où il grossit avec eux ; posé sans
/// animation, absent du fantôme. Le nom du groupe est dans la bulle de la loupe et dans VoiceOver.
extension BarreVue {
    static let nomRepereGroupe = "groupe"

    /// Pose, met à jour ou retire les fonds : `groupeDe` donne le groupe de chaque fenêtre groupée
    /// (celles des autres barres sont ignorées), `couleurs` la couleur de chaque groupe. Rien n'est
    /// touché quand rien ne change.
    func marquerGroupes(_ groupeDe: [CGWindowID: UUID], couleurs: [UUID: CouleurGroupe], contraste: Bool) {
        let sombre = fond.sombre
        changerCalques(anime: false) {
            for bureau in ordre {
                guard let calques = calques(du: bureau) else { continue }
                calques.poserFonds(Self.suites(calques.montrees.map(\.fenetre.id), groupeDe: groupeDe)) { groupe in
                    teintesGroupes.teinte(couleurs[groupe] ?? .automatique, sombre: sombre, contraste: contraste)
                }
            }
        }
    }

    /// Suites de logos contigus d'un même groupe dans une pastille (`logos` : de gauche à droite).
    static func suites(_ logos: [CGWindowID], groupeDe: [CGWindowID: UUID]) -> [SuiteGroupe] {
        var suites: [SuiteGroupe] = []
        var precedent: UUID?
        for id in logos {
            guard let groupe = groupeDe[id] else {
                precedent = nil
                continue
            }
            if groupe == precedent, let derniere = suites.indices.last {
                suites[derniere].logos.append(id)
            } else {
                suites.append(SuiteGroupe(groupe: groupe, logos: [id]))
            }
            precedent = groupe
        }
        return suites
    }

    /// Fond commun posé sous le groupe d'un logo (tests).
    func repereGroupe(logo id: CGWindowID, bureau: UInt64) -> CALayer? {
        calques(du: bureau)?.fondGroupe(de: id)
    }

    /// Calque qui porte la teinte de la pastille d'un bureau (tests).
    func calquesFond(bureau: UInt64) -> CALayer? {
        calques(du: bureau)?.forme
    }
}

// MARK: - VoiceOver

/// Actions personnalisées d'un logo groupé.
enum ActionGroupeAccessible: CaseIterable {
    case premierPlan
    case renommer
    case dissoudre

    var titre: String {
        switch self {
        case .premierPlan: String(localized: "Mettre le groupe au premier plan", comment: "VoiceOver action on a group")
        case .renommer: String(localized: "Modifier le groupe", comment: "Edit a window group (name and color)")
        case .dissoudre: String(localized: "Dissoudre le groupe", comment: "Ungroup the windows without closing them")
        }
    }
}

extension BarreVue {
    /// « Mettre le groupe au premier plan », « Modifier le groupe » et « Dissoudre le groupe » sur un
    /// logo groupé.
    func actionsGroupe(fenetre: CGWindowID) -> [NSAccessibilityCustomAction] {
        guard accessibilite.groupe(fenetre) != nil, accessibilite.agirSurGroupe != nil else { return [] }
        return ActionGroupeAccessible.allCases.map { action in
            NSAccessibilityCustomAction(name: action.titre) { [weak self] in
                MainActor.assumeIsolated { self?.accessibilite.agirSurGroupe?(fenetre, action) ?? false }
            }
        }
    }

    /// Le groupe de ces logos a changé (créé, renommé, dissous) : VoiceOver relit leur libellé. Rien si
    /// aucun client ne lit la barre ou si VoiceOver est éteint.
    func signalerGroupesAccessibles(_ changes: Set<CGWindowID>) {
        guard !changes.isEmpty, accessibilite.demandee, !accessibilite.retiree, accessibilite.voiceOverActif() else {
            return
        }
        for id in changes.sorted() {
            if let logo = accessibilite.logos[id] {
                accessibilite.poster(logo, .titleChanged)
            }
        }
    }
}
