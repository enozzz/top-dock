import Foundation

/// Un module de Top Dock : une fonction qu'on allume, règle et rétablit à part. Les modules forment un
/// arbre (un enfant n'agit que si son parent est actif), que la fenêtre Réglages suit exactement.
///
/// Chaque réglage de `Reglages` appartient à un seul module (sauf `lancementALOuverture`, qui reflète
/// l'état de macOS et n'est jamais rétabli) : c'est ce qui permet de rétablir un module sans toucher
/// aux autres.
enum Module: String, CaseIterable, Identifiable, Sendable {
    case general
    case bureaux
    case icones
    case etagere
    case organiser
    case apercus
    case sansClic
    case actions
    case apparence
    case position
    case place
    case ecrans
    case focusEcrans
    case missionControl
    case performance

    var id: String {
        rawValue
    }

    /// Module dont celui-ci dépend.
    var parent: Module? {
        switch self {
        case .etagere, .organiser: .icones
        case .sansClic: .apercus
        case .focusEcrans: .ecrans
        case .actions, .apercus, .apparence, .bureaux, .ecrans, .general, .icones, .missionControl, .performance,
             .place, .position: nil
        }
    }

    /// Modules qui dépendent directement de celui-ci, dans l'ordre de la barre latérale.
    var enfants: [Module] {
        Module.allCases.filter { $0.parent == self }
    }

    /// Ce module et tous ceux qui en dépendent.
    var descendance: [Module] {
        [self] + enfants.flatMap(\.descendance)
    }

    /// Profondeur dans l'arbre (0 : module de premier niveau).
    var profondeur: Int {
        parent.map { $0.profondeur + 1 } ?? 0
    }

    /// Modules dans l'ordre de la barre latérale : chaque parent suivi de ses enfants.
    static var ordreAffichage: [Module] {
        allCases.filter { $0.parent == nil }.flatMap(\.descendance)
    }

    var titre: String {
        switch self {
        case .general: String(localized: "Général")
        case .bureaux: String(localized: "Bureaux")
        case .icones: String(localized: "Icônes", comment: "Settings module: app icons in the bar")
        case .etagere: String(localized: "Étagère", comment: "Settings module: apps without windows and kept apps")
        case .organiser: String(localized: "Organiser")
        case .apercus: String(localized: "Aperçus")
        case .sansClic: String(localized: "Sans clic")
        case .apparence: String(localized: "Apparence", comment: "Settings module: glass and transparency")
        case .ecrans: String(localized: "Écrans", comment: "Settings module: displays")
        case .focusEcrans: String(
                localized: "Focus entre écrans",
                comment: "Settings module: focus follows the display"
            )
        case .missionControl: String(
                localized: "Icônes dans Mission Control",
                comment: "Settings module: big app icons in Mission Control"
            )
        case .place: String(
                localized: "Ordre d'importance",
                comment: "Settings module: what gives way first when space runs out"
            )
        case .position: String(
                localized: "Position dans la barre",
                comment: "Settings module: where the bar sits, what it may cover, its edges and margins"
            )
        case .actions: String(
                localized: "Clics et raccourcis",
                comment: "Settings module: clicks and keyboard shortcuts"
            )
        case .performance: String(
                localized: "Performance",
                comment: "Settings module: reduce what Top Dock consumes"
            )
        }
    }

    /// Symbole SF de la barre latérale.
    var symbole: String {
        switch self {
        case .general: "gearshape"
        case .bureaux: "rectangle.split.3x1"
        case .icones: "app.dashed"
        case .etagere: "tray"
        case .organiser: "hand.draw"
        case .apercus: "rectangle.on.rectangle"
        case .sansClic: "cursorarrow.motionlines"
        case .apparence: "paintbrush"
        case .ecrans: "display.2"
        case .focusEcrans: "cursorarrow.rays"
        case .missionControl: "rectangle.3.group"
        case .place: "arrow.left.and.right"
        case .position: "arrow.left.and.right.square"
        case .actions: "cursorarrow.click.2"
        case .performance: "gauge.with.dots.needle.33percent"
        }
    }

