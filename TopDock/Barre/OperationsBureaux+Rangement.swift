import Foundation

/// Rangement d'un bureau seul, déplacements un par un, messages et guet (`OperationsBureaux.ranger`).
extension OperationsBureaux {
    /// Bulle quand macOS refuse le pont pour de bon (deux échecs de suite) : ni geste ni menu ensuite.
    nonisolated static let texteRangementRefuse = String(
        localized: "macOS refuse de ranger les bureaux depuis Top Dock. Utilisez Mission Control.",
        comment: "Bubble: macOS keeps ignoring requests to reorder desktops (Spaces); the feature is turned off"
    )

    /// Bulle d'un geste de rangement sur un macOS sans le pont qui range (avant macOS 26.4).
    nonisolated static let texteRangementIndisponible = String(
        localized: "Cette version de macOS ne laisse pas Top Dock ranger les bureaux. Utilisez Mission Control.",
        comment: "Bubble: this macOS version cannot reorder desktops (Spaces) from Top Dock"
    )

    /// Met le bureau au rang `rang` parmi tous ceux de l'écran (plein écran compris, ordre de SkyLight), sans
    /// changer le bureau affiché (voir `ranger(bloc:vers:ecran:apres:remettre:)`).
    @discardableResult
    func ranger(
        _ bureau: UInt64,
        rang: Int,
        ecran: String,
        apres arrivee: UInt64? = nil,
        remettre: @escaping @MainActor (Bool) -> Void = { _ in }
    ) async -> Bool {
        let final = ordreAttendu(bureau, rang: rang, ecran: ecran) ?? []
        return await ranger(bloc: [bureau], vers: final, ecran: ecran, apres: arrivee, remettre: remettre)
    }

    /// Échec d'un rangement : l'erreur, le bureau du déplacement en échec et l'ordre qu'il attendait (`nil` s'il
    /// n'est pas parti), et si l'ordre de l'écran a déjà changé (une partie du bloc rangée).
    struct EchecRangement {
        let erreur: ErreurBureaux
        var bureau: UInt64?
        let attendu: [UInt64]?
        let partiel: Bool
    }

    /// Un déplacement par bureau du bloc, dans l'ordre, chacun juste après celui qui le précède dans `final`
    /// (relu avant chacun ; un bureau parti avant ou pendant son déplacement est sauté) ; le premier qui échoue
    /// arrête la suite. `nil` : tout est rangé.
    func rangerUnParUn(
        _ bloc: [UInt64],
        vers final: [UInt64],
        ecran: String,
        gestion: GestionBureaux
    ) async -> EchecRangement? {
        let avant = espaces.lire().strictementPour(ecran)?.tous.map(\.id)
        for (index, bureau) in bloc.enumerated() {
            guard let courant = espaces.lire().strictementPour(ecran)?.tous.map(\.id) else {
                journal("rangement du bureau \(bureau) abandonné : écran \(ecran) disparu")
                return EchecRangement(erreur: .annulee, attendu: nil, partiel: false)
            }
            guard let rang = OrdreBureaux.rang(de: bureau, vers: final, dans: courant) else {
                journal("bureau \(bureau) sauté : parti de l'écran \(ecran) avant son déplacement")
                continue
            }
            do throws(ErreurBureaux) {
                try await gestion.ranger(bureau, rang: rang, ecran: ecran)
            } catch {
                let lus = espaces.lire().strictementPour(ecran)?.tous.map(\.id)
                if error == .annulee, let lus, !lus.contains(bureau) {
                    journal("bureau \(bureau) sauté : parti de l'écran \(ecran) pendant son déplacement")
                    continue
                }
                if index > 0 {
                    journal("rangement de \(bloc.count) bureaux arrêté au bureau \(bureau) (\(index) déjà rangés)")
                }
                let partiel = if let lus, let avant {
                    !OrdreBureaux.meme(lus, avant)
                } else {
                    false
                }
                return EchecRangement(
                    erreur: error,
                    bureau: bureau,
                    attendu: OrdreBureaux.attendu(courant, bureau: bureau, rang: rang),
                    partiel: partiel
                )
            }
        }
        return nil
    }

    /// Ordre de tous les bureaux de l'écran attendu après le rangement (`nil` : écran introuvable).
    func ordreAttendu(_ bureau: UInt64, rang: Int, ecran: String) -> [UInt64]? {
        let tous = espaces.lire().strictementPour(ecran)?.tous.map(\.id)
        return tous.map { OrdreBureaux.attendu($0, bureau: bureau, rang: rang) }
    }

