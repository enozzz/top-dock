import AppKit

/// État d'un glissement de fenêtre sur les barres (gardé par `BarresController`).
struct GlissementFenetre {
    var decideur = DecideurGlissement()
    /// Rappel du décideur quand une bascule attend son délai, et son heure.
    var echeance: Task<Void, Never>?
    var heureEcheance: Date?
    /// Bureau vers lequel on bascule pas à pas (jusqu'à l'arrivée ou l'abandon).
    var enRoute: DecideurGlissement.Cible?
    /// Raccourcis des bureaux utilisables, lus au début du glissement (sinon rien n'est fait).
    var disponible = true
    /// Pastille agrandie, et pastille marquée « en route » (écran, bureau).
    var agrandie: (ecran: String, bureau: UInt64)?
    var marquee: (ecran: String, bureau: UInt64)?
    /// Les bureaux vides cachés sont montrés : leur pastille est le seul moyen d'y mettre une fenêtre.
    var videsRevenus = false
    /// Dernier bureau atteint pendant ce glissement (la fenêtre y est emportée) : au relâchement, ses
    /// groupes l'apprennent (`ServiceGroupes.noterDepot`).
    var atteint: (ecran: String, bureau: UInt64)?
    /// Annonce VoiceOver (remplacée dans les tests).
    var annoncer: @MainActor (String) -> Void = { texte in
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: texte, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    /// Dernières bandes transmises à l'écoute (rien n'est renvoyé si elles n'ont pas changé).
    var bandesPubliees: [CGRect]?
    /// Bouton gauche enfoncé (remplacé dans les tests) : un glissement dont on n'a pas vu le
    /// relâchement (écoute coupée en route) se termine dès qu'on le constate.
    var boutonEnfonce: @MainActor () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    /// Étapes du dernier glissement vues par la barre (`--diagnostic`), sans répétition, les plus
    /// récentes à la fin.
    var journal: [String] = []

    static let tailleJournal = 10

    /// Ajoute une étape au journal si elle diffère de la précédente.
    mutating func noter(_ etape: String) {
        guard journal.last != etape else { return }
        journal.append(etape)
        if journal.count > Self.tailleJournal {
            journal.removeFirst(journal.count - Self.tailleJournal)
        }
    }
}

// MARK: - Glisser une fenêtre sur une pastille

/// Quand l'utilisateur glisse une fenêtre sur une pastille, on bascule sur ce bureau après un court
/// délai, et macOS y emporte la fenêtre (`BasculeEmportee`). Le relâchement n'est jamais touché : il
/// garde le comportement normal de la barre de menus (Rectangle, ancrage de macOS). Ressortir de la
/// barre sans relâcher garde le bureau atteint. Pendant le glissement, pas de survol, de loupe ni
/// d'aperçus, et la disposition reste figée (les pastilles ne glissent pas sous la souris), une fois
/// revenus, à l'arrivée sur la barre, les bureaux vides cachés (cibles comme les autres). Le gris
/// foncé suit le bureau réellement affiché, pas à pas ; la cible garde la couleur de survol, son
/// agrandissement et un repère « en route » jusqu'à l'arrivée.
extension BarresController {
    /// Branche l'écoute des glissements sur les barres (une fois, à la création du contrôleur).
    func brancherGlissements() {
        dependances.glissements?.evenement = { [weak self] etape in self?.recevoir(glissement: etape) }
        dependances.basculeEmportee?.fin = { [weak self] fin in self?.finBasculeEmportee(fin) }
    }

    /// Vrai si une fenêtre est glissée sur les barres (bouton pas encore relâché). Un glissement dont
    /// le relâchement a été manqué est terminé ici.
    func glissementFenetreEnCours() -> Bool {
        guard glissementFenetre.decideur.enCours else { return false }
        guard glissementFenetre.boutonEnfonce() else {
            glissementFenetre.noter("bouton relâché selon NSEvent.pressedMouseButtons, relâchement pas vu : fin")
            terminerGlissement()
            return false
        }
        return true
    }

