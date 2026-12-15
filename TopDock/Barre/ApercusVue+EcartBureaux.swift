import AppKit

// MARK: - Écart dans un bureau côte à côte

/// Bureaux côte à côte qui écartent leurs fenêtres, chacun dans son cadre : ceux de la pastille la souris sur
/// la barre, puis ceux qu'elle désigne sur les aperçus (`OptionsSuperposition.pastilles`, `apercus`).
extension ApercusVue {
    /// La souris est à `point` sur les aperçus (coordonnées de la vue), ou sur aucun (`nil` : hors du
    /// panneau, ou sur une languette) : les bureaux côte à côte voulus (`casesVoulues`) écartent leurs
    /// fenêtres, chacun dans son cadre (la fenêtre gardée en place si elle y est), les autres se referment.
    /// Rien si tous sont écartés dès l'ouverture : ils le sont dès la disposition (`Apercus.ecarterBureaux`).
    /// Vrai si des miniatures ont bougé (`notifier` : signalé à `imagesDeplacees`).
    @discardableResult
    func ecarterCase(
        sous point: NSPoint?,
        anime: Bool = true,
        retenues: Set<UInt64> = [],
        notifier: Bool = true
    ) -> Bool {
        pastilleAttendue = false
        guard let disposition, !optionsEcart.toujours else { return false }
        let voulus = casesVoulues(sous: point, dans: disposition, retenues: retenues)
        return ecarterCases(voulus, anime: anime, notifier: notifier)
    }

    /// La pastille survolée a changé sans que les aperçus se rouvrent (la rangée glisse d'un bureau à
    /// l'autre), avec ses réglages (`options` : ceux de son bureau, courant ou non) : souris sur la barre,
    /// son bureau s'écarte dès la pastille (réglage) et l'ancien se referme.
    func suivrePastille(bureau: UInt64?, options: OptionsSuperposition) {
        guard bureau != bureauPastille || options != optionsEcart || pastilleAttendue else { return }
        bureauPastille = bureau
        optionsEcart = options
        guard !sourisDedans else { return }
        ecarterCase(sous: nil)
    }

    /// La rangée peut glisser vers une pastille réglée par `options` sans que les aperçus se rouvrent : les
    /// bureaux tous écartés dès l'ouverture le sont dans la disposition même (`Apercus.ecarterBureaux`).
    func peutSuivre(_ options: OptionsSuperposition) -> Bool {
        options == optionsEcart || !options.toujours && !optionsEcart.toujours
    }

    /// La souris est revenue sur la barre depuis les aperçus : les bureaux écartés redeviennent ceux de la
    /// pastille (réglage), et la visée (assombrissement) aussi.
    func retrouverPastille() {
        guard pastilleAttendue, !sourisDedans else { return }
        ecarterCase(sous: nil)
        appliquerVisee()
    }

    /// Bureaux côte à côte à écarter. Souris sur les aperçus : tous (réglage), ou celui sous elle ; entre
    /// deux, sur une languette ou dans un panneau refait sous elle (`retenues`), le dernier survolé le reste
    /// (sinon, celui de la pastille se refermerait à l'entrée sur le panneau, avant que la souris n'arrive
    /// sur sa case). Ailleurs : ceux de la pastille (réglage).
    private func casesVoulues(
        sous point: NSPoint?,
        dans disposition: DispositionApercus,
        retenues: Set<UInt64>
    ) -> Set<UInt64> {
        guard optionsEcart.decaler else { return [] }
        let cases = Set(disposition.groupesInclus.compactMap(\.bureau))
        let pastille: Set<UInt64> = switch optionsEcart.pastilles {
        case .aucun: []
        case .sonBureau: cases.intersection(bureauPastille.map { [$0] } ?? [])
        case .tous: cases
        }
        // Un point donné : la souris est sur les aperçus.
        guard sourisDedans || point != nil else { return pastille }
        if optionsEcart.apercus == .tous {
            return cases
        }
        if let point,
           let bureau = disposition.groupesInclus.first(where: { $0.bureau != nil && $0.cadre.contains(point) })?
               .bureau
        {
            return [bureau]
        }
        let ecartees = Set(casesEcartees.keys).union(retenues).intersection(cases)
        return ecartees.isEmpty ? pastille : ecartees
    }

