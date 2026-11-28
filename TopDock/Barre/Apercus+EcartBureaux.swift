import AppKit

// MARK: - Groupes et écart des bureaux en miniature

extension Apercus {
    /// Groupe (son numéro) de chaque miniature, et couleur de chaque groupe : dans un bureau seul en
    /// miniature, son groupe ; parmi des fenêtres, le groupe montré qui la contient ; dans un bureau côte à
    /// côte, son groupe, numéroté après ceux-là. Les fenêtres d'un groupe partagent un cadre, passent devant
    /// ensemble et s'écartent d'un bloc.
    func groupesDesElements(_ logo: LogoSurvole) -> (numeros: [Int?], couleurs: [Int: CouleurGroupe]) {
        if let groupe = logo.groupe {
            return (elements.map { groupe.groupesFenetres[$0.fenetre.id] }, groupe.couleursGroupes)
        }
        var couleurs = logo.couleursInclus
        var numeros: [CGWindowID: Int] = [:]
        var suivant = logo.groupesInclus.count
        for inclus in logo.groupesInclus where inclus.caseBureau != nil {
            var globaux: [Int: Int] = [:]
            for local in Set(inclus.groupesFenetres.values).sorted() {
                globaux[local] = suivant
                couleurs[suivant] = inclus.couleursGroupes[local] ?? .automatique
                suivant += 1
            }
            for (id, local) in inclus.groupesFenetres {
                numeros[id] = globaux[local]
            }
        }
        let groupes = elements.map { element in
            let id = element.fenetre.id
            return numeros[id] ?? logo.groupesInclus.firstIndex { groupe in
                groupe.caseBureau == nil && groupe.fenetres.contains { $0.fenetre.id == id }
            }
        }
        return (groupes, couleurs)
    }

    /// Bureaux côte à côte toujours écartés (réglage) : chacun écarte ses fenêtres dans sa case dès la
    /// disposition, avec laquelle elles glissent ensuite. Un bureau seul s'écarte dans sa vue
    /// (`SuperpositionApercu`).
    func ecarterBureaux(_ disposition: DispositionApercus, logo: LogoSurvole) -> DispositionApercus {
        guard superposition.decaler, superposition.toujours else { return disposition }
        let groupes = groupesDesElements(logo).numeros
        var resultat = disposition
        for inclus in disposition.groupesInclus where inclus.rangs.allSatisfy(disposition.images.indices.contains) {
            guard let bureau = inclus.bureau else { continue }
            let contexte = ContexteDeploiement(
                apps: inclus.rangs.map { elements[safe: $0]?.fenetre.bundle ?? "" },
                groupes: inclus.rangs.map { groupes[safe: $0].flatMap(\.self) }
            )
            let places = panel.vue.ecarts.ecarter(
                inclus.rangs.map { disposition.images[$0] },
                dans: inclus.cadre,
                contexte: contexte,
                regles: superposition.regles,
                bureau: bureau
            )
            for (rang, place) in zip(inclus.rangs, places) {
                resultat.cellules[rang] = place
                resultat.images[rang] = place
            }
        }
        return resultat
    }
}

/// Écarts déjà calculés, un par bureau : rouvrir les aperçus (pastilles entrées, autre app) ou revenir sur
/// un bureau côte à côte ne refait que ce qui a changé. Les cadres sont gardés depuis le coin du bureau : un
/// bureau qui a glissé avec la rangée se retrouve. Vidé à la fermeture des aperçus.
@MainActor
final class EcartsBureaux {
    /// Ce dont dépend un écart : les fenêtres depuis le coin du bureau, sa taille, leurs apps et leurs groupes
    /// (numérotés dans l'ordre où ils viennent : la numérotation change d'une ouverture à l'autre), la
    /// fenêtre gardée et les règles.
    private struct Entree: Equatable {
        var cadres: [CGRect]
        var taille: CGSize
        var apps: [String]
        var groupes: [Int?]
        var ancre: Int?
        var regles: ReglesEcart
    }

    private var ecarts: [UInt64: (entree: Entree, places: [CGRect])] = [:]

    /// Nombre de bureaux gardés (tests).
    var nombre: Int {
        ecarts.count
    }

    /// Les cadres de `bureau` écartés dans `zone` (`DeploiementApercus.ecarter`), calculés une fois.
    func ecarter(
        _ cadres: [CGRect],
        dans zone: CGRect,
        contexte: ContexteDeploiement,
        regles: ReglesEcart,
        bureau: UInt64
    ) -> [CGRect] {
        let coin = zone.origin
        let entree = Entree(
            cadres: cadres.map { Self.relatif($0, coin) },
            taille: zone.size,
            apps: contexte.apps,
            groupes: Self.renumeroter(contexte.groupes),
            ancre: contexte.ancre,
            regles: regles
        )
        if let connu = ecarts[bureau], connu.entree == entree {
            return connu.places.map { $0.offsetBy(dx: coin.x, dy: coin.y) }
        }
        let places = DeploiementApercus.ecarter(cadres, dans: zone, contexte: contexte, regles: regles)
        ecarts[bureau] = (entree, places.map { $0.offsetBy(dx: -coin.x, dy: -coin.y) })
        return places
    }

    func vider() {
        ecarts = [:]
    }

    /// Cadre depuis le coin du bureau, au 1/64 de point : un bureau qui a glissé avec la rangée retrouve les
    /// mêmes valeurs, malgré les arrondis du calcul en virgule flottante.
    private static func relatif(_ cadre: CGRect, _ coin: CGPoint) -> CGRect {
        let pas = { (valeur: CGFloat) in (valeur * 64).rounded() / 64 }
        return CGRect(
            x: pas(cadre.minX - coin.x),
            y: pas(cadre.minY - coin.y),
            width: pas(cadre.width),
            height: pas(cadre.height)
        )
    }

    /// Groupes numérotés dans l'ordre où ils apparaissent.
    private static func renumeroter(_ groupes: [Int?]) -> [Int?] {
        var numeros: [Int: Int] = [:]
        return groupes.map { groupe in
            groupe.map { groupe in
                if let numero = numeros[groupe] {
                    return numero
                }
                numeros[groupe] = numeros.count
                return numeros.count - 1
            }
        }
    }
}
