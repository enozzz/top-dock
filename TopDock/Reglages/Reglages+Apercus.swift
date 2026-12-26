import Foundation

// MARK: - Portée des aperçus

extension Reglages {
    /// Ancien réglage des aperçus (fenêtres de la même app, de ce bureau, de cet écran ou de tous les
    /// écrans), lu seulement pour être repris dans `ReglagesApercus.ou`.
    enum PorteeApercus: String, Codable, CaseIterable, Sendable {
        case bureau, ecran, tousLesEcrans

        var ou: OuApercus {
            switch self {
            case .bureau: .bureau
            case .ecran: .bureauxDeLEcran
            case .tousLesEcrans: .tousLesBureaux
            }
        }
    }

    /// Fenêtres d'un aperçu : la fenêtre (ou le groupe) du logo, toutes celles de la même app, ou toutes.
    enum QuoiApercus: String, Codable, CaseIterable, Sendable {
        case fenetre, memeApp, toutes
    }

    /// Aperçu d'un logo groupé : un seul cadre, les fenêtres posées à leur place comme sur le bureau, ou
    /// leurs miniatures côte à côte, comme pour une app (dans l'ordre des logos du groupe).
    enum ApercuDesGroupes: String, Codable, CaseIterable, Sendable {
        case cadre, coteACote
    }

    /// D'où viennent les fenêtres d'un aperçu : le bureau du logo, tous les bureaux de cet écran, le bureau
    /// affiché de chaque écran, ou tous les bureaux de tous les écrans.
    enum OuApercus: String, Codable, CaseIterable, Sendable {
        case bureau, bureauxDeLEcran, bureauxAffiches, tousLesBureaux
    }

    enum AnciennesCles: String, CodingKey {
        case ecartIcones
        /// Réglages communs aux deux genres de bureaux, avant `ReglagesApercus.quoi`, `ou`, `groupes` et
        /// `iconesAlignees`, et avant eux la portée.
        case porteeApercus, apercusQuoi, apercusOu, apercusGroupes, apercusIconesAlignees
    }

    /// Vide transparent autour du dessin d'une icône d'app, de chaque côté, en part de son côté : la
    /// grille des icônes de macOS (dessin de 824 px sur 1024) ; la marge entre les icônes se compte entre
    /// leurs dessins.
    static let videIcones: CGFloat = 100.0 / 1024

    /// L'ancienne marge entre les icônes (écart entre leurs cadres), si elle a été enregistrée.
    static func ecartIconesAncien(_ decoder: Decoder) -> CGFloat? {
        guard let conteneur = try? decoder.container(keyedBy: AnciennesCles.self),
              let ancien = try? conteneur.decodeIfPresent(CGFloat.self, forKey: .ecartIcones)
        else {
            return nil
        }
        return ancien
    }
}

extension Reglages {
    /// Réglages des aperçus d'une version où ils étaient communs, repris pour les deux genres de bureaux ; et
    /// s'ils sont communs à tous les bureaux.
    mutating func reprendreApercus(_ decoder: Decoder) {
        apercusCourant.reprendre(decoder)
        apercusAutres.reprendre(decoder)
        reprendreLoupeIcones(decoder)
        // Avant ce choix, chaque genre de bureau avait toujours ses réglages : ceux qui diffèrent déjà le restent.
        let distincts = try? decoder.container(keyedBy: CodingKeys.self)
            .decodeIfPresent(Bool.self, forKey: .apercusDistincts)
        apercusDistincts = distincts ?? (apercusCourant != apercusAutres)
        // Les aperçus d'ailleurs demandent désormais leurs icônes : ce qui marchait continue, au survol.
        let cles = (try? decoder.container(keyedBy: AnciennesCles.self))?.allKeys ?? []
        guard cles.contains(.apercusOu) || cles.contains(.porteeApercus) else { return }
        for profil in [apercusCourant, apercusAutres] where profil.actifs {
            montrerIcones(pour: profil.ou)
        }
    }
}

extension Reglages {
    /// Réglages d'aperçus communs à tous les bureaux (sans `apercusDistincts`) : ceux des autres bureaux
    /// suivent ceux du bureau courant.
    mutating func accorderApercus() {
        guard !apercusDistincts else { return }
        apercusAutres = apercusCourant
    }
}

extension ReglagesApercus {
    /// Réglages d'une version où ils étaient communs aux deux genres de bureaux, repris tels quels. Une
    /// version récente n'écrit plus ces clés : leur présence dit qu'ils n'ont pas encore été repris.
    mutating func reprendre(_ decoder: Decoder) {
        guard let anciens = try? decoder.container(keyedBy: Reglages.AnciennesCles.self) else { return }
        func lire<T: Decodable>(_ cle: Reglages.AnciennesCles) -> T? {
            try? anciens.decodeIfPresent(T.self, forKey: cle)
        }
        quoi = lire(.apercusQuoi) ?? quoi
        let portee: Reglages.PorteeApercus? = lire(.porteeApercus)
        ou = lire(.apercusOu) ?? portee?.ou ?? ou
        groupes = lire(.apercusGroupes) ?? groupes
        iconesAlignees = lire(.apercusIconesAlignees) ?? iconesAlignees
    }
}

// MARK: - Icônes des aperçus d'ailleurs

extension Reglages {
    /// Ce que la barre doit montrer pour que des aperçus venus d'ailleurs aient leur icône.
    enum ManqueApercus: Equatable, Sendable {
        /// Les pastilles et les icônes des autres bureaux de l'écran, au moins au survol.
        case autresBureaux
        /// Celles des autres écrans, au moins au survol.
        case autresEcrans
    }

