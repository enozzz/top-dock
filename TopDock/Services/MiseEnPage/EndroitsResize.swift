import CoreGraphics

// MARK: - Endroits de resize

/// Ce que fait un endroit de resize tiré : un bord de la barre ou le trait entre deux de ses parties. Chaque endroit
/// garde le rôle qu'il a dans la barre au repos, même quand un survol fait apparaître de nouvelles parties autour : le
/// bord gauche du repos, devenu un trait entre les bureaux d'un autre écran et ceux de l'écran, fait toujours grandir
/// les bureaux de l'écran, ce qui est à sa gauche suivant.
enum EffetResize: Equatable, Sendable {
    /// Trait entre les parties de rangs `gauche` et `droite` : l'une prend ce que l'autre perd (colonnes de tableur),
    /// la barre garde sa largeur. Voisines au repos, un survol peut en faire apparaître d'autres entre elles : le
    /// trait reste celui des deux parties du repos, celles du milieu suivent.
    case partage(gauche: Int, droite: Int)
    /// Bord `cote` de la partie de rang `partie` : elle grandit ou rétrécit, ce qui est au-delà de ce bord suit,
    /// l'autre bout de la barre ne bouge pas. `repos` : un bord de la barre au repos (sa position est retenue au
    /// relâchement, pour que la barre reste où on l'a lâchée).
    case bord(partie: Int, cote: CoteBarre, repos: Bool)

    /// Rangs des parties dont la place change.
    var parties: [Int] {
        switch self {
        case let .partage(gauche, droite): [gauche, droite]
        case let .bord(partie, _, _): [partie]
        }
    }

    /// Bord gauche d'une partie : tiré, il garde le bout droit de la barre en place.
    var gauche: Bool {
        if case .bord(_, .gauche, _) = self {
            true
        } else {
            false
        }
    }

    /// Changement de place de la partie de rang `rang` pour un endroit déplacé de `delta` vers la droite.
    func changement(_ rang: Int, delta: CGFloat) -> CGFloat {
        switch self {
        case let .partage(gauche, droite): rang == gauche ? delta : rang == droite ? -delta : 0
        case let .bord(partie, cote, _): rang == partie ? (cote == .gauche ? -delta : delta) : 0
        }
    }
}

/// Un endroit de resize de la barre affichée.
struct EndroitResize: Equatable, Sendable {
    let poignee: PoigneeBarre
    /// Rang de la limite entre les parties : 0 avant la première (bord gauche), `parties.count` après la dernière
    /// (bord droit), `n` entre les parties `n - 1` et `n` (trait).
    let limite: Int
    /// Abscisse depuis le bord gauche de la barre : la ligne du trait (`abscisse`) ou le bord.
    let x: CGFloat
    let effet: EffetResize

    /// Zone sensible autour d'un trait, de chaque côté de sa ligne.
    static let zone: CGFloat = 4

    /// Ligne du trait avant la partie `droite`, depuis le bord gauche de la rangée : le séparateur est dessiné au bord
    /// gauche du fond de sa première pastille (`BarreVue+Etagere`), sur un point de large.
    static func abscisse(_ droite: PartiePlacee) -> CGFloat {
        droite.debut + 0.5
    }

    /// Un bord de la barre, pas un trait entre deux parties.
    var bord: Bool {
        if case .bord = poignee {
            true
        } else {
            false
        }
    }

    /// Nom pour le journal : `bord gauche`, `trait bureaux|etagere`.
    var nom: String {
        switch poignee {
        case let .bord(cote): "bord \(cote.rawValue)"
        case let .trait(parties): "trait \(parties.gauche.rawValue)|\(parties.droite.rawValue)"
        }
    }
}

/// Ce que le contrôleur sait des parties d'une barre pour en tirer les endroits de resize.
struct ReglesResize: Equatable, Sendable {
    /// Parties de la barre au repos, de gauche à droite.
    var repos: [PartieBarre] = []
    /// Les bureaux de l'écran sont tous montrés : leur place posée vaut quel que soit le bureau affiché.
    var bureauxFixes = true
    /// Pastilles des autres écrans quand elles sont toutes montrées : en partie (place qui manque), leur place
    /// posée ne vaut pas pour elles.
    var nombreEcrans = 0
    /// Faux : aucun endroit (barre repliée faute de place).
    var actives = false
}

