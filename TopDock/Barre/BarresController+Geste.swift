import AppKit

/// État du glisser-déposer dans la barre (gardé par `BarresController`).
struct EtatGeste {
    var decideur = DecideurGeste()
    var fantome: FantomeGeste?
    /// Fantômes qui finissent leur animation (gardés en vie jusqu'à sa fin).
    var fantomesSortants: [FantomeGeste] = []
    /// Objet pris pendant le glissement.
    var prise: PriseGeste?
    /// Barre emmenée par une pastille tenue (`BarresController+Deplacement`), et sa prochaine image.
    var deplacement: DeplacementBarre?
    var imageDeplacement: Task<Void, Never>?
    /// Objet déposé, caché jusqu'à la fin du rangement qu'il a lancé.
    var prisePrecedente: PriseGeste?
    /// Point et heure de l'appui retenu.
    var depart: CGPoint?
    var debut: Date?
    /// Numéro de l'appui retenu : une tâche différée d'un geste précédent ne touche pas au suivant.
    var generation = 0
    var cible = CibleDepot.aucune
    /// Pastille d'origine, ses cibles et ses logos, figés au début du geste (cibles ouvertes).
    var geometrie: GeometrieGeste?
    /// Cibles ouvertes pour le geste, et la barre où elles le sont.
    var demandeCibles: DemandeCibles?
    var ecranCibles: String?
    /// ⌥ enfoncé au dernier glissement (toutes les fenêtres de l'app).
    var option = false
    /// ⌥ dans les drapeaux du dernier appui ou glissement avalé (`ClicIntercepte.option`).
    var optionEvenement = false
    /// Receveur survolé (logo seul, groupe), début de l'arrêt sur lui (`--diagnostic`) et tâche qui l'arme
    /// après `arretSurLogo` de curseur presque immobile (`arretCurseur`), annulée dès qu'il est quitté.
    var attenteReceveur: CibleDepot?
    var debutAttente: Date?
    var armementReceveur: Task<Void, Never>?
    var arretCurseur = ArretCurseur()
    /// Confirmation par maintien de la cible sous le fantôme (poubelle, dupliquer, cisaille), et la seule
    /// tâche qui l'arme à l'instant prévu quand la souris ne bouge plus.
    var chargement = ChargementCible()
    var etatChargement = EtatChargement.aucun
    var armementCible: Task<Void, Never>?
    /// L'indice « ⌥ pour sortir ce logo seul » a été montré depuis le lancement.
    var indiceOptionDonne = false
    /// L'indice « Maintenez jusqu'à ce que l'anneau soit plein » a été montré depuis le lancement.
    var indiceMaintienDonne = false
    /// Logos d'un groupe emporté cachés avec le logo pris (sa pastille), par fenêtre prise : remontrés
    /// avec lui.
    var compagnons: [CGWindowID: [CGWindowID]] = [:]
    /// Opération lancée par la barre (fermeture de fenêtres ou de bureaux, duplication), jusqu'à sa fin
    /// réelle, et son écran.
    var operation: Task<Void, Never>?
    var ecranOperation: String?
    /// Arrêt demandé pendant l'opération (Échap, appui, barres masquées, écran retiré) : il vaut pour
    /// toute l'opération (fermeture groupée de fenêtres ou de bureaux), pas seulement l'étape en cours ;
    /// `arretDur` : souris reprise ou arrêt immédiat, sans retour au bureau de départ.
    var arretDemande = false
    var arretDur = false
    /// Ce que la bulle dit après Échap pendant l'opération.
    var messageArret = EtatGeste.arretFenetres
    /// Filet d'un relâchement manqué, de l'appui à la fin du geste.
    var filet: Task<Void, Never>?
    /// L'appui ou un glissement reçu depuis le dernier tour du filet : le bouton est tenu, quoi qu'en
    /// dise `boutonEnfonce`. Un glissement avalé prouve le bouton enfoncé, alors que
    /// `NSEvent.pressedMouseButtons` peut le dire relevé pour des événements imités avalés avant le
    /// serveur de fenêtres (constaté : aucun logo déposé par des événements imités).
    var signeRecu = false
    /// Le filet a vu le bouton relevé selon NSEvent alors que l'état HID ou des glissements le disaient
    /// enfoncé (noté une fois par appui).
    var boutonContredit = false
    /// Tours successifs du filet où rien ne disait le bouton enfoncé (ni NSEvent, ni HID, ni signe) :
    /// le relâchement manqué n'est constaté qu'au deuxième.
    var tenueDementie = 0
    /// Glissements reçus depuis l'appui retenu et plus grande distance à l'appui (pt), pour le journal.
    var glissementsRecus = 0
    var distanceMax: CGFloat = 0
    /// Dernier appui gauche avalé vu par le glisser-déposer : retenu ou non, seuil, fin (`--diagnostic`).
    var journal = JournalDepot()
    /// Annonce VoiceOver, et message de la bulle sous la barre (remplacés dans les tests).
    var annoncer: @MainActor (String) -> Void = EtatGeste.annonceVoiceOver
    var signaler: (@MainActor (Signalement) -> Void)?
    /// Retour d'un appui refusé (opération en cours) : le son d'alerte de macOS (remplacé dans les tests).
    var bip: @MainActor () -> Void = { NSSound.beep() }
    /// Bouton gauche enfoncé selon NSEvent, et modificateurs (remplacés dans les tests). Un appui réel
    /// avalé par l'interception n'atteint ni NSEvent ni l'état de la session : ils disent le bouton
    /// relevé pendant tout le geste.
    var boutonEnfonce: @MainActor () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    /// Bouton gauche enfoncé selon l'état HID (la souris elle-même), seule lecture juste pour un appui
    /// réel avalé ; toujours relevé pour des événements imités (remplacé dans les tests).
    var boutonEnfonceHID: @MainActor () -> Bool = { CGEventSource.buttonState(.hidSystemState, button: .left) }
    var modificateurs: @MainActor () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    /// Les lectures du bouton gauche par macOS, pour le journal (remplacé dans les tests).
    var etatBoutons: @MainActor () -> String = EtatGeste.etatBoutonsSysteme