    /// Transmet à l'écoute les bandes des barres visibles (coordonnées du haut), si elles ont changé
    /// (`remplacant` : une barre pas encore rangée dans `barres`, comme pour les zones des clics).
    func publierBandesGlissement(remplacant: Barre? = nil) {
        guard let glissements = dependances.glissements else { return }
        let bandes = actif ? barres.keys.sorted().compactMap { identifiant -> CGRect? in
            guard var barre = barres[identifiant] else { return nil }
            if let remplacant, remplacant.ecran.identifiant == identifiant {
                barre = remplacant
            }
            guard barre.visible else { return nil }
            // Cachée par le masquage automatique : sa bande au repos, où une fenêtre glissée la fait apparaître.
            if masqueeAuto(identifiant) {
                return bandeRepos(barre)
            }
            return CGRect(
                origin: origineHaut(barre),
                size: CGSize(width: barre.panel.frame.width, height: barre.ecran.hauteurBarreMenus)
            )
        } : []
        guard bandes != glissementFenetre.bandesPubliees else { return }
        glissementFenetre.bandesPubliees = bandes
        glissements.definirBandes(bandes)
    }

    /// Étape d'un glissement, reçue sur le fil principal.
    func recevoir(glissement etape: EvenementGlissement) {
        guard actif, !menuOuvert, reglages.glisserFenetres || glissementFenetre.decideur.enCours else {
            let raison = !actif ? "barres masquées" : menuOuvert ? "menu ouvert" : "réglage coupé"
            // Pendant un glissement, l'étape s'ajoute au journal ; hors glissement, elle le remplace.
            if glissementFenetre.decideur.enCours {
                glissementFenetre.noter("étape ignorée : \(raison)")
            } else {
                glissementFenetre.journal = ["étape ignorée : \(raison)"]
            }
            return
        }
        switch etape {
        case let .dedans(point):
            apparaitrePourGlissement(en: point)
            if !glissementFenetre.decideur.enCours {
                commencerGlissement()
            }
            // Raccourcis désactivés : rien ne peut partir, donc rien n'est mis en évidence.
            let visee = glissementFenetre.disponible ? cible(en: point) : nil
            if !glissementFenetre.disponible {
                glissementFenetre.noter("raccourcis des bureaux désactivés : rien ne part")
            } else if let visee {
                let bord = visee.bordHaut ? ", bord haut" : ""
                glissementFenetre.noter("sur la pastille du bureau \(visee.cible.bureau) (\(visee.cible.ecran)\(bord))")
            } else {
                glissementFenetre.noter("sur la barre, hors des pastilles")
            }
            let bordHaut = visee?.bordHaut ?? false
            appliquer(glissementFenetre.decideur.survoler(visee?.cible, bordHaut: bordHaut, a: horloge()))
            // Toutes les pastilles sont des cibles, celles qui passent sur les menus aussi.
            actualiserFondus()
        case .dehors:
            glissementFenetre.noter("ressorti de la barre")
            appliquer(glissementFenetre.decideur.survoler(nil, a: horloge()))
        case .fin:
            glissementFenetre.noter("relâché")
            terminerGlissement()
            // Relâchée sur une barre : pas de prévisualisation avant d'en sortir, comme après un clic.
            if sourisSurUneBarre() {
                ignorerJusquaSortie = true
            }
            rafraichir(force: true)
        }
    }

    /// Rappel du décideur à l'échéance du délai.
    func echeanceGlissement() {
        guard glissementFenetreEnCours() else { return }
        appliquer(glissementFenetre.decideur.echeance(a: horloge()))
    }

    /// Début du glissement sur une barre : la prévisualisation en cours est abandonnée sans retour (le
    /// bureau affiché reste, ses envois en attente sont oubliés), l'aperçu ouvert se ferme, et les
    /// raccourcis des bureaux sont lus une fois.
    private func commencerGlissement() {
        if let survol {
            dependances.bascule.abandonner(ecran: survol.ecran)
            self.survol = nil
            finSurvol?()
        }
        fermerApercus()
        glissementFenetre.atteint = nil
        glissementFenetre.disponible = dependances.basculeEmportee?.disponible ?? true
        glissementFenetre.journal = ["début"]
        noter(.glissement, "fenêtre glissée sur la barre")
        // Le décideur n'a pas encore commencé : cette disposition est la dernière avant le relâchement.
        if reglages.cacherBureauxVides {
            glissementFenetre.videsRevenus = true
            rafraichir()
        }
    }

