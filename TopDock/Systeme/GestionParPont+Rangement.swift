import Foundation

/// Ranger un bureau parmi ceux de son écran, par le pont de SkyLight seulement.
extension GestionParPont {
    /// Par le pont seulement : sans réponse, refusé, ou l'ordre resté celui d'avant au délai, c'est un échec du
    /// pont (compté par le disjoncteur), sans secours (Mission Control ne range pas les bureaux). Un bureau ou un
    /// écran disparu entre-temps, ou un ordre changé autrement : rien à signaler (`.annulee`).
    func ranger(_ bureau: UInt64, rang: Int, ecran: String) async throws(ErreurBureaux) {
        guard rangementPossible else { throw .pontSansEffet }
        guard let bureaux = espaces.lire().strictementPour(ecran), let depart = bureaux.index(de: bureau),
              bureaux.tous.indices.contains(rang)
        else {
            journal("rangement du bureau \(bureau) abandonné : bureau ou écran \(ecran) disparu")
            throw .annulee
        }
        guard depart != rang else { return }
        guard !Task.isCancelled else { throw .annulee }
        let attendu = OrdreBureaux.attendu(bureaux.tous.map(\.id), bureau: bureau, rang: rang)
        let cible = bureaux.identifiant
        let debut = ContinuousClock.now
        let pont = pont
        let demande = await FilePont.executer(delai: delaiAppel) { pont.deplacer(bureau, ecran: cible, rang: rang) }
        guard demande == true else {
            let detail = demande == nil ? "demande sans réponse en \(Self.texte(delaiAppel))" : "demande impossible"
            noterSansSecours(.rangement, raison: noterEchec(detail))
            throw .pontSansEffet
        }
        let issue = await Self.guetter(espaces, pas: pas, delai: delaiRangement, attendre: attendre) { lus in
            Self.constat(bureau, ecran: ecran, attendu: attendu, dans: lus)
        }
        switch issue {
        case .annule:
            throw .annulee
        case .vu(.disparu):
            journal("rangement du bureau \(bureau) interrompu : bureau ou écran \(ecran) disparu")
            throw .annulee
        case .vu(.range):
            noterReussite(
                .rangement,
                "bureau \(bureau) rangé du rang \(depart) au rang \(rang) sur l'écran \(ecran)",
                depuis: debut
            )
        case .pasVu:
            try constaterPasVu(bureau, rang: rang, ecran: ecran, avant: bureaux.tous.map(\.id))
        }
    }

    /// L'ordre attendu n'est pas vu au délai. Seul l'ordre resté celui d'avant dit un refus de macOS (compté par le
    /// disjoncteur) : un ordre changé autrement (app passée en plein écran, bureau ajouté), ou un écran parti juste
    /// après la dernière lecture, n'est ni une réussite ni un échec (`.annulee`).
    private func constaterPasVu(_ bureau: UInt64, rang: Int, ecran: String, avant: [UInt64]) throws(ErreurBureaux) {
        guard let lus = espaces.lire().strictementPour(ecran)?.tous.map(\.id) else {
            journal("rangement du bureau \(bureau) interrompu : écran \(ecran) disparu")
            throw .annulee
        }
        guard OrdreBureaux.meme(lus, avant) else {
            journal("rangement du bureau \(bureau) : ordre changé autrement en \(Self.texte(delaiRangement))")
            throw .annulee
        }
        let detail = "bureau \(bureau) pas au rang \(rang) en \(Self.texte(delaiRangement))"
        noterSansSecours(.rangement, raison: noterEchec(detail))
        throw .pontSansEffet
    }

    /// Ce que montre une lecture des bureaux pendant l'attente d'un rangement.
    enum ConstatRangement: Sendable {
        /// Le bureau est à sa nouvelle place parmi les bureaux de l'écran.
        case range
        /// Le bureau ou l'écran n'y sont plus : rien à confirmer ni à signaler.
        case disparu
    }

    /// `nil` : pas encore. Le bureau est confirmé à sa place par ses voisins (`OrdreBureaux.place`).
    nonisolated static func constat(
        _ bureau: UInt64,
        ecran: String,
        attendu: [UInt64],
        dans lus: [BureauxEcran]
    ) -> ConstatRangement? {
        guard let tous = lus.strictementPour(ecran)?.tous.map(\.id), tous.contains(bureau) else { return .disparu }
        return OrdreBureaux.place(de: bureau, attendu: attendu, dans: tous) ? .range : nil
    }
}

/// Sans pont, rien ne se range.
extension GestionBureaux {
    var rangementPossible: Bool {
        false
    }

    var rangementCoupe: Bool {
        false
    }

    func ranger(_: UInt64, rang _: Int, ecran _: String) async throws(ErreurBureaux) {
        throw .pontSansEffet
    }

    func noterRangementTardif() {}
}

/// Ordre des bureaux d'un écran attendu après un rangement, et sa vérification.
enum OrdreBureaux {
    /// `tous` avec `bureau` au rang `rang`.
    static func attendu(_ tous: [UInt64], bureau: UInt64, rang: Int) -> [UInt64] {
        var ordre = tous.filter { $0 != bureau }
        ordre.insert(bureau, at: min(max(rang, 0), ordre.count))
        return ordre
    }

    /// Les bureaux présents dans les deux listes y sont dans le même ordre : ceux arrivés ou partis entre-temps
    /// (une app passée en plein écran pendant l'attente) mis à part.
    static func meme(_ lus: [UInt64], _ reference: [UInt64]) -> Bool {
        let communs = Set(lus).intersection(reference)
        return lus.filter(communs.contains) == reference.filter(communs.contains)
    }

    /// Rang où mettre `bureau` parmi les bureaux `courant` pour qu'il suive le bureau qui le précède dans `final`
    /// (le plus proche encore là ; au début s'il n'y en a pas). Les bureaux d'un bloc rangés ainsi l'un après
    /// l'autre, dans l'ordre de `final`, donnent `final`, quels que soient les bureaux arrivés ou partis
    /// entre-temps. `nil` : `bureau` n'est plus là (ou n'est pas dans `final`).
    static func rang(de bureau: UInt64, vers final: [UInt64], dans courant: [UInt64]) -> Int? {
        guard courant.contains(bureau), let place = final.firstIndex(of: bureau) else { return nil }
        let sans = courant.filter { $0 != bureau }
        for precedent in final[..<place].reversed() {
            if let index = sans.firstIndex(of: precedent) {
                return index + 1
            }
        }
        return 0
    }

    /// `bureau` est à sa place de `attendu` : entre les mêmes voisins (aucun au bout), parmi les bureaux présents
    /// dans les deux listes. Seul son voisinage compte : un autre changement d'ordre pendant l'attente (Mission
    /// Control, un rangement arrivé en retard) ne cache pas un déplacement réussi.
    static func place(de bureau: UInt64, attendu: [UInt64], dans lus: [UInt64]) -> Bool {
        let communs = Set(lus).intersection(attendu)
        let reference = attendu.filter(communs.contains)
        let vus = lus.filter(communs.contains)
        guard let voulu = reference.firstIndex(of: bureau), let lu = vus.firstIndex(of: bureau) else { return false }
        return voisins(voulu, dans: reference) == voisins(lu, dans: vus)
    }

    private static func voisins(_ index: Int, dans liste: [UInt64]) -> (UInt64?, UInt64?) {
        (index > 0 ? liste[index - 1] : nil, index + 1 < liste.count ? liste[index + 1] : nil)
    }
}
