import AppKit

/// Ce que VoiceOver lit d'une barre : un groupe « Top Dock, écran <nom> » qui contient, dans l'ordre,
/// chaque pastille (bouton « Bureau 3, affiché, 2 fenêtres : … ») suivie de ses logos (boutons au nom
/// de l'app), puis le bouton « Nouveau bureau » quand il est visible.
///
/// Rien n'est construit tant qu'aucun client d'accessibilité (VoiceOver, Inspecteur d'accessibilité)
/// n'a demandé les enfants de la barre ; ensuite, les notifications ne partent que si VoiceOver est
/// allumé, au plus un envoi par tour du fil principal, et seulement si ce qui est lu a changé.
@MainActor
final class AccessibiliteBarre {
    /// Nom d'une app (libellé d'un logo et d'une pastille).
    var nomApp: (Fenetre) -> String = { $0.bundle }
    /// Titres de fenêtres (libellés des logos), lus en une fois ; vides sans titre (mode réduit).
    var titres: ([Fenetre]) -> [CGWindowID: String] = { _ in [:] }
    /// « Appuyer » sur un logo : (pastille, fenêtre) ; met la fenêtre au premier plan, sur son bureau.
    var afficherFenetre: ((Int, CGWindowID) -> Void)?
    /// Un menu contextuel des barres est ouvert : pas d'autre menu.
    var menuOuvert: () -> Bool = { false }
    /// Élément dans la sélection multiple : (bureau, fenêtre ; `nil` pour la pastille).
    var selectionne: (UInt64, CGWindowID?) -> Bool = { _, _ in false }
    /// Actions « Sélectionner » (vrai) et « Désélectionner » (faux) : (bureau, fenêtre, choisir).
    var basculerSelection: ((UInt64, CGWindowID?, Bool) -> Bool)?
    /// « Déplacer à gauche » et « Déplacer à droite » possibles pour un bureau : la pastille seule, puis le bloc
    /// sélectionné dont elle fait partie (`CotesRangement.bloc`) ; vide : rien (pont absent ou écarté).
    var rangement: (UInt64) -> [CotesRangement] = { _ in [] }
    /// Range un bureau, ou son bloc sélectionné (vrai), d'une place vers un côté ; vrai si le rangement est lancé.
    var ranger: ((UInt64, CoteRangement, Bool) -> Bool)?
    /// Nom du groupe d'une fenêtre (« dans le groupe X »), `nil` hors d'un groupe.
    var groupe: (CGWindowID) -> String? = { _ in nil }
    /// Actions « Mettre le groupe au premier plan » et « Dissoudre le groupe » : (fenêtre, action).
    var agirSurGroupe: ((CGWindowID, ActionGroupeAccessible) -> Bool)?
    /// Nom de l'écran ; `nil` : celui de l'écran de la fenêtre de la barre.
    var nomEcran: String?
    /// VoiceOver allumé (sinon, aucune notification n'est calculée ni envoyée).
    var voiceOverActif: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }
    /// Envoi d'une notification (remplacé dans les tests).
    var poster: (Any, NSAccessibility.Notification) -> Void = { element, notification in
        NSAccessibility.post(element: element, notification: notification)
    }

    /// Lance `action` après la réponse à VoiceOver, par la boucle d'événements (mode par défaut) et non
    /// par une tâche : le menu contextuel tient la boucle, et une tâche du fil principal bloquerait
    /// pendant ce temps toutes les autres (lecture de « Nouvelle fenêtre », filets, notifications).
    var differer: (@escaping @MainActor @Sendable () -> Void) -> Void = { action in
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { action() }
        }
    }

    /// Contenus des pastilles, dans l'ordre de la barre (dernière disposition appliquée).
    var contenus: [ContenuPastille] = [] {
        didSet { cacheTitres = nil }
    }

    /// Bureau affiché (retenu) sur l'écran de la barre.
    var affiche: UInt64?
    /// Un client d'accessibilité a demandé les éléments : les changements lui sont signalés.
    private(set) var demandee = false
    /// Barre retirée (écran débranché, fenêtre recréée, masquée) : plus aucun envoi.
    var retiree = false
    /// Dernier état signalé (ou lu par le client), comparé au suivant.
    var dernier: EtatAccessible?
    /// Envoi prévu à la fin de ce tour du fil principal (un seul pour plusieurs changements).
    var envoi: Task<Void, Never>?
    /// Menu demandé par VoiceOver, pas encore ouvert : une deuxième demande est refusée.
    var menuEnAttente = false

    /// Génération des contenus : les enfants sont reconstruits seulement quand elle change.
    var generation = 0
    var enfants: (generation: Int, liste: [Any])?
    /// Éléments déjà construits, gardés d'une lecture à l'autre (VoiceOver garde sa place).
    var pastilles: [UInt64: ElementPastille] = [:]
    var logos: [CGWindowID: ElementLogo] = [:]
    var ajout: ElementAjout?
    /// Ceux des « + » gardés (`PlusGardes`), par bureau suivi.
    var ajoutsGardes: [UInt64: ElementAjout] = [:]

    /// Titres lus pendant ce tour du fil principal (une seule lecture de CGWindowList par tour).
    private var cacheTitres: [CGWindowID: String]?

    /// Un client lit la barre : la référence des changements est ce qu'il voit maintenant.
    /// `etat` n'est calculé qu'à la première demande.
    func demander(_ etat: @autoclosure () -> EtatAccessible) {
        if !demandee {
            demandee = true
            dernier = etat()
        }
    }

    /// Nouvelle fenêtre de la même barre : le client qui lisait l'ancienne lit celle-ci ; son
    /// premier envoi annonce la nouvelle disposition.
    func reprendre(_ ancienne: AccessibiliteBarre) {
        demandee = ancienne.demandee
        dernier = nil
        nomEcran = ancienne.nomEcran
        voiceOverActif = ancienne.voiceOverActif
        poster = ancienne.poster
        differer = ancienne.differer
    }

    /// Titre connu d'une fenêtre, lu avec ceux de toute la barre au plus une fois par tour.
    func titre(_ fenetre: Fenetre) -> String? {
        if cacheTitres == nil {
            cacheTitres = titres(contenus.flatMap(\.fenetres))
            Task { [weak self] in self?.cacheTitres = nil }
        }
        return cacheTitres?[fenetre.id]
    }
}

