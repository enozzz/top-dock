import AppKit

// MARK: - Le « + » devient la pastille du bureau créé

extension BoutonAjout {
    /// Le « + » devient la pastille du bureau qu'il vient de créer : elle part de sa
    /// taille, son signe au milieu, puis s'élargit jusqu'à sa place pendant que le signe s'efface et que son numéro
    /// apparaît. `departX` : là où elle part (le bord affiché de la pastille d'avant, plus l'écart), pour suivre sa
    /// voisine qui glisse encore sans jamais passer dessus ; `nil` : à sa place. Faux sans animation (« Réduire les
    /// animations », mode performance) : l'appelant la fait apparaître en fondu.
    func transformer(en calques: CalquesPastille, largeur: CGFloat, departX: CGFloat? = nil) -> Bool {
        guard !ressorts.animationsReduites, !ressorts.modePerformance else { return false }
        let cadre = calques.fond.frame
        let depart = CGRect(
            x: departX ?? cadre.minX,
            y: cadre.minY,
            width: min(largeur, cadre.width),
            height: cadre.height
        )
        let signe = [CALayer.barre(ressorts), CALayer.barre(ressorts)]
        let couleur = etat.map { $0.couleurs.couleur($0.couleurs.texte, attenuation: $0.attenuation) }
        changerCalques(anime: false) {
            calques.placerFond(depart, garderVague: false)
            for trait in signe {
                trait.name = Self.nomSigneNaissance
                trait.cornerRadius = Self.epaisseurTrait / 2
                trait.backgroundColor = couleur
                calques.fond.addSublayer(trait)
            }
            Self.placer(signe, largeur: depart.width, hauteur: depart.height)
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { signe.forEach { $0.removeFromSuperlayer() } }
        changerCalques(anime: true) {
            calques.placerFond(cadre, garderVague: false)
            Self.placer(signe, largeur: cadre.width, hauteur: cadre.height)
            signe.forEach { $0.opacity = 0 }
        }
        CATransaction.commit()
        // Le « + » a disparu au clic, Mission Control a occupé l'écran : la graine apparaît en un fondu court. Le
        // numéro va jusqu'à l'opacité que la barre lui a donnée (effacé près d'un bord en mode fondu), jamais plus.
        Self.fondreDepuisZero(calques.fond)
        Self.fondreDepuisZero(calques.numero)
        return true
    }

    /// Fondu de 0 à l'opacité du modèle, la valeur posée restant celle du modèle : rien ne la remplace, et une couche
    /// déjà affichée apparaît quand même (un ressort partirait de l'opacité affichée).
    private static func fondreDepuisZero(_ calque: CALayer) {
        let voulue = calque.opacity
        guard voulue > 0 else { return }
        let fondu = CABasicAnimation(keyPath: "opacity")
        fondu.fromValue = 0
        fondu.toValue = voulue
        fondu.duration = dureeApparition
        fondu.timingFunction = courbeFondu
        calque.add(fondu, forKey: cleFondu)
    }

    /// Nom des traits du « + » posés dans la pastille qui naît de lui, le temps qu'ils s'effacent.
    static let nomSigneNaissance = "signeNaissance"
}