    /// Interrupteur du module, s'il en a un (affiché dans la barre latérale).
    var interrupteur: WritableKeyPath<Reglages, Bool>? {
        switch self {
        case .bureaux: \.bureauxAffiches
        case .icones: \.logosAffiches
        case .organiser: \.glisserDeposer
        case .apercus: \.apercus
        case .sansClic: \.modeSansClic
        case .focusEcrans: \.focusEntreEcrans
        case .missionControl: \.iconesMissionControl
        case .performance: \.modePerformance
        case .actions, .apparence, .ecrans, .etagere, .general, .place, .position: nil
        }
    }

    /// Libellé de l'interrupteur en haut de la page du module.
    var libelleInterrupteur: String {
        switch self {
        case .bureaux: String(localized: "Afficher les pastilles des bureaux")
        case .icones: String(localized: "Afficher les icônes des fenêtres")
        case .organiser: String(localized: "Glisser une icône dans sa pastille")
        case .apercus: String(localized: "Afficher les aperçus au survol")
        case .sansClic: String(localized: "Choisir une fenêtre sans cliquer")
        case .focusEcrans: String(localized: "Donner le focus à l'écran où arrive la souris")
        case .missionControl: String(localized: "Afficher de grandes icônes dans Mission Control")
        case .performance: String(localized: "Mode performance", comment: "Settings switch and menu item")
        case .actions, .apparence, .ecrans, .etagere, .general, .place, .position: titre
        }
    }

    /// Ce que fait le module, en une phrase sous son interrupteur.
    var resume: String {
        switch self {
        case .bureaux: String(localized: """
            Une pastille par bureau, avec les icônes de ses fenêtres. Coupé : la barre ne montre que les icônes.
            """)
        case .icones: String(localized: """
            Une icône par fenêtre, dans la pastille de son bureau. Coupé : la barre ne montre que les bureaux.
            """)
        case .organiser: String(localized: """
            Fermer, grouper ou dupliquer des fenêtres en glissant leur icône ; déplacer Top Dock en emmenant une \
            pastille de côté.
            """)
        case .apercus: String(localized: "Des miniatures des fenêtres s'ouvrent sous la barre.")
        case .sansClic: String(localized: """
            Une pause sur une miniature retient sa fenêtre ; quitter les aperçus la met au premier plan.
            """)
        case .focusEcrans: String(localized: "La fenêtre la plus en avant de cet écran reçoit le focus.")
        case .missionControl: String(localized: """
            Chaque fenêtre de Mission Control porte en grand l'icône de son app : on la reconnaît d'un coup d'œil.
            """)
        case .performance: String(localized: """
            Réduit le travail de Top Dock (processeur, batterie) en coupant ce qui n'est pas indispensable. Vos \
            préférences sont gardées et reviennent quand vous le désactivez.
            """)
        case .actions, .apparence, .ecrans, .etagere, .general, .place, .position: ""
        }
    }

