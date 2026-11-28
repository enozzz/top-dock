import CoreGraphics

/// Marges avec les menus et les icônes.
struct MargesBarre: Codable, Equatable, Sendable {
    var normale: CGFloat
    var reduite: CGFloat

    /// Les mêmes marges dans leurs bornes, la réduite jamais au-dessus de la normale.
    func bornees() -> MargesBarre {
        let defaut = Reglages.standard
        let normale = Reglages.borner(normale, Reglages.bornesMargeNormale, defaut.margeNormale)
        return MargesBarre(
            normale: normale,
            reduite: min(Reglages.borner(reduite, Reglages.bornesMargeReduite, defaut.margeReduite), normale)
        )
    }
}

/// Ce qu'un écran change sur la page « Position dans la barre ».
struct BlocsPosition: Equatable, Sendable {
    var position: PositionBarre?
    var recouvrement: RecouvrementZones?
    var marges: MargesBarre?
    var parties: PlacesParties?
}

/// Ce qu'un écran change aux réglages généraux. Un champ à `nil` suit le réglage général : un écran
/// jamais personnalisé n'a pas de surcharges, et un changement général s'y applique aussitôt.
///
/// Le décodage est tolérant, champ par champ, comme celui de `Reglages` : une valeur illisible (écrite
/// par une version plus récente) suit le réglage général sans faire perdre les autres surcharges.
struct SurchargesEcran: Codable, Equatable, Sendable {
    /// Nom de l'écran au dernier réglage, pour le montrer une fois débranché.
    var nom: String?
    var contenu: Reglages.Contenu?
    var bureauxMontres: Reglages.BureauxMontres?
    var iconesDe: Reglages.IconesDe?
    var tailleLogo: CGFloat?
    var loupe: Bool?
    var apercus: Bool?
    var survol: Reglages.Survol?
    var fondFlou: Reglages.FondFlou?
    var appsSansFenetre: Reglages.AppsSansFenetre?
    var boutonAjout: Bool?
    var regrouperParApp: Bool?
    var suivreBarreMenus: Bool?
    /// Page « Position dans la barre » : un bloc entier, ou le réglage général.
    var position: PositionBarre?
    var recouvrement: RecouvrementZones?
    var marges: MargesBarre?
    /// Place des parties propre à cet écran : un endroit tiré sur cet écran n'agit que là.
    var parties: PlacesParties?
    /// Page « Ordre d'importance » : tout l'ordre, ou celui de tous les écrans.
    var importance: [ElementImportance]?

    init() {}

    private enum CodingKeys: String, CodingKey {
        case nom, contenu, bureauxMontres, iconesDe, tailleLogo, loupe, apercus, survol, fondFlou
        case appsSansFenetre, boutonAjout, regrouperParApp, suivreBarreMenus
        case position, recouvrement, marges, importance, parties
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: CodingKeys.self)
        func lire<T: Decodable>(_ cle: CodingKeys) -> T? {
            try? conteneur.decodeIfPresent(T.self, forKey: cle)
        }
        nom = lire(.nom)
        contenu = lire(.contenu)
        bureauxMontres = lire(.bureauxMontres)
        iconesDe = lire(.iconesDe)
        tailleLogo = lire(.tailleLogo)
        loupe = lire(.loupe)
        apercus = lire(.apercus)
        survol = lire(.survol)
        fondFlou = lire(.fondFlou)
        appsSansFenetre = lire(.appsSansFenetre)
        boutonAjout = lire(.boutonAjout)
        regrouperParApp = lire(.regrouperParApp)
        suivreBarreMenus = lire(.suivreBarreMenus)
        position = lire(.position)
        recouvrement = lire(.recouvrement)
        marges = lire(.marges)
        parties = lire(.parties)
        importance = (lire(.importance) as [ElementImportance]?).map(ElementImportance.complet)
    }

    /// Rien de changé : l'écran suit tous les réglages généraux (`nom` ne compte pas).
    var vide: Bool {
        var sansNom = self
        sansNom.nom = nil
        return sansNom == SurchargesEcran()
    }

    var blocsPosition: BlocsPosition {
        get {
            BlocsPosition(
                position: position,
                recouvrement: recouvrement,
                marges: marges,
                parties: parties
            )
        }
        set {
            position = newValue.position
            recouvrement = newValue.recouvrement
            marges = newValue.marges
            parties = newValue.parties
        }
    }

    /// Change la disposition des barres, pas seulement ce qu'elles montrent (`Reglages.parametres`).
    var changeDisposition: Bool {
        tailleLogo != nil || contenu != nil || marges != nil || importance != nil
    }

    /// Les réglages généraux, avec ces surcharges.
    func appliquer(sur generaux: Reglages) -> Reglages {
        var reglages = generaux
        reglages.contenu = contenu ?? generaux.contenu
        reglages.bureauxMontres = bureauxMontres ?? generaux.bureauxMontres
        reglages.iconesDe = iconesDe ?? generaux.iconesDe
        reglages.tailleLogo = tailleLogo ?? generaux.tailleLogo
        reglages.loupe = loupe ?? generaux.loupe
        reglages.apercus = apercus ?? generaux.apercus
        reglages.survol = survol ?? generaux.survol
        reglages.fondFlou = fondFlou ?? generaux.fondFlou
        reglages.appsSansFenetre = appsSansFenetre ?? generaux.appsSansFenetre
        reglages.boutonAjout = boutonAjout ?? generaux.boutonAjout
        reglages.regrouperParApp = regrouperParApp ?? generaux.regrouperParApp
        reglages.suivreBarreMenus = suivreBarreMenus ?? generaux.suivreBarreMenus
        reglages.zones.position = position ?? generaux.zones.position
        reglages.zones.recouvrement = recouvrement ?? generaux.zones.recouvrement
        reglages.zones.parties = parties ?? generaux.zones.parties
        reglages.marges = marges ?? generaux.marges
        reglages.importance = importance ?? generaux.importance
        return reglages
    }

    /// Les mêmes surcharges, les nombres ramenés dans leurs bornes (une taille illisible suit le général).
    func bornees() -> SurchargesEcran {
        var surcharges = self
        surcharges.tailleLogo = tailleLogo.flatMap { taille in
            taille.isFinite ? Reglages.borner(taille, Reglages.bornesTailleLogo, taille) : nil
        }
        surcharges.position = position?.bornee()
        surcharges.recouvrement = recouvrement.map { recouvrement in
            var zones = ReglagesZones()
            zones.recouvrement = recouvrement
            return zones.bornees().recouvrement
        }
        surcharges.marges = marges?.bornees()
        surcharges.parties = parties?.bornees()
        surcharges.importance = importance.map(ElementImportance.complet)
        return surcharges
    }
}

