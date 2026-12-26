import AppKit

// MARK: - Icônes en face des aperçus

/// Ce que l'alignement des logos sur les miniatures (`Apercus+Alignement`) lit dans la barre et y change :
/// les logos au repos de la pastille du logo survolé, à l'écran, et leur place cachée le temps qu'ils
/// sont au-dessus des miniatures.
extension BarresController {
    /// Logos au repos de la pastille de cet aperçu, à l'écran (coordonnées d'AppKit) ; `nil` si la barre
    /// est cachée ou la pastille partie.
    func logosBarre(_ logo: LogoSurvole) -> LogosBarre? {
        logosBarre(ecran: logo.ecran.identifiant, bureau: logo.contenu.bureau)
    }

    /// Logos au repos de la pastille d'un bureau, à l'écran.
    func logosBarre(ecran identifiant: String, bureau: UInt64) -> LogosBarre? {
        guard let barre = barres[identifiant], barre.visible else { return nil }
        let panel = barre.panel
        let vue = panel.vue
        guard let calques = vue.calques(du: bureau), let pastille = vue.cadrePastille(bureau: bureau) else {
            return nil
        }
        let aLEcran = { (cadre: CGRect) in panel.convertToScreen(vue.convert(cadre, to: nil)) }
        let pleine = calques.calqueLogos.opacity
            * (fermetures.bureauxEstompes.contains(bureau) ? FermeturesEnAttente.opacite : 1)
        let logos = calques.montrees.compactMap { montree -> LogoAligne? in
            guard let image = calques.logos[montree.fenetre.id],
                  let cadre = vue.cadreReposLogo(montree.fenetre.id, bureau: bureau)
            else {
                return nil
            }
            return LogoAligne(
                fenetre: montree.fenetre.id,
                cadre: aLEcran(cadre),
                image: image,
                bundle: montree.fenetre.bundle,
                affiche: vue.cadreAfficheLogo(montree.fenetre.id, bureau: bureau).map(aLEcran),
                vise: vue.cadreLogo(montree.fenetre.id, bureau: bureau).map(aLEcran),
                opacite: pleine * calques.opacite(de: montree.fenetre.id)
            )
        }
        guard !logos.isEmpty else { return nil }
        return LogosBarre(pastille: aLEcran(pastille), logos: logos)
    }

    /// Les logos ont bougé : à la fin du tour, barre rangée et fenêtre à sa place, une seule lecture pour
    /// les copies en route vers eux. Rien sans retour en cours.
    func suivreLogosBientot() {
        guard apercus?.iconesAlignees.enRetour == true, suiviLogos == nil else { return }
        suiviLogos = Task { [weak self] in
            guard let self else { return }
            suiviLogos = nil
            apercus?.suivreLogos()
        }
    }

    /// Pastille d'un bureau sur un écran dont la barre est affichée.
    func contenuBureau(ecran identifiant: String, bureau: UInt64) -> ContenuPastille? {
        guard let barre = barres[identifiant], barre.visible else { return nil }
        return barre.contenus.first { $0.bureau == bureau && !$0.etagere }
    }

    /// Logo qui représente cette fenêtre dans la pastille de son bureau (une icône réunie en représente
    /// plusieurs) ; `nil` si la pastille ne la montre pas.
    func logoFenetre(ecran identifiant: String, bureau: UInt64, fenetre id: CGWindowID) -> LogoAligne? {
        guard let contenu = contenuBureau(ecran: identifiant, bureau: bureau),
              let representant = contenu.fenetres.first(where: { logo in
                  contenu.placees[logo.id] == nil && contenu.representees(par: logo).contains { $0.id == id }
              })
        else {
            return nil
        }
        return logosBarre(ecran: identifiant, bureau: bureau)?.logos.first { $0.fenetre == representant.id }
    }

    /// Cadre à l'écran de la pastille de cet aperçu (les bureaux côte à côte suivent la sienne).
    func cadrePastille(_ logo: LogoSurvole) -> CGRect? {
        guard let barre = barres[logo.ecran.identifiant], barre.visible,
              let pastille = barre.panel.vue.cadrePastille(bureau: logo.contenu.bureau)
        else {
            return nil
        }
        return barre.panel.convertToScreen(barre.panel.vue.convert(pastille, to: nil))
    }

    /// Le panneau des aperçus juste derrière la barre de son écran : la pastille étendue et la loupe
    /// passent devant lui.
    func rangerApercusSousLaBarre(_ identifiant: String) {
        guard let apercus, let barre = barres[identifiant], barre.visible else { return }
        apercus.panel.order(.below, relativeTo: barre.panel.windowNumber)
    }

    /// Cache (ou remontre) dans la barre les logos alignés au-dessus des miniatures.
    /// `anime` : le fond d'un groupe reprend sa place en glissant, à la fin d'un retour.
    func cacherLogosAlignes(_ logo: LogoSurvole, _ ids: Set<CGWindowID>, _ cache: Bool, anime: Bool) {
        let identifiant = logo.ecran.identifiant
        if let vue = barres[identifiant]?.panel.vue {
            for id in ids {
                vue.cacherLogo(id, bureau: logo.contenu.bureau, cache, anime: anime)
            }
        }
        let liste = ids.sorted().map(String.init).joined(separator: ", ")
        noter(
            .survol,
            cache
                ? "aperçus : logos \(liste) en face des miniatures (\(identifiant))"
                : "aperçus : logos \(liste) revenus dans la barre (\(identifiant))"
        )
        // Les logos passent devant la barre (ou s'en vont) : leur fenêtre compte parmi les nôtres.
        publierZones()
    }
}
