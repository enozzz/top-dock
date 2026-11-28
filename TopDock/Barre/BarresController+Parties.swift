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
        barre.panel.vue.resize.regles = ReglesResize(
            repos: barre.partiesRepos.map(\.partie),
            // Bureaux qui changent avec le bureau affiché : pas de place à retenir pour eux (`Reglages.parametres`).
            bureauxFixes: reglages(de: identifiant).bureauxMontres == .tous,
            nombreEcrans: etatZones.nombreEcrans[identifiant] ?? 0,
            actives: !repliee
        )
    }

    /// Les places des parties pendant le tirage d'un endroit de la barre au repos, à la place de celles retenues.
    func placesTirees(_ parametres: inout ParametresMiseEnPage, ecran identifiant: String) {
        guard let tirage = etatZones.tirage, tirage.commence, tirage.ecran == identifiant, tirage.etalee == nil else {
            return
        }
        for (partie, place) in tirage.places(tirage.delta) {
            parametres.placesParties[partie] = place
        }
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
        let etendues = parametres.etendues(
            disposition,
            actif: contenus.firstIndex { !$0.horsRangee && $0.bureau == affiche },
            horsBureaux: Set(contenus.indices.filter { contenus[$0].horsRangee }),
            etagere: contenus.firstIndex(where: \.etagere)
        )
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
        poserParties(posees, position: position, ecran: tirage.ecran)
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
                let ramenee = parametresMiseEnPage(de: tirage.ecran).ramener(
                    etalee,
                    parties: tirage.parties,
                    effet: tirage.endroit.effet,
                    auRepos: Set(tirage.partiesRepos.map(\.partie))
                )
                appliquerExtension(ramenee, identifiant: tirage.ecran, ancrer: false)
            }
        }
        return true
    }

    /// Places des parties (`nil` : automatique) et position de la barre retenues pour cet écran quand il y en a
    /// plusieurs ou qu'il a déjà les siennes, pour tous sinon.
    private func poserParties(_ places: [PartieBarre: CGFloat?], position: PositionBarre? = nil, ecran: String) {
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
        let texte = if places.values.allSatisfy({ $0 == nil }) {
            String(localized: "Place automatique rétablie")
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
        var parties: [PartieBarre: EtatPartie] = [:]
        for partie in barre.partiesRepos where parties[partie.partie] == nil {
            let etat = parametres.etat(de: partie)
            let bornes = etat.bornes
            let haut = max(bornes.lowerBound, min(bornes.upperBound, (etat.place + libre).rounded(.down)))
            parties[partie.partie] = EtatPartie(place: etat.place, bornes: bornes.lowerBound ... haut)
        }
        return parties
    }

    /// Lignes de `--diagnostic` : `Parties <écran> : <partie> x … l … (posée | auto), … ; traits x …, …` (abscisses
    /// globales, coordonnées du haut ; traits : les endroits de resize entre deux parties, à leur ligne), sur un écran
    /// à deux parties ou plus.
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
            return "Parties \(identifiant) : " + textes.joined(separator: ", ") + " ; traits " + suite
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