/// Ce qui, lu par VoiceOver, change d'un rafraîchissement à l'autre.
struct EtatAccessible: Equatable {
    /// Bureaux et fenêtres des pastilles, avec leur numéro.
    var contenus: [ContenuPastille]
    /// Zones sensibles des pastilles (coordonnées de l'écran).
    var zones: [CGRect]
    var ajoutVisible: Bool
    /// Bureaux suivis par un « + » gardé affiché (`PlusGardes`).
    var gardes: [UInt64] = []
    var affiche: UInt64?

    enum Changement: Equatable {
        /// Pastilles, logos, bouton « + » ou cadres changés : VoiceOver relit la barre.
        case disposition
        /// Seul le bureau affiché a changé : l'ancien et le nouveau (libellé, sélection).
        case affichage([UInt64])
    }

    /// Changement à signaler de `ancien` à `self`, ou `nil` si rien de ce qui est lu n'a changé.
    func changement(depuis ancien: EtatAccessible?) -> Changement? {
        guard let ancien else { return .disposition }
        if contenus != ancien.contenus || zones != ancien.zones || ajoutVisible != ancien.ajoutVisible
            || gardes != ancien.gardes
        {
            return .disposition
        }
        guard affiche != ancien.affiche else { return nil }
        return .affichage([ancien.affiche, affiche].compactMap(\.self))
    }
}

/// Textes lus par VoiceOver.
enum TextesAccessibilite {
    static func barre(ecran: String?) -> String {
        guard let ecran, !ecran.isEmpty else { return "Top Dock" }
        return String(localized: "Top Dock, écran \(ecran)", comment: "VoiceOver label of the bar; screen name")
    }

