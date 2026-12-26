import AppKit

// MARK: - Survol d'une pastille d'un autre écran

/// Bureaux unifiés : la souris sur la pastille d'un bureau d'un autre écran montre ce bureau sur son écran,
/// le temps du survol, et cet écran revient à son bureau de départ à la sortie (un clic l'y laisse). L'écran
/// de la barre, lui, revient à son bureau de départ : seul le bureau sous la souris est montré.
extension BarresController {
    /// Écran montrant un autre bureau parce que la souris est sur sa pastille, dans la barre d'un autre écran.
    struct VisiteAutreEcran: Equatable {
        /// Écran de la barre où est la souris.
        var source: String
        /// Écran du bureau montré.
        let ecran: String
        /// Bureau de `ecran` avant la visite.
        let origine: UInt64
        var vu: UInt64
    }

    /// Une entrée sur une pastille n'est acceptée ni juste après une action ni pendant une opération.
    func entreePermise(_ barre: Barre, bureau: UInt64) -> Bool {
        !entreeVerrouillee(identifiant: barre.ecran.identifiant, bureau: bureau)
            && Date() >= barre.ignorerJusqua && !glissementFenetreEnCours() && !tirageEnCours
            && !gesteEnCours && !operationExclusive
            // Pendant une sélection, on choisit sur plusieurs bureaux sans y aller.
            && !selectionActive
    }

    /// Entrée sur une pastille qui n'est pas un bureau de cet écran : étagère, ou bureau d'un autre écran. La
    /// barre s'étend comme depuis un bureau, et le « + » suit les bureaux de l'écran de cette pastille.
    func entrerHorsRangee(identifiant: String, index: Int, differee: Bool) {
        let bureau = barres[identifiant]?.contenus[safe: index]?.bureau
        survolerHorsRangee(identifiant: identifiant, index: index)
        // Des pastilles révélées avant elle (« courant seul, les autres au survol ») ont pu décaler son rang.
        let rang = barres[identifiant]?.contenus.firstIndex { $0.bureau == bureau } ?? index
        if barres[identifiant]?.contenus[safe: rang]?.ecranAutre != nil {
            if survol?.ecran == identifiant {
                revelerGardeesPastille(identifiant: identifiant, index: rang)
            }
            entrerAutreEcran(identifiant: identifiant, index: rang, differee: differee)
        } else {
            // L'étagère : la pastille quittée ne montrera pas son bureau.
            oublierEntreeDifferee()
            oublierPastilleSurvolee()
        }
    }

    /// Survol de la barre commencé (ou poursuivi) sur l'étagère ou la pastille d'un autre écran : sans changer de
    /// bureau, la barre s'étend comme depuis un bureau ; le « + » suit les bureaux de l'écran de cette pastille.
    private func survolerHorsRangee(identifiant: String, index: Int) {
        guard let barre = barres[identifiant], let contenu = barre.contenus[safe: index],
              entreePermise(barre, bureau: contenu.bureau)
        else {
            return
        }
        // De retour sur une pastille, comme sur celle d'un bureau (`entrer`) : la sortie n'est plus à vérifier, et le
        // « + » effacé avant la fin du survol revient. Sinon la vérification continuait toutes les 100 ms tant que la
        // souris restait ici, et effaçait le « + » dès qu'elle passait sous la bande (pastille descendue par la loupe).
        verificationSortie?.cancel()
        verificationSortie = nil
        barre.panel.vue.plusEstompes = false
        guard survol?.ecran != identifiant else {
            suivreAjout(identifiant: identifiant, index: index)
            return
        }
        if let ancien = survol {
            abandonner(ancien)
        }
        // Cet écran visité depuis la barre d'un autre : il revient d'abord à son bureau, celui du départ.
        if visiteAutreEcran?.ecran == identifiant {
            finirVisiteAutreEcran()
        }
        guard let actif = dependances.espaces.lire().pour(identifiant)?.actif else { return }
        let affiche = bureauAffiche(identifiant, actif: actif)
        // Aucun bureau changé sur cet écran : rien à défaire à la sortie, tant qu'une de ses pastilles ne l'a pas
        // fait (`entrer`).
        survol = Survol(origine: affiche, ecran: identifiant, vu: affiche, bascule: false)
        outilsBureaux.ecranAjout = contenu.ecranAutre
        noter(.survol, "pastille \(index) de \(identifiant) : survol sans changer de bureau")
        etendre(identifiant: identifiant, ancre: index)
        // Ce que le survol a fait entrer (étagère, apps gardées) prend ses couleurs, même sans pastille teintée.
        colorer()
    }

