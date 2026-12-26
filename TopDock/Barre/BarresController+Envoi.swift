import AppKit

// MARK: - Envoi de fenêtres sur un autre bureau

/// Un logo, un groupe ou une sélection lâchés sur la pastille d'un autre bureau, ou « Déplacer vers » du
/// clic droit : leurs fenêtres partent sur ce bureau (`DeplacementFenetres`), l'écran reste sur le bureau
/// affiché. Seulement d'un bureau numéroté vers un autre ; ni cible ni menu là où macOS ne le permet pas.
/// Une fenêtre groupée qui part sans tout son groupe en sort aussitôt ; un groupe envoyé en entier le
/// suit (`BureauxGroupes`). Une fenêtre envoyée quitte sa pastille dès son arrivée, sans attendre que la
/// souris quitte la barre : c'est une action de la barre (`geste.envoyees`).
extension BarresController {
    /// L'envoi est possible sur ce macOS.
    var envoiDisponible: Bool {
        dependances.deplacement?.disponible == true
    }

    /// Ligne de `--diagnostic` : « Envoi vers un autre bureau : disponible | INDISPONIBLE (raison) » ;
    /// `nil` sans adaptateur.
    var ligneEnvoi: String? {
        guard let deplacement = dependances.deplacement else { return nil }
        let etat = deplacement.indisponibilite.map { "INDISPONIBLE (\($0))" } ?? "disponible"
        return "Envoi vers un autre bureau : \(etat)"
    }

    /// Celles des fenêtres que macOS peut changer de bureau, d'après l'index : sur un seul bureau
    /// numéroté, ni réduites, ni sur « Tous les bureaux », ni en plein écran.
    func envoyables(_ ids: [CGWindowID]) -> [CGWindowID] {
        let ordinaires = Set(dependances.espaces.lire().flatMap(\.numerotes).map(\.id))
        var bureaux: [CGWindowID: Int] = [:]
        for (bureau, fenetres) in dependances.index.fenetresParBureau where ordinaires.contains(bureau) {
            for fenetre in fenetres {
                bureaux[fenetre.id, default: 0] += 1
            }
        }
        let reduites = Set(dependances.index.fenetresReduites.values.joined().map(\.id))
        return ids.filter { bureaux[$0] == 1 && !reduites.contains($0) }
    }

    /// Les fenêtres qu'un dépôt sur une autre pastille enverrait : le groupe emporté ou la sélection, sinon
    /// celles du logo (son app avec ⌥) ; seulement les envoyables.
    func aEnvoyer(_ prise: PriseGeste) -> [CGWindowID] {
        guard case let .logo(ecran, _, bureau, fenetre) = prise else { return [] }
        let emportees = localiserEmportees(prise)?.map(\.fenetre.id)
        let ids = emportees.flatMap { $0.isEmpty ? nil : $0 } ?? fenetresPrises(fenetre, ecran: ecran, bureau: bureau)
            .map(\.id)
        return envoyables(ids)
    }

    // MARK: Pendant le geste

    /// La pastille d'un autre bureau sous la souris, une fois partie de l'appui (comme toute cible).
    func bureauVise(_ point: CGPoint, geometrie: GeometrieGeste) -> GeometrieGeste.ZoneBureau? {
        guard let depart = geste.depart, hypot(point.x - depart.x, point.y - depart.y) >= EtatGeste.deplacementClic
        else {
            return nil
        }
        return geometrie.bureau(sous: point)
    }

    /// La pastille visée par `cible` grandit et prend la teinte du survol ; la précédente revient.
    func viserPastille(_ cible: CibleDepot) {
        let visee: (barre: String, bureau: UInt64)? = if case let .bureau(barre, bureau) = cible {
            (barre, bureau)
        } else {
            nil
        }
        let avant = geste.pastilleVisee
        guard visee?.barre != avant?.barre || visee?.bureau != avant?.bureau else { return }
        geste.pastilleVisee = visee
        let reduites = animationsReduites
        if let avant {
            barres[avant.barre]?.panel.vue.agrandirPourGlissement(
                bureau: avant.bureau,
                false,
                animationsReduites: reduites
            )
        }
        if let visee {
            barres[visee.barre]?.panel.vue.agrandirPourGlissement(
                bureau: visee.bureau,
                true,
                animationsReduites: reduites
            )
        }
        let espaces = dependances.espaces.lire()
        for identifiant in Set([avant?.barre, visee?.barre].compactMap(\.self)) {
            colorer(identifiant, espaces: espaces, anime: true)
        }
    }

