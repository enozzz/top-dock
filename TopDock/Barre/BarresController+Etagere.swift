import AppKit

extension ContenuPastille {
    /// Bureau fictif de l'étagère des apps sans fenêtre (`etagere` vrai), au bout de la rangée.
    static let bureauEtagere = UInt64.max
    /// Numéros fictifs des icônes de l'étagère (au-delà de ceux de macOS) : une par app.
    static let premierIdEtagere: CGWindowID = 0xF000_0000

    /// Numéro fictif stable d'une app de l'étagère (FNV-1a de son identifiant) : son calque garde son
    /// icône quand l'étagère change.
    static func idEtagere(_ bundle: String) -> CGWindowID {
        var empreinte: UInt32 = 2_166_136_261
        for octet in bundle.utf8 {
            empreinte = (empreinte ^ UInt32(octet)) &* 16_777_619
        }
        return premierIdEtagere | (empreinte & 0x0FFF_FFFF)
    }
}

// MARK: - Étagère des apps sans fenêtre

/// Réglage « Apps sans fenêtre » : les apps lancées qui n'ont aucune fenêtre (et, avec « apps gardées »,
/// celles que l'on garde, même éteintes) dans une étagère au bout de la barre de chaque écran, après un
/// séparateur fin. Ouverte sans fenêtre : icône atténuée avec un point dessous ; éteinte : icône en gris.
/// Une app gardée qui a des fenêtres apparaît dans sa pastille, pas dans l'étagère. Le Finder n'y est
/// que s'il est gardé (il tourne toujours, son bureau n'est pas une fenêtre). Un clic fait comme le
/// Dock : il lance l'app ou la rouvre, sans fenêtre elle en montre une. Dans l'ordre d'importance, en dernier par
/// défaut : elle cède la place avant tout.
extension BarresController {
    static let finder = "com.apple.finder"

    /// Démarre ou arrête le suivi des apps lancées selon le réglage ; arrêté quand les barres sont masquées.
    func suivreAppsOuvertes() {
        guard let source = dependances.appsOuvertes else { return }
        let placees = !(dependances.apps?.placees.isEmpty ?? true)
        guard actif, quelquePart({ $0.logosAffiches && ($0.appsSansFenetre != .non || placees) }) else {
            source.changement = nil
            source.arreter()
            return
        }
        source.changement = { [weak self] in self?.rafraichir(deFond: true) }
        source.demarrer()
    }

    /// L'étagère, ou `nil` si elle est coupée ou vide : les apps gardées d'abord (dans l'ordre où elles
    /// ont été gardées), puis les autres apps ouvertes sans fenêtre, dans l'ordre de leur lancement.
    func contenuEtagere(ecran: String? = nil) -> ContenuPastille? {
        let propres = ecran.map { reglages(de: $0) } ?? reglages
        guard propres.logosAffiches, propres.appsSansFenetre != .non, let source = dependances.appsOuvertes,
              etagereMontree(ecran: ecran)
        else {
            return nil
        }
        let avecFenetre = Set(dependances.index.fenetresParBureau.values.flatMap { $0.map(\.bundle) })
        let ouvertes = Dictionary(source.apps.map { ($0.bundle, $0.pid) }) { premier, _ in premier }
        let gardees = propres.appsSansFenetre == .ouvertesEtGardees ? gardeesSansBureauMontrees : []
        var vues = Set<String>()
        // « Garder leur place même ouvertes » : une app gardée dont les fenêtres sont toutes dans la portée
        // réglée reste dans l'étagère.
        let restent = Set(gardees.filter { gardeeResteOuverte($0, ecran: ecran) })
        let bundles = (gardees + source.apps.map(\.bundle).filter { $0 != Self.finder })
            .filter { (!avecFenetre.contains($0) || restent.contains($0)) && vues.insert($0).inserted }
        guard !bundles.isEmpty else { return nil }
        let rangees = reglages.ordreLogos == .personnalise
            ? OrdreApps.trier(bundles.map { Fenetre(id: 0, pid: 0, bundle: $0) }, ordre: dependances.apps?.ordre ?? [])
            .map(\.bundle)
            : bundles
        let fenetres = rangees.map { bundle in
            Fenetre(id: ContenuPastille.idEtagere(bundle), pid: ouvertes[bundle] ?? 0, bundle: bundle)
        }
        return ContenuPastille(bureau: ContenuPastille.bureauEtagere, numero: 0, fenetres: fenetres, etagere: true)
    }

    /// Les pastilles et l'étagère au bout, si elle tient (sinon les pastilles seules). Placée avant un
    /// autre élément dans l'ordre d'importance, sa place entière est réservée d'abord, si cela se peut.
    func avecEtagere(
        _ contenus: [ContenuPastille],
        disposition: DispositionBarre,
        place: PlaceBarre,
        ecran identifiant: String
    ) -> ([ContenuPastille], DispositionBarre) {
        // Étagère unifiée : sur l'écran principal seul.
        let ici = reglages.porteeEtagere == .parEcran || ecranPrincipal == nil || ecranPrincipal == identifiant
        guard ici, let etagere = contenuEtagere(ecran: identifiant) else { return (contenus, disposition) }
        let parametres = parametresMiseEnPage(de: identifiant)
        let nombre = etagere.fenetres.count
        let logos = contenus.map(\.fenetres.count)
        // Sa place entière réservée d'abord (étagère plus importante, ou qui ne peut ni passer en « +n » ni
        // se cacher), si les pastilles tiennent encore.
        let reservee: () -> DispositionBarre? = {
            let reduite = place.reservant(parametres.largeurEtagereVoulue(nombre) + parametres.ecartPastilles)
            return parametres.disposer(logos: logos, place: reduite)
                .flatMap { parametres.ajouterEtagere($0, logos: nombre, place: place) }
        }
        if reglages(de: identifiant).etagerePrioritaire, let avec = reservee() {
            return (contenus + [etagere], avec)
        }
        let avec = parametres.besoinsReels(
            logos,
            etagere: nombre,
            disposition: disposition,
            place: place
        )
        // « Peut passer en +n » coupé : une étagère qui n'est pas entière ne compte pas.
        let acceptee = avec.flatMap { $0.pastilles.last?.logos.reste == 0 || reglages.etagerePlusN ? $0 : nil }
        if let acceptee {
            return (contenus + [etagere], acceptee)
        }
        // « Peut se cacher » coupé : sa place est prise sur les pastilles ; s'il n'y en a pas assez, elle
        // reste en « +n » plutôt que de disparaître.
        if !reglages.etagereSeCache, let gardee = reservee() ?? avec {
            return (contenus + [etagere], gardee)
        }
        return (contenus, disposition)
    }

