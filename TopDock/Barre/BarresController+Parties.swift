import AppKit

/// Une partie placée dans la barre : une suite de pastilles de la même partie (`PartieBarre`), du bord gauche de la
/// première au bord droit de la dernière, en abscisses depuis le bord gauche de la barre.
struct PartiePlacee: Equatable, Sendable {
    let partie: PartieBarre
    let debut: CGFloat
    let fin: CGFloat
    /// Logos de chacune de ses pastilles.
    let logos: [Int]

    var largeur: CGFloat {
        fin - debut
    }

    /// La même partie, `ecart` plus large (vers la droite).
    func elargie(_ ecart: CGFloat) -> PartiePlacee {
        PartiePlacee(partie: partie, debut: debut, fin: fin + ecart, logos: logos)
    }
}

extension DispositionBarre {
    /// Les parties de la barre, de gauche à droite (`contenus` : ceux de ses pastilles). Une partie qui revient plus
    /// loin (bureaux d'autres écrans des deux côtés pendant un survol) compte deux fois. Pur.
    func parties(_ contenus: [ContenuPastille]) -> [PartiePlacee] {
        guard contenus.count == pastilles.count else { return [] }
        var parties: [PartiePlacee] = []
        for (pastille, contenu) in zip(pastilles, contenus) {
            let partie = PartieBarre(contenu)
            let fin = pastille.x + pastille.largeur
            if let derniere = parties.last, derniere.partie == partie {
                parties[parties.count - 1] = PartiePlacee(
                    partie: partie,
                    debut: derniere.debut,
                    fin: fin,
                    logos: derniere.logos + [contenu.fenetres.count]
                )
            } else {
                parties.append(PartiePlacee(
                    partie: partie,
                    debut: pastille.x,
                    fin: fin,
                    logos: [contenu.fenetres.count]
                ))
            }
        }
        return parties
    }
}

/// Ce que l'étagère, ajustée à ses apps sous sa place posée, cède à la partie à sa gauche (`ajusterEtagere`) : la
/// place posée de l'étagère est plus large que ce qu'elle montre, celle de sa voisine plus étroite d'autant.
struct CessionEtagere: Equatable, Sendable {
    /// La partie à gauche de l'étagère.
    let partie: PartieBarre
    let largeur: CGFloat

    /// Ce qu'il faut ajouter à la largeur affichée de `partie` pour avoir sa place posée.
    func ecart(_ partie: PartieBarre) -> CGFloat {
        partie == .etagere ? largeur : partie == self.partie ? -largeur : 0
    }
}

extension ParametresMiseEnPage {
    /// Place d'une partie placée, et ce qu'elle peut prendre.
    func etat(de partie: PartiePlacee) -> EtatPartie {
        EtatPartie(place: partie.largeur, bornes: bornesPartie(partie.partie, logos: partie.logos))
    }
}

/// Dernier clic sur un endroit de resize (`EtatZones.clicEndroit`) : le suivant, assez tôt, est un double-clic.
struct ClicEndroit {
    let ecran: String
    let poignee: PoigneeBarre
    let date: Date
}

// MARK: - Places des parties

/// Chaque endroit de resize tiré change la place des parties qui le touchent (`BarresController+Endroits`) : un trait
/// fait comme une colonne de tableur, la partie d'un côté prenant ce que l'autre perd ; un bord fait grandir ou
/// rétrécir la partie de son côté, l'autre bout de la barre ne bougeant pas. Les places sont retenues pour cet écran
/// quand il y en a plusieurs (chacun a ses bureaux et sa place), pour tous sinon (page « Position dans la barre ») ;
/// un bord de la barre au repos retient aussi sa position, pour qu'elle reste où on l'a lâchée. Un double-clic sur un
/// endroit rend à ses parties leur place automatique.
extension BarresController {
    /// Parties de la barre au repos, relevées à chaque disposition (`disposer`), et ce qu'en sait la vue pour placer
    /// les endroits de resize de ce qu'elle affiche, au repos comme au survol.
    func noterParties(
        _ barre: inout Barre,
        contenus: [ContenuPastille],
        disposition: DispositionBarre,
        repliee: Bool
    ) {
        let identifiant = barre.ecran.identifiant
        barre.partiesRepos = disposition.parties(contenus)
        etatZones.reposEtendus[identifiant] = nil
        barre.panel.vue.resize.regles = ReglesResize(
            repos: barre.partiesRepos.map(\.partie),
            // Bureaux qui changent avec le bureau affiché : pas de place à retenir pour eux (`Reglages.parametres`).
            bureauxFixes: reglages(de: identifiant).bureauxMontres == .tous,
            nombreEcrans: etatZones.nombreEcrans[identifiant] ?? 0,
            actives: !repliee
        )
    }