    /// « Déplacer vers Bureau 3 » (une fenêtre), « Déplacer Travail vers Bureau 3 » (un groupe emporté),
    /// « Déplacer 3 fenêtres vers Bureau 3 » ; « Écran 2 · Bureau 1 » pour un bureau d'un autre écran.
    func etiquetteEnvoi(_ prise: PriseGeste, vers bureau: UInt64) -> String {
        let lieu = lieu(de: bureau, ecranAction: prise.ecran)
        if !priseDansSelection(prise), let groupe = groupeEmporte(prise), !groupe.nom.isEmpty {
            return Self.texteDeplacerGroupe(groupe.nom, vers: lieu)
        }
        let nombre = aEnvoyer(prise).count
        return nombre > 1 ? Self.texteDeplacerFenetres(nombre, vers: lieu) : Self.texteDeplacerVers(lieu)
    }

    nonisolated static func texteDeplacerVers(_ lieu: String) -> String {
        String(localized: "Déplacer vers \(lieu)", comment: "Drop caption: send the dragged window to a desktop")
    }

    nonisolated static func texteDeplacerGroupe(_ nom: String, vers lieu: String) -> String {
        String(
            localized: "Déplacer \(nom) vers \(lieu)",
            comment: "Drop caption: send the dragged group (its name) to a desktop (Bureau 3)"
        )
    }

    nonisolated static func texteDeplacerFenetres(_ nombre: Int, vers lieu: String) -> String {
        String(
            localized: "Déplacer \(nombre) fenêtres vers \(lieu)",
            comment: "Drop caption: send the dragged windows to a desktop (Bureau 3); plural variations"
        )
    }

    /// « Bureau 3 », ou « Écran 2 · Bureau 1 » quand le bureau est sur un autre écran que celui de l'action
    /// (`ecranAction`, la barre du geste ou du menu).
    func lieu(de bureau: UInt64, ecranAction: String) -> String {
        let espaces = dependances.espaces.lire()
        guard let ecran = espaces.first(where: { $0.numerotes.contains { $0.id == bureau } }),
              let rang = ecran.numerotes.firstIndex(where: { $0.id == bureau })
        else {
            return Self.libelleAilleurs(bureau: 0, ecran: nil)
        }
        let autreEcran = espaces.count > 1 && ecranAction != ecran.identifiant
        let numeroEcran = dependances.ecrans.ecrans.firstIndex { $0.identifiant == ecran.identifiant }.map { $0 + 1 }
        return Self.libelleAilleurs(bureau: rang + 1, ecran: autreEcran ? numeroEcran : nil)
    }

    /// Une autre barre que celle du geste redisposée (fenêtre fermée) : les zones de ses pastilles sont
    /// relues, et sa pastille visée ne l'est plus.
    func actualiserZonesBureaux(ecran identifiant: String) {
        guard let prise = geste.prise, prise.ecran != identifiant, let geometrie = geste.geometrie,
              !geometrie.bureaux.isEmpty
        else {
            return
        }
        geste.geometrie?.bureaux = zonesBureaux(
            depuis: prise.bureau,
            ecran: prise.ecran,
            pastille: geometrie.pastille,
            cibles: geometrie.cibles
        )
        if case let .bureau(barre, _) = geste.cible, barre == identifiant {
            geste.cible = .aucune
            montrer(.aucune, prise: prise)
        }
    }

    // MARK: Dépôt

    /// Lâché sur la pastille d'un autre bureau : le fantôme s'y pose et disparaît, l'objet reste caché à sa
    /// place jusqu'à la fin de l'envoi, puis quitte sa pastille (il n'y revient que si ses fenêtres n'ont
    /// pas pu partir).
    func deposerSurBureau(_ prise: PriseGeste, fenetre: Fenetre, vers visee: (barre: String, bureau: UInt64)) {
        guard case let .logo(ecran, _, _, _) = prise else { return }
        let (barre, bureau) = visee
        let ids = aEnvoyer(prise)
        if priseDansSelection(prise) {
            viderSelection(redisposer: false)
        }
        // Cibles refermées d'abord : la pastille d'origine reprend sa largeur et ses voisines leur place,
        // celle que le fantôme vise.
        fermerCibles()
        // Sans la pastille visée (barre redisposée), le fantôme revient à la place de l'objet.
        let arrivee = cadreArrivee(prise, barre: barre, bureau: bureau) ?? cadreHaut(de: prise)
        let reduites = animationsReduites
        terminerDepot(prise) { fantome in
            sortir(fantome) { fantome, fin in
                guard let arrivee else {
                    fin()
                    return
                }
                fantome.rejoindre(arrivee, reduites: reduites, fondu: true, fin: fin)
            }
        }
        envoyerFenetres(ids, vers: bureau, ecran: ecran, prise: prise)
        // La souris lâchée sous la barre : le survol éventuel finit, comme après un dépôt ailleurs.
        if survol != nil, !sourisSurUneBarre() {
            sortir()
        }
    }