    /// Fin d'une bascule pas à pas : la cible perd son repère ; à l'arrivée, annonce VoiceOver.
    func finBasculeEmportee(_ fin: FinEmportee) {
        guard let enRoute = glissementFenetre.enRoute else { return }
        glissementFenetre.enRoute = nil
        switch fin {
        case let .arrivee(bureau, ecran):
            noter(.glissement, "arrivée sur le bureau \(bureau) de \(ecran)")
            glissementFenetre.noter("arrivé sur le bureau \(bureau)")
            glissementFenetre.atteint = (ecran, bureau)
        case .abandon:
            noter(.glissement, "bascule abandonnée")
            glissementFenetre.noter("bascule abandonnée (\(dependances.basculeEmportee?.dernierConstat ?? "?"))")
        }
        if case let .arrivee(bureau, ecran) = fin, bureau == enRoute.bureau, ecran == enRoute.ecran,
           let numero = barres[ecran]?.contenus.first(where: { $0.bureau == bureau })?.numero
        {
            glissementFenetre.annoncer(String(localized: "Fenêtre déplacée sur le bureau \(numero)"))
        }
        mettreEnEvidence()
    }

    /// Oublie le glissement en cours (relâchement, masquage des barres).
    func terminerGlissement() {
        glissementFenetre.echeance?.cancel()
        glissementFenetre.echeance = nil
        glissementFenetre.heureEcheance = nil
        glissementFenetre.enRoute = nil
        glissementFenetre.videsRevenus = false
        let enCours = glissementFenetre.decideur.enCours
        glissementFenetre.decideur.terminer()
        guard enCours else { return }
        noter(.glissement, "fenêtre relâchée")
        // La fenêtre est déposée là où l'on est : pas de bureau de plus sans elle.
        dependances.basculeEmportee?.arreter()
        if let atteint = glissementFenetre.atteint, let fenetre = dependances.glissements?.fenetreTenue {
            glissementFenetre.atteint = nil
            noterDepotGroupe(fenetre, sur: atteint.bureau, ecran: atteint.ecran)
        }
        mettreEnEvidence()
    }

    /// Lignes de `--diagnostic` : écoute, étapes vues par la barre, dernière bascule emportée.
    func lignesGlissement() -> [String] {
        var lignes = [dependances.glissements?.ligneDiagnostic].compactMap(\.self)
        let journal = glissementFenetre.journal.joined(separator: " → ")
        lignes.append("Glissement (barre) : \(journal.isEmpty ? "aucune étape reçue" : journal)")
        if let constat = dependances.basculeEmportee?.dernierConstat {
            lignes.append("Glissement (bascule) : \(constat)")
        }
        return lignes
    }

    /// Barres masquées : glissement oublié et écoute retirée.
    func arreterGlissements() {
        terminerGlissement()
        dependances.glissements?.arreter()
    }

    /// Loupe permise : réglage actif, aucune fenêtre glissée sur les barres, aucun logo tenu par un geste
    /// (sinon, un mouvement reçu pendant le geste rouvrait la loupe, les logos
    /// grossissaient et s'écartaient sous le fantôme alors que les zones visées restaient au repos ;
    /// « aucun logo survolé » avec le fantôme sur le logo), aucune barre emmenée et aucune pastille qui se
    /// range.
    func loupeAutorisee(_ identifiant: String) -> Bool {
        reglages(de: identifiant).loupe && !glissementFenetreEnCours() && geste.prise == nil
            && geste.deplacement == nil && geste.rangement == nil && !geste.decideur.rangePastille
            && !survolSousMissionControl
    }

    /// Pastille de la loupe reprise après un geste (celle du bureau affiché).
    func retablirLoupe(_ identifiant: String) {
        guard let barre = barres[identifiant], barre.visible else { return }
        let affiche = survol?.ecran == identifiant ? survol?.vu
            : bureauAffiche(identifiant, actif: dependances.espaces.lire().pour(identifiant)?.actif ?? 0)
        poserLoupe(barre, affiche: affiche)
    }

    /// Bureau en évidence (couleur de survol) sur la barre d'un écran pendant un glissement.
    func bureauGlisse(_ identifiant: String) -> UInt64? {
        guard let cible = pastilleEnEvidence, cible.ecran == identifiant else { return nil }
        return cible.bureau
    }

    /// La pastille sous la souris, sinon celle vers laquelle on bascule encore (écran toujours là).
    private var pastilleEnEvidence: DecideurGlissement.Cible? {
        let cible = glissementFenetre.decideur.surlignee ?? glissementFenetre.enRoute
        return cible.flatMap { barres[$0.ecran] == nil ? nil : $0 }
    }

    /// Hauteur (pt) de la zone du bord haut de l'écran où le délai est plus long (Rectangle, mosaïque).
    static let bordHautGlissement: CGFloat = 5