    /// Les places des parties pendant le tirage d'un endroit de la barre au repos, à la place de celles retenues. Le
    /// trait entre l'étagère et la partie à sa gauche suit la souris, l'étagère prenant sa largeur sous la souris.
    func placesTirees(_ parametres: inout ParametresMiseEnPage, ecran identifiant: String) {
        guard let tirage = etatZones.tirage, tirage.commence, tirage.ecran == identifiant, tirage.etalee == nil else {
            return
        }
        for (partie, place) in tirage.places(tirage.delta) {
            parametres.placesParties[partie] = place
        }
        parametres.etagereTiree = tirage.etagereTiree(tirage.delta)
    }

    /// L'étagère ajustée à ses apps sous sa place posée (`ParametresMiseEnPage.ajusterEtagere`) ; ce qu'elle cède à
    /// la partie à sa gauche est relevé, pour compter en places posées pendant un tirage et dans les Préférences.
    func ajusterEtagere(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        place: PlaceBarre,
        ecran identifiant: String
    ) -> DispositionBarre {
        let parties = disposition.parties(contenus)
        let (ajustee, cession) = parametresMiseEnPage(de: identifiant)
            .ajusterEtagere(disposition, parties: parties, place: place)
        let voisine = parties.count >= 2 ? parties[parties.count - 2].partie : nil
        etatZones.cessionsEtagere[identifiant] = cession > 0
            ? voisine.map { CessionEtagere(partie: $0, largeur: cession) }
            : nil
        return ajustee
    }

    /// La barre à sa position (`PositionBarre`), bornée par sa place. Pendant le tirage d'un endroit, elle garde son
    /// bout gauche (son bout droit pour un bord gauche) : seul ce qui est au-delà de l'endroit tiré bouge ; là où
    /// serait cet autre bout sans le tirage est relevé (`TirageEndroit.boutLibre`).
    func positionnee(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        affiche: UInt64,
        place: PlaceBarre,
        ecran identifiant: String
    ) -> DispositionBarre {
        guard var tirage = etatZones.tirage, tirage.commence, tirage.ecran == identifiant, tirage.etalee == nil else {
            return aSaPosition(disposition, contenus: contenus, affiche: affiche, place: place, ecran: identifiant)
        }
        let libre = aSaPosition(disposition, contenus: contenus, affiche: affiche, place: place, ecran: identifiant)
        let gardeDroite = tirage.endroit.effet.gauche
        tirage.boutLibre = TirageEndroit.BoutLibre(
            delta: tirage.delta,
            x: gardeDroite ? libre.x + libre.largeur : libre.x
        )
        etatZones.tirage = tirage
        var figee = disposition
        // Comme la position manuelle qu'il retiendra (`positionner`) : jusqu'à la marge réduite, pour qu'une barre
        // serrée que le tirage rend plus étroite ne saute pas quand elle repasse à la marge normale.
        let marge = min(disposition.marge, parametresMiseEnPage(de: identifiant).margeReduite)
        let gauche = place.bordGauche(marge: marge)
        let droite = place.bordDroit(marge: marge)
        let voulu = gardeDroite ? tirage.repos.upperBound - disposition.largeur : tirage.repos.lowerBound
        figee.x = max(gauche, min(droite - disposition.largeur, voulu))
        return figee
    }