    /// Place où le fantôme se pose : centré sur la pastille visée, à la taille de l'objet (coordonnées du
    /// haut).
    private func cadreArrivee(_ prise: PriseGeste, barre identifiant: String, bureau: UInt64) -> CGRect? {
        guard let barre = barres[identifiant], let pastille = barre.panel.vue.cadrePastille(bureau: bureau) else {
            return nil
        }
        let origine = origineHaut(barre)
        let centre = CGPoint(x: pastille.midX + origine.x, y: pastille.midY + origine.y)
        let taille = cadreHaut(de: prise)?.size ?? CGSize(width: pastille.height, height: pastille.height)
        return CGRect(
            x: centre.x - taille.width / 2,
            y: centre.y - taille.height / 2,
            width: taille.width,
            height: taille.height
        )
    }

    // MARK: Envoi

    /// Envoie les fenêtres sur `bureau` (dépôt ou menu) : opération exclusive, courte (une demi-seconde au
    /// plus), qu'Échap n'arrête pas ; VoiceOver dit le résultat, la bulle un échec. `ecran` : la barre de
    /// l'action ; `prise` : l'objet lâché, caché jusqu'à la fin.
    func envoyerFenetres(_ ids: [CGWindowID], vers bureau: UInt64, ecran: String, prise: PriseGeste? = nil) {
        guard let deplacement = dependances.deplacement, deplacement.disponible, !ids.isEmpty else {
            finOperation(nil)
            return
        }
        annulerFermetures(Set(ids))
        let lieu = lieu(de: bureau, ecranAction: ecran)
        let sortantes = sortantesDeLeurGroupe(ids)
        let departs = Dictionary(ids.compactMap { id in fenetreEtBureau(id).map { (id, $0) } }) { premier, _ in
            premier
        }
        noter(.operation, "envoi de \(ids.count) fenêtre(s) vers le bureau \(bureau) lancé depuis \(ecran)")
        journalDepot.lancer(
            "envoi vers le bureau \(bureau) lancé",
            horsDepot: "envoi vers le bureau \(bureau) lancé hors d'un dépôt (menu)"
        )
        geste.ecranOperation = ecran
        geste.messageArret = nil
        geste.operation = Task { [weak self] in
            let bilan = await deplacement.deplacer(ids, vers: bureau)
            guard let self else { return }
            noter(.operation, Self.texte(bilan))
            let parties = bilan.deplacees.filter { sortantes.contains($0) }
            if !parties.isEmpty, let groupes = dependances.groupes {
                groupesBarres.ecranDepot = ecran
                for id in parties {
                    groupes.noterDepot(id, sur: bureau)
                }
            }
            noterArrivees(bilan.deplacees, vers: bureau, departs: departs, prise: prise)
            noterAAjuster(bilan.deplacees, vers: bureau, departs: departs)
            finOperation(Self.messageEnvoi(bilan, lieu: lieu))
        }
    }

    /// Les fenêtres arrivées quittent aussitôt leur pastille de départ (souris sur la barre ou survol
    /// compris) et sont montrées sur leur bureau d'arrivée jusqu'à ce que l'index les y voie. L'objet lâché
    /// dont tout est parti reste caché : ses logos s'en vont sans réapparaître.
    private func noterArrivees(
        _ arrivees: [CGWindowID],
        vers bureau: UInt64,
        departs: [CGWindowID: (fenetre: Fenetre, bureau: UInt64)],
        prise: PriseGeste?
    ) {
        let maintenant = horloge()
        for id in arrivees {
            guard let depart = departs[id] else { continue }
            // Renvoyée sur le bureau où l'index la voit encore : plus rien à corriger.
            geste.envoyees[id] = depart.bureau == bureau ? nil : FenetreEnvoyee(
                fenetre: depart.fenetre,
                depart: depart.bureau,
                arrivee: bureau,
                date: maintenant
            )
        }
        if !geste.envoyees.isEmpty {
            // Un index qui ne bouge plus n'envoie aucun événement : relire une fois la correction échue.
            apres(.seconds(Self.dureeEnvoiCorrige)) { [weak self] in self?.rafraichir(deFond: true) }
        }
        if let prise, prise == geste.prisePrecedente, let fenetre = prise.fenetre {
            let logos = [fenetre.id] + (geste.compagnons[fenetre.id] ?? [])
            if Set(logos).isSubset(of: arrivees) {
                geste.prisePrecedente = nil
                geste.compagnons[fenetre.id] = nil
            }
        }
        retirerLogosFermes()
    }

