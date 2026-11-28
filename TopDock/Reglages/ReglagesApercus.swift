import CoreGraphics
import Foundation

/// Réglages des aperçus d'un genre de bureau : le bureau courant (celui où l'on est, celui de départ
/// pendant un survol) ou les autres. Chaque réglage de la section Aperçus existe pour les deux, et se lit
/// du général au détail : `actifs`, `mode` (le genre d'aperçu), puis, pour les fenêtres d'une icône,
/// `quoi` (lesquelles), `ou` (d'où) et `groupes` (comment), enfin leur présentation.
/// Décodage tolérant, comme `Reglages`.
struct ReglagesApercus: Codable, Equatable, Sendable {
    /// Ce que montrent les aperçus.
    enum Mode: String, Codable, CaseIterable, Sendable {
        /// Au survol d'un logo, les fenêtres de son app (ou de son groupe) sur ce bureau (défaut).
        case fenetres
        /// Au survol d'une pastille, son bureau en miniature : l'écran avec son fond et toutes ses fenêtres.
        case bureau
    }

    /// Quand les fenêtres d'un bureau en miniature s'écartent.
    enum MomentEcart: String, Codable, CaseIterable, Sendable {
        /// La souris sur l'aperçu (défaut).
        case survol
        /// Dès l'ouverture : l'aperçu montre toujours les fenêtres écartées.
        case toujours
    }

    /// Geste qui fait agir la languette du bord de l'écran.
    enum Languette: String, Codable, CaseIterable, Sendable {
        /// La souris sur elle suffit (défaut) : après un petit temps, l'aperçu suivant entre, puis les autres.
        case survol
        /// Un clic par aperçu.
        case clic
    }

    /// Aperçus de ce genre de bureau (sous `Reglages.apercus`, qui les coupe tous).
    var actifs = true
    var mode: Mode = .fenetres
    /// Bureaux que couvre l'aperçu, quel que soit le mode, et fenêtres montrées au survol d'une icône.
    var ou: Reglages.OuApercus = .bureau
    var quoi: Reglages.QuoiApercus = .memeApp
    /// Fenêtres d'ailleurs (`Mode.fenetres`) : les mêmes que sur le bureau de l'icône, chacune sa miniature
    /// (`.fenetres`), ou chaque autre bureau en miniature, côte à côte (`.bureau`).
    var ailleurs: Mode = .fenetres
    /// Aperçu d'un groupe : un cadre aux fenêtres à leur place (par défaut), ou leurs miniatures.
    var groupes: Reglages.ApercuDesGroupes = .cadre
    /// Souris sur les miniatures : les logos de la pastille se posent sur les leurs.
    var iconesAlignees = true
    /// Un bureau sans fenêtre a aussi son aperçu : son fond seul, là où un bureau est montré en miniature.
    var bureauxVides = false
    /// Bureaux côte à côte, au survol d'une icône : seulement ceux où son app a une fenêtre.
    var bureauxMemeApp = false
    /// Les bureaux d'ailleurs sont montrés chacun en miniature, côte à côte. Avec la fenêtre seule de
    /// l'icône, c'est la seule façon de montrer ailleurs.
    var bureauxCoteACote: Bool {
        ou != .bureau && (mode == .bureau || ailleurs == .bureau || quoi == .fenetre)
    }

    /// Ces aperçus montrent des bureaux en miniature : `bureauxVides` a un effet.
    var bureauxEnMiniature: Bool {
        mode == .bureau || bureauxCoteACote
    }

    /// Les aperçus sont sur une rangée qui peut dépasser de l'écran : autre chose qu'un seul bureau, en cadre.
    var rangeePossible: Bool {
        mode == .fenetres || bureauxCoteACote
    }

    /// Des fenêtres peuvent se recouvrir dans ces aperçus, en un cadre ou en bureaux côte à côte.
    var superpositionPossible: Bool {
        mode == .bureau || groupes == .cadre || bureauxCoteACote
    }

    /// Des fenêtres peuvent s'écarter : celles d'un bureau en miniature, seul ou côte à côte. Un groupe garde
    /// toujours ses fenêtres à leur place relative.
    var ecartPossible: Bool {
        bureauxEnMiniature
    }

