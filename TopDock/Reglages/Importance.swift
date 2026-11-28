import Foundation

/// Ce qui prend de la place dans la barre, dans l'ordre d'importance réglé par l'utilisateur : quand la
/// place manque, le moins important cède le premier. La pastille du bureau courant passe toujours en
/// tête (sans elle, pas de barre) ; elle n'est pas dans la liste.
enum ElementImportance: String, Codable, CaseIterable, Identifiable, Sendable {
    /// L'icône de la fenêtre qui a le focus (repère « Fenêtre au premier plan ») : placée avant les icônes
    /// de son bureau, elle n'est jamais cachée derrière le « +n ».
    case fenetreAuPremierPlan
    /// Toutes les icônes de la pastille du bureau courant, sans chevauchement.
    case iconesBureauCourant
    /// Les groupes de fenêtres, face à « Regrouper les fenêtres d'une même app » : placés avant, une
    /// fenêtre groupée reste dans son groupe.
    case groupes
    /// « Regrouper les fenêtres d'une même app » : placé avant les groupes, toutes les fenêtres d'une
    /// app sont réunies hors des groupes.
    case regrouperParApp
    /// Les pastilles des autres bureaux, à leur part de la place.
    case autresBureaux
    /// Les pastilles des autres écrans (bureaux unifiés) : en dernier parmi les pastilles, elles cèdent
    /// avant celles des autres bureaux de l'écran.
    case ecransAutres
    /// Les icônes placées sans fenêtre : après les icônes du bureau courant, elles passent les premières
    /// derrière le « +n » quand la place manque.
    case iconesPlacees
    /// L'étagère des apps sans fenêtre : en dernier, elle passe en « +n » puis se cache avant tout le
    /// reste ; placée plus haut, sa place est réservée avant que les pastilles se la partagent.
    case appsSansFenetre
    /// Ne pas recouvrir les menus de gauche, ni les icônes de droite (avec « Peut les recouvrir ») : ce qui
    /// passe avant a droit à leur place, ce qui passe après cède d'abord (`Reglages+Zones`).
    case menusVisibles
    case iconesVisibles

    var id: String {
        rawValue
    }

    var titre: String {
        switch self {
        case .fenetreAuPremierPlan: String(localized: "Fenêtre au premier plan")
        case .iconesBureauCourant: String(localized: "Icônes du bureau courant")
        case .groupes: String(localized: "Groupes de fenêtres")
        case .regrouperParApp: String(localized: "Une icône par app")
        case .autresBureaux: String(localized: "Pastilles des autres bureaux")
        case .iconesPlacees: String(localized: "Icônes placées")
        case .ecransAutres: String(localized: "Pastilles des autres écrans")
        case .appsSansFenetre: String(localized: "Apps sans fenêtre")
        case .menusVisibles: String(localized: "Garder les menus visibles")
        case .iconesVisibles: String(localized: "Garder les icônes de la barre de menus visibles")
        }
    }

    /// Ordre par défaut : le bureau actif montre d'abord toutes ses apps.
    static let ordreStandard: [ElementImportance] = [
        .fenetreAuPremierPlan, .iconesBureauCourant, .groupes, .regrouperParApp, .autresBureaux, .ecransAutres,
        .menusVisibles, .iconesVisibles, .iconesPlacees,
        .appsSansFenetre,
    ]

    /// Ajouté après la première version de l'ordre, il va en tête d'un ordre enregistré qui ne l'a pas
    /// (juste après la pastille du bureau courant, comme par défaut) ; les autres vont à la fin.
    private var enTeteSiAbsent: Bool {
        self == .fenetreAuPremierPlan
    }

    /// Un côté de la barre de menus, plutôt qu'un élément de la barre.
    var coteBarreMenus: Bool {
        self == .menusVisibles || self == .iconesVisibles
    }