    /// La fenêtre et son bureau dans l'index (le premier qui la montre).
    func fenetreEtBureau(_ id: CGWindowID) -> (fenetre: Fenetre, bureau: UInt64)? {
        for (bureau, fenetres) in dependances.index.fenetresParBureau {
            if let fenetre = fenetres.first(where: { $0.id == id }) {
                return (fenetre, bureau)
            }
        }
        return nil
    }

    /// Les envois que l'index montre arrivés (ou partis ailleurs, ou fermés) sont oubliés : seul compte
    /// celui qui la montre encore sur son bureau de départ, et pas au-delà de `dureeEnvoiCorrige` (une
    /// fenêtre que macOS remettrait sur son bureau resterait sinon montrée ailleurs).
    func oublierEnvoisArrives() {
        guard !geste.envoyees.isEmpty else { return }
        let index = dependances.index
        let maintenant = horloge()
        geste.envoyees = geste.envoyees.filter { id, envoi in
            maintenant.timeIntervalSince(envoi.date) < Self.dureeEnvoiCorrige
                && index.fenetresParBureau[envoi.depart]?.contains { $0.id == id } == true
        }
    }

    /// L'index relit les fenêtres quelques millisecondes après un envoi : bien au-delà, il a raison.
    static let dureeEnvoiCorrige: TimeInterval = 3

    /// Les fenêtres d'un bureau, corrigées des envois que l'index n'a pas encore vus : celles parties en
    /// sont retirées, celles arrivées y sont ajoutées en tête (les plus récemment utilisées).
    func avecEnvois(_ fenetres: [Fenetre], bureau: UInt64) -> [Fenetre] {
        guard !geste.envoyees.isEmpty else { return fenetres }
        let restees = fenetres.filter { geste.envoyees[$0.id] == nil }
        let arrivees = geste.envoyees.values.filter { $0.arrivee == bureau }.map(\.fenetre)
            .sorted { $0.id < $1.id }
        return arrivees + restees
    }

    /// Fenêtres groupées dont le groupe ne part pas tout entier : elles en sortent dès leur arrivée. Les
    /// fenêtres du groupe que macOS ne peut pas envoyer (réduites, masquées, en plein écran) ne retiennent
    /// pas le groupe : il part avec les autres, et elles y restent.
    func sortantesDeLeurGroupe(_ ids: [CGWindowID]) -> Set<CGWindowID> {
        let envoyees = Set(ids)
        return envoyees.filter { id in
            guard let groupe = etatGroupes.groupe(de: id) else { return false }
            return !Set(envoyables(groupe.ids)).isSubset(of: envoyees)
        }
    }

    /// VoiceOver : « 2 fenêtres déplacées vers Bureau 3 » ; bulle : « 1 fenêtre n'a pas pu changer de
    /// bureau », ou ce que faire quand macOS refuse l'envoi. Rien quand tout était déjà sur ce bureau ni
    /// quand l'attente a été interrompue.
    nonisolated static func messageEnvoi(_ bilan: BilanDeplacement, lieu: String) -> Message? {
        if bilan.coupe {
            return Message(texte: texteEnvoiRefuse, bulle: true)
        }
        if bilan.restees > 0 {
            return Message(
                texte: String(
                    localized: "\(bilan.restees) fenêtres n'ont pas pu changer de bureau",
                    comment: "Bubble: windows that could not be sent to another desktop; plural variations"
                ),
                bulle: true
            )
        }
        guard !bilan.deplacees.isEmpty else { return nil }
        return Message(texte: String(
            localized: "\(bilan.deplacees.count) fenêtres déplacées vers \(lieu)",
            comment: "VoiceOver: windows sent to a desktop; count, then the desktop (Bureau 3)"
        ))
    }

    nonisolated static let texteEnvoiRefuse = String(
        localized: "macOS refuse cet envoi. Glissez la fenêtre elle-même sur une pastille.",
        comment: "Bubble: macOS ignores requests to send windows to another desktop; drag the real window instead"
    )

    /// Ligne du journal d'activité : des nombres seulement.
    nonisolated static func texte(_ bilan: BilanDeplacement) -> String {
        "envoi : \(bilan.deplacees.count) déplacée(s), \(bilan.dejaLa.count) déjà là, "
            + "\(bilan.ecartees.count) écartée(s), \(bilan.echouees.count) échouée(s)"
            + (bilan.enRoute.isEmpty ? "" : ", \(bilan.enRoute.count) en route (attente interrompue)")
            + (bilan.coupe ? " ; envoi coupé : demandes sans effet" : "")
    }