    /// « Bureau 3, affiché, 3 fenêtres : Safari, Mail » : le contenu est l'information principale, il
    /// est dans le libellé (VoiceOver lit mal la valeur d'un bouton). « sélectionné » suit « affiché ». Bureau
    /// d'un autre écran (`ecran` : son numéro) : « Écran 2 · Bureau 1, … ». Sans numéro (« Icônes seules », une
    /// pastille pour tous les bureaux) : l'état seul.
    static func pastille(
        numero: Int,
        ecran: Int? = nil,
        affiche: Bool,
        selectionne: Bool = false,
        fenetres: Int,
        apps: [String]
    ) -> String {
        let valeur = valeurPastille(affiche: affiche, selectionne: selectionne, fenetres: fenetres, apps: apps)
        guard numero > 0 else { return valeur }
        if let ecran {
            return "\(BarresController.libelleAilleurs(bureau: numero, ecran: ecran)), \(valeur)"
        }
        return String(
            localized: "Bureau \(numero), \(valeur)",
            comment: "VoiceOver label of a desktop (Space) pill: number, then its state (e.g. shown, 3 windows: Safari)"
        )
    }

    /// « affiché, 3 fenêtres : Safari, Mail » ; « aucune fenêtre » pour un bureau vide.
    static func valeurPastille(affiche: Bool, selectionne: Bool = false, fenetres: Int, apps: [String]) -> String {
        var parties: [String] = affiche
            ? [String(localized: "affiché", comment: "VoiceOver state of the desktop (Space) currently shown")] : []
        if selectionne {
            parties.append(String(
                localized: "sélectionné",
                comment: "VoiceOver state of a selected desktop or window"
            ))
        }
        if fenetres == 0 {
            parties.append(String(localized: "aucune fenêtre", comment: "VoiceOver: a desktop with no windows"))
        } else {
            let liste = apps.joined(separator: ", ")
            parties.append(String(
                localized: "\(nombreFenetres(fenetres)) : \(liste)",
                comment: "VoiceOver: window count, then the list of apps (French puts a space before the colon)"
            ))
        }
        return parties.joined(separator: ", ")
    }

    /// « Safari, Rapport.pdf » si le titre est connu ; sinon « Safari, fenêtre 1 sur 2 » s'il y a
    /// plusieurs fenêtres de l'app sur ce bureau ; sinon « Safari ». Puis « , dans le groupe X » et
    /// « , sélectionné ».
    static func logo(
        app: String,
        titre: String?,
        rang: Int,
        total: Int,
        selectionne: Bool = false,
        groupe: String? = nil,
        reunies: Int? = nil,
        secondaires: Int = 0
    ) -> String {
        let selection = String(localized: "sélectionné", comment: "VoiceOver state of a selected desktop or window")
        let suite = (secondaires > 0 ? ", " + fenetresSecondaires(secondaires) : "")
            + (groupe.map { ", " + dansLeGroupe($0) } ?? "") + (selectionne ? ", " + selection : "")
        if let reunies {
            return reunie(app: app, nombre: reunies) + suite
        }
        if let titre, !titre.isEmpty, titre != app {
            return "\(app), \(titre)" + suite
        }
        let rangDansApp = String(
            localized: "\(app), fenêtre \(rang) sur \(total)",
            comment: "VoiceOver: app name, then the window's position among this app's windows on the desktop"
        )
        return (total > 1 ? rangDansApp : app) + suite
    }

    /// « 1 fenêtre secondaire », « 2 fenêtres secondaires » (dialogues, palettes, Coup d'œil rattachés).
    static func fenetresSecondaires(_ nombre: Int) -> String {
        String(
            localized: "\(nombre) fenêtres secondaires",
            comment: "VoiceOver: number of secondary windows (dialogs, palettes, Quick Look) attached to a logo"
        )
    }

    /// « dans Groupe 1 » (un nom par défaut se dit seul), « dans le groupe Travail », « dans le groupe
    /// Groupes clients ».
    static func dansLeGroupe(_ nom: String) -> String {
        estNomParDefaut(nom)
            ? String(localized: "dans \(nom)", comment: "VoiceOver: in a group with a default name (Group 1)")
            : String(localized: "dans le groupe \(nom)", comment: "VoiceOver: in a group named by the user")
    }

    /// Libellé des aperçus d'un groupe : « Fenêtres de Groupe 1 », « Fenêtres du groupe Travail ».
    static func fenetresDuGroupe(_ nom: String) -> String {
        estNomParDefaut(nom)
            ? String(localized: "Fenêtres de \(nom)", comment: "Previews of a group with a default name (Group 1)")
            : String(localized: "Fenêtres du groupe \(nom)", comment: "Previews of a group named by the user")
    }

