import CoreGraphics

// MARK: - Bornes

extension Reglages {
    static let bornesDelaiVoisineReelle: ClosedRange<CGFloat> = 0 ... 0.6
    static let bornesDelaiFermetureApercus: ClosedRange<CGFloat> = 0.1 ... 1
    static let bornesDureeSansClic: ClosedRange<CGFloat> = 0.2 ... 1.5

    /// Les mêmes réglages, chaque nombre ramené dans ses bornes (valeur par défaut s'il n'est pas fini).
    func bornes() -> Reglages {
        var reglages = self
        let defaut = Reglages.standard
        reglages.agrandissementLoupe = Self.borner(agrandissementLoupe, Self.bornesLoupe, defaut.agrandissementLoupe)
        reglages.largeurMaxPastille = Self.borner(
            largeurMaxPastille,
            Self.bornesLargeurMax,
            defaut.largeurMaxPastille
        )
        reglages.largeurMinPastille = min(
            Self.borner(largeurMinPastille, Self.bornesLargeurMin, defaut.largeurMinPastille),
            reglages.largeurMaxPastille
        )
        reglages.tailleLogo = Self.borner(tailleLogo, Self.bornesTailleLogo, defaut.tailleLogo)
        bornerModules(&reglages)
        reglages.margeNormale = Self.borner(margeNormale, Self.bornesMargeNormale, defaut.margeNormale)
        reglages.margeReduite = min(
            Self.borner(margeReduite, Self.bornesMargeReduite, defaut.margeReduite),
            reglages.margeNormale
        )
        reglages.opaciteLogoActif = Self.borner(opaciteLogoActif, Self.bornesOpacite, defaut.opaciteLogoActif)
        reglages.opaciteLogoAutre = Self.borner(opaciteLogoAutre, Self.bornesOpacite, defaut.opaciteLogoAutre)
        reglages.delaiApercus = Self.borner(delaiApercus, Self.bornesDelaiApercus, defaut.delaiApercus)
        reglages.delaiSurvolPastille = Self.borner(
            delaiSurvolPastille,
            Self.bornesDelaiSurvolPastille,
            defaut.delaiSurvolPastille
        )
        reglages.delaiApercusLoupe = Self.borner(delaiApercusLoupe, Self.bornesDelaiApercus, defaut.delaiApercusLoupe)
        reglages.delaiTailleReelle = Self.borner(
            delaiTailleReelle,
            Self.bornesDelaiTailleReelle,
            defaut.delaiTailleReelle
        )
        reglages.delaiVoisineReelle = Self.borner(
            delaiVoisineReelle,
            Self.bornesDelaiVoisineReelle,
            defaut.delaiVoisineReelle
        )
        reglages.apercusCourant = apercusCourant.bornes()
        reglages.apercusAutres = apercusAutres.bornes()
        reglages.accorderApercus()
        reglages.delaiFermetureApercus = Self.borner(
            delaiFermetureApercus,
            Self.bornesDelaiFermetureApercus,
            defaut.delaiFermetureApercus
        )
        reglages.dureeSansClic = Self.borner(dureeSansClic, Self.bornesDureeSansClic, defaut.dureeSansClic)
        return reglages
    }

    static func borner(_ valeur: CGFloat, _ bornes: ClosedRange<CGFloat>, _ defaut: CGFloat) -> CGFloat {
        valeur.isFinite ? min(max(valeur, bornes.lowerBound), bornes.upperBound) : defaut
    }

    /// Bornes des réglages des modules ajoutés depuis la refonte.
    private func bornerModules(_ reglages: inout Reglages) {
        let defaut = Reglages.standard
        // Sans bureau, pas de pastille : « au survol de leur pastille » devient « au survol de la barre ».
        if gardeesSansBureau == .auSurvolPastille {
            reglages.gardeesSansBureau = .auSurvol
        }
        reglages.margeIcones = Self.borner(margeIcones, Self.bornesMargeIcones, defaut.margeIcones)
        reglages.delaiFocusEcrans = Self.borner(
            delaiFocusEcrans,
            Self.bornesDelaiFocusEcrans,
            defaut.delaiFocusEcrans
        )
        reglages.tailleIconesMissionControl = Self.borner(
            tailleIconesMissionControl,
            Self.bornesTailleIconesMissionControl,
            defaut.tailleIconesMissionControl
        )
        reglages.opaciteAutresEcrans = Self.borner(
            opaciteAutresEcrans,
            Self.bornesOpacite,
            defaut.opaciteAutresEcrans
        )
        reglages.opaciteEtagere = Self.borner(opaciteEtagere, Self.bornesOpacite, defaut.opaciteEtagere)
        reglages.surchargesEcrans = surchargesEcrans.mapValues { $0.bornees() }
        reglages.zones = zones.bornees()
    }
}