    static let arretFenetres = String(localized: "Fermeture des fenêtres arrêtée après le bureau en cours")
    static let arretUneFenetre = String(localized: "Fermeture arrêtée")
    static let arretBureaux = String(localized: "Fermeture arrêtée après le bureau en cours")

    /// Période du filet d'un relâchement manqué.
    static let periodeFilet: Duration = .milliseconds(150)
    /// Arrêt au-dessus d'un logo ou d'un groupe avant qu'il devienne cible (grouper), comme sur iOS.
    static let arretSurLogo: Duration = .milliseconds(400)
    /// Bulle montrée une fois par lancement, à la première saisie d'un groupe.
    static let indiceOption = String(localized: "⌥ en saisissant une icône groupée pour la sortir seule du groupe")
    /// En deçà, un dépôt est un clic tremblé (et aucune cible ne s'allume).
    static let deplacementClic: CGFloat = 10
    static let dureeClic: TimeInterval = 0.3

    /// « NSEvent relevé, session enfoncé, HID relevé » : le bouton gauche selon les trois lectures.
    @MainActor static func etatBoutonsSysteme() -> String {
        func texte(_ enfonce: Bool) -> String {
            enfonce ? "enfoncé" : "relevé"
        }
        let session = CGEventSource.buttonState(.combinedSessionState, button: .left)
        let hid = CGEventSource.buttonState(.hidSystemState, button: .left)
        return "NSEvent \(texte(NSEvent.pressedMouseButtons & 1 != 0)), session \(texte(session)), HID \(texte(hid))"
    }

