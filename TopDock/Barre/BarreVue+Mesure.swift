import AppKit

/// Cadres tels qu'ils sont affichés à l'instant (couches de présentation), dans le repère de la vue :
/// la mesure de l'apparition du « + » (`MesureApparitionPlus`) et ses tests.
struct CadresAffiches: Equatable {
    /// Pastilles de gauche à droite (rang dans la barre, cadre).
    var pastilles: [(rang: Int, cadre: CGRect)] = []
    /// Logos montrés, pastille par pastille.
    var logos: [(fenetre: CGWindowID, cadre: CGRect)] = []
    /// Fond du « + », s'il est affiché.
    var plus: CGRect?
    /// Opacité affichée du « + ».
    var opacitePlus: Float = 0
    /// Rangée affichée (le verre doit en suivre les bords).
    var rangee: CGRect = .zero
    /// Verre ou effet du fond flou (cadre de sa vue, celui que le serveur de rendu dessine).
    var verre: CGRect = .zero
    /// Ce que le verre laisse de la rangée de chaque côté (`FondFlou.retraitCotes`) : ses bords voulus.
    var retraitVerre: CGFloat = 0
    /// Un masque est posé sur le fond flou lui-même, ancêtre du verre (l'ancien glissement du verre ; le
    /// repli masque son effet, pas le fond).
    var masque = false
    /// Masque du conteneur de verre (liseré adouci, `LisereAdouci`) : posé une fois pour toutes, il ne doit ni
    /// partir ni changer pendant une apparition (le verre se recomposerait en entier).
    var masqueConteneur: ObjectIdentifier?
    /// Fond de repli (`NSVisualEffectView`) plutôt que Liquid Glass.
    var repli = false

    static func == (gauche: CadresAffiches, droite: CadresAffiches) -> Bool {
        gauche.pastilles.map(\.rang) == droite.pastilles.map(\.rang)
            && gauche.pastilles.map(\.cadre) == droite.pastilles.map(\.cadre)
            && gauche.logos.map(\.fenetre) == droite.logos.map(\.fenetre)
            && gauche.logos.map(\.cadre) == droite.logos.map(\.cadre)
            && gauche.plus == droite.plus && gauche.opacitePlus == droite.opacitePlus
            && gauche.rangee == droite.rangee && gauche.verre == droite.verre
            && gauche.retraitVerre == droite.retraitVerre
            && gauche.masque == droite.masque && gauche.repli == droite.repli
            && gauche.masqueConteneur == droite.masqueConteneur
    }
}

extension BarreVue {
    /// Barre retirée, masquée ou remplacée : le glissement du verre s'arrête avec son horloge d'images.
    func arreterHorloges() {
        arreterHorlogeMouvements()
        fond.arreterGlissement()
        verre.arreterHorloge()
    }

    /// Cadres affichés des pastilles, des logos, du « + » et du fond, dans le repère de la vue (celui
    /// des zones : origine en haut à gauche de la fenêtre). Lecture seule.
    func cadresAffiches() -> CadresAffiches {
        let rangeeAffichee = Self.affiche(rangee)
        var cadres = CadresAffiches()
        cadres.rangee = rangeeAffichee
        for (rang, bureau) in ordre.enumerated() {
            guard let calques = pastilles[bureau] else { continue }
            let fond = Self.affiche(calques.fond).offsetBy(dx: rangeeAffichee.minX, dy: rangeeAffichee.minY)
            cadres.pastilles.append((rang, fond))
            for (fenetre, _) in calques.montrees {
                guard let logo = calques.logos[fenetre.id] else { continue }
                cadres.logos.append((fenetre.id, Self.affiche(logo).offsetBy(dx: fond.minX, dy: fond.minY)))
            }
        }
        if boutonAjout.visible {
            let plus = boutonAjout.fond
            // Repère de la rangée, comme avant la découpe (format de la ligne « plus x … » inchangé).
            cadres.plus = boutonAjout.cadreDansRangee(affiche: true)
                .offsetBy(dx: rangeeAffichee.minX, dy: rangeeAffichee.minY)
            cadres.opacitePlus = (plus.presentation() ?? plus).opacity
        }
        cadres.verre = fond.effet.frame.offsetBy(dx: fond.frame.minX, dy: fond.frame.minY)
        cadres.retraitVerre = fond.retraitCotes
        cadres.masque = fond.layer?.mask != nil
        cadres.masqueConteneur = verre.vue.layer?.mask.map(ObjectIdentifier.init)
        cadres.repli = fond.variante == .effetVisuel
        return cadres
    }

    /// Cadre affiché d'un calque dans son parent (sa présentation, sinon son modèle avant tout affichage).
    static func affiche(_ calque: CALayer) -> CGRect {
        (calque.presentation() ?? calque).frame
    }
}