extension DispositionBarre {
    /// Endroits de resize de cette barre aux parties `parties` (`parties(_:)`) : ses deux bords et chaque trait, qui
    /// gardent leur rôle du repos (`EffetResize`). Seulement ceux dont chaque partie a une place à retenir : les
    /// bureaux s'ils sont tous montrés, les autres écrans s'ils le sont tous, jamais une partie qui revient deux fois.
    /// Pur.
    func endroits(_ parties: [PartiePlacee], regles: ReglesResize) -> [EndroitResize] {
        guard regles.actives, !parties.isEmpty else { return [] }
        let nombres = Dictionary(parties.map { ($0.partie, 1) }, uniquingKeysWith: +)
        let unique = { (rang: Int) in nombres[parties[rang].partie] == 1 }
        let permise = { (rang: Int) -> Bool in
            guard unique(rang) else { return false }
            switch parties[rang].partie {
            case .bureaux: return regles.bureauxFixes
            case .ecrans: return parties[rang].logos.count == regles.nombreEcrans
            case .etagere: return true
            }
        }
        let auRepos = parties.indices.map { unique($0) && regles.repos.contains(parties[$0].partie) }
        // Les bords de la barre au repos, là où ils sont maintenant.
        let premier = auRepos.firstIndex(of: true).flatMap { parties[$0].partie == regles.repos.first ? $0 : nil }
        let dernier = auRepos.lastIndex(of: true).flatMap { parties[$0].partie == regles.repos.last ? $0 : nil }
        return (0 ... parties.count)
            .map { endroit(limite: $0, parties, auRepos: auRepos, premier: premier, dernier: dernier) }
            .filter { $0.effet.parties.allSatisfy(permise) }
    }

    /// Endroit à la limite `limite` entre les parties (`EndroitResize.limite`), les bords de la barre au repos étant
    /// avant la partie `premier` et après la partie `dernier`. Juste après une partie du repos, c'est le trait du
    /// repos : il partage avec la partie du repos suivante, même si le survol en a fait apparaître entre elles (les
    /// pastilles révélées entrent après celles qui ne bougent pas, `revelerAutresEcrans`).
    private func endroit(
        limite: Int,
        _ parties: [PartiePlacee],
        auRepos: [Bool],
        premier: Int?,
        dernier: Int?
    ) -> EndroitResize {
        if limite == 0 {
            return EndroitResize(
                poignee: .bord(.gauche),
                limite: 0,
                x: 0,
                effet: .bord(partie: 0, cote: .gauche, repos: premier == 0)
            )
        }
        if limite == parties.count {
            return EndroitResize(
                poignee: .bord(.droite),
                limite: limite,
                x: largeur,
                effet: .bord(partie: limite - 1, cote: .droite, repos: dernier == limite - 1)
            )
        }
        let effet: EffetResize = if limite == premier {
            .bord(partie: limite, cote: .gauche, repos: true)
        } else if limite - 1 == dernier {
            .bord(partie: limite - 1, cote: .droite, repos: true)
        } else if auRepos[limite - 1], let suivante = auRepos[limite...].firstIndex(of: true) {
            .partage(gauche: limite - 1, droite: suivante)
        } else {
            .partage(gauche: limite - 1, droite: limite)
        }
        return EndroitResize(
            poignee: .trait(TraitParties(gauche: parties[limite - 1].partie, droite: parties[limite].partie)),
            limite: limite,
            x: EndroitResize.abscisse(parties[limite]),
            effet: effet
        )
    }
}

// MARK: - Barre étirée à la souris

extension ParametresMiseEnPage {
    /// Ce que la partie `partie` peut prendre, sa place `place` comprise (une partie déjà hors de ses bornes, comme
    /// une pastille étendue au survol, ne saute pas au premier mouvement).
    func bornesTirage(_ partie: PartiePlacee) -> ClosedRange<CGFloat> {
        let bornes = bornesPartie(partie.partie, logos: partie.logos)
        return min(bornes.lowerBound, partie.largeur) ... max(bornes.upperBound, partie.largeur)
    }