    /// Exactement « Groupe N » (le nom donné par défaut), en français ou dans la langue de l'app : un nom
    /// choisi qui commence par « Groupe » (« Groupes clients », « Groupe Travail ») est un nom comme un autre.
    static func estNomParDefaut(_ nom: String) -> Bool {
        if nom.hasPrefix("Groupe ") {
            let numero = nom.dropFirst("Groupe ".count)
            if !numero.isEmpty, numero.allSatisfy(\.isASCII), numero.allSatisfy(\.isNumber) {
                return true
            }
        }
        // Le nom traduit (même clé que `EtatGroupes.nomParDefaut`), pour le numéro qui termine le nom.
        let chiffres = String(nom.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard let numero = Int(chiffres) else { return false }
        return nom == String(localized: "Groupe \(numero)", comment: "Default name of a new window group")
    }

    /// Aide d'un logo groupé (VoiceOver), comme dans les Préférences.
    static let aideLogoGroupe = String(
        localized: "Un clic amène le groupe ; s'il est déjà devant, un clic n'amène que cette fenêtre.",
        comment: "VoiceOver help of a grouped window icon"
    )

    /// L'étagère : « Apps sans fenêtre : Mail, Notes ».
    static func etagere(apps: [String]) -> String {
        let titre = String(localized: "Apps sans fenêtre")
        return String(
            localized: "\(titre) : \(apps.joined(separator: ", "))",
            comment: "VoiceOver: shelf title, then its apps (French puts a space before the colon)"
        )
    }

    /// Une app de l'étagère : « Mail, ouverte sans fenêtre » ou « Mail, éteinte ».
    static func appEtagere(_ app: String, eteinte: Bool) -> String {
        eteinte
            ? String(localized: "\(app), éteinte", comment: "VoiceOver: kept app that is not running")
            : String(localized: "\(app), ouverte sans fenêtre", comment: "VoiceOver: running app with no window")
    }

    /// Une icône placée : « Mail, placée, sans fenêtre ».
    static func placee(_ app: String) -> String {
        String(localized: "\(app), placée, sans fenêtre", comment: "VoiceOver: app placed on a desktop, with no window")
    }

    /// Icône réunie : « Safari, 3 fenêtres ».
    static func reunie(app: String, nombre: Int) -> String {
        String(
            localized: "\(app), \(nombre) fenêtres",
            comment: "Icon standing for all windows of an app: app name, window count"
        )
    }

    static func nombreFenetres(_ nombre: Int) -> String {
        EtatGroupes.fenetres(nombre)
    }

    /// Apps d'une pastille, sans doublon, dans l'ordre des logos (la plus récente d'abord).
    static func apps(_ fenetres: [Fenetre], nom: (Fenetre) -> String) -> [String] {
        var vues = Set<String>()
        return fenetres.map(nom).filter { vues.insert($0).inserted }
    }
}

// MARK: - Éléments

// AppKit lit et appelle les éléments sur le fil principal seulement (d'où `assumeIsolated`) ; la vue,
// isolée sur le fil principal, est copiée avant d'y passer.

/// Pastille vue par VoiceOver : bouton « Bureau 3, affiché, 2 fenêtres : … », sélectionné si son bureau
/// est dans la sélection multiple (« affiché » est dans le libellé ; pas de valeur : elle répéterait le
/// libellé). Appuyer va au bureau (comme un clic) ;
/// afficher le menu ouvre celui du clic droit.
final class ElementPastille: NSAccessibilityElement {
    private(set) weak var vue: BarreVue?
    let bureau: UInt64

    @MainActor
    init(vue: BarreVue, bureau: UInt64) {
        self.vue = vue
        self.bureau = bureau
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityParent(vue)
    }

    override func accessibilityLabel() -> String? {
        let (vue, bureau) = (vue, bureau)
        return MainActor.assumeIsolated { vue?.libelleAccessible(pastille: bureau) }
    }

    /// Sélectionné dans la sélection multiple (⌘ + clic), pas parce qu'il est affiché.
    override func isAccessibilitySelected() -> Bool {
        let (vue, bureau) = (vue, bureau)
        return MainActor.assumeIsolated { vue?.accessibilite.selectionne(bureau, nil) ?? false }
    }