    private func aSaPosition(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        affiche: UInt64,
        place: PlaceBarre,
        ecran identifiant: String
    ) -> DispositionBarre {
        let position = reglages(de: identifiant).zones.position
        let parametres = parametresMiseEnPage(de: identifiant)
        var etendues = parametres.etendues(
            disposition,
            actif: contenus.firstIndex { !$0.horsRangee && $0.bureau == affiche },
            horsBureaux: Set(contenus.indices.filter { contenus[$0].horsRangee }),
            etagere: contenus.firstIndex(where: \.etagere)
        )
        if let cession = etatZones.cessionsEtagere[identifiant] {
            // L'étagère jusqu'à son maximum, les bureaux sans ce qu'elle leur cède : une app de plus ou de moins ne
            // déplace pas une barre alignée sur l'une ou sur l'autre.
            etendues.etagere = etendues.etagere.map { $0.lowerBound - cession.largeur ... $0.upperBound }
            if cession.partie == .bureaux {
                etendues.bureaux = etendues.bureaux.map { $0.lowerBound ... max(
                    $0.lowerBound,
                    $0.upperBound - cession.largeur
                ) }
            }
        }
        // Aussi pour la position automatique : une barre déplacée à la main en part (`positionDeplacee`).
        etatZones.etenduesRepos[identifiant] = etendues
        guard position.cible != .automatique else { return disposition }
        return parametres.positionner(disposition, position: position, etendues: etendues, place: place)
    }

    /// Relâchement d'un endroit tiré : les places des parties qu'il change sont retenues, les autres restent comme
    /// elles étaient ; un bord de la barre au repos retient aussi la position de son autre bout.
    func retenir(_ tirage: TirageEndroit) {
        guard tirage.delta != 0 else {
            // Revenu au départ : la barre quitte les places du tirage pour les siennes.
            rafraichir()
            return
        }
        let parametres = parametresMiseEnPage(de: tirage.ecran)
        let places = tirage.places(tirage.delta).map { partie, place in
            let bornes = parametres.bornesPartie(partie, logos: tirage.logos(partie))
            return (partie, min(max(place, bornes.lowerBound), bornes.upperBound).rounded())
        }.sorted { $0.0.rawValue < $1.0.rawValue }
        // Une barre que sa propre position laisse là où on l'a lâchée (poussée contre une limite, alignée sur une
        // partie qui n'a pas bougé) garde cette position.
        let position = tirage.positionNecessaire ? positionRetenue(tirage) : nil
        let texte = places.map { "\($0.0.rawValue) \(Int($0.1))" }.joined(separator: ", ")
        let suite = position.map { " ; position manuelle \(Int($0.valeur)) depuis la \($0.depuis.rawValue)" } ?? ""
        noter(.geste, "\(tirage.endroit.nom) de \(tirage.ecran) posé : \(texte)\(suite)")
        let posees = Dictionary(places.map { ($0.0, CGFloat?.some($0.1)) }) { $1 }
        guard tirage.etalee == nil else {
            // Pendant un survol, la barre étendue reste telle qu'elle est tirée (`resserrerEtagereEtendue`).
            poserParties(posees, position: position, ecran: tirage.ecran, etagere: tirage.traitEtagere)
            return
        }
        // Au repos, la barre redisposée avec ce qui est retenu glisse vivement : l'étagère tirée plus large que ses
        // apps s'y resserre, la partie à sa gauche prenant le reste ; ailleurs, rien ne bouge d'ordinaire
        // (« Réduire les animations » et le mode performance : sans glissement, `Ressorts`).
        CATransaction.begin()
        defer { CATransaction.commit() }
        CATransaction.setValue(Self.dureeAjustementEtagere, forKey: Ressorts.cleGlissementCourt)
        poserParties(posees, position: position, ecran: tirage.ecran, etagere: tirage.traitEtagere)
    }

    /// Durée du glissement de la barre au relâchement d'un endroit tiré.
    static let dureeAjustementEtagere: TimeInterval = 0.12

    /// Relâchement du trait de l'étagère pendant un survol, la souris restée sur la barre : la barre étendue montre
    /// aussitôt l'étagère resserrée sur ses apps, comme au repos (`ParametresMiseEnPage.resserrerApresTrait`).
    func resserrerEtagereEtendue(_ tirage: TirageEndroit) {
        guard let etalee = tirage.etalee, tirage.traitEtagere, tirage.delta != 0, survol?.ecran == tirage.ecran,
              sourisSurBarreOuApercus(), let etagere = tirage.rangEtagere, let voisine = tirage.voisineRepos
        else {
            return
        }
        let resserree = parametresMiseEnPage(de: tirage.ecran).resserrerApresTrait(
            etalee,
            parties: tirage.parties,
            effet: tirage.endroit.effet,
            rangs: RangsEtagere(etagere: etagere, voisine: voisine.rang),
            delta: tirage.delta
        )
        guard resserree != barres[tirage.ecran]?.disposition else { return }
        CATransaction.begin()
        defer { CATransaction.commit() }
        CATransaction.setValue(Self.dureeAjustementEtagere, forKey: Ressorts.cleGlissementCourt)
        appliquerExtension(resserree, identifiant: tirage.ecran, ancrer: false)
    }

