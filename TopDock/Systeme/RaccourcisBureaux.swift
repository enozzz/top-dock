import CoreGraphics
import Foundation

/// Un raccourci clavier de macOS : touche et modificateurs.
struct Raccourci: Equatable, Sendable {
    let touche: CGKeyCode
    let modificateurs: CGEventFlags

    /// Ctrl + ← et Ctrl + →, les raccourcis par défaut de macOS.
    static let gaucheParDefaut = Raccourci(touche: 123, modificateurs: .maskControl)
    static let droiteParDefaut = Raccourci(touche: 124, modificateurs: .maskControl)

    var description: String {
        var texte = ""
        let noms: [(CGEventFlags, String)] = [
            (.maskControl, "Ctrl + "), (.maskAlternate, "Option + "), (.maskShift, "Maj + "), (.maskCommand, "Cmd + "),
        ]
        for (masque, nom) in noms where modificateurs.contains(masque) {
            texte += nom
        }
        let touches: [CGKeyCode: String] = [123: "←", 124: "→", 125: "↓", 126: "↑"]
        return texte + (touches[touche] ?? "touche \(touche)")
    }
}

/// Raccourcis « Déplacer d’un Space vers la gauche / vers la droite » de Réglages Système > Clavier >
/// Raccourcis clavier… > Mission Control (`nil` : désactivé).
struct RaccourcisEspaces: Equatable, Sendable {
    var gauche: Raccourci?
    var droite: Raccourci?

    static let parDefaut = RaccourcisEspaces(gauche: .gaucheParDefaut, droite: .droiteParDefaut)

    /// Les deux sont actifs : un changement de bureau pas à pas est possible.
    var utilisables: Bool {
        gauche != nil && droite != nil
    }

    /// Identifiants de `AppleSymbolicHotKeys` (domaine `com.apple.symbolichotkeys`).
    static let cleGauche = "79"
    static let cleDroite = "81"

    /// Lit `AppleSymbolicHotKeys`. Une entrée absente vaut le raccourci par défaut (macOS ne l'écrit
    /// qu'une fois modifié) ; `enabled = 0` le désactive ; sinon `value.parameters` = (caractère,
    /// touche, modificateurs au format de `CGEventFlags`).
    static func decoder(_ raccourcis: [String: Any]?) -> RaccourcisEspaces {
        RaccourcisEspaces(
            gauche: lire(raccourcis?[cleGauche], defaut: .gaucheParDefaut),
            droite: lire(raccourcis?[cleDroite], defaut: .droiteParDefaut)
        )
    }

    private static func lire(_ entree: Any?, defaut: Raccourci) -> Raccourci? {
        guard let entree = entree as? [String: Any] else { return defaut }
        if let actif = entree["enabled"] as? NSNumber, !actif.boolValue {
            return nil
        }
        guard let valeur = entree["value"] as? [String: Any],
              let parametres = valeur["parameters"] as? [NSNumber], parametres.count >= 3,
              let touche = CGKeyCode(exactly: parametres[1].intValue), touche != 0xFFFF
        else {
            return defaut
        }
        // Seuls les modificateurs comptent (Fn, ajouté par macOS aux flèches, n'en est pas un ici).
        let masques: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn]
        let lus = CGEventFlags(rawValue: UInt64(parametres[2].uint64Value)).intersection(masques)
        return Raccourci(touche: touche, modificateurs: lus)
    }

    /// Ligne de `--diagnostic`.
    var ligneDiagnostic: String {
        guard utilisables, let gauche, let droite else {
            return "Raccourcis des bureaux voisins : désactivés (glisser une fenêtre sur une pastille est sans effet)"
        }
        let parDefaut = self == .parDefaut ? "par défaut" : "réaffectés"
        return "Raccourcis des bureaux voisins : \(gauche.description) et \(droite.description) (\(parDefaut))"
    }
}

/// Lecture des raccourcis des bureaux et envoi d'un raccourci, derrière un protocole pour les tests.
@MainActor
protocol ClavierBureaux: AnyObject {
    /// Raccourcis lus dans le cache des préférences (sans relire le disque).
    func raccourcis() -> RaccourcisEspaces
    /// Relit le domaine sur disque : une fois au début de chaque opération (emport, repli, Réglages),
    /// pas à chaque pas (l'utilisateur a pu changer les raccourcis dans Réglages Système).
    func relire()
    /// Envoie le raccourci (appui puis relâchement).
    func envoyer(_ raccourci: Raccourci)
}

/// Une touche envoyée : code, appui ou relâchement, et modificateurs posés explicitement.
struct ToucheEnvoyee: Equatable, Sendable {
    let touche: CGKeyCode
    let appui: Bool
    let flags: CGEventFlags
}