    /// Déplacement permis de l'endroit `effet` depuis l'appui : chaque partie reste dans ses bornes, et la barre dans
    /// `etendue` (abscisses depuis le bord gauche de l'écran). Comprend toujours 0.
    func course(
        _ effet: EffetResize,
        parties: [PartiePlacee],
        barre: ClosedRange<CGFloat>,
        etendue: ClosedRange<CGFloat>
    ) -> ClosedRange<CGFloat> {
        var bas = -CGFloat.infinity
        var haut = CGFloat.infinity
        for rang in effet.parties {
            guard let partie = parties[safe: rang] else { return 0 ... 0 }
            let bornes = bornesTirage(partie)
            // Changement de place : `sens` × déplacement, dans [bornes − place].
            let sens = effet.changement(rang, delta: 1)
            let (moins, plus) = (bornes.lowerBound - partie.largeur, bornes.upperBound - partie.largeur)
            if sens > 0 {
                bas = max(bas, moins)
                haut = min(haut, plus)
            } else if sens < 0 {
                bas = max(bas, -plus)
                haut = min(haut, -moins)
            }
        }
        if case let .bord(_, cote, _) = effet {
            // Le bord tiré emmène le bout de la barre de son côté.
            if cote == .gauche {
                bas = max(bas, etendue.lowerBound - barre.lowerBound)
            } else {
                haut = min(haut, etendue.upperBound - barre.upperBound)
            }
        }
        return min(0, bas.rounded(.up)) ... max(0, haut.rounded(.down))
    }

    /// La barre affichée `disposition` (parties `parties`) avec l'endroit `effet` déplacé de `delta` vers la droite
    /// (dans sa course) : seules les parties de l'effet changent de largeur. Une partie dont les pastilles ont les
    /// largeurs qu'une place posée leur donnerait (`largeursComblees`, au-delà de leur maximum pour celle qui reçoit ce
    /// que l'étagère laisse) les garde ainsi, comme au repos après le relâchement ; sinon ses pastilles se partagent le
    /// changement selon ce que chacune peut encore prendre ou céder (aucun saut au premier mouvement). Ce qui est
    /// au-delà d'un bord tiré suit, l'autre bout de la barre ne bouge pas ; le « + » reste après sa pastille. Pur.
    func etirer(
        _ disposition: DispositionBarre,
        parties: [PartiePlacee],
        effet: EffetResize,
        delta: CGFloat
    ) -> DispositionBarre {
        redimensionner(disposition, parties: parties, gardeDroite: effet.gauche) { rang, partie, largeurs in
            let changement = effet.changement(rang, delta: delta)
            guard changement != 0 else { return nil }
            let somme = largeurs.reduce(0, +)
            if partie.partie != .etagere {
                let ecarts = CGFloat(largeurs.count - 1) * ecartPastilles
                let remplies = largeursComblees(partie.partie, logos: partie.logos, place: somme + changement + ecarts)
                if largeursComblees(partie.partie, logos: partie.logos, place: somme + ecarts) == largeurs,
                   remplies.reduce(0, +) == (somme + changement).rounded()
                {
                    return remplies
                }
            }
            return Self.repartir(largeurs, limites: limitesTirage(partie, largeurs: largeurs), vers: somme + changement)
        }
    }

    /// La barre étendue `disposition` avec les parties de l'endroit `effet` à leur place automatique : chaque pastille
    /// à sa largeur de repos, celles qu'un survol révèle (parties absentes de `auRepos`) à leur contenu, comme
    /// `largeursRevelees`. L'autre bout de la barre ne bouge pas pour un bord gauche. Pur.
    func ramener(
        _ disposition: DispositionBarre,
        parties: [PartiePlacee],
        effet: EffetResize,
        auRepos: Set<PartieBarre>
    ) -> DispositionBarre {
        redimensionner(disposition, parties: parties, gardeDroite: effet.gauche) { rang, partie, _ in
            guard effet.parties.contains(rang) else { return nil }
            switch partie.partie {
            case .etagere:
                return [largeurEtagere(partie.logos.first ?? 0)]
            case .ecrans where !auRepos.contains(.ecrans):
                return partie.logos.map { max(minimumVoulu, largeurContenu($0)) }
            case .bureaux, .ecrans:
                return partie.logos.map { limitesPastille($0, partie: partie.partie).repos }
            }
        }
    }

