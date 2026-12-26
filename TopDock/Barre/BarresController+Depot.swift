import AppKit

// MARK: - Dépôt

extension BarresController {
    /// Dépôt du logo au relâchement, d'après la cible sous le centre du fantôme (borné à sa pastille, sauf
    /// sur la pastille d'un autre bureau).
    func deposer(_ prise: PriseGeste, en point: CGPoint) {
        // Un logo pas encore armé (pas d'arrêt au-dessus de lui) n'est pas une cible.
        let cible = cibleAuRelachement(prise, en: point)
        // Journal ouvert le temps du dépôt (un rangement lancé ici y note sa fin).
        ouvrirDepot(prise, cible: cible, en: point)
        defer { journalDepot.fermer() }
        if clicTremble(cible, en: point), let depart = geste.depart {
            // À peine bougé, ou aussitôt lâché hors d'une cible : c'était un clic (le logo affiche sa fenêtre).
            journalDepot.noter("clic tremblé")
            defaireGeste(revenir: false)
            if !geste.annulation {
                cliquerBarre(clicRetenu(depart))
            }
            return
        }
        // Une opération lancée pendant le geste (fermeture au clavier, bureau créé) finit d'abord. Ranger un logo
        // dans sa pastille ne la gêne pas.
        if operationExclusive {
            if cible != .aucune {
                geste.bip()
                journalDepot.noter("opération en cours : rien")
            }
            _ = reordonnerAuRelachement(prise, cible: cible)
            revenirSansRangement()
            return
        }
        // Un vrai dépôt d'un objet hors de la sélection ne concerne que lui : la sélection est vidée.
        viderSelectionAuDepot(prise, cible: cible)
        guard case let .logo(ecran, _, bureau, fenetre) = prise else {
            revenirSansRangement()
            return
        }
        if cible == .cible(.poubelle) {
            jeter(prise, fenetre: fenetre, ecran: ecran, bureau: bureau)
            return
        }
        if case let .bureau(barre, vise) = cible {
            deposerSurBureau(prise, fenetre: fenetre, vers: (barre, vise))
            return
        }
        // Ordre personnalisé : lâché à une nouvelle place, il y reste (le rafraîchissement l'y pose).
        _ = reordonnerAuRelachement(prise, cible: cible)
        // Les autres cibles : l'action est décidée (objet pris lu), le logo revient à sa place, puis elle part.
        let action = actionApresRetour(prise, cible: cible, fenetre: fenetre, ecran: ecran, bureau: bureau)
        revenirSansRangement()
        action()
    }

    /// Ce que fait le dépôt sur une cible autre que la poubelle, une fois le logo revenu.
    private func actionApresRetour(
        _ prise: PriseGeste,
        cible: CibleDepot,
        fenetre: Fenetre,
        ecran: String,
        bureau: UInt64
    ) -> @MainActor () -> Void {
        let groupe = priseDansSelection(prise) ? nil : groupeEmporte(prise)
        switch cible {
        case .cible(.cisaille):
            return { groupe.map { self.dissoudreGroupe($0.id) } }
        case .cible(.sortir):
            return { self.retirerDuGroupe(fenetre.id) }
        case .cible(.dupliquer):
            if let groupe {
                return { self.dupliquerGroupe(groupe.id, identifiant: ecran) }
            }
            return { self.dupliquerFenetre(fenetre, identifiant: ecran) }
        case let .logo(id):
            // Une icône réunie, prise ou visée, compte pour toutes ses fenêtres.
            let contenu = barres[ecran]?.contenus.first { $0.bureau == bureau }
            let autres = contenu?.fenetres.first { $0.id == id }.map { contenu?.representees(par: $0) ?? [$0] } ?? []
            let prises = fenetresPrises(fenetre, ecran: ecran, bureau: bureau)
            return { self.grouperAvec(prises, autres: autres, ecran: ecran) }
        case let .groupe(id, _):
            let entrantes = fenetresQuiEntrent(prise, fenetre: fenetre)
            let selectionPrise = priseDansSelection(prise)
            return {
                // Comme « Grouper N fenêtres » : la sélection qui entre dans le groupe est consommée.
                if selectionPrise {
                    self.viderSelection(redisposer: false)
                }
                self.ajouterAuGroupe(entrantes, groupe: id)
            }
        case .aucune, .bureau, .cible(.poubelle):
            return {}
        }
    }