    /// Pendant un survol, la barre au repos reste figée jusqu'à la fin du survol : ce qu'un endroit relâché (tiré ou
    /// double-cliqué) y change est relevé aussitôt d'après la barre étendue, pour qu'un nouveau tirage dans le même
    /// survol parte de la barre telle qu'elle sera au repos. Chaque partie du repos change de ce qu'elle a changé dans
    /// la barre étendue, un bord du repos emmenant le bout de la barre de son côté (`EtatZones.reposEtendus`), et
    /// l'étagère cède ce que sa place retenue (`retenir`) dépasse sa largeur au repos ; redevenue automatique
    /// (`etagereAutomatique`), plus rien.
    func noterReposEtendu(_ tirage: TirageEndroit, etagereAutomatique: Bool = false) {
        guard tirage.etalee != nil, survol?.ecran == tirage.ecran, var barre = barres[tirage.ecran],
              let affichees = barre.disposition?.parties(barre.contenus),
              affichees.map(\.partie) == tirage.parties.map(\.partie)
        else {
            return
        }
        var changements: [PartieBarre: CGFloat] = [:]
        for partie in Set(barre.partiesRepos.map(\.partie)) {
            let rangs = affichees.indices.filter { affichees[$0].partie == partie }
            guard rangs.count == 1, let rang = rangs.first else { continue }
            changements[partie] = affichees[rang].largeur - tirage.parties[rang].largeur
        }
        var decalage: CGFloat = 0
        barre.partiesRepos = barre.partiesRepos.map { partie in
            let debut = partie.debut + decalage
            decalage += changements[partie.partie] ?? 0
            return PartiePlacee(partie: partie.partie, debut: debut, fin: partie.fin + decalage, logos: partie.logos)
        }
        barres[tirage.ecran] = barre
        if decalage != 0, case let .bord(_, cote, true) = tirage.endroit.effet {
            let repos = tirage.repos
            etatZones.reposEtendus[tirage.ecran] = cote == .gauche
                ? repos.lowerBound - decalage ... repos.upperBound
                : repos.lowerBound ... repos.upperBound + decalage
        }
        guard let etagere = barre.partiesRepos.last, etagere.partie == .etagere, let voisine = tirage.voisineRepos
        else {
            return
        }
        var cedee: CGFloat = 0
        if !etagereAutomatique {
            guard tirage.delta != 0, let posee = tirage.places(tirage.delta)[.etagere] else { return }
            let bornes = parametresMiseEnPage(de: tirage.ecran).bornesPartie(.etagere, logos: etagere.logos)
            cedee = min(max(posee, bornes.lowerBound), bornes.upperBound).rounded() - etagere.largeur
        }
        etatZones.cessionsEtagere[tirage.ecran] = cedee > 0
            ? CessionEtagere(partie: voisine.partie.partie, largeur: cedee)
            : nil
    }

    /// Position que garde la barre après le tirage d'un de ses bords au repos : son autre bout, là où il était.
    private func positionRetenue(_ tirage: TirageEndroit) -> PositionBarre? {
        guard case let .bord(_, cote, true) = tirage.endroit.effet, let barre = barres[tirage.ecran] else {
            return nil
        }
        return cote == .droite
            ? PositionBarre(cible: .manuelle, alignement: .gauche, valeur: tirage.repos.lowerBound, depuis: .gauche)
            : PositionBarre(
                cible: .manuelle,
                alignement: .droite,
                valeur: barre.ecran.cadre.width - tirage.repos.upperBound,
                depuis: .droite
            )
    }

