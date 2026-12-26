import CoreGraphics

/// Contenu d'une pastille : son bureau et ses fenêtres.
struct ContenuPastille: Equatable {
    let bureau: UInt64
    let numero: Int
    var fenetres: [Fenetre]
    /// « Regrouper les fenêtres d'une même app » : fenêtres de chaque icône réunie (deux ou plus), la
    /// plus récente d'abord, par fenêtre qui la représente (`ReunionApps`).
    var reunies: [CGWindowID: [Fenetre]] = [:]
    /// Fenêtres groupées que la pastille ne montre pas dans leur groupe (regrouper d'abord).
    var horsGroupes: Set<CGWindowID> = []
    /// L'étagère des apps sans fenêtre (`BarresController+Etagere`) : ses « fenêtres » sont des apps
    /// (pid 0 : éteinte), avec des numéros fictifs.
    var etagere = false
    /// Icônes placées montrées, par numéro fictif (`BarresController+Placees`), et celles dont l'app tourne.
    var placees: [CGWindowID: IconePlacee] = [:]
    var placeesOuvertes: Set<CGWindowID> = []
    /// Pastille d'un bureau d'un autre écran (bureaux unifiés), et le numéro de cet écran.
    var ecranAutre: String?
    var numeroEcran = 0
    /// Logos de fenêtres réduites dans le Dock (état propre : estompées, marque de réduction).
    var reduites: Set<CGWindowID> = []
    /// Badge de l'app (celui du Dock) posé sur certains logos (option « Badges des apps »).
    var badges: [CGWindowID: String] = [:]
    /// Fenêtres secondaires (dialogues, palettes, Coup d'œil) rattachées à une fenêtre de la pastille, par
    /// fenêtre (`RattachementSecondaires`) : dans son aperçu et son menu, comptées sur son logo.
    var secondaires: [CGWindowID: [Fenetre]] = [:]

    /// L'étagère ou un bureau d'un autre écran : ni survol, ni glisser, ni ligne `Pastille` du diagnostic.
    var horsRangee: Bool {
        etagere || ecranAutre != nil
    }

    /// Texte de la pastille : son numéro (« 2·1 » pour un bureau d'un autre écran), rien sans numéro.
    var libelle: String {
        guard numero > 0 else { return "" }
        return ecranAutre == nil ? "\(numero)" : "\(numeroEcran)·\(numero)"
    }

    /// Fenêtres représentées par le logo de `fenetre` : celles de son icône réunie, sinon elle seule
    /// (jamais ses fenêtres secondaires : elles n'entrent ni dans un groupe ni dans une prise).
    func representees(par fenetre: Fenetre) -> [Fenetre] {
        reunies[fenetre.id] ?? [fenetre]
    }

    /// Fenêtres entre lesquelles des clics sur ce logo passent : celles de son icône réunie, sans les
    /// réduites (le cycle ne les rouvre pas) ni `exclues` (elles se ferment) ; `nil` s'il n'en reste pas au moins deux.
    func cycle(de fenetre: Fenetre, sans exclues: Set<CGWindowID> = []) -> [Fenetre]? {
        let exclues = exclues.union(reduites)
        guard let membres = reunies[fenetre.id]?.filter({ !exclues.contains($0.id) }), membres.count > 1 else {
            return nil
        }
        return membres
    }

    /// Fenêtres secondaires du logo de `fenetre` (celles de toute son icône réunie).
    func secondairesDuLogo(_ fenetre: Fenetre) -> [Fenetre] {
        secondaires.isEmpty ? [] : representees(par: fenetre).flatMap { secondaires[$0.id] ?? [] }
    }

    /// Toutes les fenêtres de la pastille, celles des icônes réunies comprises, dans l'ordre des logos.
    var toutesLesFenetres: [Fenetre] {
        reunies.isEmpty ? fenetres : fenetres.flatMap(representees(par:))
    }

    /// Les mêmes sans les icônes placées, des apps sans fenêtre : celles qu'on compte et qu'on annonce.
    var vraiesFenetres: [Fenetre] {
        placees.isEmpty ? toutesLesFenetres : toutesLesFenetres.filter { placees[$0.id] == nil }
    }

    /// La même pastille sans les fenêtres secondaires fermées (absentes de `ouvertes`).
    func sansSecondairesFermees(_ ouvertes: Set<CGWindowID>) -> ContenuPastille {
        guard !secondaires.isEmpty else { return self }
        var reste = self
        reste.secondaires = secondaires.mapValues { $0.filter { ouvertes.contains($0.id) } }
            .filter { !$0.value.isEmpty }
        return reste
    }

    /// Toutes les fenêtres secondaires rattachées à la pastille, dans l'ordre des logos (aperçus).
    var toutesLesSecondaires: [Fenetre] {
        secondaires.isEmpty ? [] : toutesLesFenetres.flatMap { secondaires[$0.id] ?? [] }
    }
}

/// État des couleurs d'une barre.
struct EtatCouleurs: Equatable {
    /// Bureau où l'on est vraiment (celui de départ pendant un survol) : gris foncé, numéro en gras.
    var retenu: UInt64
    /// Bureau visité au survol : gris intermédiaire.
    var vu: UInt64?
    /// Écran sans focus : tout est atténué, sauf le fond flou.
    var attenuation: CGFloat
    var couleurs: Couleurs
}

extension EtatCouleurs {
    /// Opacité du fond de la pastille du bureau `bureau` : bureau retenu, bureau vu au survol, ou un autre.
    func opaciteFond(_ bureau: UInt64) -> CGFloat {
        bureau == retenu ? couleurs.retenu : bureau == vu ? couleurs.survol : couleurs.fond
    }

    /// Teinte du fond de cette pastille, atténuation comprise (étendue sous la loupe et sous les aperçus
    /// avec elle).
    func teinteFond(_ bureau: UInt64) -> CGColor {
        couleurs.couleur(opaciteFond(bureau), attenuation: attenuation)
    }
}