    /// Ce qui entre dans un groupe visé : toute la sélection pour un de ses logos, sinon la fenêtre du logo
    /// seule (⌥ ne vaut que pour la poubelle ; un groupe emporté n'a pas de groupe receveur).
    private func fenetresQuiEntrent(_ prise: PriseGeste, fenetre: Fenetre) -> [Fenetre] {
        guard priseDansSelection(prise) else {
            // Une icône réunie entre avec toutes ses fenêtres (⌥ au début : sa plus récente seule).
            guard case let .logo(ecran, _, bureau, _) = prise else { return [fenetre] }
            return fenetresPrises(fenetre, ecran: ecran, bureau: bureau)
        }
        let emportees = localiserEmportees(prise)?.map(\.fenetre) ?? []
        return emportees.isEmpty ? [fenetre] : emportees
    }

    /// Poubelle : la fenêtre (⌥ : celles de son app sur ce bureau, ou tout son groupe), ou toute la
    /// sélection, est fermée dans un petit nuage.
    private func jeter(_ prise: PriseGeste, fenetre: Fenetre, ecran: String, bureau: UInt64) {
        let fenetres = fenetresPrises(fenetre, ecran: ecran, bureau: bureau)
        let nom = dependances.actions.nomApp(fenetre.pid) ?? fenetre.bundle
        let nombre = localiserEmportees(prise)?.count ?? fenetres.count
        let operation = fermetureSelection(prise) ?? fermetureParBureau(fenetres, ecran: ecran)
            ?? { rangement, retour in
                let bilan = await rangement.fermer(fenetres, bureau: bureau, ecran: ecran, retour: retour)
                return Self.messageFermeture(bilan, nom: nom)
            }
        let reduites = animationsReduites
        terminerDepot(prise) { fantome in sortir(fantome) { $0.poof(reduites: reduites, fin: $1) } }
        lancer(ecran: ecran, fenetres: nombre, operation)
    }

    /// Le logo revient à sa place, sans rangement. Souris restée sur la barre : pas de prévisualisation
    /// avant d'en être sortie, comme après un clic.
    private func revenirSansRangement() {
        defaireGeste(revenir: true)
        finirSansRangement()
        if sourisSurUneBarre() {
            ignorerJusquaSortie = true
        }
    }

    /// Cible « dupliquer » d'un logo seul : une nouvelle fenêtre de son app, par le chemin de « Nouvelle
    /// fenêtre » du menu (moyen lu hors du fil principal ; sans moyen, la bulle le dit, jamais de ⌘N à
    /// l'aveugle).
    func dupliquerFenetre(_ fenetre: Fenetre, identifiant: String) {
        guard let menusApps = dependances.menusApps else { return }
        let pid = fenetre.pid
        let nom = dependances.actions.nomApp(pid) ?? fenetre.bundle
        let cle = UUID()
        taches[cle] = Task { [weak self] in
            let moyen = await Task.detached { ChoixNouvelleFenetre.choisir(dans: menusApps, pid: pid) }.value
            guard let self, !Task.isCancelled else { return }
            taches[cle] = nil
            guard actif else { return }
            guard let moyen else {
                annoncerEtMontrer(String(localized: "\(nom) ne propose pas de nouvelle fenêtre"), ecran: identifiant)
                return
            }
            ouvrirNouvelleFenetre(fenetre, moyen: moyen, identifiant: identifiant)
        }
    }

    private func ouvrirDepot(_ prise: PriseGeste, cible: CibleDepot, en point: CGPoint) {
        let etape = "\(Self.texte(prise)) lâché \(Self.texte(cible)) en \(Self.texte(point))"
        noter(.geste, etape)
        journalDepot.commencer(etape)
    }

    /// À moins de 10 pt de l'appui, ou moins de 0,3 s après lui hors des cibles dupliquer, cisaille et
    /// poubelle : un clic tremblé (un logo voisin n'est pas visé par un lâcher aussi rapide).
    private func clicTremble(_ cible: CibleDepot, en point: CGPoint) -> Bool {
        guard let depart = geste.depart, let debut = geste.debut else { return false }
        let deplacement = hypot(point.x - depart.x, point.y - depart.y)
        if deplacement < EtatGeste.deplacementClic {
            return true
        }
        if case .cible = cible {
            return false
        }
        return horloge().timeIntervalSince(debut) < EtatGeste.dureeClic
    }

    /// Fin du geste au dépôt : le fantôme part (`animer`) ; l'objet pris reste caché (il disparaît),
    /// puis revient à la fin de la fermeture s'il est encore là.
    func terminerDepot(_ prise: PriseGeste, animer: (FantomeGeste) -> Void) {
        geste.prisePrecedente = prise
        if let fantome = geste.fantome {
            animer(fantome)
        }
        geste.fantome = nil
        geste.cible = .aucune
        geste.geometrie = nil
        geste.prise = nil
        oublierChargement()
        _ = finirReordre()
        fermerCibles()
        // La loupe, retirée pendant le geste, revient (une fermeture refusée laisse la pastille comme avant).
        retablirLoupe(prise.ecran)
    }