    // MARK: Menus

    /// « Déplacer vers ▸ » : chaque bureau numéroté (sous le nom de son écran s'il y en a plusieurs) ; celui
    /// où sont déjà toutes les fenêtres est coché et grisé. `nil` sans envoi possible ou sans fenêtre ;
    /// grisé, avec la raison, si aucune ne peut partir (réduite, en plein écran, sur tous les bureaux).
    /// `selection` : les fenêtres de la sélection, vidée quand l'envoi part.
    func elementDeplacerVers(
        _ tous: [CGWindowID],
        titre: String,
        ecran identifiant: String,
        selection deLaSelection: Bool = false
    ) -> NSMenuItem? {
        guard envoiDisponible, !tous.isEmpty else { return nil }
        let ids = envoyables(tous)
        guard !ids.isEmpty else {
            let element = NSMenuItem(title: titre, action: nil, keyEquivalent: "")
            element.isEnabled = false
            element.toolTip = Self.texteNonEnvoyable
            return element
        }
        let espaces = dependances.espaces.lire()
        // Le bureau où la barre les montre : celui d'arrivée d'un envoi que l'index n'a pas encore vu.
        let departs = Set(ids.compactMap { geste.envoyees[$0]?.arrivee ?? fenetreEtBureau($0)?.bureau })
        let ici = departs.count == 1 ? departs.first : nil
        let sousMenu = NSMenu(title: titre)
        sousMenu.autoenablesItems = false
        let ecrans = dependances.ecrans.ecrans.enumerated().compactMap { rang, ecran -> (Int, BureauxEcran)? in
            espaces.first { $0.identifiant == ecran.identifiant }.map { (rang + 1, $0) }
        }
        let listes = ecrans.isEmpty ? espaces.map { (0, $0) } : ecrans
        let raison = operationExclusive ? Self.autreOperation : nil
        for (numeroEcran, bureaux) in listes where !bureaux.numerotes.isEmpty {
            if listes.count > 1 {
                sousMenu.addItem(.sectionHeader(title: String(
                    localized: "Écran \(numeroEcran)",
                    comment: "Menu section: display number"
                )))
            }
            for (rang, bureau) in bureaux.numerotes.enumerated() {
                let destination = bureau.id
                let element = ElementMenuBureaux(String(
                    localized: "Bureau \(rang + 1)",
                    comment: "Menu section: desktop number"
                )) { [weak self] in
                    guard let self, !refuserPendantOperation() else { return }
                    if deLaSelection {
                        viderSelection(redisposer: false)
                    }
                    noter(.menu, "déplacer \(ids.count) fenêtre(s) vers le bureau \(destination)")
                    envoyerFenetres(ids, vers: destination, ecran: identifiant)
                }
                element.state = destination == ici ? .on : .off
                element.isEnabled = destination != ici && raison == nil
                element.toolTip = raison
                sousMenu.addItem(element)
            }
        }
        guard !sousMenu.items.isEmpty else { return nil }
        let element = NSMenuItem(title: titre, action: nil, keyEquivalent: "")
        element.submenu = sousMenu
        return element
    }

    static let texteDeplacerVersMenu = String(
        localized: "Déplacer vers",
        comment: "Menu: submenu listing the desktops where the window can be sent"
    )
    static let texteDeplacerFenetreVers = String(
        localized: "Déplacer la fenêtre vers",
        comment: "Menu: submenu listing the desktops where this window of a group can be sent (it leaves its group)"
    )
    static let texteNonEnvoyable = String(
        localized: "Fenêtre réduite, en plein écran ou sur tous les bureaux",
        comment: "Menu tooltip: why the window cannot be sent to another desktop"
    )
    static let texteDeplacerGroupeVers = String(
        localized: "Déplacer le groupe vers",
        comment: "Menu: submenu listing the desktops where the whole group can be sent"
    )

    static func texteDeplacerFenetresVers(_ nombre: Int) -> String {
        String(
            localized: "Déplacer \(nombre) fenêtres vers",
            comment: "Menu: submenu listing the desktops where the selected windows can be sent; plural variations"
        )
    }
}

/// Une fenêtre envoyée sur un autre bureau par la barre, que l'index montre encore sur son bureau de départ.
struct FenetreEnvoyee: Equatable {
    let fenetre: Fenetre
    /// Le bureau où l'index la voit encore.
    let depart: UInt64
    let arrivee: UInt64
    /// Arrivée confirmée à cet instant.
    let date: Date
}