    /// Taille des aperçus (× la taille standard).
    var taille: CGFloat = 1
    /// Après une pause sur une miniature, la fenêtre s'affiche en taille réelle à sa place.
    var tailleReelle = true
    /// Où la montrer : par-dessus le bureau affiché (`false`), ou sur son bureau, où l'écran passe le temps
    /// de l'aperçu.
    var tailleReelleSurSonBureau = false
    /// Après une pause sur le fond d'un aperçu de bureau, l'écran passe sur ce bureau le temps de l'aperçu.
    var bureauTailleReelle = false
    /// Aperçus cachés par le bord de l'écran : ce qui fait agir la languette.
    var languette: Languette = .survol
    /// Souris sur une miniature : les autres fenêtres de la même app sont mises en valeur.
    var memeApp = false
    /// Bureau en miniature, seul ou côte à côte : ses fenêtres s'écartent comme dans Mission Control, plus
    /// aucune ne recouvre une autre (`DeploiementApercus`), au survol de l'aperçu ou toujours (`momentEcart`).
    /// Sans écart, le bureau est montré tel quel et les icônes restent dans la barre.
    var ecarter = true
    var momentEcart: MomentEcart = .survol
    /// Règles de l'écart, de la plus forte à la plus faible (`ReglesEcart`) : la fenêtre visée depuis son
    /// icône garde sa place (et reste choisie `maintien` secondes, même si la souris passe sur une voisine),
    /// les fenêtres d'une app se rangent ensemble, chacune reste près de sa place, toutes prennent le plus de
    /// place possible.
    var garderPlace = true
    var maintien: CGFloat = 0.25
    var grouperParApp = true
    var resterPres = true
    var occuperLaPlace = true

    var reglesEcart: ReglesEcart {
        ReglesEcart(
            garderLaVisee: gardeLaVisee,
            grouperParApp: grouperParApp,
            resterPres: resterPres,
            occuperLaPlace: occuperLaPlace
        )
    }

    static let standard = ReglagesApercus()

    static let bornesTaille: ClosedRange<CGFloat> = 0.6 ... 2
    static let bornesMaintien: ClosedRange<CGFloat> = 0 ... 1

    init() {}

    /// La fenêtre visée garde sa place : seulement quand les fenêtres s'écartent à l'arrivée de la souris.
    /// Toujours écartées, elles ne bougent plus quand elle arrive ; sans écart, jamais.
    var gardeLaVisee: Bool {
        ecarter && momentEcart == .survol && garderPlace
    }

    /// Écart des fenêtres des bureaux en miniature.
    var superposition: OptionsSuperposition {
        OptionsSuperposition(
            decaler: ecarter,
            toujours: momentEcart == .toujours,
            regles: reglesEcart,
            maintien: gardeLaVisee ? .milliseconds(Int((max(0, maintien) * 1000).rounded())) : nil
        )
    }

    /// Les mêmes réglages, chaque nombre ramené dans ses bornes.
    func bornes() -> ReglagesApercus {
        var reglages = self
        let defaut = Self.standard
        reglages.taille = Self.borner(taille, Self.bornesTaille, defaut.taille)
        reglages.maintien = Self.borner(maintien, Self.bornesMaintien, defaut.maintien)
        return reglages
    }

    private static func borner(_ valeur: CGFloat, _ bornes: ClosedRange<CGFloat>, _ defaut: CGFloat) -> CGFloat {
        valeur.isFinite ? min(max(valeur, bornes.lowerBound), bornes.upperBound) : defaut
    }

    // MARK: Décodage tolérant

    private enum CodingKeys: String, CodingKey {
        case languette, actifs, mode, quoi, ou, ailleurs, groupes, iconesAlignees, taille, tailleReelle, memeApp
        case bureauxVides, bureauxMemeApp
        case tailleReelleSurSonBureau, bureauTailleReelle
        case ecarter, momentEcart, garderPlace, maintien, grouperParApp, resterPres, occuperLaPlace
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: CodingKeys.self)
        func lire<T: Decodable>(_ cle: CodingKeys, _ defaut: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? defaut
        }
        let defaut = Self.standard
        actifs = lire(.actifs, defaut.actifs)
        languette = lire(.languette, defaut.languette)
        mode = lire(.mode, defaut.mode)
        quoi = lire(.quoi, defaut.quoi)
        ou = lire(.ou, defaut.ou)
        ailleurs = lire(.ailleurs, defaut.ailleurs)
        groupes = lire(.groupes, defaut.groupes)
        bureauxVides = lire(.bureauxVides, defaut.bureauxVides)
        bureauxMemeApp = lire(.bureauxMemeApp, defaut.bureauxMemeApp)
        iconesAlignees = lire(.iconesAlignees, defaut.iconesAlignees)
        taille = lire(.taille, defaut.taille)
        tailleReelle = lire(.tailleReelle, defaut.tailleReelle)
        tailleReelleSurSonBureau = lire(.tailleReelleSurSonBureau, defaut.tailleReelleSurSonBureau)
        bureauTailleReelle = lire(.bureauTailleReelle, defaut.bureauTailleReelle)
        memeApp = lire(.memeApp, defaut.memeApp)
        ecarter = lire(.ecarter, defaut.ecarter)
        momentEcart = lire(.momentEcart, defaut.momentEcart)
        garderPlace = lire(.garderPlace, defaut.garderPlace)
        maintien = lire(.maintien, defaut.maintien)
        grouperParApp = lire(.grouperParApp, defaut.grouperParApp)
        resterPres = lire(.resterPres, defaut.resterPres)
        occuperLaPlace = lire(.occuperLaPlace, defaut.occuperLaPlace)
        self = bornes()
    }
}
