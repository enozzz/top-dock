import AppKit

// MARK: - Encoches des bureaux grossis

/// Bureaux côte à côte grossis (`LoupeCases`) : la case grossie descend sous la frise des aperçus, dans une encoche
/// de verre fondue avec celui du panneau (`VerreVague`, comme une pastille étendue sous la barre). La fenêtre du
/// panneau garde la profondeur de l'encoche sur toute sa largeur, mais n'y dessine rien hors des encoches : la souris
/// et les clics y passent à ce qui est dessous.
extension ApercusVue {
    /// Formes données au verre : celle de chaque encoche, moins la marge que le verre ajoute autour.
    var formesEncoches: FormesVague {
        guard hauteurFrise != nil else { return FormesVague() }
        let marge = VerreVague.marge
        let formes = encoches.mapValues { cadre in
            CGRect(
                x: cadre.minX + marge,
                y: cadre.minY,
                width: max(0, cadre.width - 2 * marge),
                height: max(0, cadre.height - marge)
            )
        }
        return FormesVague(affichees: formes, arrivees: formes, bougent: false)
    }

    /// Ce que le panneau montre, à l'écran (coordonnées d'AppKit) : sa frise et ses encoches.
    var formeEcran: [CGRect] {
        let frise = cadreFrise
        let dessous = encoches.values.filter { $0.maxY > frise.maxY }.map { cadre in
            CGRect(x: cadre.minX, y: frise.maxY, width: cadre.width, height: cadre.maxY - frise.maxY)
        }
        return ([frise] + dessous).map(cadreEcran)
    }

    /// Le verre suit la vue (sa frise, s'il y a des encoches), derrière ses miniatures, et celui des encoches suit
    /// leurs cases.
    func calerFond() {
        verre.couvrir(bounds.size)
        let frise = cadreFrise
        let cadre = fond.superview.map { convert(frise, to: $0) } ?? frise
        if fond.frame != cadre {
            fond.frame = cadre
        }
        fond.placer(fond.bounds, anime: false)
        verre.basBarre = frise.maxY
        // Le verre des bureaux de la rangée est gardé d'une case à l'autre, celui des autres retiré : le panneau vit
        // aussi longtemps que l'app.
        verre.oublier(sauf: Set(encoches.keys).union(disposition?.groupesInclus.compactMap(\.bureau) ?? []))
        verre.actualiser()
    }

    /// Le panneau sans ses encoches (repère de la vue).
    var cadreFrise: CGRect {
        CGRect(x: 0, y: 0, width: bounds.width, height: min(hauteurFrise ?? bounds.height, bounds.height))
    }

    /// Plus d'encoche : le panneau entier est sa frise.
    func oublierEncoches() {
        guard hauteurFrise != nil || !encoches.isEmpty else { return }
        hauteurFrise = nil
        encoches = [:]
        calerFond()
    }

    /// Hauteur de la bande transparente sous la frise (la profondeur des encoches).
    var profondeurEncoches: CGFloat {
        bounds.height - cadreFrise.height
    }

    // MARK: VoiceOver

    /// Pour VoiceOver, le panneau est sa frise : la bande transparente dessous n'en est pas (une case grossie a son
    /// propre cadre, dans son encoche).
    override func accessibilityFrame() -> NSRect {
        MainActor.assumeIsolated {
            hauteurFrise == nil || window == nil ? super.accessibilityFrame() : cadreEcran(cadreFrise)
        }
    }

    /// Sous la frise, hors des encoches, rien du panneau : ce qui est dessous, comme pour la souris.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        let dehors = MainActor.assumeIsolated {
            hauteurFrise != nil && !formeEcran.contains { $0.contains(point) }
        }
        return dehors ? nil : super.accessibilityHitTest(point)
    }
}
