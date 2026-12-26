import AppKit

// MARK: - Loupe oubliée et diagnostic de la rangée

extension BarresController {
    /// Ce qui demande au filet de tourner : un survol, une visite, une barre défilée, un clic, des aperçus, une
    /// sélection, une loupe ouverte dont la vue a ignoré la sortie (`fermerLoupesOubliees`), ou des fermetures qui
    /// attendent la sortie ou s'achèvent (`suivreFermetures`).
    var filetUtile: Bool {
        actif && (survol != nil || visiteAutreEcran != nil || barreDefilee != nil || ignorerJusquaSortie
            || apercus?.ouvert == true || selectionFigee || loupeOuverteQuelquePart || fermetures.aSuivre)
    }

    /// Une barre a sa loupe ouverte et sa vue a ignoré une sortie : seul le filet peut voir la souris partir.
    var loupeOuverteQuelquePart: Bool {
        barres.values.contains { $0.panel.vue.sortieIgnoree && ($0.loupeOuverte || $0.panel.vue.loupeActive) }
    }

    /// Loupe restée ouverte sur une barre que la souris a quittée sans que sa vue voie la sortie : aperçus
    /// ouverts par-dessus la barre (la vue reçoit une sortie alors que la souris est encore dans son cadre, et
    /// l'ignore), bureau changé sous la souris. Les logos restaient agrandis jusqu'au prochain survol. Refermée,
    /// sauf la souris sur les aperçus ou pendant un geste.
    func fermerLoupesOubliees() {
        // Menu contextuel ouvert depuis un logo : la loupe reste, comme dans le Dock ; sa fermeture s'occupe de la
        // sortie.
        guard !gesteEnCours, !menuOuvert else { return }
        rattraperSortiesSousLaBande()
        guard !sourisSurApercus() else { return }
        let souris = dependances.ecrans.souris
        for (identifiant, barre) in barres where barre.panel.vue.loupeActive || barre.loupeOuverte {
            guard !barre.visible || !Self.contient(barre.panel.frame, souris) else { continue }
            noter(.survol, "loupe de \(identifiant) refermée : souris partie sans sortie vue")
            refermerLoupe(identifiant)
        }
    }

    /// Sous la bande de la barre, hors de ses pastilles étendues, la fenêtre est transparente : macOS donne la
    /// souris à ce qui est dessous (le passage des aperçus, une fenêtre), et la vue ne voit ni mouvement ni
    /// sortie. Constaté : la souris sortie de la pastille tenue par le côté, la loupe restait figée
    /// à son dernier point, et la pastille agrandie avalait l'appui. Le filet montre la souris à la vue : la loupe
    /// se referme comme si elle l'avait vue partir (les aperçus, eux, restent tant qu'elle est dans le passage).
    /// Aussi la souris passée sous une voisine, à hauteur des logos agrandis : la voisine descend (le moniteur
    /// de la loupe le fait d'ordinaire aussitôt, `sourisSousLaLoupe`).
    private func rattraperSortiesSousLaBande() {
        let souris = dependances.ecrans.souris
        for barre in barres.values where barre.visible && Self.contient(barre.panel.frame, souris) {
            let vue = barre.panel.vue
            guard vue.loupeActive || vue.survolee != nil else { continue }
            let point = vue.convert(barre.panel.convertPoint(fromScreen: souris), from: nil)
            // Menu refermé souris immobile sur une pastille : elle reste comme pendant le menu.
            guard point.y > vue.hauteurBarre, !vue.retenueApresMenu(point) else { continue }
            let visee = vue.pastille(a: point)
            guard visee == nil || visee != vue.survolee else { continue }
            noter(
                .survol,
                visee == nil
                    ? "loupe de \(barre.ecran.identifiant) refermée : souris sortie sous la barre"
                    : "loupe de \(barre.ecran.identifiant) passée à une voisine sous la barre"
            )
            vue.suivre(point: point)
        }
    }

