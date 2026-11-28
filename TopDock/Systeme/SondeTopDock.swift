import ApplicationServices

/// Barre de menus de Top Dock à laquelle appartient un élément d'accessibilité.
enum BarreDeTopDock: Equatable, Sendable {
    /// Sa barre de menus d'app (`kAXMenuBarAttribute`) : logo Apple, nom de l'app, et le fond de la
    /// barre. Affichée seulement quand Top Dock est au premier plan (fenêtre des réglages).
    case principale
    /// La barre de ses icônes (`AXExtrasMenuBar`) : l'icône de Top Dock.
    case icones
    /// Ni l'une ni l'autre n'a pu être lue.
    case inconnue
}

/// Un élément de la chaîne qui va de l'élément sondé vers ses parents.
struct MaillonAX: Equatable, Sendable {
    var role: String?
    var sousRole: String?
    /// Pour un élément de rôle AXMenuBar : laquelle des barres de Top Dock il est.
    var barre: BarreDeTopDock?
}

/// Ce que montre une sonde de la barre de menus tombée sur un élément de Top Dock lui-même.
enum SondeTopDock {
    /// Classe un élément de Top Dock d'après sa chaîne de parents (lui d'abord, au plus quelques
    /// maillons, arrêtée à la première barre de menus ou fenêtre) :
    /// - l'icône de Top Dock (sous-rôle AXMenuExtra, ou dans la barre de ses icônes) est une icône
    ///   comme les autres ;
    /// - sa barre de menus d'app, affichée quand Top Dock est au premier plan (réglages ouverts), est
    ///   le fond de la barre (`element`) ou un de ses menus (`menu`) : jamais une icône. La prendre pour
    ///   une icône faisait courir la sonde des icônes sur toute la place libre jusqu'à la barre de
    ///   pastilles, supposer des icônes sous elle et la faire reculer, mesure après mesure : la barre se
    ///   comprimait au maximum, collée à gauche ;
    /// - une fenêtre de Top Dock (barre, loupe, aperçus) cache ce qui est dessous (`notrePanneau`).
    ///
    /// Barre non reconnue : son fond et ses menus ne sont ceux de Top Dock que s'il est au premier plan
    /// (`auPremierPlan`) ; sinon c'est la barre de ses icônes.
    static func classer(_ chaine: [MaillonAX], pid: pid_t, auPremierPlan: Bool) -> SondeBarreMenus {
        var dansUnMenu = false
        for maillon in chaine {
            if maillon.sousRole == "AXMenuExtra" {
                return .icone
            }
            switch maillon.role {
            case kAXWindowRole:
                return .notrePanneau
            case kAXMenuBarItemRole:
                dansUnMenu = true
            case kAXMenuBarRole:
                let principale = maillon.barre == .principale || (maillon.barre != .icones && auPremierPlan)
                return principale ? barreDApp(pid: pid, dansUnMenu: dansUnMenu) : .icone
            default:
                continue
            }
        }
        // Chaîne coupée avant toute barre : un menu de la barre de menus, ou une fenêtre.
        guard dansUnMenu else { return .notrePanneau }
        return auPremierPlan ? .menu(pid) : .icone
    }

    /// Un élément de la barre de menus d'app de Top Dock : un de ses menus, ou son fond.
    private static func barreDApp(pid: pid_t, dansUnMenu: Bool) -> SondeBarreMenus {
        dansUnMenu ? .menu(pid) : .element(pid)
    }
}