    /// Les bureaux `voulus` s'écartent (ceux qui le sont déjà ne bougent pas), les autres reprennent leurs
    /// cadres d'origine. Vrai si des miniatures ont bougé.
    private func ecarterCases(_ voulus: Set<UInt64>, anime: Bool, notifier: Bool) -> Bool {
        guard var nouvelle = disposition else { return false }
        let partants = casesEcartees.filter { !voulus.contains($0.key) }
        let arrivants = nouvelle.groupesInclus.filter { inclus in
            inclus.bureau.map { voulus.contains($0) && casesEcartees[$0] == nil } == true
                && inclus.rangs.allSatisfy(nouvelle.images.indices.contains)
        }
        guard !partants.isEmpty || !arrivants.isEmpty else { return false }
        var modifies: [Int: CGRect] = [:]
        for (bureau, origines) in partants {
            for (rang, image) in origines where nouvelle.images.indices.contains(rang) {
                nouvelle.cellules[rang] = image
                nouvelle.images[rang] = image
                modifies[rang] = image
            }
            casesEcartees[bureau] = nil
        }
        for inclus in arrivants {
            guard let bureau = inclus.bureau else { continue }
            let origine = inclus.rangs.map { nouvelle.images[$0] }
            casesEcartees[bureau] = Dictionary(zip(inclus.rangs, origine)) { premiere, _ in premiere }
            let contexte = ContexteDeploiement(
                apps: inclus.rangs.map { miseEnValeur.bundles[safe: $0] ?? "" },
                groupes: inclus.rangs.map { miseEnValeur.groupes[safe: $0].flatMap(\.self) },
                ancre: etatEcart.ancre.flatMap { inclus.rangs.firstIndex(of: $0) }
            )
            let places = ecarts.ecarter(
                origine,
                dans: inclus.cadre,
                contexte: contexte,
                regles: optionsEcart.regles,
                bureau: bureau
            )
            for (rang, place) in zip(inclus.rangs, places) {
                nouvelle.cellules[rang] = place
                nouvelle.images[rang] = place
                modifies[rang] = place
            }
        }
        disposition = nouvelle
        poserCases(modifies, dans: nouvelle, anime: anime)
        // La loupe reprend les nouvelles places de son bureau.
        appliquerVisee(anime: anime)
        if notifier {
            imagesDeplacees?()
        }
        return true
    }

    /// Miniatures des bureaux écartés ou refermés à leurs nouveaux cadres (`modifies`, par rang). Seuls les
    /// bureaux visibles glissent : ceux hors du panneau (rangée qui défile) sont posés d'un coup, sans
    /// animation par miniature (tous les bureaux écartés à l'entrée sur les aperçus).
    private func poserCases(_ modifies: [Int: CGRect], dans nouvelle: DispositionApercus, anime: Bool) {
        let visibles = Set(nouvelle.groupesInclus.filter { $0.cadre.intersects(bounds) }.flatMap(\.rangs))
        changerCalques(anime: false) {
            for (rang, cadre) in modifies where !visibles.contains(rang) {
                calquesMiniatures[safe: rang]?.poser(cellule: cadre, image: cadre, superposee: true)
            }
        }
        changerCalques(anime: anime) {
            for (rang, cadre) in modifies where visibles.contains(rang) {
                calquesMiniatures[safe: rang]?.poser(cellule: cadre, image: cadre, superposee: true)
            }
            miseEnValeur.placer(nouvelle.images)
        }
    }

    /// La rangée glisse (`nouvelle`, sans écart) : les bureaux écartés glissent avec elle, écart compris. Les
    /// reposer sans écart à chaque image relançait l'écart depuis les fenêtres d'origine : elles grossissaient
    /// puis rétrécissaient tant que la rangée n'était pas arrivée.
    func avecCasesEcartees(_ nouvelle: DispositionApercus) -> DispositionApercus {
        guard !casesEcartees.isEmpty, let avant = disposition else { return nouvelle }
        var resultat = nouvelle
        for (bureau, origines) in casesEcartees {
            var images = origines
            for (rang, depart) in origines {
                guard let image = nouvelle.images[safe: rang], let ecart = avant.images[safe: rang] else { continue }
                images[rang] = image
                // Une case grossie (`LoupeCases`) emporte ses fenêtres écartées à la même échelle.
                let echelle = depart.width > 0 ? image.width / depart.width : 1
                let place = CGRect(
                    x: image.minX + (ecart.minX - depart.minX) * echelle,
                    y: image.minY + (ecart.minY - depart.minY) * echelle,
                    width: ecart.width * echelle,
                    height: ecart.height * echelle
                )
                resultat.cellules[rang] = place
                resultat.images[rang] = place
            }
            casesEcartees[bureau] = images
        }
        return resultat
    }
}