    /// Sous la bande de la barre, hors des pastilles étendues, la fenêtre est transparente : la souris qui
    /// glisse à hauteur des logos agrandis d'une pastille vers sa voisine (pas encore descendue) n'atteint plus
    /// la vue, et la voisine ne descendrait qu'au filet suivant. Tant qu'une loupe de la souris est ouverte sans
    /// aperçus, un moniteur des mouvements de la souris les montre à la vue ; aucun sinon. Revu à chaque loupe
    /// ouverte ou refermée (`agrandir`).
    func suivreSourisLoupe() {
        guard let souris = dependances.sourisLoupe else { return }
        if loupeAEcouter {
            souris.demarrer { [weak self] _ in self?.sourisSousLaLoupe() }
        } else {
            souris.arreter()
        }
    }

    private var loupeAEcouter: Bool {
        actif && barres.values.contains { barre in
            barre.visible && barre.loupeDemandee && barre.panel.vue.pastilleTenue == nil
        }
    }

    /// Mouvement de la souris, une loupe ouverte : montré à la vue de la barre où elle est, seulement sous la bande
    /// et hors des pastilles étendues (ailleurs, la vue le reçoit elle-même), au rythme de ceux qu'elle reçoit.
    func sourisSousLaLoupe() {
        // Une barre cachée ou remontrée referme sa loupe sans passer par `agrandir`, des aperçus s'ouvrent : plus
        // rien à écouter.
        guard loupeAEcouter else {
            dependances.sourisLoupe?.arreter()
            return
        }
        let souris = dependances.ecrans.souris
        for barre in barres.values where barre.visible && Self.contient(barre.panel.frame, souris) {
            let vue = barre.panel.vue
            guard vue.loupeActive, vue.pastilleTenue == nil else { continue }
            let point = vue.convert(barre.panel.convertPoint(fromScreen: souris), from: nil)
            guard point.y > vue.hauteurBarre, vue.pastilleEtendue(sous: point) == nil else { continue }
            vue.suivreDepuisMoniteur(point)
        }
    }

    /// Referme la loupe d'une barre, sa pastille survolée oubliée (et l'attente d'un mouvement après un menu : la
    /// souris est partie).
    func refermerLoupe(_ identifiant: String) {
        guard let vue = barres[identifiant]?.panel.vue else { return }
        vue.oublierSurvol()
        vue.pointApresMenu = nil
        if vue.loupeActive {
            vue.arreterLoupe()
        } else {
            agrandir(identifiant: identifiant, false)
        }
    }

    /// Lignes de `--diagnostic` : `Rangée <écran> : de <x> à <x>, fenêtre de <x> à <x>, cadre de <x> à <x>[, loupe
    /// ouverte][, défilée][, retenue après un menu]` (abscisses depuis le bord gauche de l'écran). Une rangée qui sort
    /// de sa fenêtre sans fondu ni glissement, une loupe ouverte souris ailleurs, ou une barre qui attend un mouvement
    /// de la souris depuis la fermeture d'un menu (`pointApresMenu`), se lit ici.
    func lignesRangee() -> [String] {
        barres.keys.sorted().compactMap { identifiant -> String? in
            guard let barre = barres[identifiant], barre.visible else { return nil }
            let origine = barre.ecran.cadre.minX
            let fenetre = barre.panel.frame
            let rangee = barre.panel.vue.rangee.frame.offsetBy(dx: fenetre.minX - origine, dy: 0)
            var ligne = "Rangée \(identifiant) : de \(Int(rangee.minX)) à \(Int(rangee.maxX)), fenêtre de "
                + "\(Int(fenetre.minX - origine)) à \(Int(fenetre.maxX - origine)), cadre de "
                + "\(Int(barre.cadre.minX - origine)) à \(Int(barre.cadre.maxX - origine))"
            if barre.loupeOuverte || barre.panel.vue.loupeActive {
                ligne += ", loupe ouverte"
            }
            if barreDefilee == identifiant {
                ligne += ", défilée"
            }
            if barre.panel.vue.pointApresMenu != nil {
                ligne += ", retenue après un menu"
            }
            return ligne
        }
    }
}