    @MainActor static func annonceVoiceOver(_ texte: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: texte, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    /// « 0 fenêtre », « 1 fenêtre », « 3 fenêtres ».
    static func fenetres(_ nombre: Int) -> String {
        String(localized: "\(nombre) fenêtres")
    }
}

// MARK: - Glisser-déposer dans la barre

/// Un appui sur une pastille ou un logo reste un clic tant que la souris n'a pas bougé de 4 pt. Au-delà,
/// un logo suit la souris (fantôme) sans sortir de sa pastille : une fenêtre ne change pas de bureau par
/// la barre (aucune API sans désactiver SIP ; glisser la vraie fenêtre sur une pastille,
/// `GlissementsFenetres`, le fait). Ses cibles s'ouvrent dans la pastille (`CiblesGeste`) : dupliquer à
/// gauche, poubelle à droite (⌥ : toutes les fenêtres de l'app sur ce bureau ; un logo de la sélection
/// ou d'un groupe : toute la sélection ou tout le groupe), cisaille pour un groupe ; un autre logo groupe
/// les deux fenêtres. Une pastille ne se glisse pas : relâchée sur elle-même, c'est un clic.
/// Échap (avalé) annule, et arrête une fermeture en cours. Les clics arrivent par l'interception (appui,
/// glissements, relâchement avalés) : l'app au premier plan garde le focus. Pendant le geste : ni
/// prévisualisation, ni retour au bureau de départ, ni loupe, ni aperçus, disposition figée. Une pastille
/// emmenée de côté emmène toute la barre (`BarresController+Deplacement`).
extension BarresController {
    /// Glisser-déposer branché et permis par le réglage (les clics gauches sont alors traités au
    /// relâchement ; sinon dès l'appui, comme avant).
    var depotDisponible: Bool {
        dependances.depot != nil && reglages.glisserDeposer
    }

    /// Un logo est glissé, ou une pastille tenue a bougé (seuil franchi, pas encore relâché), ou la barre
    /// suit la souris : ni prévisualisation, ni retour au bureau de départ, disposition figée.
    var gesteEnCours: Bool {
        geste.decideur.enGlissement || geste.decideur.pastilleBougee || geste.decideur.deplaceBarre
    }

    /// Une opération lancée par la barre (fermeture, duplication) n'est pas finie.
    var operationEnCours: Bool {
        geste.operation != nil
    }

    /// L'unique exclusion des opérations : une fermeture ou une duplication lancées par la
    /// barre (`geste.operation`), ou un bureau créé ou fermé par Mission Control (`OperationsBureaux`).
    /// Elle grise les menus et garde chaque départ (bureaux, groupes, sélection, appui retenu).
    var operationExclusive: Bool {
        operationEnCours || operationsBureaux.occupe
    }

    /// ⌥ tenu : selon le clavier (NSEvent), ou les drapeaux du dernier événement avalé.
    var optionTenue: Bool {
        geste.modificateurs().contains(.option) || geste.optionEvenement
    }

    /// Infobulle et bulle d'une action refusée pendant une opération (sans point final, comme toutes
    /// les infobulles).
    nonisolated static let autreOperation = String(localized: "Une autre opération est en cours")