extension Raccourci {
    /// Touches des modificateurs (kVK_Control, kVK_Option, kVK_Shift, kVK_Command), dans l'ordre d'appui.
    static let touchesModificateurs: [(masque: CGEventFlags, touche: CGKeyCode)] = [
        (.maskControl, 59), (.maskAlternate, 58), (.maskShift, 56), (.maskCommand, 55),
    ]

    /// Les quatre modificateurs d'un raccourci.
    static let masquesModificateurs: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]

    /// Séquence d'un vrai clavier : chaque modificateur appuyé, la touche appuyée puis relâchée, puis chaque
    /// modificateur relâché. Sans ces relâchements, macOS garde le Ctrl dans son état : le relâchement de la
    /// souris qui suit, ou le clic suivant, le porte (constaté sur macOS 27 : relâchement à
    /// 0x40000 après une bascule emportée, un Ctrl + clic). `tenus` : modificateurs déjà tenus par
    /// l'utilisateur, ni appuyés ni relâchés, portés par chaque événement ; les drapeaux de fin les valent.
    func sequence(tenus: CGEventFlags = []) -> [ToucheEnvoyee] {
        let tenus = tenus.intersection(Self.masquesModificateurs)
        let presents = Self.touchesModificateurs.filter {
            modificateurs.contains($0.masque) && !tenus.contains($0.masque)
        }
        var sequence: [ToucheEnvoyee] = []
        var flags = tenus
        for (masque, touche) in presents {
            flags.insert(masque)
            sequence.append(ToucheEnvoyee(touche: touche, appui: true, flags: flags))
        }
        // Fn sur les flèches, comme le vrai clavier (sur la flèche seulement : jamais d'appui de Fn).
        let fleche = (123 ... 126).contains(touche)
        let flagsTouche = fleche ? flags.union(.maskSecondaryFn) : flags
        sequence.append(ToucheEnvoyee(touche: touche, appui: true, flags: flagsTouche))
        sequence.append(ToucheEnvoyee(touche: touche, appui: false, flags: flagsTouche))
        for (masque, touche) in presents.reversed() {
            flags.remove(masque)
            sequence.append(ToucheEnvoyee(touche: touche, appui: false, flags: flags))
        }
        return sequence
    }
}

/// Raccourcis lus dans les préférences de macOS, envoyés par CGEvent.
@MainActor
final class ClavierSysteme: ClavierBureaux {
    /// Envoi d'une séquence de touches (remplacé dans les tests).
    private let poster: @MainActor ([ToucheEnvoyee]) -> Void
    /// Modificateurs tenus par l'utilisateur (remplacé dans les tests).
    private let tenus: @MainActor () -> CGEventFlags

    /// Relecture du domaine sur disque, puis lecture de la valeur (remplacées dans les tests).
    private let synchroniser: @MainActor () -> Void
    private let copier: @MainActor () -> Any?

    nonisolated static let domaine = "com.apple.symbolichotkeys"

    init(
        tenus: @escaping @MainActor () -> CGEventFlags = { CGEventSource.flagsState(.hidSystemState) },
        poster: @escaping @MainActor ([ToucheEnvoyee]) -> Void = ClavierSysteme.posterCGEvent,
        synchroniser: @escaping @MainActor ()
            -> Void = { CFPreferencesAppSynchronize(ClavierSysteme.domaine as CFString) },
        copier: @escaping @MainActor () -> Any? = {
            CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, ClavierSysteme.domaine as CFString)
        }
    ) {
        self.tenus = tenus
        self.poster = poster
        self.synchroniser = synchroniser
        self.copier = copier
    }

    /// Un raccourci changé dans Réglages Système depuis le lancement (écrit par un autre processus)
    /// n'est dans le cache de cette app qu'après `relire`.
    func raccourcis() -> RaccourcisEspaces {
        RaccourcisEspaces.decoder(copier() as? [String: Any])
    }

    func relire() {
        synchroniser()
    }

    func envoyer(_ raccourci: Raccourci) {
        poster(raccourci.sequence(tenus: tenus()))
    }

    /// Source `hidSystemState`, celle avec laquelle Ctrl + → emporte la fenêtre sur le vrai Mac
    /// (`.privateState` n'a pas été essayé) ; chaque événement porte ses modificateurs explicites.
    static func posterCGEvent(_ touches: [ToucheEnvoyee]) {
        let source = CGEventSource(stateID: .hidSystemState)
        for touche in touches {
            let evenement = CGEvent(keyboardEventSource: source, virtualKey: touche.touche, keyDown: touche.appui)
            evenement?.flags = touche.flags
            evenement?.post(tap: .cghidEventTap)
        }
    }
}
