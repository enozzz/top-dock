import AppKit

// MARK: - Disposition

extension BarresController {
    /// Redispose les barres si quelque chose a changé ; pendant un survol, seules les couleurs changent
    /// (et les logos des fenêtres fermées s'en vont). `deFond` : changement venu de macOS (fenêtres,
    /// bureaux, focus, mesures) ou de la suite d'un clic, pas d'une action dans la barre ; il attend que
    /// la souris quitte les barres et les aperçus. `malgreSelection` : même pendant une sélection (des bureaux
    /// rangés depuis la barre, dont les pastilles sont déjà là où la disposition les met).
    func rafraichir(force: Bool = false, deFond: Bool = false, malgreSelection: Bool = false) {
        guard actif else { return }
        // Bureaux, fenêtres ou mesures ont pu changer : les aperçus prennent les bureaux lus ici, ou les relisent.
        espacesSurvol.oublier()
        oublierEnvoisArrives()
        relireFermetures()
        // Dans tous les cas, disposition figée comprise : une barre nouvelle naît cachée, une barre quittée se cache.
        defer { actualiserMasquage() }
        ressorts.animationsReduites = animationsReduites
        ressorts.modePerformance = reglages.modePerformance
        if survol != nil, !menuOuvert, !sourisSurUneBarre() {
            sortir()
        }
        guard !ecransInstables else { return }
        // Écrans masqués dans les Préférences : pas de barre, comme un écran débranché.
        let tous = dependances.ecrans.ecrans
        noterEcransMasquage(tous)
        let ecrans = tous.filter { reglages.barreAffichee(sur: $0.identifiant) }
        retirerBarres(horsDe: ecrans)
        // Pendant un survol, un glissement, une sélection faite à la souris, ou un changement de fond la
        // souris sur une barre ou les aperçus : disposition figée.
        guard survol == nil, !(deFond && retenirSousLaSouris(force: force)), !glissementFenetreEnCours(), !gesteEnCours,
              !selectionFigee || malgreSelection
        else {
            retirerLogosFermes()
            let espaces = dependances.espaces.lire()
            espacesSurvol.poser(espaces, maintenant: horloge())
            montrerOuvertures(espaces: espaces)
            ajusterEnvoyees(espaces: espaces)
            suivreBureauSansBascule(espaces)
            cacherSansBarreMenus(ecrans)
            // Pendant un survol aussi : sinon la barre disparaît sur le bureau visité.
            verifierRattachements(espaces: espaces)
            colorer(espaces: espaces)
            actualiserFondus()
            return
        }
        if force || forceDifferee {
            dependances.miseEnPage.prendrePlaceEnAttente()
        }
        dispositionDifferee = false
        forceDifferee = false
        // La barre repart de l'état du moment : les fenêtres fermées pendant le survol la quittent.
        fermetures.oublierParties()
        // Redisposée, la barre n'est plus défilée : ce qui en est sorti pourra y entrer de nouveau.
        barreDefilee = nil
        let espaces = dependances.espaces.lire()
        espacesSurvol.poser(espaces, maintenant: horloge())
        ajusterEnvoyees(espaces: espaces)
        for ecran in ecrans {
            disposer(ecran: ecran, bureaux: espaces.pour(ecran.identifiant))
        }
        verifierRattachements(espaces: espaces)
        colorer(espaces: espaces)
        demanderZones()
        verifierAttentePlacee()
        actualiserFondus()
        suivreSourisZones()
    }

    func disposer(ecran: Ecran, bureaux: BureauxEcran?) {
        if let raison = raisonDeCacher(ecran, bureaux: bureaux) {
            masquerBarre(ecran, raison: raison)
            return
        }
        guard let bureaux else { return }
        // Un retour (ou un clic) pas encore arrivé : on dispose déjà pour le bureau demandé
        // (sinon deux glissements de suite).
        let affiche = bureauAffiche(ecran.identifiant, actif: bureaux.actif)
        let tous = contenus(bureaux, affiche: affiche, ecran: ecran.identifiant)
        let place = placeRecouvrante(tous, affiche: affiche, ecran: ecran)
        guard let rangee = rangee(tous, affiche: affiche, place: place, ecran: ecran.identifiant) else {
            masquerBarre(ecran, raison: raisonSansPlace(ecran.identifiant))
            return
        }
        placeTrouvee(ecran.identifiant)
        let (contenus, disposition) = rangeeComplete(rangee, affiche: affiche, place: place, ecran: ecran)

        let cadre = Self.cadre(disposition, ecran: ecran)
        noterRecouvertsFondu(ecran.identifiant, cadre: cadre, ecran: ecran)
        // Fenêtre créée directement à sa place, sur son écran (voir `BarrePanel`).
        var barre = barres[ecran.identifiant] ?? nouvelleBarre(ecran, cadre: cadre)
        barre.ecran = ecran
        barre.cadreRepos = cadre
        noterParties(&barre, contenus: contenus, disposition: disposition, repliee: rangee.repliee)
        noterRepli(&barre, repliee: rangee.repliee)
        defer { barres[ecran.identifiant] = barre }
        guard !barre.visible || barre.disposition != disposition || barre.contenus != contenus
            || barre.cadre != cadre
        else {
            // Fenêtre déplacée par macOS (écran reconfiguré, réveil) : remise à sa place.
            if barre.finAnimation == nil, barre.glissement == nil {
                // Sans cadre à changer, le dégradé peut changer : la zone libre suit l'app au premier plan.
                placerFenetre(barre)
            }
            return
        }
        // Cachée par le masquage automatique : posée d'un coup, rien ne s'anime sur une fenêtre transparente.
        let cachee = barre.visible && phaseMasquage(ecran.identifiant) == .cachee
        let anime = barre.visible && !cachee
        barre.disposition = disposition
        barre.contenus = contenus
        barre.cadre = cadre
        barre.finAnimation?.cancel()
        let tiree = etatZones.tirage.map { $0.commence && $0.ecran == ecran.identifiant && $0.etalee == nil }
        if tiree == true, barre.visible {
            suivreTirage(&barre)
        } else if anime {
            animer(&barre, vers: cadre)
        } else if cachee {
            poserSansAnimation(&barre)
        } else {
            montrer(&barre)
        }
    }

    private func nouvelleBarre(_ ecran: Ecran, cadre: NSRect) -> Barre {
        Barre(panel: nouveauPanneau(ecran.identifiant, cadre: cadre), ecran: ecran)
    }
}