    /// Appui gauche avalé : retenu (clic ou début d'un glissement) s'il tombe sur une pastille ou un
    /// logo. Un appui précédent dont le relâchement n'a pas été vu est oublié. Pendant une fermeture, un
    /// appui l'arrête après l'étape en cours et ne fait rien d'autre. Faux : traité comme avant.
    func retenirAppui(_ clic: ClicIntercepte) -> Bool {
        guard clic.bouton == .gauche else { return false }
        // Le journal repart de cet appui ; l'oubli du précédent y est noté.
        let precedent = geste.decideur.attendRelachement
        oublierGeste("nouvel appui sans relâchement vu")
        let point = Self.texte(clic.point)
        func noterAppui(_ texte: String) {
            geste.journal.commencer(texte)
            if precedent {
                geste.journal.noter("appui précédent oublié : son relâchement n'a pas été vu")
            }
        }
        // Avant le réglage : une fermeture lancée avant qu'on coupe le glisser-déposer s'arrête aussi.
        if operationEnCours {
            noterAppui("appui en \(point) pendant un rangement : arrêt demandé")
            geste.arretDemande = true
            dependances.depot?.rangement.arreterApresEtape()
            return true
        }
        // Mission Control piloté (bureau créé ou fermé) : ni clic, ni geste, rien d'autre ; le son
        // d'alerte dit que l'appui est refusé. Avant le réglage : même sans glisser-déposer.
        if operationExclusive {
            noterAppui("appui en \(point) pendant une opération sur les bureaux : ignoré")
            geste.bip()
            return true
        }
        guard depotDisponible else {
            noterAppui("appui en \(point) pas retenu : \(dependances.depot == nil ? "pas de dépôt" : "réglage coupé")")
            return false
        }
        guard let prise = prise(en: clic.point) else {
            noterAppui("appui en \(point) pas retenu : ni pastille ni logo")
            return false
        }
        noterAppui("appui retenu : \(Self.texte(prise)) en \(point)")
        geste.optionEvenement = clic.option
        geste.decideur.appuyer(prise, en: clic.point, barreMobile: barreDeplacable(prise, clic: clic))
        geste.depart = clic.point
        geste.debut = horloge()
        geste.generation += 1
        geste.signeRecu = true
        geste.boutonContredit = false
        geste.tenueDementie = 0
        geste.glissementsRecus = 0
        geste.distanceMax = 0
        surveiller()
        surveillerRelachement()
        return true
    }

    /// Une action qui changerait de bureau pendant une opération (VoiceOver « appuyer », fenêtre de la
    /// barre) : refusée par le son d'alerte et l'annonce « Une autre opération est en cours ». Vrai si
    /// refusée.
    func refuserPendantOperation() -> Bool {
        guard operationExclusive else { return false }
        geste.bip()
        geste.annoncer(Self.autreOperation)
        return true
    }

    /// Clic droit pendant une opération : il l'arrête après l'étape en cours (comme un appui
    /// gauche), sinon il est refusé (son d'alerte) ; aucun menu ne s'ouvre. Faux hors d'une opération.
    func refuserClicDroitPendantOperation() -> Bool {
        guard operationExclusive else { return false }
        if operationEnCours {
            geste.journal.commencer("clic droit pendant un rangement : arrêt demandé")
            geste.arretDemande = true
            dependances.depot?.rangement.arreterApresEtape()
        } else {
            geste.bip()
        }
        return true
    }

    /// Glissement ou relâchement d'un appui avalé.
    func recevoirGeste(_ clic: ClicIntercepte) {
        switch clic.phase {
        case .appui, .passage:
            return
        case .glisse:
            geste.optionEvenement = clic.option
            recevoirGlissement(clic.point)
        case .relache:
            let attendu = geste.decideur.attendRelachement
            let fin = geste.decideur.relacher(en: clic.point)
            finirFilet()
            if attendu {
                geste.journal.noter(texteRelachement(fin, en: clic.point))
            }
            switch fin {
            case .rien:
                break
            case let .clic(point):
                cliquerBarre(clicRetenu(point))
            case let .clicSiSurPlace(prise, depart, point):
                cliquerPastilleBougee(prise, depart: depart, relache: point)
            case let .deposer(prise, point):
                deposer(prise, en: point)
            case let .poserBarre(prise, depart, point):
                poserBarre(en: point, prise: prise, depart: depart)
            }
            // Plus rien à surveiller, sauf la fermeture que le dépôt a lancée ou la sélection.
            if !operationEnCours {
                arreterSurveillanceSaufSelection()
            }
        }
    }

