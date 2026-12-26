import AppKit

// MARK: - Aperçus qui attendent d'entrer

/// Aucun aperçu sans icône : ceux d'un élément que la barre n'a pas la place de montrer restent dehors. Arrivé au
/// bout de la rangée, le défilement ou la languette des aperçus fait entrer ces éléments dans la barre, comme le
/// premier défilement sur elle, et leurs aperçus arrivent. La barre bouge alors pendant un survol, sans que rien
/// ne l'ait demandé sur elle : la souris est sur les aperçus, pas sous elle.
extension BarresController {
    /// Côtés de la rangée de ce logo où arriveraient des aperçus si la barre faisait entrer ce qui lui manque.
    func cotesEnAttente(_ logo: LogoSurvole) -> Set<CoteBord> {
        let identifiant = logo.ecran.identifiant
        guard barreDevoilee != identifiant, defilementPermis(identifiant), let barre = barres[identifiant],
              barre.visible
        else {
            return []
        }
        let ici = logo.contenu
        // Demandé à chaque ouverture des aperçus : les bureaux gardés pour le survol, sans relire le système.
        let espaces = espacesDuSurvol()
        let profil = reglages.reglagesApercus(courant: pastilleCourante(identifiant, ici, espaces: espaces))
        guard profil.ou != .bureau, let devoiles = elementsDevoiles(barre, espaces: espaces) else { return [] }
        let possibles = fenetresAilleurs(
            logo.fenetre,
            contenu: ici,
            ecran: identifiant,
            profil: profil,
            pastilles: devoiles.contenus,
            app: logo.appVisee,
            espaces: { espaces }
        )
        let connues = Set(logo.ailleurs.map(\.fenetre.id))
        let avant = ailleursAvant(
            possibles,
            bureau: ici.bureau,
            ecran: ici.ecranAutre ?? identifiant,
            espaces: { espaces }
        )
        return Set(possibles.enumerated().filter { !connues.contains($0.element.fenetre.id) }.map {
            $0.offset < avant ? CoteBord.gauche : .droite
        })
    }

    /// Fait entrer dans la barre ce qui lui manque, en glissant, et allonge les aperçus ouverts d'autant. Faux si
    /// rien n'est entré.
    func faireEntrerApercus() -> Bool {
        guard let apercus, let ouverts = apercus.ouverts else { return false }
        let identifiant = ouverts.ecran.identifiant
        guard defilementPermis(identifiant), var barre = barres[identifiant], barre.visible else { return false }
        let avant = barre.contenus
        guard devoilerElementsCaches(&barre), var disposition = barre.disposition else { return false }
        noter(.survol, "aperçus : éléments entrés dans la barre de \(identifiant)")
        // Ce qui reste de place vide leur revient : à leur largeur minimale, leurs logos n'y tiennent pas.
        let parametres = parametresMiseEnPage(de: identifiant)
        let logos = barre.contenus.map(\.fenetres.count)
        let zone = barre.ecran.zoneBarre(a: disposition.x)
        for rang in barre.contenus.indices
            where !avant.contains(where: { Self.memePastille($0, barre.contenus[rang]) })
        {
            disposition = parametres.deployer(disposition, rang: rang, logos: logos, zone: zone, prendre: false)
                ?? disposition
        }
        barre.disposition = disposition
        barres[identifiant] = barre
        appliquerExtension(disposition, identifiant: identifiant)
        apresDevoilement(barre)
        guard let logo = logoElargi(ouverts, barre: barre) else { return false }
        apercus.elargir(logo)
        return true
    }

    /// Barre où tout est entré : la souris va sur les aperçus d'une pastille qui n'a pas la place de ses logos, la
    /// barre la déploie, en prenant aux plus larges, pour que ses logos viennent se poser sur leurs miniatures. Une
    /// barre au repos ne bouge pas. Vrai si elle a bougé.
    func faireDeLaPlace(_ logo: LogoSurvole) -> Bool {
        let identifiant = logo.ecran.identifiant
        guard barreDevoilee == identifiant, defilementPermis(identifiant), reglages(de: identifiant).logosAffiches,
              let barre = barres[identifiant],
              barre.visible, let disposition = barre.disposition,
              let rang = barre.contenus.firstIndex(where: { Self.memePastille($0, logo.contenu) }),
              let pastille = disposition.pastilles[safe: rang],
              pastille.logos.positions.count < barre.contenus[rang].fenetres.count,
              let deployee = parametresMiseEnPage(de: identifiant).deployer(
                  disposition,
                  rang: rang,
                  logos: barre.contenus.map(\.fenetres.count),
                  zone: barre.ecran.zoneBarre(a: disposition.x),
                  prendre: true
              )
        else {
            return false
        }
        noter(.survol, "aperçus : pastille \(rang) de \(identifiant) déployée pour ses logos")
        appliquerExtension(deployee, identifiant: identifiant)
        return true
    }

    /// Le logo des aperçus ouverts, avec ce que la barre montre maintenant.
    func logoElargi(_ ouverts: LogoSurvole, barre: Barre) -> LogoSurvole? {
        let identifiant = barre.ecran.identifiant
        guard let contenu = barre.contenus.first(where: { Self.memePastille($0, ouverts.contenu) }) else { return nil }
        var logo = ouverts
        logo.contenu = contenu
        logo.ailleurs = []
        logo.ailleursAvant = 0
        logo.groupesInclus = []
        logo.couleursInclus = [:]
        logo.fenetresIci = nil
        let profil = reglages.reglagesApercus(courant: pastilleCourante(identifiant, contenu))
        // Ouverts depuis le fond d'une pastille vide, ils y restent : sans logo, pas de fenêtres de l'icône.
        guard profil.mode == .bureau || ouverts.fenetre.estBureauVide,
              reglages(de: identifiant).contenu != .iconesSeules
        else {
            // La fenêtre du logo vient d'être fermée : une autre de son app en tient lieu.
            if !contenu.toutesLesFenetres.contains(logo.fenetre), !logo.fenetre.estBureauVide {
                guard let autre = contenu.toutesLesFenetres.first(where: { $0.bundle == ouverts.fenetre.bundle }) else {
                    return nil
                }
                logo.fenetre = autre
            }
            logo.groupe = profil.quoi == .toutes ? nil : apercuGroupe(logo.fenetre.id, barre: barre)
            rangerAilleurs(&logo, barre: barre, profil: profil)
            return logo
        }
        guard let apercu = apercuBureau(contenu, vide: profil.bureauxVides) else { return nil }
        logo.groupe = apercu
        if !apercu.fenetres.contains(where: { $0.fenetre == logo.fenetre }), let premiere = apercu.fenetres.first {
            logo.fenetre = premiere.fenetre
        }
        logo.quoi = .memeApp
        mettreCoteACote(&logo, identifiant: identifiant, profil: profil)
        return logo
    }
}