    /// Réussite annoncée par le numéro que la pastille montre désormais, ou ceux du premier et du dernier bureau
    /// d'un bloc (ceux encore là).
    func annoncerRangement(_ bloc: [UInt64], ecran: String) {
        guard let numerotes = espaces.lire().strictementPour(ecran)?.numerotes else { return }
        let presents = bloc.filter { id in numerotes.contains { $0.id == id } }
        guard let premier = presents.first, let debut = numerotes.firstIndex(where: { $0.id == premier }) else {
            return
        }
        guard presents.count > 1, let dernier = presents.last,
              let fin = numerotes.firstIndex(where: { $0.id == dernier })
        else {
            annoncer(String(
                localized: "Bureau déplacé, maintenant bureau \(debut + 1)",
                comment: "VoiceOver: a desktop (Space) was moved; its new number among the desktops of the display"
            ))
            return
        }
        // Deux bureaux se suivent : « 2 et 3 » se dit mieux que « 2 à 3 ».
        annoncer(presents.count == 2
            ? String(
                localized: "Bureaux déplacés, maintenant bureaux \(debut + 1) et \(fin + 1)",
                comment: "VoiceOver: two desktops (Spaces) were moved together; their new numbers"
            )
            : String(
                localized: "Bureaux déplacés, maintenant bureaux \(debut + 1) à \(fin + 1)",
                comment: "VoiceOver: several desktops (Spaces) were moved together; their new numbers, first to last"
            ))
    }

    /// Échec dit par la bulle ; le pont coupé pour la session (`coupe`) : la bulle le dit, sans inviter à
    /// réessayer, avec le bouton de Mission Control. Une partie du bloc rangée (`partiel`) : la bulle le dit.
    func signalerEchecRangement(_ erreur: ErreurBureaux, ecran: String, coupe: Bool, partiel: Bool = false) {
        guard erreur == .pontSansEffet, !Task.isCancelled else {
            signalerEchec(erreur, ecran: ecran)
            return
        }
        if coupe {
            journal("rangement coupé sur l'écran \(ecran) : macOS refuse le pont")
            signaler(Signalement(ecran: ecran, texte: Self.texteRangementRefuse, reglages: false, missionControl: true))
        } else if partiel {
            journal("échec sur l'écran \(ecran) : \(erreur.detail), bureaux rangés en partie")
            signaler(Signalement(ecran: ecran, texte: Self.texteRangementPartiel, reglages: false))
        } else {
            signalerEchec(erreur, ecran: ecran)
        }
    }

    /// Bulle d'un bloc dont une partie seulement a été rangée : la barre montre l'ordre lu.
    nonisolated static let texteRangementPartiel = String(
        localized: "macOS n'a pas répondu : une partie seulement des bureaux a été déplacée. Réessayez.",
        comment: "Bubble: reordering several desktops (Spaces) stopped midway; some of them were moved"
    )

    /// Déplacement en échec (`echec` : son bureau entre ses voisins attendus) ou ordre final du bloc (`final`), vu
    /// après le délai : l'échec ne compte plus pour le disjoncteur (sauf si ce bureau est parti). Ordre final
    /// atteint : la bulle est retirée, la barre redisposée (`remettre`) et la réussite annoncée ; sinon la suite
    /// n'a pas été faite, la bulle reste et la barre suivra l'ordre lu au prochain rafraîchissement.
    func guetterRangement(
        _ bloc: [UInt64],
        ecran: String,
        echec: (bureau: UInt64, attendu: [UInt64]),
        final: [UInt64],
        remettre: @escaping @MainActor (Bool) -> Void
    ) -> Task<Void, Never> {
        let tours = Int((guetDuree / .milliseconds(500)).rounded(.up))
        return Task { [weak self, espaces, attendre] in
            for _ in 0 ..< tours {
                do {
                    try await attendre(.milliseconds(500))
                } catch {
                    return
                }
                guard !Task.isCancelled, let self, let tous = espaces.lire().strictementPour(ecran)?.tous.map(\.id)
                else {
                    return
                }
                // Bureaux partis entre-temps mis à part ; le déplacement en échec reconnu à ses voisins.
                let fini = OrdreBureaux.meme(tous, final)
                if fini || OrdreBureaux.place(de: echec.bureau, attendu: echec.attendu, dans: tous) {
                    journal("bureaux \(bloc) : déplacement arrivé en retard sur l'écran \(ecran)")
                    // Le bureau en échec fermé entre-temps : rien ne dit que le pont a fini par agir.
                    if tous.contains(echec.bureau) {
                        gestion?.noterRangementTardif()
                    }
                    guard fini else { return }
                    retirerSignalement(ecran)
                    remettre(true)
                    annoncerRangement(bloc, ecran: ecran)
                    return
                }
            }
        }
    }
}
