import AppKit

// MARK: - Vague de la loupe

/// Une pastille sous la vague de la loupe (`VagueLoupe`) : sa forme s'étend vers le bas et sur les côtés,
/// ses logos grossissent dedans, le numéro, le « +n » et le séparateur suivent ses bords.
extension CalquesPastille {
    /// La pastille telle que la vague de la loupe la lit, au repos, dans le repère de la rangée.
    func vague(active: Bool) -> PastilleVague {
        PastilleVague.pastille(
            debut: fond.frame.minX,
            largeur: fond.frame.width,
            logos: montrees.map(\.cadre.minX),
            blocs: blocsLoupe,
            debutLogos: debutLogos,
            taille: montrees.first?.cadre.width ?? tailleLogo,
            active: active
        )
    }

    /// Haut des logos dans la pastille (ils grossissent vers le bas).
    var hautLogos: CGFloat {
        montrees.first?.cadre.minY ?? (fond.bounds.height - tailleLogo) / 2
    }

    /// Applique ce que la vague fait de la pastille (`nil` ou au repos : elle y revient, avec le ressort
    /// habituel si `anime`). Sa forme s'étend, ses logos s'écartent (et grossissent sous la souris), le numéro
    /// et le « +n » suivent ses bords ; sous la souris, elle passe devant ses voisines. Les logos d'un groupe
    /// (et leur fond commun) grossissent ensemble, comme un seul bloc (`blocsLoupe`).
    func etendre(_ nouvelle: PastilleEtendue?, anime: Bool) {
        let nouvelle = nouvelle.flatMap { $0.auRepos && $0.proximite == 0 ? nil : $0 }
        guard nouvelle != etendue else { return }
        etendue = nouvelle
        let plan = nouvelle?.proximite ?? 0
        if fond.zPosition != plan {
            fond.zPosition = plan
        }
        guard let nouvelle else {
            cadresLoupe = nil
            changerCalques(anime: anime) {
                poserRepos()
                ajusterReperes()
            }
            return
        }
        let logosEtendus = montrees.isEmpty ? [] : nouvelle.logos
        cadresLoupe = logosEtendus.dropFirst().reduce(logosEtendus.first) { $0?.union($1) }
        // Suivi continu de la souris, sans décalage : pas d'animation pendant le mouvement.
        changerCalques(anime: anime) {
            poserForme(nouvelle)
            for ((fenetre, _), cadre) in zip(montrees, logosEtendus) {
                logos[fenetre.id]?.frame = cadre
            }
            numero.frame = cadreNumero.offsetBy(dx: decalageNumero(nouvelle), dy: 0)
            plus.frame = cadrePlus.offsetBy(dx: nouvelle.decalage + nouvelle.elargissement, dy: 0)
            decalerSeparateur(nouvelle.decalage)
            ajusterReperes()
        }
    }

    /// Fenêtre pointée par la souris à `pointeur` (abscisse dans la pastille) et son cadre affiché : même
    /// zone de prise que le clic, entre deux logos le plus proche.
    func pointee(_ pointeur: CGFloat) -> (Fenetre, CGRect)? {
        guard let pointe = zonesPrise().first(where: { $0.zone.contains(pointeur) })?.id,
              let montree = montrees.first(where: { $0.fenetre.id == pointe }),
              let cadre = logos[pointe]?.frame
        else {
            return nil
        }
        return (montree.fenetre, cadre)
    }

    /// Cadre affiché de la forme (repère du fond) : celui de la pastille au repos, ou étendu.
    var cadreForme: CGRect {
        forme.frame
    }

    /// Pastille au repos : forme, logos, numéro et « +n » à leur place (dans la transaction de l'appelant).
    func poserRepos() {
        forme.frame = fond.bounds
        // Seulement s'il change : une pastille seulement poussée par la loupe n'a pas grandi, et un ressort de son
        // rayon vers lui-même ferait travailler le serveur de rendu pour rien à chaque fermeture.
        if forme.cornerRadius != Self.rayon {
            forme.cornerRadius = Self.rayon
        }
        for (fenetre, cadre) in montrees {
            logos[fenetre.id]?.frame = cadre
        }
        numero.frame = cadreNumero
        plus.frame = cadrePlus
        decalerSeparateur(0)
    }

    /// Rayon des coins de la pastille au repos ; il grandit avec elle (même allure, plus grande).
    static let rayon: CGFloat = 6

    func poserForme(_ etendue: PastilleEtendue) {
        let taille = fond.bounds.size
        forme.frame = CGRect(
            x: etendue.decalage,
            y: 0,
            width: taille.width + etendue.elargissement,
            height: taille.height + etendue.descente
        )
        let rayon = Self.rayon * (1 + etendue.descente / max(1, taille.height))
        if forme.cornerRadius != rayon {
            forme.cornerRadius = rayon
        }
    }

    /// Numéro décalé avec le bord gauche de la pastille ; pastille vide réduite à son numéro, il suit le milieu
    /// de sa place fictive (qui grossit comme un logo). Au repos, celle-ci est au milieu de la pastille
    /// (`PastilleVague.pastille`) : le numéro garde sa place au repos, sans saut quand la loupe s'ouvre.
    func decalageNumero(_ etendue: PastilleEtendue) -> CGFloat {
        guard montrees.isEmpty, let place = etendue.logos.first, fond.bounds.width < debutLogos + tailleLogo else {
            return etendue.decalage
        }
        return place.midX - max(fond.bounds.width, tailleLogo) / 2
    }

    /// Le séparateur de l'étagère ou des autres écrans suit le bord gauche de la pastille.
    func decalerSeparateur(_ decalage: CGFloat) {
        guard let trait = fond.sublayers?.first(where: { $0.name == Self.nomSeparateur }),
              trait.frame.minX != decalage
        else {
            return
        }
        trait.frame.origin.x = decalage
    }

    /// Nom du séparateur fin posé à gauche de l'étagère (`BarreVue+Etagere`).
    static let nomSeparateur = "separateurEtagere"
}