    /// Un ordre lu (réglage enregistré) rendu complet : chaque élément une fois, ceux qui manquent
    /// (ajoutés dans une version plus récente) à leur place par défaut, à la fin ; les côtés de la barre de
    /// menus juste après les pastilles des autres écrans, comme par défaut.
    static func complet(_ lu: [ElementImportance]) -> [ElementImportance] {
        var vus = Set<ElementImportance>()
        let uniques = lu.filter { vus.insert($0).inserted }
        let manquants = ordreStandard.filter { !vus.contains($0) }
        var ordre = manquants.filter(\.enTeteSiAbsent) + uniques
            + manquants.filter { !$0.enTeteSiAbsent && !$0.coteBarreMenus }
        let apres = (ordre.firstIndex(of: .ecransAutres) ?? -1) + 1
        ordre.insert(contentsOf: manquants.filter(\.coteBarreMenus), at: apres)
        return ordre
    }
}

extension Reglages {
    /// Éléments de l'ordre d'importance qui existent avec ces réglages (les autres gardent leur rang
    /// sans être montrés).
    var importanceActive: [ElementImportance] {
        importanceActive(placees: false)
    }

    /// Les mêmes, `placees` : il existe au moins une icône placée (une donnée, pas un réglage).
    func importanceActive(placees: Bool) -> [ElementImportance] {
        importance.filter { element in
            switch element {
            case .fenetreAuPremierPlan: logosAffiches && repereFocus != .aucun
            case .iconesBureauCourant: logosAffiches
            // Les groupes ne s'arbitrent qu'avec « Regrouper par app ».
            case .groupes, .regrouperParApp: logosAffiches && regrouperParApp
            case .autresBureaux: contenu != .iconesSeules && bureauxMontres == .tous
            case .appsSansFenetre: logosAffiches && appsSansFenetre != .non
            case .iconesPlacees: logosAffiches && placees
            case .ecransAutres: porteeBureaux == .unifie && contenu != .iconesSeules && autresEcransToujours
            // Un écran peut recouvrir ce que le réglage général ne recouvre pas.
            case .menusVisibles: zones.recouvrement.recouvreMenus || surchargesEcrans.values.contains {
                    $0.recouvrement?.recouvreMenus == true
                }
            case .iconesVisibles: zones.recouvrement.recouvreIcones || surchargesEcrans.values.contains {
                    $0.recouvrement?.recouvreIcones == true
                }
            }
        }
    }

    /// Vrai si `premier` passe avant `second` dans l'ordre d'importance.
    func plusImportant(_ premier: ElementImportance, que second: ElementImportance) -> Bool {
        (importance.firstIndex(of: premier) ?? .max) < (importance.firstIndex(of: second) ?? .max)
    }

    /// Ce que l'ordre décide aujourd'hui, une phrase par paire d'éléments actifs qui s'arbitrent (vide :
    /// rien à arbitrer avec ces réglages).
    var arbitragesImportance: [String] {
        arbitragesImportance(placees: false)
    }

    func arbitragesImportance(placees: Bool) -> [String] {
        let actifs = Set(importanceActive(placees: placees))
        var phrases: [String] = []
        if actifs.isSuperset(of: [.fenetreAuPremierPlan, .iconesBureauCourant]) {
            phrases.append(focusProtege
                ? String(localized: """
                Fenêtre au premier plan avant les icônes du bureau courant : l'icône de la fenêtre qui a le \
                focus n'est jamais cachée derrière le « +n ».
                """)
                : String(localized: """
                Icônes du bureau courant avant la fenêtre au premier plan : l'icône de la fenêtre qui a le \
                focus peut être cachée derrière le « +n ».
                """))
        }
        return phrases + arbitragesSuite(actifs) + arbitragesZones(actifs)
    }

    /// L'icône au focus prend la dernière place montrée plutôt que d'être cachée derrière le « +n ».
    var focusProtege: Bool {
        logosAffiches && repereFocus != .aucun && plusImportant(.fenetreAuPremierPlan, que: .iconesBureauCourant)
    }

