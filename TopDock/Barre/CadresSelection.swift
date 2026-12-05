import AppKit

// MARK: - Cadre de la sélection

/// Cadre neutre des éléments sélectionnés : un léger fond et un fin contour, gris clair sur le verre
/// sombre, gris foncé sur le clair (jamais l'accentuation ni la couleur d'un groupe). Le contour le
/// distingue du fond commun d'un groupe, le tremblement (`Tremblement`) du repère du focus.
struct StyleCadreSelection: Equatable {
    var remplissage: CGColor
    var contour: CGColor
    var epaisseur: CGFloat

    /// Écart de plus que le fond commun d'un groupe : un groupe sélectionné reste lisible dans le cadre.
    static let ecartLogos: CGFloat = 0.5
    /// Autour d'une pastille : le cadre est dessous (son fond la dépasse d'autant).
    static let margePastilles: CGFloat = 1.5

    static func pour(sombre: Bool, contraste: Bool) -> StyleCadreSelection {
        let gris: CGFloat = sombre ? 1 : 0
        return StyleCadreSelection(
            remplissage: CGColor(gray: gris, alpha: fondOpacite(sombre: sombre, contraste: contraste)),
            contour: CGColor(gray: gris, alpha: contourOpacite(sombre: sombre, contraste: contraste)),
            epaisseur: contraste ? 1.5 : 1
        )
    }

    private static func fondOpacite(sombre: Bool, contraste: Bool) -> CGFloat {
        switch (sombre, contraste) {
        case (true, false): 0.14
        case (false, false): 0.08
        case (true, true): 0.26
        case (false, true): 0.18
        }
    }

    private static func contourOpacite(sombre: Bool, contraste: Bool) -> CGFloat {
        switch (sombre, contraste) {
        case (true, false): 0.5
        case (false, false): 0.35
        case (true, true): 0.85
        case (false, true): 0.75
        }
    }

    /// Séries d'éléments choisis contigus dans `ordre` (de gauche à droite) : un cadre pour chacune.
    static func suites<Element: Hashable>(_ ordre: [Element], choisis: Set<Element>) -> [[Element]] {
        var suites: [[Element]] = []
        var enCours: [Element] = []
        for element in ordre {
            if choisis.contains(element) {
                enCours.append(element)
            } else if !enCours.isEmpty {
                suites.append(enCours)
                enCours = []
            }
        }
        return enCours.isEmpty ? suites : suites + [enCours]
    }

    /// Calque d'un nouveau cadre, avec les ressorts du calque qui le porte : il suit son cadre animé.
    func nouveauCalque(dans porteur: CALayer, nom: String, plan: CGFloat) -> CALayer {
        let calque = (porteur.delegate as? Ressorts).map(CALayer.barre) ?? CALayer()
        calque.name = nom
        calque.zPosition = plan
        porteur.addSublayer(calque)
        return calque
    }

    /// Pose ce style ; rien n'est touché de ce qui ne change pas.
    func peindre(_ calque: CALayer) {
        if calque.backgroundColor != remplissage {
            calque.backgroundColor = remplissage
        }
        if calque.borderColor != contour {
            calque.borderColor = contour
        }
        if calque.borderWidth != epaisseur {
            calque.borderWidth = epaisseur
        }
    }

    /// Recale un cadre sur `cadre`, rayon compris (`nil` : ce qu'il englobe est caché, lui aussi).
    static func placer(_ calque: CALayer, cadre: CGRect?) {
        guard let cadre else {
            if !calque.isHidden {
                calque.isHidden = true
            }
            return
        }
        if calque.isHidden {
            calque.isHidden = false
        }
        if calque.frame != cadre {
            calque.frame = cadre
        }
        let rayon = (cadre.height * StyleFondGroupe.rayon).rounded()
        if calque.cornerRadius != rayon {
            // Sans action, comme le fond d'un groupe : un ressort sur le rayon ne suivrait pas le cadre.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            calque.cornerRadius = rayon
            CATransaction.commit()
        }
    }
}

// MARK: - Tremblement

