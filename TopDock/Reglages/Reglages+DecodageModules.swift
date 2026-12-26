import CoreGraphics

// MARK: - Décodage des modules

extension Reglages {
    /// Taille des icônes posées sur Mission Control (points) ; réduite sur une petite vignette.
    static let bornesTailleIconesMissionControl: ClosedRange<CGFloat> = 48 ... 256

    /// Mode sans clic (même décodage tolérant que les autres réglages).
    mutating func lireSansClic(_ conteneur: KeyedDecodingContainer<CodingKeys>, defaut: Reglages) {
        func lire<T: Decodable>(_ cle: CodingKeys, _ valeur: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? valeur
        }
        modeSansClic = lire(.modeSansClic, defaut.modeSansClic)
        dureeSansClic = lire(.dureeSansClic, defaut.dureeSansClic)
        sansClicMouvement = lire(.sansClicMouvement, defaut.sansClicMouvement)
        sansClicBureau = lire(.sansClicBureau, defaut.sansClicBureau)
        sansClicBureauSeul = lire(.sansClicBureauSeul, defaut.sansClicBureauSeul)
    }

    /// Icônes dans Mission Control (même décodage tolérant).
    mutating func lireMissionControl(_ conteneur: KeyedDecodingContainer<CodingKeys>, defaut: Reglages) {
        func lire<T: Decodable>(_ cle: CodingKeys, _ valeur: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? valeur
        }
        iconesMissionControl = lire(.iconesMissionControl, defaut.iconesMissionControl)
        tailleIconesMissionControl = lire(.tailleIconesMissionControl, defaut.tailleIconesMissionControl)
    }

    /// Ce que font les clics (même décodage tolérant).
    mutating func lireActions(
        _ conteneur: KeyedDecodingContainer<CodingKeys>,
        _ decoder: Decoder,
        defaut: Reglages
    ) {
        func lire<T: Decodable>(_ cle: CodingKeys, _ valeur: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? valeur
        }
        actionClicLogo = lire(.actionClicLogo, defaut.actionClicLogo)
        actionOptionClicLogo = lire(.actionOptionClicLogo, defaut.actionOptionClicLogo)
        let ancienClic = Self.clicMilieuAncien(decoder)
        actionClicMilieuLogo = lire(.actionClicMilieuLogo, ancienClic.logo ?? defaut.actionClicMilieuLogo)
        actionClicPastille = lire(.actionClicPastille, defaut.actionClicPastille)
        actionOptionClicPastille = lire(.actionOptionClicPastille, defaut.actionOptionClicPastille)
        actionClicMilieuPastille =
            lire(.actionClicMilieuPastille, ancienClic.pastille ?? defaut.actionClicMilieuPastille)
        margeHautBureau = lire(.margeHautBureau, defaut.margeHautBureau)
        margeHautSaufCourant = lire(.margeHautSaufCourant, defaut.margeHautSaufCourant)
        momentFermeture = lire(.momentFermeture, defaut.momentFermeture)
    }
}