    /// Suite de `arbitragesImportance` : icônes placées, étagère, groupes et « Regrouper par app ».
    private func arbitragesSuite(_ actifs: Set<ElementImportance>) -> [String] {
        var phrases: [String] = []
        if actifs.isSuperset(of: [.iconesPlacees, .iconesBureauCourant]) {
            phrases.append(placeesCedent
                ? String(localized: """
                Icônes placées après les icônes du bureau courant : quand la place manque, elles passent les \
                premières derrière le « +n ».
                """)
                : String(localized: """
                Icônes placées avant les icônes du bureau courant : quand la place manque, elles restent \
                montrées, les fenêtres passent derrière le « +n ».
                """))
        }
        if actifs.isSuperset(of: [.ecransAutres, .autresBureaux]) {
            phrases.append(ecransAutresPrioritaires
                ? String(localized: """
                Pastilles des autres écrans avant celles des autres bureaux : leur place est réservée d'abord.
                """)
                : String(localized: """
                Pastilles des autres écrans après celles des autres bureaux : quand la place manque, elles se \
                cachent les premières, en partant de la fin.
                """))
        }
        if actifs.contains(.appsSansFenetre), actifs.count > 1 {
            phrases.append(etagerePrioritaire
                ? String(localized: """
                Apps sans fenêtre avant d'autres éléments : la place de l'étagère est réservée avant que les \
                pastilles se partagent le reste.
                """)
                : phraseEtagere)
        }
        if actifs.isSuperset(of: [.groupes, .regrouperParApp]) {
            phrases.append(plusImportant(.groupes, que: .regrouperParApp)
                ? String(localized: """
                Groupes avant Une icône par app : une fenêtre groupée reste dans son groupe ; les autres \
                fenêtres de son app sont réunies dehors.
                """)
                : String(localized: """
                Une icône par app avant Groupes : toutes les fenêtres d'une app sont réunies hors des \
                groupes ; un groupe ne garde que les autres apps (réduit à une fenêtre, il ne s'affiche plus \
                comme groupe, sans être dissous).
                """))
        }
        return phrases
    }

    /// Ce que fait l'étagère quand elle est en dernier, avec ce qui peut céder.
    private var phraseEtagere: String {
        switch (etagerePlusN, etagereSeCache) {
        case (true, true):
            String(localized: """
            Apps sans fenêtre en dernier : quand la place manque, les pastilles cèdent d'abord leur place vide ; \
            puis l'étagère passe en « +n », et se cache s'il ne reste même pas sa place.
            """)
        case (false, true):
            String(localized: """
            Apps sans fenêtre en dernier : les pastilles cèdent d'abord leur place vide ; l'étagère est montrée \
            entière ou cachée, jamais en « +n ».
            """)
        case (true, false):
            String(localized: """
            Apps sans fenêtre en dernier, mais jamais cachées : elles passent en « +n », et si même sa place \
            manque, les pastilles rétrécissent pour elle.
            """)
        case (false, false):
            String(localized: """
            Apps sans fenêtre en dernier, mais toujours entières : si leur place manque, les pastilles \
            rétrécissent pour elles.
            """)
        }
    }

    /// Les pastilles des autres écrans passent avant celles des autres bureaux : leur place est réservée.
    var ecransAutresPrioritaires: Bool {
        plusImportant(.ecransAutres, que: .autresBureaux)
    }

    /// Les icônes placées passent derrière le « +n » avant les fenêtres de leur pastille.
    var placeesCedent: Bool {
        !plusImportant(.iconesPlacees, que: .iconesBureauCourant)
    }

    /// L'étagère passe avant un autre élément actif : sa place est réservée d'abord.
    var etagerePrioritaire: Bool {
        let actifs = importanceActive.filter { !$0.coteBarreMenus }
        return actifs.contains(.appsSansFenetre) && actifs.last != .appsSansFenetre
    }

    /// Monte (`vers` −1) ou descend (+1) un élément d'un rang parmi les éléments actifs.
    mutating func deplacerImportance(_ element: ElementImportance, vers sens: Int, placees: Bool = false) {
        let actifs = importanceActive(placees: placees)
        guard let rang = actifs.firstIndex(of: element), actifs.indices.contains(rang + sens),
              let ici = importance.firstIndex(of: element),
              let la = importance.firstIndex(of: actifs[rang + sens])
        else {
            return
        }
        importance.swapAt(ici, la)
    }
}