    /// Glissement d'un appui avalé : le geste commence au seuil, puis le fantôme suit la souris.
    private func recevoirGlissement(_ point: CGPoint) {
        noterGlissement(point)
        let rapide = geste.debut.map { horloge().timeIntervalSince($0) < DecideurGeste.dureeRapide } ?? false
        switch geste.decideur.bouger(en: point, rapide: rapide) {
        case .rien:
            break
        case let .commencer(prise, depart):
            geste.journal.noter(String(format: "seuil franchi à %.1f pt", geste.distanceMax))
            commencerGeste(prise, depart: depart, point: point)
        case let .suivre(point):
            suivreGeste(point)
        case let .deplacerBarre(prise, depart):
            geste.journal.noter(String(format: "pastille emmenée de côté à %.1f pt", geste.distanceMax))
            commencerDeplacement(prise, depart: depart, point: point)
        case let .suivreBarre(point):
            suivreDeplacement(point)
        }
    }

    /// Échap ou vrai appui vus par la surveillance du geste.
    func recevoirSurveillance(_ evenement: EvenementSurveille) {
        switch evenement {
        case .echap:
            if geste.decideur.attendRelachement {
                let deplacait = geste.decideur.deplaceBarre
                let glissait = geste.decideur.annuler()
                geste.journal.noter(glissait ? "Échap : glissement annulé"
                    : deplacait ? "Échap : déplacement de la barre annulé" : "Échap : appui annulé")
                if glissait {
                    defaireGeste(revenir: true)
                }
                if deplacait {
                    abandonnerDeplacement()
                }
                if glissait || deplacait {
                    geste.annoncer(String(localized: "Glisser annulé", comment: "VoiceOver: drag cancelled"))
                }
            } else if operationEnCours {
                geste.arretDemande = true
                dependances.depot?.rangement.arreterApresEtape()
                annoncerEtMontrer(geste.messageArret, ecran: geste.ecranOperation)
            } else {
                _ = echapSelection()
            }
        case let .appuiReel(point):
            // Sur une pastille, l'interception le rend à `retenirAppui` : arrêt après l'étape en cours.
            if zonesPubliees?.cadres.contains(where: { FiltreClics.contient($0, point) }) == true {
                return
            }
            // Un nouvel appui gauche prouve que le précédent a été relâché, même si l'état HID dit encore
            // enfoncé (périphérique virtuel qui a perdu son relâchement) : le geste en attente est oublié.
            if geste.decideur.attendRelachement {
                oublierGeste("appui ailleurs : le relâchement précédent a eu lieu")
            }
            // Ailleurs, l'utilisateur reprend la souris pendant une fermeture : tout s'arrête, tout de suite.
            if operationEnCours, !geste.decideur.attendRelachement {
                geste.arretDemande = true
                geste.arretDur = true
                dependances.depot?.rangement.annuler()
            }
            // Un clic ailleurs vide la sélection.
            appuiHorsSelection()
        }
    }

    /// Oublie un appui ou un glissement dont le relâchement ne viendra pas (nouvel appui, plus de zones) ;
    /// `raison` va au journal si un appui attendait son relâchement.
    func oublierGeste(_ raison: String) {
        if geste.decideur.attendRelachement {
            geste.journal.noter("oublié : \(raison)")
        }
        if geste.prise != nil {
            defaireGeste(revenir: false)
        }
        abandonnerDeplacement()
        geste.decideur.oublier()
        finirFilet()
        if !operationEnCours {
            arreterSurveillanceSaufSelection()
        }
    }

