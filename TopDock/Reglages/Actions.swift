import Carbon.HIToolbox
import Foundation

// MARK: - Actions et raccourcis

extension Reglages {
    /// Ce que fait un geste sur le logo d'une fenêtre (parmi les actions qui existent déjà).
    enum ActionLogo: String, Codable, CaseIterable, Sendable {
        /// La fenêtre (ou son groupe) au premier plan : le clic habituel.
        case premierPlan
        /// Une nouvelle fenêtre de l'app, par son menu « Nouvelle fenêtre ».
        case nouvelleFenetre
        case fermerFenetre
        case masquerApp
        case rien
    }

    /// Ce que fait un geste sur une pastille.
    enum ActionPastille: String, Codable, CaseIterable, Sendable {
        /// Rester sur ce bureau, le focus à sa fenêtre la plus en avant : le clic habituel.
        case allerAuBureau
        /// Fermer le bureau s'il n'a aucune fenêtre ni icône ; sinon rien.
        case fermerSiVide
        case rien

        /// Les choix des Préférences pour `geste` : fermer un bureau, seulement au clic du milieu (un clic pour
        /// aller sur un bureau vide ne doit pas le fermer).
        static func offertes(pour geste: GesteSouris) -> [ActionPastille] {
            geste == .clicMilieu ? allCases : allCases.filter { $0 != .fermerSiVide }
        }
    }

    /// Geste de la souris réglable (le clic droit ouvre toujours le menu).
    enum GesteSouris: String, Codable, CaseIterable, Sendable {
        case clic, optionClic, clicMilieu
    }

    /// Quand se ferme ce qu'un clic réglé pour fermer a visé.
    enum MomentFermeture: String, Codable, CaseIterable, Sendable {
        /// Estompé d'abord, fermé quand la souris quitte la barre et les aperçus : un autre clic dessus l'annule.
        case finDuSurvol
        /// Fermé au clic, et retiré aussitôt de la barre et des aperçus.
        case aussitot
    }

    /// Un geste de la souris ferme une fenêtre ou un bureau (`momentFermeture` compte).
    var unClicFerme: Bool {
        GesteSouris.allCases.contains { actionLogo($0) == .fermerFenetre || actionPastille($0) == .fermerSiVide }
    }

    /// Ce qu'un raccourci global déclenche.
    enum ActionRaccourci: String, Codable, CaseIterable, Sendable {
        case bureau1, bureau2, bureau3, bureau4, bureau5, bureau6, bureau7, bureau8, bureau9
        case montrerCacher
        case reglages
        /// « Enregistrer un rapport » : activité des 30 dernières secondes et état des barres, en local.
        case rapport

        /// Numéro du bureau visé (1 à 9), pour « Aller au bureau N ».
        var numeroBureau: Int? {
            switch self {
            case .bureau1: 1
            case .bureau2: 2
            case .bureau3: 3
            case .bureau4: 4
            case .bureau5: 5
            case .bureau6: 6
            case .bureau7: 7
            case .bureau8: 8
            case .bureau9: 9
            case .montrerCacher, .rapport, .reglages: nil
            }
        }
    }

    /// Une combinaison de touches (code de touche et modificateurs au format de Carbon).
    struct Raccourci: Codable, Hashable, Sendable {
        var code: UInt32
        var modificateurs: UInt32

        /// « ⌃⌥1 » : les modificateurs dans l'ordre de macOS, puis la touche.
        var texte: String {
            let symboles: [(UInt32, String)] = [
                (UInt32(controlKey), "⌃"), (UInt32(optionKey), "⌥"), (UInt32(shiftKey), "⇧"), (UInt32(cmdKey), "⌘"),
            ]
            return symboles.filter { modificateurs & $0.0 != 0 }.map(\.1).joined() + Self.touche(code)
        }

        /// Au moins ⌃, ⌥ ou ⌘ : une touche seule (ou avec ⇧) taperait du texte.
        var valide: Bool {
            modificateurs & UInt32(controlKey | optionKey | cmdKey) != 0
        }