    /// Lance la fermeture de fenêtres : la prévisualisation éventuelle est abandonnée (le rangement
    /// revient lui-même au bureau de départ).
    /// `fenetres` : combien de fenêtres sont à fermer (le message d'un arrêt en dépend).
    func lancer(ecran: String, fenetres: Int, _ operation: @escaping OperationRangement) {
        guard let rangement = dependances.depot?.rangement else {
            journalDepot.noter("aucun rangement branché")
            finirSansRangement()
            return
        }
        geste.arretDemande = false
        geste.arretDur = false
        geste.messageArret = fenetres > 1 ? EtatGeste.arretFenetres : EtatGeste.arretUneFenetre
        journalDepot.lancer()
        noter(.operation, "fermeture de \(fenetres) fenêtre(s) lancée sur \(ecran)")
        // Une fenêtre qui attendait de passer devant (clic juste avant) n'y passe plus : la fermeture
        // peut passer par un autre bureau.
        dependances.actions.annulerPremiersPlansEnAttente()
        let retour = bureauDeDepart(ecran)
        abandonnerSurvol()
        geste.ecranOperation = ecran
        geste.operation = Task { [weak self] in
            let message = await operation(rangement, retour)
            self?.finOperation(message)
        }
        // Échap et les vrais appuis l'arrêtent, quel qu'en soit le départ (dépôt, menu de la sélection).
        surveiller()
    }

    /// Bureau où l'écran revient après un rangement : celui d'avant un survol, ou d'avant la visite de cet écran
    /// depuis la barre d'un autre (elle finit ici, le rangement ramène l'écran), sinon le bureau affiché.
    private func bureauDeDepart(_ ecran: String) -> UInt64? {
        if let visite = visiteAutreEcran, visite.ecran == ecran {
            finirVisiteAutreEcran(resteSur: ecran)
            return visite.origine
        }
        return survol?.ecran == ecran ? survol?.origine : dependances.espaces.lire().strictementPour(ecran)?.actif
    }

    /// Une prévisualisation en cours est abandonnée sans retour : le rangement s'en charge.
    private func abandonnerSurvol() {
        guard let survol else { return }
        dependances.bascule.abandonner(ecran: survol.ecran)
        self.survol = nil
        finSurvol?()
    }

    /// Fin réelle d'une opération (même après un masquage : elle n'est oubliée qu'ici).
    func finOperation(_ message: Message?) {
        let ecran = geste.ecranOperation
        journalDepot.finir(message?.texte ?? "sans message")
        noter(.operation, "fin : \(message?.texte ?? "sans message")")
        geste.operation = nil
        geste.ecranOperation = nil
        if geste.arretDemande {
            fermetures.abandonner()
        }
        arreterSurveillanceSaufSelection()
        if let prise = geste.prisePrecedente {
            geste.prisePrecedente = nil
            remontrer(prise)
        }
        // Barres masquées entre-temps : rien d'autre.
        guard actif else { return }
        if let message {
            if message.bulle {
                annoncerEtMontrer(message.texte, ecran: ecran)
            } else {
                geste.annoncer(message.texte)
            }
        }
        // Souris laissée sur la barre : pas de prévisualisation avant d'en sortir, comme après un clic.
        ignorerJusquaSortie = sourisSurUneBarre()
        dependances.index.rafraichir()
        rafraichir(force: true)
    }

    /// Dépôt sans rangement : la souris partie de la barre ramène au bureau de départ.
    private func finirSansRangement() {
        if !operationEnCours {
            arreterSurveillanceSaufSelection()
        }
        if let prise = geste.prisePrecedente {
            geste.prisePrecedente = nil
            remontrer(prise)
        }
        if survol != nil, !sourisSurUneBarre() {
            sortir()
        }
        rafraichir()
    }
}

// MARK: - Messages

/// Résultat d'une opération : annoncé à VoiceOver, et montré dans la bulle pour un échec.
struct Message: Equatable {
    let texte: String
    var bulle = false
}

extension BarresController {
    static func messageFermeture(_ bilan: BilanRangement, nom: String) -> Message {
        if bilan.enAttente > 0 {
            return Message(
                texte: String(localized: "\(nom) demande une confirmation", comment: "App name; closing awaits it"),
                bulle: true
            )
        }
        guard bilan.reussis > 0 else {
            return Message(
                texte: bilan.annule ? String(localized: "Fermeture annulée")
                    : String(localized: "La fenêtre n'a pas pu être fermée"),
                bulle: true
            )
        }
        guard bilan.reussis > 1 else { return Message(texte: String(localized: "Fenêtre de \(nom) fermée")) }
        let texte = String(localized: "\(bilan.reussis) fenêtres de \(nom) fermées", comment: "Count, then app name")
        return Message(texte: texte)
    }
}