    /// Réglages propres à ce module (sans ceux de ses enfants).
    var champs: [ChampReglage] {
        switch self {
        case .general:
            // Le contenu de la barre porte les interrupteurs des Bureaux et des Icônes.
            [ChampReglage(\.contenu), ChampReglage(\.autorisationsAuDemarrage)]
        case .bureaux:
            [
                ChampReglage(\.bureauxMontres), ChampReglage(\.cacherBureauxVides), ChampReglage(\.boutonAjout),
                ChampReglage(\.survol),
                ChampReglage(\.delaiSurvolPastille),
                ChampReglage(\.extensionAuSurvol), ChampReglage(\.largeurMaxPastille),
                ChampReglage(\.largeurMinPastille),
                ChampReglage(\.glisserFenetres),
            ]
        case .icones:
            [
                ChampReglage(\.iconesDe), ChampReglage(\.tailleLogo), ChampReglage(\.margeIcones),
                ChampReglage(\.ordreLogos), ChampReglage(\.loupe),
                ChampReglage(\.agrandissementLoupe), ChampReglage(\.logosAutresBureauxActifs),
                ChampReglage(\.regrouperParApp), ChampReglage(\.regrouperDansLesGroupes),
                ChampReglage(\.repereFocus), ChampReglage(\.fenetresReduites), ChampReglage(\.fenetresSecondaires),
                ChampReglage(\.rouvrirReduite), ChampReglage(\.badgesApps), ChampReglage(\.badgesSur),
            ]
        case .etagere:
            [
                ChampReglage(\.appsSansFenetre), ChampReglage(\.etagereAuSurvol), ChampReglage(\.eteintesEnCouleur),
                ChampReglage(\.gardeesCourant), ChampReglage(\.gardeesAutres), ChampReglage(\.gardeesSansBureau),
                ChampReglage(\.gardeesSansDoublon), ChampReglage(\.gardeesRestent),
            ]
        case .organiser:
            [ChampReglage(\.glisserDeposer)]
        case .apercus:
            [
                ChampReglage(\.apercus), ChampReglage(\.apercusDistincts), ChampReglage(\.apercusCourant),
                // Communs, ceux des autres bureaux suivent : un changement ne compte qu'une fois.
                ChampReglage(\.apercusAutres, compte: \.apercusDistincts),
                ChampReglage(\.delaiApercus), ChampReglage(\.delaiApercusLoupe), ChampReglage(\.delaiTailleReelle),
                ChampReglage(\.delaiVoisineReelle), ChampReglage(\.delaiFermetureApercus),
            ]
        case .sansClic:
            [
                ChampReglage(\.modeSansClic), ChampReglage(\.dureeSansClic), ChampReglage(\.sansClicMouvement),
                ChampReglage(\.sansClicBureau), ChampReglage(\.sansClicBureauSeul),
            ]
        case .apparence:
            [
                ChampReglage(\.fondFlou), ChampReglage(\.opaciteLogoActif), ChampReglage(\.opaciteLogoAutre),
                ChampReglage(\.opaciteEtagere),
            ]
        case .ecrans:
            [
                ChampReglage(\.ecransMasques), ChampReglage(\.suivreBarreMenus), ChampReglage(\.masquageAutomatique),
                ChampReglage(\.surchargesPageEcrans),
                ChampReglage(\.porteeBureaux), ChampReglage(\.autresEcransAuSurvol),
                ChampReglage(\.porteeIconesSeules),
                ChampReglage(\.porteeEtagere), ChampReglage(\.opaciteAutresEcrans),
            ]
        case .focusEcrans:
            [ChampReglage(\.focusEntreEcrans), ChampReglage(\.delaiFocusEcrans)]
        case .missionControl:
            [ChampReglage(\.iconesMissionControl), ChampReglage(\.tailleIconesMissionControl)]
        case .performance:
            [ChampReglage(\.modePerformance)]
        case .place:
            [
                ChampReglage(\.importance), ChampReglage(\.pastillesConfort), ChampReglage(\.etagerePlusN),
                ChampReglage(\.etagereSeCache), ChampReglage(\.importanceEcrans),
            ]
        case .position:
            [
                ChampReglage(\.margeNormale), ChampReglage(\.margeReduite), ChampReglage(\.zones),
                ChampReglage(\.blocsPositionEcrans),
            ]
        case .actions:
            [
                ChampReglage(\.actionClicLogo), ChampReglage(\.actionOptionClicLogo),
                ChampReglage(\.actionClicMilieuLogo),
                ChampReglage(\.actionClicPastille), ChampReglage(\.actionOptionClicPastille),
                ChampReglage(\.actionClicMilieuPastille), ChampReglage(\.raccourcis),
                ChampReglage(\.margeHautBureau), ChampReglage(\.margeHautSaufCourant),
                ChampReglage(\.momentFermeture),
            ]
        }
    }

    /// Réglages de ce module et de ses enfants.
    var champsAvecEnfants: [ChampReglage] {
        descendance.flatMap(\.champs)
    }

    /// Nombre de réglages de ce module et de ses enfants qui diffèrent de leur valeur par défaut.
    func modifications(dans reglages: Reglages) -> Int {
        champsAvecEnfants.count(where: { $0.modifie(reglages) })
    }

    /// Les mêmes réglages, ceux de ce module et de ses enfants remis à leur valeur par défaut.
    func reinitialiser(_ reglages: Reglages) -> Reglages {
        var resultat = reglages
        for champ in champsAvecEnfants {
            champ.reinitialiser(&resultat)
        }
        return resultat
    }

    /// Tous les modules remis à leur valeur par défaut ; le lancement à l'ouverture de session (état
    /// de macOS) est gardé.
    static func toutReinitialiser(_ reglages: Reglages) -> Reglages {
        var resultat = Reglages.standard
        resultat.lancementALOuverture = reglages.lancementALOuverture
        return resultat
    }