    /// Entrée sur la pastille `index`, bureau d'un autre écran : en « clic seulement », ou sous Mission Control,
    /// rien.
    private func entrerAutreEcran(identifiant: String, index: Int, differee: Bool) {
        guard let barre = barres[identifiant], let contenu = barre.contenus[safe: index],
              let ecran = contenu.ecranAutre, reglages(de: identifiant).survol == .basculeInstantanee,
              !survolSousMissionControl, entreePermise(barre, bureau: contenu.bureau)
        else {
            oublierPastilleSurvolee()
            return
        }
        if !differee, survol?.bascule != true, visiteAutreEcran == nil, let delai = delaiEntree(identifiant) {
            differerEntree(identifiant: identifiant, index: index, bureau: contenu.bureau, delai: delai)
            return
        }
        pastilleSurvolee = PastilleSurvolee(ecran: identifiant, bureau: contenu.bureau)
        ramenerSurvol(identifiant: identifiant)
        if visiteAutreEcran?.ecran != ecran {
            finirVisiteAutreEcran()
        }
        if visiteAutreEcran == nil {
            guard let bureaux = dependances.espaces.lire().pour(ecran) else { return }
            let origine = bureauAffiche(ecran, actif: bureaux.actif)
            visiteAutreEcran = VisiteAutreEcran(source: identifiant, ecran: ecran, origine: origine, vu: origine)
        }
        visiteAutreEcran?.source = identifiant
        if visiteAutreEcran?.vu != contenu.bureau {
            dependances.actions.annulerPremiersPlansEnAttente()
            apercus?.arreterRelais()
            visiteAutreEcran?.vu = contenu.bureau
            noter(.survol, "pastille \(index) de \(identifiant) : bureau \(contenu.bureau) montré sur \(ecran)")
            dependances.bascule.aller(vers: contenu.bureau, ecran: ecran)
        }
        colorer()
    }

    /// Survol d'une barre : quitté pour une pastille d'un autre écran, l'écran de cette barre reprend son
    /// bureau de départ, le survol restant ouvert (barre étendue, pastilles révélées).
    private func ramenerSurvol(identifiant: String) {
        guard let ancien = survol else { return }
        guard ancien.ecran == identifiant else {
            abandonner(ancien)
            return
        }
        if ancien.bascule, ancien.vu != ancien.origine {
            survol?.vu = ancien.origine
            dependances.bascule.aller(vers: ancien.origine, ecran: ancien.ecran)
        }
    }

    /// Fin de la visite : l'écran revient à son bureau de départ, sauf `resteSur`, où un clic va.
    func finirVisiteAutreEcran(resteSur: String? = nil) {
        guard let visite = visiteAutreEcran else { return }
        visiteAutreEcran = nil
        if visiteApercu?.ecran == visite.ecran {
            visiteApercu = nil
        }
        if visite.ecran != resteSur, visite.vu != visite.origine {
            noter(.survol, "fin du survol : retour au bureau \(visite.origine) de \(visite.ecran)")
            retenir(visite.origine, ecran: visite.ecran)
            dependances.bascule.aller(vers: visite.origine, ecran: visite.ecran)
        }
        colorer()
    }

    /// La visite s'arrête quand la souris quitte la barre où elle a commencé et ses aperçus.
    func finirVisiteAutreEcranSiPartie() {
        guard let visite = visiteAutreEcran, !menuOuvert, !gesteEnCours, !sourisSurApercus() else { return }
        if let barre = barres[visite.source], barre.visible,
           Self.contient(barre.panel.frame, dependances.ecrans.souris)
        {
            return
        }
        finirVisiteAutreEcran()
    }
}