extension Reglages {
    /// Les marges d'un bloc (`SurchargesEcran.marges`).
    var marges: MargesBarre {
        get { MargesBarre(normale: margeNormale, reduite: margeReduite) }
        set {
            margeNormale = newValue.normale
            margeReduite = newValue.reduite
        }
    }

    /// Blocs de la page « Position dans la barre », par écran : ils se rétablissent avec elle, pas avec la page
    /// « Écrans » (`Module.champs`).
    var blocsPositionEcrans: [String: BlocsPosition] {
        get { surchargesEcrans.mapValues(\.blocsPosition).filter { $0.value != BlocsPosition() } }
        set {
            for identifiant in Set(surchargesEcrans.keys).union(newValue.keys) {
                var surcharges = surchargesEcrans[identifiant] ?? SurchargesEcran()
                surcharges.blocsPosition = newValue[identifiant] ?? BlocsPosition()
                surchargesEcrans[identifiant] = surcharges.vide ? nil : surcharges
            }
        }
    }

    /// Ordres d'importance propres à un écran : ils se rétablissent avec leur page, pas avec « Écrans ».
    var importanceEcrans: [String: [ElementImportance]] {
        get { surchargesEcrans.compactMapValues(\.importance) }
        set {
            for identifiant in Set(surchargesEcrans.keys).union(newValue.keys) {
                var surcharges = surchargesEcrans[identifiant] ?? SurchargesEcran()
                surcharges.importance = newValue[identifiant]
                surchargesEcrans[identifiant] = surcharges.vide ? nil : surcharges
            }
        }
    }

    /// Les surcharges de la page « Écrans », sans ce que rétablissent les pages « Position dans la barre » et
    /// « Ordre d'importance ».
    var surchargesPageEcrans: [String: SurchargesEcran] {
        get {
            surchargesEcrans.compactMapValues { surcharges in
                var reste = surcharges
                reste.blocsPosition = BlocsPosition()
                reste.importance = nil
                return reste.vide ? nil : reste
            }
        }
        set {
            let blocs = blocsPositionEcrans
            let ordres = importanceEcrans
            let noms = surchargesEcrans.mapValues(\.nom)
            surchargesEcrans = newValue
            blocsPositionEcrans = blocs
            importanceEcrans = ordres
            for (identifiant, nom) in noms where surchargesEcrans[identifiant]?.nom == nil {
                surchargesEcrans[identifiant]?.nom = nom
            }
        }
    }

    /// Réglages vus par un écran : les généraux avec ses surcharges.
    func pour(ecran: String) -> Reglages {
        surchargesEcrans[ecran]?.appliquer(sur: self) ?? self
    }

    /// Seule la pastille du bureau courant est montrée, sur tous les écrans personnalisés aussi.
    var bureauCourantPartout: Bool {
        bureauxMontres == .courant && !surchargesEcrans.values.contains {
            $0.bureauxMontres.map { $0 != .courant } ?? false
        }
    }

    /// Les mêmes réglages, pour griser ce qui ne sert nulle part : un écran au contenu différent peut
    /// faire agir ce que le contenu général coupe (la barre générale peut être sans icônes, pas lui).
    var contenuElargi: Reglages {
        guard surchargesEcrans.values.contains(where: { $0.contenu.map { $0 != contenu } ?? false }) else {
            return self
        }
        var reglages = self
        reglages.contenu = .bureauxEtIcones
        return reglages
    }
}