        /// Touches sans caractère, et chiffres (gravés aussi sur un clavier AZERTY, où ils demandent ⇧).
        private static let touches: [UInt32: String] = [
            UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2", UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4",
            UInt32(kVK_ANSI_5): "5", UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
            UInt32(kVK_ANSI_9): "9", UInt32(kVK_ANSI_0): "0",
            UInt32(kVK_LeftArrow): "←", UInt32(kVK_RightArrow): "→", UInt32(kVK_UpArrow): "↑",
            UInt32(kVK_DownArrow): "↓", UInt32(kVK_Return): "↩", UInt32(kVK_ANSI_KeypadEnter): "⌤",
            UInt32(kVK_Tab): "⇥", UInt32(kVK_Delete): "⌫", UInt32(kVK_ForwardDelete): "⌦",
            UInt32(kVK_Escape): "⎋", UInt32(kVK_Home): "↖", UInt32(kVK_End): "↘",
            UInt32(kVK_PageUp): "⇞", UInt32(kVK_PageDown): "⇟", UInt32(kVK_ANSI_KeypadClear): "⌧",
            UInt32(kVK_Help): "?",
            UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3", UInt32(kVK_F4): "F4",
            UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6", UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8",
            UInt32(kVK_F9): "F9", UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
            UInt32(kVK_F13): "F13", UInt32(kVK_F14): "F14", UInt32(kVK_F15): "F15", UInt32(kVK_F16): "F16",
            UInt32(kVK_F17): "F17", UInt32(kVK_F18): "F18", UInt32(kVK_F19): "F19", UInt32(kVK_F20): "F20",
        ]

        /// Nom de la touche : gravé sur le clavier, sinon lu dans sa disposition ; `#code` si elle ne le dit pas.
        static func touche(
            _ code: UInt32,
            disposition: (UInt32) -> String? = DispositionClavier.caractere
        ) -> String {
            if code == UInt32(kVK_Space) {
                return String(localized: "Espace", comment: "Space bar, in a keyboard shortcut")
            }
            if let touche = touches[code] {
                return touche
            }
            // Des touches sans caractère (Eisu, menu d'un clavier PC) rendent un caractère de contrôle, invisible.
            guard let caractere = disposition(code), !caractere.isEmpty,
                  !caractere.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else {
                return "#\(code)"
            }
            // Pas de capitale d'une seule lettre (ß donnerait SS) : la touche telle quelle.
            let capitale = caractere.uppercased()
            return capitale.count == caractere.count ? capitale : caractere
        }
    }

    /// Action d'un geste sur un logo.
    func actionLogo(_ geste: GesteSouris) -> ActionLogo {
        switch geste {
        case .clic: actionClicLogo
        case .optionClic: actionOptionClicLogo
        case .clicMilieu: actionClicMilieuLogo
        }
    }

    /// Action d'un geste sur une pastille.
    func actionPastille(_ geste: GesteSouris) -> ActionPastille {
        switch geste {
        case .clic: actionClicPastille
        case .optionClic: actionOptionClicPastille
        case .clicMilieu: actionClicMilieuPastille
        }
    }

    /// Clés du clic du milieu quand « Rien » était son défaut.
    private enum ClesClicMilieu: String, CodingKey {
        case actionClicMilieuLogo, actionClicMilieuPastille
    }

    /// Clic du milieu enregistré sous son ancienne clé : seul un choix autre que « Rien » est repris, « Rien »
    /// (l'ancien défaut) laisse les actions par défaut.
    static func clicMilieuAncien(_ decoder: Decoder) -> (logo: ActionLogo?, pastille: ActionPastille?) {
        guard let conteneur = try? decoder.container(keyedBy: ClesClicMilieu.self) else { return (nil, nil) }
        let logo = try? conteneur.decodeIfPresent(ActionLogo.self, forKey: .actionClicMilieuLogo)
        let pastille = try? conteneur.decodeIfPresent(ActionPastille.self, forKey: .actionClicMilieuPastille)
        return (logo.flatMap { $0 == .rien ? nil : $0 }, pastille.flatMap { $0 == .rien ? nil : $0 })
    }

    /// Le même raccourci pour deux actions : la seconde ne serait jamais déclenchée.
    var raccourcisEnConflit: Set<String> {
        var vus: [Raccourci: String] = [:]
        var conflits = Set<String>()
        for (action, raccourci) in raccourcis.sorted(by: { $0.key < $1.key }) {
            if let premiere = vus[raccourci] {
                conflits.formUnion([premiere, action])
            } else {
                vus[raccourci] = action
            }
        }
        return conflits
    }
}