/// Petit tremblement des éléments sélectionnés, façon iOS : une rotation additive, seule animation qui
/// dure tant qu'une sélection existe, portée par Core Animation (aucune minuterie). Rien avec « Réduire
/// les animations » ni en mode performance : le cadre suffit alors.
enum Tremblement {
    static let cle = "tremblement"
    /// Angle de chaque côté pour un logo.
    static let angleLogo: CGFloat = 4 * .pi / 180
    /// Déplacement du bord d'une pastille, bien plus large qu'un logo.
    static let bordPastille: CGFloat = 0.8
    static let demiPeriode: CFTimeInterval = 0.14

    /// Angle d'une pastille de cette largeur : jamais plus que celui d'un logo.
    static func anglePastille(largeur: CGFloat) -> CGFloat {
        guard largeur > 0 else { return angleLogo }
        return min(bordPastille / (largeur / 2), angleLogo)
    }

    /// Deux voisins partent en sens opposés, à des rythmes un peu différents : ils ne bougent pas d'un bloc.
    static func animation(rang: Int, angle: CGFloat) -> CABasicAnimation {
        let sens: CGFloat = rang.isMultiple(of: 2) ? 1 : -1
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = -angle * sens
        animation.toValue = angle * sens
        animation.isAdditive = true
        animation.duration = demiPeriode + Double(rang % 3) * 0.012
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    /// Lance ou arrête le tremblement de `calque` (`angle` à `nil` : arrêté). Déjà lancé, il continue :
    /// une coloration ne le fait pas repartir.
    static func poser(sur calque: CALayer, rang: Int, angle: CGFloat?) {
        let lance = calque.animation(forKey: cle) != nil
        if let angle, !lance {
            calque.add(animation(rang: rang, angle: angle), forKey: cle)
        } else if angle == nil, lance {
            calque.removeAnimation(forKey: cle)
        }
    }
}

// MARK: - Cadres des logos

/// Un cadre par série de logos sélectionnés contigus d'une pastille, sous-calque du fond de la pastille
/// comme le fond commun d'un groupe : il suit les logos (disposition, loupe) par `ajusterReperes` et reste
/// lisible sur un bureau non affiché, où les logos sont estompés.
extension CalquesPastille {
    /// Sous le fond commun d'un groupe (z -0,5), qu'il entoure ; au-dessus du fond de la pastille.
    static let planCadreSelection: CGFloat = -0.75

    /// Pose, recale ou retire les cadres (`suites` : les séries de logos contigus), sans animation.
    func poserCadresSelection(_ suites: [[CGWindowID]], style: StyleCadreSelection) {
        var voulus: [CGWindowID: [CGWindowID]] = [:]
        for suite in suites {
            if let premier = suite.first {
                voulus[premier] = suite
            }
        }
        var change = false
        for (cle, place) in cadresSelection where voulus[cle] == nil {
            place.calque.removeFromSuperlayer()
            cadresSelection[cle] = nil
            change = true
        }
        for (cle, suite) in voulus {
            let calque = cadresSelection[cle]?.calque
                ?? style.nouveauCalque(dans: fond, nom: BarreVue.nomRepere, plan: Self.planCadreSelection)
            if cadresSelection[cle]?.logos != suite {
                change = true
            }
            cadresSelection[cle] = (suite, calque)
            style.peindre(calque)
        }
        if change {
            ajusterCadresSelection()
        }
    }

    /// Recale les cadres sur les cadres actuels (modèle) des logos ; pendant qu'on les glisse, le cadre
    /// n'englobe que les logos montrés, et se cache avec eux.
    func ajusterCadresSelection() {
        for (cle, place) in cadresSelection {
            let presents = place.logos.compactMap { logos[$0] }
            guard !presents.isEmpty else {
                place.calque.removeFromSuperlayer()
                cadresSelection[cle] = nil
                continue
            }
            let ecart = StyleCadreSelection.ecartLogos
            let cadre = StyleFondGroupe.cadre(presents.filter { !$0.isHidden }.map(\.frame))?
                .insetBy(dx: -ecart, dy: -ecart)
            StyleCadreSelection.placer(place.calque, cadre: cadre)
        }
    }

    /// Fait trembler les logos `ids`, et arrête les autres.
    func trembler(_ ids: Set<CGWindowID>, actif: Bool) {
        for (rang, montree) in montrees.enumerated() {
            guard let logo = logos[montree.fenetre.id] else { continue }
            let voulu = actif && ids.contains(montree.fenetre.id)
            Tremblement.poser(sur: logo, rang: rang, angle: voulu ? Tremblement.angleLogo : nil)
        }
    }

