import AppKit

// MARK: - Pastille visée par un glissement de fenêtre

extension BarreVue {
    /// Agrandissement maximal d'une pastille visée par une fenêtre glissée.
    static let echelleGlissementMax: CGFloat = 1.12
    /// Marge gagnée par l'agrandissement, à peu près constante quelle que soit la largeur (points).
    static let margeGlissement: CGFloat = 5
    private static let cleGlissement = "glissement.echelle"
    private static let cleEnRoute = "glissement.enRoute"

    /// Échelles d'une pastille de cette taille : quelques points de plus en largeur (une large pastille
    /// grandit moins) ; en hauteur, au plus autant, sans dépasser la hauteur de la barre de menus (une
    /// pastille qui la remplit déjà ne grandit qu'en largeur).
    static func echellesGlissement(
        largeur: CGFloat,
        hauteur: CGFloat,
        hauteurBarre: CGFloat
    ) -> (x: CGFloat, y: CGFloat) {
        guard largeur > 0, hauteur > 0 else { return (1, 1) }
        let enLargeur = max(1, min(echelleGlissementMax, 1 + margeGlissement / largeur))
        let enHauteur = max(1, min(enLargeur, hauteurBarre / hauteur))
        return (enLargeur, enHauteur)
    }

    /// Agrandit légèrement la pastille du bureau `bureau` avec un ressort, ou la ramène à sa taille.
    /// Seule l'animation porte l'agrandissement (le modèle du calque garde sa taille) : les cadres
    /// posés par la disposition restent justes. Avec « Réduire les animations », pas d'agrandissement
    /// (la couleur de survol suffit).
    func agrandirPourGlissement(bureau: UInt64, _ agrandie: Bool, animationsReduites: Bool) {
        guard let fond = calques(du: bureau)?.fond else { return }
        let actuelle = fond.presentation()?.transform ?? CATransform3DIdentity
        fond.removeAnimation(forKey: Self.cleGlissement)
        guard agrandie, !animationsReduites else {
            guard !animationsReduites, !CATransform3DIsIdentity(actuelle) else { return }
            fond.add(
                Self.ressortGlissement(de: actuelle, a: CATransform3DIdentity, garder: false),
                forKey: Self.cleGlissement
            )
            return
        }
        let echelles = Self.echellesGlissement(
            largeur: fond.bounds.width,
            hauteur: fond.bounds.height,
            hauteurBarre: hauteurBarre
        )
        let arrivee = CATransform3DMakeScale(echelles.x, echelles.y, 1)
        fond.add(Self.ressortGlissement(de: actuelle, a: arrivee, garder: true), forKey: Self.cleGlissement)
    }

    /// Opacité fixe du repère « en route » avec « Réduire les animations ».
    static let opaciteEnRouteFixe: Float = 0.8

    /// Repère « en route » sur la pastille vers laquelle on bascule pas à pas : une pulsation douce de
    /// l'opacité, retirée à l'arrivée ; avec « Réduire les animations », une opacité fixe de 0,8.
    func marquerEnRoute(bureau: UInt64, _ enRoute: Bool, animationsReduites: Bool) {
        guard let fond = calques(du: bureau)?.fond else { return }
        guard enRoute else {
            fond.removeAnimation(forKey: Self.cleEnRoute)
            return
        }
        guard fond.animation(forKey: Self.cleEnRoute) == nil else { return }
        guard !animationsReduites else {
            // Repère fixe : une animation sans durée visible qui garde l'opacité (le modèle ne change pas).
            let fixe = CABasicAnimation(keyPath: "opacity")
            fixe.fromValue = Self.opaciteEnRouteFixe
            fixe.toValue = Self.opaciteEnRouteFixe
            fixe.duration = .greatestFiniteMagnitude
            fond.add(fixe, forKey: Self.cleEnRoute)
            return
        }
        let pulsation = CABasicAnimation(keyPath: "opacity")
        pulsation.fromValue = 1
        pulsation.toValue = 0.65
        pulsation.duration = 0.45
        pulsation.autoreverses = true
        pulsation.repeatCount = .infinity
        pulsation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fond.add(pulsation, forKey: Self.cleEnRoute)
    }

    /// Repère « en route » affiché sur la pastille d'un bureau (tests).
    func enRoute(bureau: UInt64) -> Bool {
        calques(du: bureau)?.fond.animation(forKey: Self.cleEnRoute) != nil
    }

    /// Repère « en route » pulsé (faux pour le repère fixe ou sans repère ; tests).
    func enRoutePulse(bureau: UInt64) -> Bool {
        (calques(du: bureau)?.fond.animation(forKey: Self.cleEnRoute) as? CABasicAnimation)?.autoreverses == true
    }

    /// Échelles visées de la pastille d'un bureau (tests : l'agrandissement est dans l'animation).
    func echellesGlissement(bureau: UInt64) -> (x: CGFloat, y: CGFloat)? {
        guard let fond = calques(du: bureau)?.fond else { return nil }
        guard let ressort = fond.animation(forKey: Self.cleGlissement) as? CASpringAnimation,
              let valeur = ressort.toValue as? NSValue
        else {
            return (1, 1)
        }
        let transformation = valeur.caTransform3DValue
        return (transformation.m11, transformation.m22)
    }

    /// Échelle visée en largeur (tests).
    func echelleGlissement(bureau: UInt64) -> CGFloat? {
        echellesGlissement(bureau: bureau)?.x
    }

    private static func ressortGlissement(
        de depart: CATransform3D,
        a arrivee: CATransform3D,
        garder: Bool
    ) -> CASpringAnimation {
        let ressort = CASpringAnimation(perceptualDuration: 0.3, bounce: 0)
        ressort.keyPath = "transform"
        ressort.fromValue = NSValue(caTransform3D: depart)
        ressort.toValue = NSValue(caTransform3D: arrivee)
        ressort.duration = ressort.settlingDuration
        // Agrandie : l'état final est gardé jusqu'au retour.
        ressort.fillMode = garder ? .forwards : .removed
        ressort.isRemovedOnCompletion = !garder
        return ressort
    }
}

// MARK: - Rangée affichée

extension BarreVue {
    /// Rangée telle qu'elle est affichée avant un changement (au milieu d'un glissement, sinon le modèle) :
    /// sa largeur et le bord droit de la pastille du bureau `bureau` (celle que le « + » suit). Lues après, les
    /// couches de présentation peuvent déjà donner l'arrivée, et le « + » ne sortirait plus du bord de la rangée
    /// ni de derrière la pastille.
    func rangeeAffichee(bordDe bureau: UInt64?) -> (largeur: CGFloat, bordPastille: CGFloat?) {
        let largeur = (rangee.presentation() ?? rangee).bounds.width
        let bord = bureau.flatMap { pastilles[$0] }.map { ($0.fond.presentation() ?? $0.fond).frame.maxX }
        return (largeur, bord)
    }
}

extension BarreVue {
    /// Le mode performance a changé : l'ombre des logos qui se chevauchent suit.
    func actualiserOmbres() {
        pastilles.values.forEach { $0.actualiserOmbre() }
    }
}