    /// Nombre de réglages qui diffèrent de leur valeur par défaut, tous modules confondus.
    static func modificationsTotales(dans reglages: Reglages) -> Int {
        allCases.reduce(0) { $0 + $1.champs.count(where: { $0.modifie(reglages) }) }
    }

    /// Pourquoi ce module est sans effet avec ces réglages (`nil` : il agit). La fenêtre Réglages le
    /// grise et affiche la raison.
    func raisonInactif(_ generaux: Reglages) -> String? {
        let reglages = generaux.contenuElargi
        if let parent, let interrupteur = parent.interrupteur, !reglages[keyPath: interrupteur] {
            return String(localized: "Demande : \(parent.titre)", comment: "Settings: module needs another one")
        }
        switch self {
        // Avant le mode performance : le couper ne rendrait pas le module disponible.
        case .missionControl where indisponible:
            return String(localized: "Demande macOS 27 ou plus récent.", comment: "Settings: module is unavailable")
        case .apercus where reglages.modePerformance, .focusEcrans where reglages.modePerformance,
             .missionControl where reglages.modePerformance:
            return String(
                localized: "Coupé par le mode performance. Vos préférences sont gardées.",
                comment: "Settings: module is turned off"
            )
        case .apercus where !reglages.logosAffiches && reglages.reglagesApercus(courant: true).mode == .fenetres
            && reglages.reglagesApercus(courant: false).mode == .fenetres:
            return String(localized: "Demande : \(Module.icones.titre)", comment: "Settings: module needs another one")
        default:
            return parent?.raisonInactif(reglages)
        }
    }
}

extension Module {
    /// Module coupé en entier par le mode performance : son interrupteur ne ferait rien.
    func coupeParPerformance(_ reglages: Reglages) -> Bool {
        guard reglages.modePerformance, !indisponible else { return false }
        return self == .apercus || self == .focusEcrans || self == .missionControl
            || (self == .sansClic && reglages.apercus)
    }

    /// Module que ce macOS ne permet pas : son interrupteur et ses réglages sont grisés.
    var indisponible: Bool {
        self == .missionControl && !IconesMissionControl.disponible
    }

    /// Ce que le mode performance change sur cette page (`nil` : rien, ou le module est coupé en entier).
    /// Bureaux, Icônes et Écrans : dit même si rien n'est allumé, leurs options coupées y sont grisées
    /// quelle que soit leur valeur. Rien sur une page dont le contenu est éteint : ce n'est pas le mode.
    func effetPerformance(_ reglages: Reglages) -> String? {
        guard reglages.modePerformance else { return nil }
        let surcharges = reglages.surchargesEcrans.values
        switch self {
        case .bureaux where reglages.contenuElargi.bureauxAffiches:
            return String(localized: "Mode performance : le survol n'affiche plus les bureaux, seul le clic y va.")
        case .icones where reglages.contenuElargi.logosAffiches:
            return String(localized: """
            Mode performance : loupe, titres, ombres, badges et repère de la fenêtre qui a le focus sont coupés.
            """)
        case .apparence where reglages.fondFlou == .toujours || surcharges.contains { $0.fondFlou == .toujours }:
            return String(localized: """
            Mode performance : le fond flou ne reste que si la barre passe devant les menus ou les icônes.
            """)
        case .ecrans:
            return String(localized: """
            Mode performance : il passe avant les préférences propres à un écran (survol, loupe, aperçus, fond).
            """)
        default:
            return nil
        }
    }
}

/// Un réglage de `Reglages`, vu sans son type : pour le comparer à sa valeur par défaut et l'y remettre.
struct ChampReglage {
    let modifie: (Reglages) -> Bool
    let reinitialiser: (inout Reglages) -> Void

    init(_ chemin: WritableKeyPath<Reglages, some Equatable>) {
        modifie = { $0[keyPath: chemin] != Reglages.standard[keyPath: chemin] }
        reinitialiser = { $0[keyPath: chemin] = Reglages.standard[keyPath: chemin] }
    }

    /// Un réglage qui ne compte comme changé que si `compte` est vrai (sinon il en suit un autre).
    init(_ chemin: WritableKeyPath<Reglages, some Equatable>, compte: KeyPath<Reglages, Bool>) {
        modifie = { $0[keyPath: compte] && $0[keyPath: chemin] != Reglages.standard[keyPath: chemin] }
        reinitialiser = { $0[keyPath: chemin] = Reglages.standard[keyPath: chemin] }
    }
}