    /// Ce qui manque aux aperçus pris sur `ou` pour que chaque miniature ait son icône dans la barre (au
    /// moins au survol), `nil` si rien : aucun aperçu sans icône (`BarresController.fenetresAilleurs`
    /// écarte aussi, écran par écran, ce que la barre ne montre pas).
    func manque(pour ou: OuApercus) -> ManqueApercus? {
        guard ou != .bureau else { return nil }
        if contenu == .iconesSeules {
            guard iconesDe == .tousLesBureaux else { return .autresBureaux }
            return ou == .bureauxDeLEcran || porteeIconesSeules == .unifie ? nil : .autresEcrans
        }
        // Le bureau affiché d'un écran garde ses icônes avec « Icônes du bureau courant ».
        guard bureauxMontres != .courant, iconesDe == .tousLesBureaux || ou == .bureauxAffiches else {
            return .autresBureaux
        }
        return ou == .bureauxDeLEcran || porteeBureaux == .unifie ? nil : .autresEcrans
    }

    /// Ce qui manque aux aperçus pris sur `ou` sur chacun de ces écrans (`surcharges` : ce qui les distingue),
    /// `nil` si l'un au moins peut les servir : un écran suffit pour que le choix ait un sens.
    func manquePartout(pour ou: OuApercus, ecrans: [String]) -> ManqueApercus? {
        let propres = ecrans.map { surchargesEcrans[$0]?.appliquer(sur: self) ?? self }
        let manques = (propres.isEmpty ? [self] : propres).map { $0.manque(pour: ou) }
        return manques.contains { $0 == nil } ? nil : manques.first.flatMap(\.self)
    }

    /// Un aperçu de ce genre de bureau montre des bureaux en miniature : une rangée d'icônes seules n'a pas de
    /// pastille à montrer, seulement des bureaux côte à côte.
    private func bureauMontre(courant: Bool) -> Bool {
        let profil = reglagesApercus(courant: courant)
        guard apercusPermisQuelquePart(courant: courant) else { return false }
        return profil.bureauxCoteACote || profil.mode == .bureau && contenuElargi.contenu != .iconesSeules
    }

    /// Un aperçu de bureau peut s'ouvrir, sur l'un des genres de bureaux : son fond a alors un effet.
    var bureauxEnApercus: Bool {
        [true, false].contains(where: bureauMontre(courant:))
    }

    /// La visite d'un bureau (`ReglagesApercus.bureauTailleReelle`) a un effet : un bureau en aperçu que
    /// l'écran ne montre pas déjà. Ni des bureaux tous affichés, ni le bureau courant seul, ni celui de la
    /// pastille seul quand le survol y passe, sur tous ces écrans.
    func visiteBureauPossible(courant: Bool, ecrans: [String]) -> Bool {
        guard bureauMontre(courant: courant) else { return false }
        let profil = reglagesApercus(courant: courant)
        if profil.bureauxCoteACote {
            return profil.ou != .bureauxAffiches
        }
        return !courant && (survol == .clicSeulement || ecrans.contains {
            surchargesEcrans[$0]?.survol == .clicSeulement
        })
    }

    /// Aperçus de ces réglages pour un genre de bureau : quelque chose peut s'ouvrir sur au moins un écran.
    func apercusPermisQuelquePart(courant: Bool) -> Bool {
        contenuElargi.apercusPermis(courant: courant)
    }

    /// Fait montrer à la barre ce qui manque aux aperçus pris sur `ou` : les icônes, et les pastilles au
    /// survol seulement quand elles sont cachées ; ce qui est déjà montré ne bouge pas.
    mutating func montrerIcones(pour ou: OuApercus) {
        if manque(pour: ou) == .autresBureaux {
            iconesDe = .tousLesBureaux
            if contenu != .iconesSeules, bureauxMontres == .courant {
                bureauxMontres = .courantPuisTousAuSurvol
            }
        }
        guard manque(pour: ou) == .autresEcrans else { return }
        if contenu == .iconesSeules {
            porteeIconesSeules = .unifie
        } else {
            porteeBureaux = .unifie
            autresEcransAuSurvol = true
        }
    }

    /// Pastilles des autres écrans permanentes (bureaux unifiés, pas seulement au survol).
    var autresEcransToujours: Bool {
        bureauxMontres == .tous && !autresEcransAuSurvol
    }
}

// MARK: - Délais des aperçus

extension Reglages {
    /// Délais des aperçus tirés des réglages.
    var delaisApercus: DelaisApercus {
        func duree(_ secondes: CGFloat) -> Duration {
            .milliseconds(Int((max(0, secondes) * 1000).rounded()))
        }
        var delais = DelaisApercus()
        delais.loupe = duree(delaiApercusLoupe)
        delais.tailleReelle = duree(delaiTailleReelle)
        delais.voisine = duree(delaiVoisineReelle)
        delais.grace = duree(delaiFermetureApercus)
        return delais
    }

    /// Mode sans clic, `nil` s'il est coupé.
    var optionsSansClic: OptionsSansClic? {
        guard modeSansClic else { return nil }
        return OptionsSansClic(
            duree: .milliseconds(Int((max(0, dureeSansClic) * 1000).rounded())),
            mouvement: sansClicMouvement,
            bureau: sansClicBureau,
            bureauSeul: sansClicBureau && sansClicBureauSeul
        )
    }
}