    /// Double-clic sur un endroit : les parties qu'il change reprennent leur place automatique. Vrai si c'en est un.
    func doubleClic(_ tirage: TirageEndroit) -> Bool {
        let dernier = etatZones.clicEndroit
        let poignee = tirage.endroit.poignee
        etatZones.clicEndroit = ClicEndroit(ecran: tirage.ecran, poignee: poignee, date: horloge())
        guard let dernier, dernier.ecran == tirage.ecran, dernier.poignee == poignee,
              horloge().timeIntervalSince(dernier.date) <= NSEvent.doubleClickInterval
        else {
            return false
        }
        etatZones.clicEndroit = nil
        noter(.geste, "double-clic sur le \(tirage.endroit.nom) de \(tirage.ecran)")
        let posees = reglages(de: tirage.ecran).zones.parties
        let parties = tirage.endroit.effet.parties.compactMap { tirage.parties[safe: $0]?.partie }
        if parties.contains(where: { posees[$0] != nil }) {
            poserParties(Dictionary(parties.map { ($0, CGFloat?.none) }) { $1 }, ecran: tirage.ecran)
            // Pendant un survol, la barre étendue le montre aussitôt, comme un tirage.
            if let etalee = tirage.etalee, survol?.ecran == tirage.ecran {
                ramenerEtendue(etalee, tirage: tirage)
            }
        }
        return true
    }

    /// Double-clic pendant un survol : la barre étendue montre aussitôt les parties de l'endroit automatiques. Une
    /// étagère redevenue automatique ne cède plus rien : la partie à sa gauche, si elle n'est pas ramenée elle aussi,
    /// rend ce qu'elle recevait.
    private func ramenerEtendue(_ etalee: DispositionBarre, tirage: TirageEndroit) {
        let parametres = parametresMiseEnPage(de: tirage.ecran)
        let effet = tirage.endroit.effet
        var ramenee = parametres.ramener(
            etalee,
            parties: tirage.parties,
            effet: effet,
            auRepos: Set(tirage.partiesRepos.map(\.partie))
        )
        let etagere = tirage.rangEtagere.map { effet.parties.contains($0) } == true
        if etagere, let voisine = tirage.voisineRepos, !effet.parties.contains(voisine.rang),
           let cession = tirage.cession?.largeur, let contenus = barres[tirage.ecran]?.contenus
        {
            ramenee = parametres.etirer(
                ramenee,
                parties: ramenee.parties(contenus),
                effet: .bord(partie: voisine.rang, cote: .droite, repos: false),
                delta: -cession
            )
        }
        appliquerExtension(ramenee, identifiant: tirage.ecran, ancrer: false)
        noterReposEtendu(tirage, etagereAutomatique: etagere)
    }

    /// Places des parties (`nil` : automatique) et position de la barre retenues pour cet écran quand il y en a
    /// plusieurs ou qu'il a déjà les siennes, pour tous sinon.
    private func poserParties(
        _ places: [PartieBarre: CGFloat?],
        position: PositionBarre? = nil,
        ecran: String,
        etagere: Bool = false
    ) {
        let plusieurs = dependances.ecrans.ecrans.count > 1
        let propre = reglages.surchargesEcrans[ecran]?.parties != nil || plusieurs
        let positionPropre = reglages.surchargesEcrans[ecran]?.position != nil || plusieurs
        var parties = reglages(de: ecran).zones.parties
        for (partie, place) in places {
            parties[partie] = place
        }
        let nouvelles = parties
        retenirReglages? { reglages in
            if propre {
                reglages.surchargesEcrans[ecran, default: SurchargesEcran()].parties = nouvelles
            } else {
                reglages.zones.parties = nouvelles
            }
            if let position, positionPropre {
                reglages.surchargesEcrans[ecran, default: SurchargesEcran()].position = position
            } else if let position {
                reglages.zones.position = position
            }
        }
        rafraichir()
        // Le trait de l'étagère revient sur ses apps : la bulle dit ce qui est retenu, qui ne se voit pas.
        // Retenue plus large que ses apps (au repos comme pendant un survol, où ce qu'elle cède n'est relevé qu'après).
        let apps = barres[ecran]?.partiesRepos.last { $0.partie == .etagere }?.logos.first ?? 0
        let maximum = etagere && position == nil && places.compactMapValues { $0 }[.etagere].map {
            $0 > parametresMiseEnPage(de: ecran).largeurEtagere(apps)
        } == true
        let texte = if places.values.allSatisfy({ $0 == nil }) {
            String(localized: "Place automatique rétablie")
        } else if maximum, propre, plusieurs {
            String(localized: "Place maximale de l'étagère retenue pour cet écran")
        } else if maximum {
            String(localized: "Place maximale de l'étagère retenue")
        } else if position != nil, propre || positionPropre, plusieurs {
            String(localized: "Place et position retenues pour cet écran")
        } else if position != nil {
            String(localized: "Place et position retenues")
        } else if propre, plusieurs {
            String(localized: "Place des parties retenue pour cet écran")
        } else {
            String(localized: "Place des parties retenue")
        }
        montrerBulle(Signalement(ecran: ecran, texte: texte, reglages: false, breve: true))
    }