    /// Clic sur une icône de l'étagère : comme dans le Dock, l'app est lancée ou rouverte.
    func ouvrirDepuisEtagere(_ fenetre: Fenetre) {
        viderSelection(redisposer: false)
        fermerApercus()
        // La fenêtre naît sur le bureau montré : on y reste, comme après un clic sur sa pastille.
        if let montre = survol, montre.bascule {
            survol?.origine = montre.vu
            retenir(montre.vu, ecran: montre.ecran)
        }
        attendreOuverture(de: fenetre.bundle)
        dependances.appsOuvertes?.rouvrir(fenetre.bundle)
    }

    /// Menu du clic droit sur l'étagère : ouvrir l'app, la quitter si elle est ouverte, la garder ou ne plus la
    /// garder.
    func menuEtagere(_ contenu: ContenuPastille, fenetre id: CGWindowID?, identifiant: String) -> NSMenu {
        let menu = NSMenu()
        guard let fenetre = id.flatMap({ id in contenu.fenetres.first { $0.id == id } }) else {
            menu.addItem(.sectionHeader(title: String(localized: "Apps sans fenêtre")))
            return menu
        }
        let nom = nomEtagere(fenetre)
        menu.addItem(.sectionHeader(title: nom))
        let ouvrir = String(localized: "Ouvrir \(nom)", comment: "Shelf menu: open the app; app name")
        menus.ajouter(menu, ouvrir) { [weak self] in
            self?.ouvrirDepuisEtagere(fenetre)
        }
        // À part de l'ouverture, comme dans le menu d'une icône. Le processus relu à l'ouverture du menu : la barre
        // n'est pas redisposée tant que la souris y est, et l'app a pu être lancée ou quittée depuis.
        menu.addItem(.separator())
        if let pid = dependances.appsOuvertes?.pid(de: fenetre.bundle) {
            menus.ajouterQuitter(menu, fenetre: Fenetre(id: fenetre.id, pid: pid, bundle: fenetre.bundle))
        }
        MenusContextuels.nettoyerSeparateurs(menu)
        ajouterAppGardee(menu, bundle: fenetre.bundle, identifiant: identifiant, groupe: nil)
        return menu
    }

    /// Nom d'une app de l'étagère : celui du processus, ou du paquet si elle est éteinte.
    func nomEtagere(_ fenetre: Fenetre) -> String {
        nomApp(fenetre)
    }

    /// Ligne de `--diagnostic` : `Étagère <écran> : x … l … ; apps <bundle> (ouverte | éteinte), …`.
    func lignesEtagere() -> [String] {
        barres.keys.sorted().compactMap { identifiant -> String? in
            guard let barre = barres[identifiant], barre.visible,
                  let rang = barre.contenus.firstIndex(where: \.etagere),
                  let zone = barre.panel.vue.zonesPastilles[safe: rang]
            else {
                return nil
            }
            let origine = origineHaut(barre)
            let apps = barre.contenus[rang].fenetres
                .map { "\($0.bundle) (\($0.pid == 0 ? "éteinte" : "ouverte"))" }.joined(separator: ", ")
            let montrees = barre.disposition?.pastilles[safe: rang]?.logos
            let reste = montrees.map { $0.reste > 0 ? " ; +\($0.reste)" : "" } ?? ""
            return String(
                format: "Étagère \(identifiant) : x %.1f l %.1f ; apps ",
                zone.minX + origine.x,
                zone.width
            ) + apps + reste
        }
    }
}

private extension ParametresMiseEnPage {
    /// L'étagère selon les besoins réels : entière à côté des pastilles si elle tient ; sinon entière avec
    /// des pastilles réduites à leur contenu (leur vide cède) ; sinon dans ce qui reste à côté des pastilles
    /// resserrées sur leur contenu (icônes chevauchées, puis « +n »). `nil` : pas même la place du « +n ».
    func besoinsReels(
        _ logos: [Int],
        etagere nombre: Int,
        disposition: DispositionBarre,
        place: PlaceBarre
    ) -> DispositionBarre? {
        let entiere = largeurEtagereVoulue(nombre)
        if let avec = ajouterEtagere(disposition, logos: nombre, place: place),
           avec.pastilles.last.map({ $0.largeur >= entiere }) == true
        {
            return avec
        }
        let reduite = place.reservant(entiere + ecartPastilles)
        if let base = disposer(logos: logos, place: reduite),
           couvreLeContenu(base, logos: logos),
           let avec = ajouterEtagere(base, logos: nombre, place: place)
        {
            return avec
        }
        let resserree = sansConfort(disposition, logos: logos, place: place)
        return ajouterEtagere(resserree, logos: nombre, place: place)
    }
}