    /// Pastille sous `point` (coordonnées du haut), sur la bande de la barre de menus d'une barre
    /// visible, et si la souris est dans la zone du bord haut de l'écran.
    private func cible(en point: CGPoint) -> (cible: DecideurGlissement.Cible, bordHaut: Bool)? {
        for identifiant in barres.keys.sorted() {
            guard let barre = barres[identifiant], barre.visible else { continue }
            // Cachée ou en route (masquage automatique) : visée à sa place au repos, où elle arrive.
            let origine = masqueeAuto(identifiant) ? bandeRepos(barre).origin : origineHaut(barre)
            let local = NSPoint(x: point.x - origine.x, y: point.y - origine.y)
            let vue = barre.panel.vue
            guard local.x >= 0, local.x < barre.panel.frame.width, local.y >= 0, local.y <= vue.hauteurBarre,
                  let index = vue.pastille(a: local), index < barre.contenus.count
            else {
                continue
            }
            let cible = DecideurGlissement.Cible(ecran: identifiant, index: index, bureau: barre.contenus[index].bureau)
            return (cible, point.y < barre.ecran.cadreHaut.minY + Self.bordHautGlissement)
        }
        return nil
    }

    private func appliquer(_ decision: DecideurGlissement.Decision) {
        mettreEnEvidence()
        if let cible = decision.basculer {
            glissementFenetre.echeance?.cancel()
            glissementFenetre.echeance = nil
            glissementFenetre.heureEcheance = nil
            // Pas de `retenir` : le gris foncé suit le bureau réellement affiché, pas à pas.
            glissementFenetre.noter("bascule demandée vers le bureau \(cible.bureau)")
            if let emportee = dependances.basculeEmportee {
                glissementFenetre.enRoute = cible
                emportee.aller(vers: cible.bureau, ecran: cible.ecran)
            } else {
                dependances.bascule.aller(vers: cible.bureau, ecran: cible.ecran)
            }
            mettreEnEvidence()
        }
        guard let date = decision.echeance else {
            glissementFenetre.echeance?.cancel()
            glissementFenetre.echeance = nil
            glissementFenetre.heureEcheance = nil
            return
        }
        // Même échéance qu'avant : la tâche en attente suffit.
        guard date != glissementFenetre.heureEcheance || glissementFenetre.echeance == nil else { return }
        glissementFenetre.echeance?.cancel()
        glissementFenetre.heureEcheance = date
        let attente = max(0, date.timeIntervalSince(horloge()))
        glissementFenetre.echeance = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int((attente * 1000).rounded(.up))))
            guard let self, !Task.isCancelled else { return }
            glissementFenetre.echeance = nil
            glissementFenetre.heureEcheance = nil
            echeanceGlissement()
        }
    }

    /// Couleur de survol et agrandissement de la pastille en évidence ; l'ancienne revient à sa taille.
    /// Repère « en route » sur la cible d'une bascule pas à pas. Les couleurs ne sont réappliquées que si
    /// l'une des deux a changé : rien n'est relu à chaque mouvement sur la même pastille.
    private func mettreEnEvidence() {
        var change = false
        let reduites = animationsReduites
        let visee = pastilleEnEvidence.map { (ecran: $0.ecran, bureau: $0.bureau) }
        let ancienne = glissementFenetre.agrandie
        if visee?.ecran != ancienne?.ecran || visee?.bureau != ancienne?.bureau {
            if let ancienne {
                barres[ancienne.ecran]?.panel.vue.agrandirPourGlissement(
                    bureau: ancienne.bureau,
                    false,
                    animationsReduites: reduites
                )
            }
            if let visee {
                barres[visee.ecran]?.panel.vue.agrandirPourGlissement(
                    bureau: visee.bureau,
                    true,
                    animationsReduites: reduites
                )
            }
            glissementFenetre.agrandie = visee
            change = true
        }
        let marquee = glissementFenetre.enRoute.map { (ecran: $0.ecran, bureau: $0.bureau) }
        let avant = glissementFenetre.marquee
        if marquee?.ecran != avant?.ecran || marquee?.bureau != avant?.bureau {
            if let avant {
                barres[avant.ecran]?.panel.vue.marquerEnRoute(bureau: avant.bureau, false, animationsReduites: reduites)
            }
            if let marquee {
                barres[marquee.ecran]?.panel.vue.marquerEnRoute(
                    bureau: marquee.bureau,
                    true,
                    animationsReduites: reduites
                )
            }
            glissementFenetre.marquee = marquee
            change = true
        }
        if change {
            colorer()
        }
    }
}
