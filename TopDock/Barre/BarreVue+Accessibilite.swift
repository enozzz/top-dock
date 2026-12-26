import AppKit

// MARK: - VoiceOver

/// La barre est un groupe dont les enfants (pastilles, logos, « + ») sont construits à la demande
/// (`AccessibiliteBarre`). Leurs cadres viennent des zones sensibles des clics, en coordonnées de
/// l'écran ; leurs actions reprennent les chemins du clic et du clic droit.
extension BarreVue {
    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .group
    }

    override func accessibilityLabel() -> String? {
        TextesAccessibilite.barre(ecran: accessibilite.nomEcran ?? window?.screen?.localizedName)
    }

    /// Construits une fois par génération des contenus (une disposition appliquée), puis gardés.
    override func accessibilityChildren() -> [Any]? {
        accessibilite.demander(etatAccessible)
        if let enfants = accessibilite.enfants, enfants.generation == accessibilite.generation {
            return enfants.liste
        }
        var pastilles: [UInt64: ElementPastille] = [:]
        var logos: [CGWindowID: ElementLogo] = [:]
        var enfants: [Any] = []
        // Le « + » après la pastille qu'il suit et ses logos, comme à l'écran.
        let ajout = boutonAjout.visible ? accessibilite.ajout ?? ElementAjout(vue: self) : nil
        accessibilite.ajout = ajout
        let apres = boutonAjout.place.map { min($0.apres, accessibilite.contenus.count - 1) }
        // Les « + » gardés aussi, chacun après la pastille qu'il suit.
        var gardes: [Int: ElementAjout] = [:]
        var ajoutsGardes: [UInt64: ElementAjout] = [:]
        for bouton in plusGardes.visibles {
            guard let bureau = bouton.suivie, let rang = bouton.place?.apres else { continue }
            let element = accessibilite.ajoutsGardes[bureau] ?? ElementAjout(vue: self, garde: bureau)
            ajoutsGardes[bureau] = element
            gardes[min(rang, accessibilite.contenus.count - 1)] = element
        }
        accessibilite.ajoutsGardes = ajoutsGardes
        for (rang, contenu) in accessibilite.contenus.enumerated() {
            let pastille = accessibilite.pastilles[contenu.bureau] ?? ElementPastille(vue: self, bureau: contenu.bureau)
            pastilles[contenu.bureau] = pastille
            enfants.append(pastille)
            // Seulement les logos montrés : les autres fenêtres sont comptées dans le libellé (« +n »).
            for (fenetre, _) in calques(du: contenu.bureau)?.montrees ?? [] {
                let logo = accessibilite.logos[fenetre.id].flatMap { $0.bureau == contenu.bureau ? $0 : nil }
                    ?? ElementLogo(vue: self, bureau: contenu.bureau, fenetre: fenetre.id)
                logos[fenetre.id] = logo
                enfants.append(logo)
            }
            if rang == apres, let ajout {
                enfants.append(ajout)
            } else if let garde = gardes[rang] {
                enfants.append(garde)
            }
        }
        accessibilite.pastilles = pastilles
        accessibilite.logos = logos
        for (rang, enfant) in enfants.enumerated() {
            (enfant as? NSAccessibilityElement)?.setAccessibilityIndex(rang)
        }
        accessibilite.enfants = (accessibilite.generation, enfants)
        return enfants
    }

    /// Élément sous `point` (coordonnées de l'écran) : curseur VoiceOver qui suit la souris,
    /// Inspecteur d'accessibilité.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        // AppKit appelle le test de cible sur le fil principal, mais la méthode n'est pas isolée : le
        // résultat (`Any`, non `Sendable`) sort de `assumeIsolated` par cette variable.
        nonisolated(unsafe) var trouve: Any?
        MainActor.assumeIsolated {
            trouve = elementAccessible(a: point)
        }
        return trouve
    }

    /// Le point est ramené une fois dans la vue et comparé aux zones des clics (logos d'abord, par
    /// `fenetre(a:pastille:)` comme un clic, puis pastilles, puis « + ») ; les enfants déjà construits
    /// sont réutilisés.
    func elementAccessible(a pointEcran: NSPoint) -> Any {
        guard let window else { return self }
        let point = convert(window.convertPoint(fromScreen: pointEcran), from: nil)
        _ = accessibilityChildren()
        if let index = pastille(a: point), let id = fenetre(a: point, pastille: index),
           let logo = accessibilite.logos[id]
        {
            return logo
        }
        // Comme un clic : dans la bande, la pastille telle que la loupe la montre ; dessous, la pastille étendue
        // par la loupe (ou tenue sous les aperçus).
        let index = point.y >= 0 ? pastille(a: point) : nil
        if let index, index < accessibilite.contenus.count,
           let pastille = accessibilite.pastilles[accessibilite.contenus[index].bureau]
        {
            return pastille
        }
        if let ajout = accessibilite.ajout, zoneAccessibleAjout()?.contains(point) == true {
            return ajout
        }
        return accessibilite.ajoutsGardes.first { zoneAccessibleAjout(garde: $0.key)?.contains(point) == true }?.value
            ?? self
    }

    // MARK: Changements

    /// La disposition a été appliquée avec ces contenus.
    func contenusAccessibles(_ contenus: [ContenuPastille]) {
        accessibilite.contenus = contenus
        accessibilite.generation += 1
        signalerAccessibilite()
    }

    /// Le bureau affiché (retenu) a pu changer.
    func afficheAccessible(_ bureau: UInt64?) {
        guard accessibilite.affiche != bureau else { return }
        accessibilite.affiche = bureau
        signalerAccessibilite()
    }

    /// La barre se cache (app en plein écran sur ce bureau) : le client est prévenu que ses éléments
    /// disparaissent ; montrée de nouveau, sa disposition est signalée comme neuve (`layoutChanged`).
    func cacherAccessibilite() {
        guard accessibilite.demandee, !accessibilite.retiree, accessibilite.voiceOverActif() else { return }
        accessibilite.envoi?.cancel()
        accessibilite.envoi = nil
        accessibilite.dernier = nil
        accessibilite.poster(self, .uiElementDestroyed)
    }

    /// La barre s'en va (écran débranché, fenêtre recréée, barres masquées) : le client est prévenu,
    /// et plus rien ne part de cette vue.
    func retirerAccessibilite() {
        guard !accessibilite.retiree else { return }
        let prevenir = accessibilite.demandee && accessibilite.voiceOverActif()
        accessibilite.retiree = true
        accessibilite.envoi?.cancel()
        accessibilite.envoi = nil
        if prevenir {
            accessibilite.poster(self, .uiElementDestroyed)
        }
    }

    var etatAccessible: EtatAccessible {
        EtatAccessible(
            contenus: accessibilite.contenus,
            // À l'écran : la fenêtre qui s'agrandit autour de la rangée (`decaler`) ne change rien.
            zones: zonesPastilles.map(cadreEcranAccessible),
            ajoutVisible: boutonAjout.visible,
            gardes: plusGardes.visibles.compactMap(\.suivie),
            affiche: accessibilite.affiche
        )
    }

    /// Prévoit l'envoi des notifications à la fin de ce tour du fil principal : un seul pour tous
    /// les changements du tour. Rien si aucun client n'a lu la barre, si VoiceOver est éteint ou si la
    /// barre est retirée.
    private func signalerAccessibilite() {
        guard accessibilite.demandee, !accessibilite.retiree, accessibilite.envoi == nil,
              accessibilite.voiceOverActif()
        else {
            return
        }
        accessibilite.envoi = Task { [weak self] in
            guard let self else { return }
            accessibilite.envoi = nil
            envoyerAccessibilite()
        }
    }

    /// Compare à ce qui a été signalé : `layoutChanged` sur la barre, ou `titleChanged` (« affiché » est
    /// dans le libellé) et `valueChanged` sur l'ancienne et la nouvelle pastille affichée, ou rien.
    private func envoyerAccessibilite() {
        guard !accessibilite.retiree else { return }
        let etat = etatAccessible
        let changement = etat.changement(depuis: accessibilite.dernier)
        accessibilite.dernier = etat
        switch changement {
        case .disposition:
            accessibilite.poster(self, .layoutChanged)
        case let .affichage(bureaux):
            for bureau in bureaux {
                if let pastille = accessibilite.pastilles[bureau] {
                    accessibilite.poster(pastille, .titleChanged)
                    accessibilite.poster(pastille, .valueChanged)
                }
            }
        case nil:
            break
        }
    }

    // MARK: Textes

    private func contenuAccessible(_ bureau: UInt64) -> (index: Int, contenu: ContenuPastille)? {
        guard let index = accessibilite.contenus.firstIndex(where: { $0.bureau == bureau }) else { return nil }
        return (index, accessibilite.contenus[index])
    }

    private func fenetreAccessible(_ id: CGWindowID, bureau: UInt64) -> (contenu: ContenuPastille, fenetre: Fenetre)? {
        guard let (_, contenu) = contenuAccessible(bureau), let fenetre = contenu.fenetres.first(where: { $0.id == id })
        else {
            return nil
        }
        return (contenu, fenetre)
    }

    private func appsAccessibles(_ contenu: ContenuPastille) -> [String] {
        TextesAccessibilite.apps(contenu.etagere ? contenu.fenetres : contenu.vraiesFenetres, nom: accessibilite.nomApp)
    }

    func libelleAccessible(pastille bureau: UInt64) -> String? {
        guard let (_, contenu) = contenuAccessible(bureau) else { return nil }
        if contenu.etagere {
            return TextesAccessibilite.etagere(apps: appsAccessibles(contenu))
        }
        return TextesAccessibilite.pastille(
            numero: contenu.numero,
            ecran: contenu.ecranAutre == nil ? nil : contenu.numeroEcran,
            affiche: bureau == accessibilite.affiche,
            selectionne: accessibilite.selectionne(bureau, nil),
            fenetres: contenu.vraiesFenetres.count,
            apps: appsAccessibles(contenu)
        )
    }

    /// « Safari, <titre> », ou « Safari, fenêtre 1 sur 2 » sans titre : deux logos de la même app
    /// restent distincts.
    func libelleAccessible(logo id: CGWindowID, bureau: UInt64) -> String? {
        guard let (contenu, fenetre) = fenetreAccessible(id, bureau: bureau) else { return nil }
        if contenu.etagere {
            return TextesAccessibilite.appEtagere(accessibilite.nomApp(fenetre), eteinte: fenetre.pid == 0)
        }
        if contenu.placees[id] != nil {
            return TextesAccessibilite.placee(accessibilite.nomApp(fenetre))
        }
        let memeApp = contenu.fenetres.filter { $0.bundle == fenetre.bundle }
        return TextesAccessibilite.logo(
            app: accessibilite.nomApp(fenetre),
            titre: accessibilite.titre(fenetre),
            rang: (memeApp.firstIndex(of: fenetre) ?? 0) + 1,
            total: memeApp.count,
            selectionne: accessibilite.selectionne(bureau, id),
            groupe: accessibilite.groupe(id),
            reunies: contenu.reunies[id]?.count,
            secondaires: contenu.secondairesDuLogo(fenetre).count
        )
    }

    /// Fenêtres de la même app sur ce bureau ; rien pour une app sans fenêtre (étagère, icône placée), que son
    /// libellé dit déjà.
    func aideAccessible(logo id: CGWindowID, bureau: UInt64) -> String? {
        guard let (contenu, fenetre) = fenetreAccessible(id, bureau: bureau), !contenu.etagere,
              contenu.placees[id] == nil
        else {
            return nil
        }
        let nombre = TextesAccessibilite.nombreFenetres(contenu.toutesLesFenetres.count { $0.bundle == fenetre.bundle })
        // Un logo groupé : ce que fait le clic (tout le groupe, ou cette fenêtre si le groupe est devant).
        guard accessibilite.groupe(id) != nil else { return nombre }
        let aide = TextesAccessibilite.aideLogoGroupe
        return String(
            localized: "\(nombre). \(aide)",
            comment: "VoiceOver help of a grouped icon: window count of the app, then what a click does"
        )
    }

    // MARK: Cadres

    /// Rectangle de la vue en coordonnées de l'écran.
    private func cadreEcranAccessible(_ rectangle: CGRect) -> NSRect {
        guard window != nil else { return rectangle }
        return NSAccessibility.screenRect(fromView: self, rect: rectangle)
    }

    /// Zone sensible de la pastille (vue), sur toute la hauteur de la barre de menus ; pendant la loupe, telle
    /// qu'elle est montrée, partie descendue sous la bande comprise (comme le test de cible).
    func zoneAccessible(pastille bureau: UInt64) -> CGRect? {
        guard let (index, _) = contenuAccessible(bureau) else { return nil }
        let lues = loupeActive ? zonesVisees : zones
        guard index < lues.count else { return nil }
        let zone = lues[index]
        let bande = CGRect(x: zone.lowerBound, y: 0, width: zone.upperBound - zone.lowerBound, height: hauteurBarre)
        guard let calques = calques(du: bureau), calques.etendue != nil, let couche = contenu.layer else {
            return bande
        }
        return bande.union(couche.convert(calques.cadreForme, from: calques.fond))
    }

    func cadreAccessible(pastille bureau: UInt64) -> NSRect? {
        zoneAccessible(pastille: bureau).map(cadreEcranAccessible)
    }

    /// Logo (vue), avec la marge de la zone sensible d'un clic sur un logo : au repos, ou tel que la loupe le
    /// montre.
    func zoneAccessible(logo id: CGWindowID, bureau: UInt64) -> CGRect? {
        guard let calques = calques(du: bureau),
              let (_, repos) = calques.montrees.first(where: { $0.fenetre.id == id })
        else {
            return nil
        }
        let cadre = calques.etendue != nil ? calques.logos[id]?.frame ?? repos : repos
        let origine = CGPoint(
            x: cadreRangee.minX + calques.fond.frame.minX,
            y: cadreRangee.minY + calques.fond.frame.minY
        )
        return cadre.insetBy(dx: -1, dy: -2).offsetBy(dx: origine.x, dy: origine.y)
    }

    func cadreAccessible(logo id: CGWindowID, bureau: UInt64) -> NSRect? {
        zoneAccessible(logo: id, bureau: bureau).map(cadreEcranAccessible)
    }

    /// Zone du « + » (vue) à sa place d'arrivée, comme les pastilles : de la fin de la pastille qu'il suit au
    /// début de la suivante, ou au bord droit de la rangée (`BoutonAjout.zone` suit l'affichage pendant un
    /// glissement).
    /// `garde` : celle du « + » gardé qui suit ce bureau (`PlusGardes`).
    func zoneAccessibleAjout(garde: UInt64? = nil) -> CGRect? {
        let zones = zonesPastilles
        let bouton = garde.map { plusGardes.boutons[$0] } ?? boutonAjout
        guard let bouton, bouton.visible, let place = bouton.place,
              let suivie = zones[safe: min(place.apres, zones.count - 1)]
        else {
            return nil
        }
        let fin = zones[safe: place.apres + 1]?.minX ?? cadreRangee.maxX
        return CGRect(x: suivie.maxX, y: 0, width: max(0, fin - suivie.maxX), height: hauteurBarre)
    }

    func cadreAccessibleAjout(garde: UInt64? = nil) -> NSRect? {
        zoneAccessibleAjout(garde: garde).map(cadreEcranAccessible)
    }

    // MARK: Actions

    /// Appuyer sur une pastille : le chemin d'un clic sur la pastille (aller au bureau).
    func appuyerAccessible(pastille bureau: UInt64) -> Bool {
        guard let (index, _) = contenuAccessible(bureau), let clic else { return false }
        clic(index)
        return true
    }

    /// Appuyer sur un logo : la fenêtre au premier plan, sur son bureau (le chemin du menu « fenêtre »
    /// et du clic sur un logo du bureau affiché) ; sans branchement, le chemin du clic sur le logo.
    func appuyerAccessible(logo id: CGWindowID, bureau: UInt64) -> Bool {
        guard let (index, _) = contenuAccessible(bureau), fenetreAccessible(id, bureau: bureau) != nil else {
            return false
        }
        if let afficher = accessibilite.afficherFenetre {
            afficher(index, id)
        } else if let clicLogo {
            clicLogo(index, id)
        } else {
            return false
        }
        return true
    }

    /// Afficher le menu : celui du clic droit (pastille, ou logo si `fenetre`), placé au milieu de
    /// l'élément, ouvert après la réponse à VoiceOver (`differer`). Refusé si un menu est déjà ouvert
    /// ou demandé.
    func menuAccessible(pastille bureau: UInt64, fenetre: CGWindowID?) -> Bool {
        guard clicDroit != nil, !accessibilite.menuEnAttente, !accessibilite.menuOuvert(),
              contenuAccessible(bureau) != nil
        else {
            return false
        }
        accessibilite.menuEnAttente = true
        accessibilite.differer { [weak self] in
            self?.ouvrirMenuAccessible(bureau: bureau, fenetre: fenetre)
        }
        return true
    }

    private func ouvrirMenuAccessible(bureau: UInt64, fenetre: CGWindowID?) {
        accessibilite.menuEnAttente = false
        // Revérifié à l'ouverture : un menu a pu s'ouvrir, la barre partir, les pastilles changer
        // (retrouvées par leur bureau).
        guard !accessibilite.retiree, !accessibilite.menuOuvert(),
              let (index, _) = contenuAccessible(bureau),
              let zone = fenetre.flatMap({ zoneAccessible(logo: $0, bureau: bureau) })
              ?? zoneAccessible(pastille: bureau),
              let panel = window as? BarrePanel,
              let evenement = BarresController.evenementClicDroit(
                  NSPoint(x: zone.midX, y: min(zone.midY, hauteurBarre)),
                  panel: panel
              )
        else {
            return
        }
        clicDroit?(index, fenetre, evenement)
    }

    /// Appuyer sur « + » : le chemin d'un clic sur le bouton (créer un bureau), celui de la barre ou un gardé.
    func appuyerAccessibleAjout(garde: UInt64? = nil) -> Bool {
        let bouton = garde.map { plusGardes.boutons[$0] } ?? boutonAjout
        guard let bouton, bouton.visible, let clic = bouton.clic else { return false }
        clic()
        return true
    }
}