    /// Les pastilles de chaque partie à la largeur que `largeurs` leur donne (`nil` : inchangées), leurs logos
    /// redisposés, puis la barre renchaînée ; `gardeDroite` : son bout droit reste où il était.
    private func redimensionner(
        _ disposition: DispositionBarre,
        parties: [PartiePlacee],
        gardeDroite: Bool,
        largeurs: (Int, PartiePlacee, [CGFloat]) -> [CGFloat]?
    ) -> DispositionBarre {
        var etiree = disposition
        var debut = 0
        for (rang, partie) in parties.enumerated() {
            let rangs = debut ..< debut + partie.logos.count
            debut = rangs.upperBound
            guard rangs.upperBound <= disposition.pastilles.count else { continue }
            // Les écarts entre ses pastilles ne changent pas : seules leurs largeurs prennent le changement.
            guard let nouvelles = largeurs(rang, partie, rangs.map { disposition.pastilles[$0].largeur }),
                  nouvelles.count == rangs.count
            else {
                continue
            }
            for (local, rangPastille) in rangs.enumerated() {
                etiree.pastilles[rangPastille].largeur = nouvelles[local]
                etiree.pastilles[rangPastille].logos = disposerLogos(
                    partie.logos[local],
                    dans: etiree.pastilles[rangPastille]
                )
            }
        }
        enchainer(&etiree)
        if gardeDroite {
            etiree.x = disposition.x + disposition.largeur - etiree.largeur
        }
        return etiree
    }

    /// Ce que chaque pastille de la partie peut prendre pendant un tirage, sa largeur `largeurs` comprise.
    private func limitesTirage(_ partie: PartiePlacee, largeurs: [CGFloat]) -> [ClosedRange<CGFloat>] {
        guard partie.partie != .etagere else {
            let bornes = bornesTirage(partie)
            return largeurs.map { min(bornes.lowerBound, $0) ... max(bornes.upperBound, $0) }
        }
        return zip(partie.logos, largeurs).map { logos, largeur in
            let limites = limitesPastille(logos, partie: partie.partie)
            return min(limites.bas, largeur) ... max(limites.haut, largeur)
        }
    }

    /// Largeurs `largeurs` amenées à la somme `cible` : chacune prend (ou cède) en proportion de ce qu'elle peut encore
    /// prendre (ou céder) dans `limites`, en points entiers dont la somme est exacte quand elle est possible. Pur.
    static func repartir(_ largeurs: [CGFloat], limites: [ClosedRange<CGFloat>], vers cible: CGFloat) -> [CGFloat] {
        let somme = largeurs.reduce(0, +)
        let ecart = cible.rounded() - somme
        guard ecart != 0, largeurs.count == limites.count else { return largeurs }
        let marges = zip(largeurs, limites).map { largeur, limites in
            max(0, ecart > 0 ? limites.upperBound - largeur : largeur - limites.lowerBound)
        }
        let total = marges.reduce(0, +)
        guard total > 0 else { return largeurs }
        let part = min(1, abs(ecart) / total) * (ecart > 0 ? 1 : -1)
        let voulues = zip(largeurs, marges).map { $0 + $1 * part }
        // Points entiers : les restes les plus grands prennent les points qui manquent.
        var arrondies = voulues.map { $0.rounded(.down) }
        let manque = Int((voulues.reduce(0, +) - arrondies.reduce(0, +)).rounded())
        let ordre = voulues.indices.sorted { voulues[$0] - arrondies[$0] > voulues[$1] - arrondies[$1] }
        for rang in ordre.prefix(max(0, manque)) {
            arrondies[rang] += 1
        }
        return arrondies
    }
}