    /// Cadre qui englobe ce logo (tests, `--diagnostic`).
    func cadreSelection(de logo: CGWindowID) -> CALayer? {
        cadresSelection.values.first { $0.logos.contains(logo) }?.calque
    }

    /// Logos qui tremblent (tests, `--diagnostic`).
    var logosTremblants: Set<CGWindowID> {
        Set(logos.filter { $0.value.animation(forKey: Tremblement.cle) != nil }.keys)
    }
}

// MARK: - Cadres des pastilles

/// Un contour par série de pastilles sélectionnées contiguës, sous-calque de la rangée, sous les pastilles : il
/// les entoure, couvre leurs écarts et suit leurs formes, telles que la loupe les étend (`CalquesContour`).
extension BarreVue {
    private static let planCadreBureaux: CGFloat = -1
    /// Plan des pastilles emmenées avec ⌘ : au-dessus des autres, et de celle que la loupe met devant.
    nonisolated static let planRangement: CGFloat = 2
    /// Cadre du bloc emmené avec ⌘ (`blocRange`) : sous ses pastilles, au-dessus de celles qu'il croise.
    private static let planCadreBloc: CGFloat = 1.5

    func poserCadresBureaux(_ suites: [[UInt64]], style: StyleCadreSelection) {
        var voulus: [UInt64: [UInt64]] = [:]
        for suite in suites {
            if let premier = suite.first {
                voulus[premier] = suite
            }
        }
        for (cle, place) in cadresBureaux where voulus[cle] == nil {
            place.contour.retirer()
            cadresBureaux[cle] = nil
        }
        for (cle, suite) in voulus {
            let contour = cadresBureaux[cle]?.contour
                ?? CalquesContour(dans: rangee, ressorts: ressorts, nom: Self.nomRepere, plan: Self.planCadreBureaux)
            cadresBureaux[cle] = (suite, contour)
            contour.peindre(style)
        }
        ajusterCadresBureaux()
    }

    /// Plan du cadre d'une série : celui du bloc tant que toutes ses pastilles sont encore au plan du rangement
    /// (la loupe rouverte juste après le geste les remet plus bas : le cadre redescend avec elles).
    private func planCadre(_ suite: [UInt64]) -> CGFloat {
        guard !blocRange.isEmpty, Set(suite) == Set(blocRange),
              suite.allSatisfy({ calques(du: $0)?.fond.zPosition == Self.planRangement })
        else {
            return Self.planCadreBureaux
        }
        return Self.planCadreBloc
    }

    /// Recale les contours sur les formes des pastilles (loupe comprise), dans la transaction qui les place ou
    /// les étend : ils glissent avec elles.
    func ajusterCadresBureaux() {
        let marge = StyleCadreSelection.margePastilles
        for (cle, place) in cadresBureaux {
            let formes = place.bureaux.compactMap { bureau -> ContourPastilles.Forme? in
                guard let calques = calques(du: bureau) else { return nil }
                return ContourPastilles.Forme(
                    cadre: rangee.convert(calques.forme.frame, from: calques.fond).insetBy(dx: -marge, dy: -marge),
                    rayon: calques.forme.cornerRadius + marge
                )
            }
            let epaisseur = place.contour.style?.epaisseur ?? 1
            guard let geometrie = ContourPastilles.geometrie(formes, epaisseur: epaisseur) else {
                place.contour.retirer()
                cadresBureaux[cle] = nil
                continue
            }
            place.contour.placer(geometrie)
            let plan = planCadre(place.bureaux)
            if place.contour.calque.zPosition != plan {
                place.contour.calque.zPosition = plan
            }
        }
    }

    /// Fait trembler les pastilles `bureaux`, et arrête les autres.
    func tremblerPastilles(_ bureaux: Set<UInt64>, actif: Bool) {
        for (rang, bureau) in ordre.enumerated() {
            guard let fond = calques(du: bureau)?.fond else { continue }
            let voulu = actif && bureaux.contains(bureau)
            Tremblement.poser(
                sur: fond,
                rang: rang,
                angle: voulu ? Tremblement.anglePastille(largeur: fond.bounds.width) : nil
            )
        }
    }
}