    /// Barres masquées (pause, veille, fin de l'app) : tout s'arrête, sans animation ni annonce, sans
    /// retour au bureau de départ. L'opération reste connue jusqu'à sa fin réelle.
    func arreterGeste() {
        oublierGeste("barres masquées ou écran retiré")
        if let prise = geste.prisePrecedente {
            geste.prisePrecedente = nil
            remontrer(prise)
        }
        if operationEnCours {
            geste.arretDemande = true
            geste.arretDur = true
        }
        dependances.depot?.rangement.annuler()
        // Écran retiré : une sélection à la souris garde sa surveillance (barres masquées : elle est
        // déjà vidée, tout s'arrête).
        arreterSurveillanceSaufSelection()
        for fantome in geste.fantomesSortants {
            fantome.fermer()
        }
        geste.fantomesSortants.removeAll()
    }

    /// Écran débranché ou masqué : le geste ou la fermeture qui le concerne s'arrête.
    func arreterGeste(surEcran identifiant: String) {
        guard geste.prise?.ecran == identifiant || geste.decideur.prise?.ecran == identifiant
            || geste.ecranOperation == identifiant
        else {
            return
        }
        arreterGeste()
    }

    // MARK: - Surveillance

    /// Échap et les vrais appuis, dès l'appui retenu et jusqu'à la fin de l'opération.
    func surveiller() {
        actualiserZonesEchap()
        guard let echap = dependances.depot?.echap, !echap.active else { return }
        echap.demarrer { [weak self] in self?.recevoirSurveillance($0) }
    }

    /// Un relâchement manqué (interception coupée en route) oublie l'appui, sans clic, ou annule le
    /// glissement, dès qu'on le constate. Le bouton est tenu si NSEvent ou l'état HID le dit enfoncé, ou
    /// si l'appui ou un glissement est arrivé depuis le tour précédent. Un appui réel avalé n'atteint pas
    /// NSEvent : seul l'état HID le voit, même souris immobile (pause au-dessus de la pastille visée,
    /// poubelle visée). Les événements imités n'ont pas d'état
    /// HID : seuls leurs glissements prouvent la tenue. Le relâchement manqué n'est constaté qu'après
    /// deux tours de suite sans aucune de ces preuves. Le filet ne tourne que de l'appui à la fin du geste.
    func surveillerRelachement() {
        geste.filet?.cancel()
        let attendre = dependances.attendre
        let generation = geste.generation
        geste.filet = Task { [weak self] in
            while !Task.isCancelled {
                try? await attendre(EtatGeste.periodeFilet)
                guard let self, !Task.isCancelled, geste.generation == generation,
                      geste.decideur.attendRelachement
                else {
                    return
                }
                guard !tenueConstatee() else {
                    geste.tenueDementie = 0
                    continue
                }
                geste.tenueDementie += 1
                guard geste.tenueDementie >= 2 else { continue }
                geste.filet = nil
                poserBarreSansRelachement()
                oublierGeste("bouton relevé selon macOS (\(geste.etatBoutons())), relâchement pas vu")
                return
            }
        }
    }

    /// Un tour du filet : vrai si quelque chose dit le bouton tenu. La première contradiction de NSEvent
    /// (par l'état HID ou par des glissements) est notée au journal.
    private func tenueConstatee() -> Bool {
        let signe = geste.signeRecu
        geste.signeRecu = false
        if geste.boutonEnfonce() {
            return true
        }
        if geste.boutonEnfonceHID() {
            if !geste.boutonContredit {
                geste.boutonContredit = true
                geste.journal
                    .noter("bouton relevé selon NSEvent mais enfoncé selon HID (\(geste.etatBoutons())) : gardé")
            }
            return true
        }
        guard signe else { return false }
        // Seul l'appui vient d'arriver : rien ne contredit encore macOS.
        if geste.glissementsRecus == 0 {
            geste.journal.noter("bouton relevé selon macOS (\(geste.etatBoutons())), appui reçu : gardé")
        } else if !geste.boutonContredit {
            geste.boutonContredit = true
            geste.journal.noter("bouton relevé selon macOS (\(geste.etatBoutons())) mais glissements reçus : gardé")
        }
        return true
    }

    func finirFilet() {
        geste.filet?.cancel()
        geste.filet = nil
    }
}