    override func accessibilityFrame() -> NSRect {
        let (vue, bureau) = (vue, bureau)
        return MainActor.assumeIsolated { vue?.cadreAccessible(pastille: bureau) ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
        let (vue, bureau) = (vue, bureau)
        return MainActor.assumeIsolated { vue?.appuyerAccessible(pastille: bureau) ?? false }
    }

    override func accessibilityPerformShowMenu() -> Bool {
        let (vue, bureau) = (vue, bureau)
        return MainActor.assumeIsolated { vue?.menuAccessible(pastille: bureau, fenetre: nil) ?? false }
    }
}

/// Logo vu par VoiceOver : bouton « Safari, <titre> » (ou « Safari, fenêtre 1 sur 2 »), aide
/// « 2 fenêtres » (celles de l'app sur ce bureau). Appuyer met la fenêtre au premier plan.
final class ElementLogo: NSAccessibilityElement {
    private(set) weak var vue: BarreVue?
    let bureau: UInt64
    let fenetre: CGWindowID

    @MainActor
    init(vue: BarreVue, bureau: UInt64, fenetre: CGWindowID) {
        self.vue = vue
        self.bureau = bureau
        self.fenetre = fenetre
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityParent(vue)
    }

    override func accessibilityLabel() -> String? {
        let (vue, bureau, fenetre) = (vue, bureau, fenetre)
        return MainActor.assumeIsolated { vue?.libelleAccessible(logo: fenetre, bureau: bureau) }
    }

    override func accessibilityHelp() -> String? {
        let (vue, bureau, fenetre) = (vue, bureau, fenetre)
        return MainActor.assumeIsolated { vue?.aideAccessible(logo: fenetre, bureau: bureau) }
    }

    override func accessibilityFrame() -> NSRect {
        let (vue, bureau, fenetre) = (vue, bureau, fenetre)
        return MainActor.assumeIsolated { vue?.cadreAccessible(logo: fenetre, bureau: bureau) ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
        let (vue, bureau, fenetre) = (vue, bureau, fenetre)
        return MainActor.assumeIsolated { vue?.appuyerAccessible(logo: fenetre, bureau: bureau) ?? false }
    }

    override func accessibilityPerformShowMenu() -> Bool {
        let (vue, bureau, fenetre) = (vue, bureau, fenetre)
        return MainActor.assumeIsolated { vue?.menuAccessible(pastille: bureau, fenetre: fenetre) ?? false }
    }
}

/// Bouton « + » vu par VoiceOver : « Nouveau bureau », comme son infobulle (avec l'écran quand il suit les bureaux
/// d'un autre écran).
final class ElementAjout: NSAccessibilityElement {
    private weak var vue: BarreVue?
    /// Bureau suivi par le « + » gardé qu'il représente (`PlusGardes`) ; `nil` : le « + » de la barre.
    let garde: UInt64?

    @MainActor
    init(vue: BarreVue, garde: UInt64? = nil) {
        self.vue = vue
        self.garde = garde
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityParent(vue)
    }

    @MainActor
    private static func bouton(_ vue: BarreVue?, garde: UInt64?) -> BoutonAjout? {
        guard let garde else { return vue?.boutonAjout }
        return vue?.plusGardes.boutons[garde]
    }

    /// Lu à chaque fois : l'élément reste le même quand le « + » passe aux bureaux d'un autre écran.
    override func accessibilityLabel() -> String? {
        let (vue, garde) = (vue, garde)
        return MainActor.assumeIsolated { Self.bouton(vue, garde: garde)?.texte ?? BoutonAjout.texteInfobulle }
    }

    override func accessibilityHelp() -> String? {
        let (vue, garde) = (vue, garde)
        return MainActor.assumeIsolated {
            Self.bouton(vue, garde: garde)?.grise == true ? ErreurBureaux.limiteAtteinte.message : nil
        }
    }

    /// Grisé (16 bureaux) : désactivé pour VoiceOver aussi.
    override func isAccessibilityEnabled() -> Bool {
        let (vue, garde) = (vue, garde)
        return MainActor.assumeIsolated { Self.bouton(vue, garde: garde)?.grise != true }
    }

    override func accessibilityFrame() -> NSRect {
        let (vue, garde) = (vue, garde)
        return MainActor.assumeIsolated { vue?.cadreAccessibleAjout(garde: garde) ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
        let (vue, garde) = (vue, garde)
        return MainActor.assumeIsolated { vue?.appuyerAccessibleAjout(garde: garde) ?? false }
    }
}
