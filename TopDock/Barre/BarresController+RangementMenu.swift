import AppKit

/// Ranger des bureaux sans glisser : « Déplacer le bureau à gauche » et « … à droite » du menu de la pastille,
/// « Déplacer N bureaux … » du menu de la sélection, et les mêmes actions VoiceOver (une place parmi les
/// pastilles de l'écran).
extension BarresController {
    /// « Déplacer le bureau à gauche » et « … à droite » : possibles de chaque côté (grisés aux bouts) ; `nil` : ni
    /// l'un ni l'autre (pont absent ou écarté, une seule pastille, pastille d'un autre écran ou de l'étagère,
    /// bureaux de l'écran illisibles).
    func rangementOffert(_ bureau: UInt64, ecran: String) -> CotesRangement? {
        guard operationsBureaux.rangementPossible else { return nil }
        let visibles = pastillesRangeables(ecran)
        guard visibles.count > 1, let position = visibles.firstIndex(of: bureau),
              dependances.espaces.lire().strictementPour(ecran) != nil
        else {
            return nil
        }
        return CotesRangement(gauche: position > 0, droite: position < visibles.count - 1)
    }

    /// « Déplacer N bureaux à gauche » et « … à droite » pour les pastilles sélectionnées de l'écran (au moins
    /// deux) : possibles de chaque côté si elles se suivent (grisés aux bouts) ; `nil` : pas de bloc sélectionné
    /// (moins de deux), ses pastilles ne se suivent pas ou sont toutes celles de l'écran (rien ne peut bouger), ou
    /// le rangement est impossible.
    func rangementBlocOffert(ecran: String) -> CotesRangement? {
        guard operationsBureaux.rangementPossible, dependances.espaces.lire().strictementPour(ecran) != nil else {
            return nil
        }
        let visibles = pastillesRangeables(ecran)
        let bloc = visibles.filter { selection.contenu.contient(bureau: $0) }
        guard bloc.count > 1, bloc.count < visibles.count,
              let voisins = RangementPastilles.voisins(bloc: bloc, visibles: visibles)
        else {
            return nil
        }
        return CotesRangement(gauche: voisins.gauche != nil, droite: voisins.droite != nil, bloc: bloc.count)
    }

    /// Pastilles sélectionnées de l'écran, dans leur ordre (celles que « Déplacer N bureaux … » rangerait).
    func pastillesSelectionnees(ecran: String) -> [UInt64] {
        pastillesRangeables(ecran).filter { selection.contenu.contient(bureau: $0) }
    }

    /// Les pastilles sélectionnées de l'écran sont au moins deux, mais ne se suivent pas.
    func blocDisperse(ecran: String) -> Bool {
        let bloc = pastillesSelectionnees(ecran: ecran)
        return bloc.count > 1 && RangementPastilles.depart(repos: pastillesRangeables(ecran), bloc: bloc) == nil
    }

    /// Range le bureau d'une place vers `cote`, parmi les pastilles de l'écran. Faux si rien n'est lancé ; pendant
    /// une autre opération, le son d'alerte et l'annonce le disent.
    @discardableResult
    func rangerBureau(identifiant: String, bureau: UInt64, vers cote: CoteRangement) -> Bool {
        rangerBloc(identifiant: identifiant, bloc: [bureau], vers: cote)
    }

    /// Range les pastilles sélectionnées de l'écran (qui se suivent) d'une place vers `cote`.
    @discardableResult
    func rangerSelection(identifiant: String, vers cote: CoteRangement) -> Bool {
        let bloc = pastillesSelectionnees(ecran: identifiant)
        guard bloc.count > 1 else { return false }
        return rangerBloc(identifiant: identifiant, bloc: bloc, vers: cote)
    }

    private func rangerBloc(identifiant: String, bloc: [UInt64], vers cote: CoteRangement) -> Bool {
        guard actif, !refuserPendantOperation(), operationsBureaux.rangementPossible else { return false }
        let visibles = pastillesRangeables(identifiant)
        guard let voisins = RangementPastilles.voisins(bloc: bloc, visibles: visibles),
              let rang = cote == .gauche ? voisins.gauche : voisins.droite,
              let tous = dependances.espaces.lire().strictementPour(identifiant)?.tous.map(\.id),
              let final = RangementPastilles.ordreFinal(bloc: bloc, visibles: visibles, rangVisible: rang, tous: tous)
        else {
            return false
        }
        noter(
            .operation,
            "bureaux \(bloc) de \(identifiant) à ranger vers la \(cote == .gauche ? "gauche" : "droite")"
        )
        let arrivee = quitterSurvolPourBureaux(identifiant)
        lancerRangement(identifiant, bloc: bloc, vers: final, apres: arrivee)
        return true
    }

    /// VoiceOver : « Déplacer le bureau à gauche » et « … à droite » sur chaque pastille de l'écran, et en plus
    /// « Déplacer N bureaux … » sur celles d'un bloc sélectionné dont les pastilles se suivent (comme le menu, qui
    /// offre les deux). Rien pour la pastille d'un autre écran ou de l'étagère.
    func brancherRangementAccessible(_ vue: BarreVue, identifiant: String) {
        vue.accessibilite.rangement = { [weak self] bureau in
            guard let self, let seul = rangementOffert(bureau, ecran: identifiant) else { return [] }
            guard pastillesSelectionnees(ecran: identifiant).contains(bureau),
                  let bloc = rangementBlocOffert(ecran: identifiant)
            else {
                return [seul]
            }
            return [seul, bloc]
        }
        vue.accessibilite.ranger = { [weak self] bureau, cote, bloc in
            guard let self else { return false }
            guard bloc else { return rangerBureau(identifiant: identifiant, bureau: bureau, vers: cote) }
            guard pastillesSelectionnees(ecran: identifiant).contains(bureau) else { return false }
            return rangerSelection(identifiant: identifiant, vers: cote)
        }
    }
}