    /// Place de chaque partie de la barre au repos d'un écran, et ce qu'elle peut prendre : ce que les Préférences
    /// montrent et proposent. Réglée seule, une partie ne prend rien aux autres : elle ne va pas au-delà de la place
    /// libre de la barre. `nil` : un écran qui suit les places générales, le principal d'abord.
    func partiesEnCours(ecran identifiant: String?) -> [PartieBarre: EtatPartie] {
        let generaux = barres.keys.filter { reglages.surchargesEcrans[$0]?.parties == nil }
        let cle = identifiant ?? ecranPrincipal.flatMap { generaux.contains($0) ? $0 : nil } ?? generaux.min()
        guard let cle, let barre = barres[cle], barre.visible else { return [:] }
        let parametres = parametresMiseEnPage(de: cle)
        let libre = etatZones.places[cle].map { place in
            let marge = parametres.margeReduite
            return max(0, place.bordDroit(marge: marge) - place.bordGauche(marge: marge) - barre.cadreRepos.width)
        } ?? .infinity
        // En places posées : l'étagère ajustée à ses apps a cédé à sa voisine ce que sa place laisse.
        let cession = etatZones.cessionsEtagere[cle]
        var parties: [PartieBarre: EtatPartie] = [:]
        for partie in barre.partiesRepos where parties[partie.partie] == nil {
            let etat = parametres.etat(de: partie)
            let place = etat.place + (cession?.ecart(partie.partie) ?? 0)
            let bornes = etat.bornes
            let haut = max(bornes.lowerBound, min(bornes.upperBound, (place + libre).rounded(.down)))
            parties[partie.partie] = EtatPartie(place: place, bornes: bornes.lowerBound ... haut)
        }
        return parties
    }

    /// Lignes de `--diagnostic` : `Parties <écran> : <partie> x … l … (posée | auto), … ; traits x …, …[ ; étagère
    /// ajustée, N pt à <partie>]` (abscisses globales, coordonnées du haut ; traits : les endroits de resize entre
    /// deux parties, à leur ligne ; ajustée : ce que l'étagère cède à sa voisine, `ajusterEtagere`), sur un écran à
    /// deux parties ou plus.
    func lignesParties() -> [String] {
        barres.keys.sorted().compactMap { identifiant -> String? in
            guard let barre = barres[identifiant], barre.visible, let disposition = barre.disposition else {
                return nil
            }
            let parties = disposition.parties(barre.contenus)
            guard parties.count > 1 else { return nil }
            let origine = origineHaut(barre).x + barre.panel.vue.rangee.frame.minX
            let posees = parametresMiseEnPage(de: identifiant).placesParties
            let textes = parties.map { partie in
                let etat = posees[partie.partie] == nil ? "auto" : "posée"
                return String(
                    format: "\(partie.partie.rawValue) x %.1f l %.1f (\(etat))",
                    partie.debut + origine,
                    partie.largeur
                )
            }
            let traits = barre.panel.vue.resize.endroits.filter { !$0.bord }
                .map { String(format: "x %.1f", origine + $0.x) }
            let suite = traits.isEmpty ? "aucun" : traits.joined(separator: ", ")
            let cession = etatZones.cessionsEtagere[identifiant].map { cession in
                String(format: " ; étagère ajustée, %.0f pt à \(cession.partie.rawValue)", cession.largeur)
            } ?? ""
            return "Parties \(identifiant) : " + textes.joined(separator: ", ") + " ; traits " + suite + cession
        }
    }

    /// Lignes de `--diagnostic` : `Position <écran> : <cible>, point <référence> <alignement>`, seulement sur un écran
    /// dont la position n'est pas automatique.
    func lignesPosition() -> [String] {
        barres.keys.sorted().compactMap { identifiant -> String? in
            let position = reglages(de: identifiant).zones.position
            guard position.cible != .automatique else { return nil }
            let point = "\(position.reference.rawValue) \(position.alignement.rawValue)"
            return "Position \(identifiant) : \(position.cible.rawValue), point \(point)"
        }
    }
}
