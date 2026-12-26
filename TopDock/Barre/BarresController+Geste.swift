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
    /// Pastille prise avec ⌘ pour ranger son bureau (`BarresController+RangementBureaux`), jusqu'à la fin du
    /// rangement qu'elle a lancé.
    var rangement: RangementBureauGeste?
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
    /// Pastille d'un autre bureau visée (où envoyer l'objet), agrandie et teintée comme sous une fenêtre
    /// glissée.
    var pastilleVisee: (barre: String, bureau: UInt64)?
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
    /// Son début a annulé une fermeture : à peine tremblé, il n'est pas rejoué en clic.
    var annulation = false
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
    /// Ce que la bulle dit après Échap pendant l'opération ; `nil` : elle ne s'arrête pas (envoi sur un
    /// autre bureau, une demi-seconde au plus), Échap n'y fait rien et un appui est refusé.
    var messageArret: String? = EtatGeste.arretFenetres
    /// Fenêtres envoyées sur un autre bureau par la barre, que l'index ne sait pas encore arrivées : les
    /// pastilles les montrent déjà sur leur bureau d'arrivée (`BarresController+Envoi`).
    var envoyees: [CGWindowID: FenetreEnvoyee] = [:]
    /// Fenêtres arrivées sur le bureau d'un autre écran, à ramener dans sa zone utile dès que
    /// l'accessibilité les donne (`BarresController+AjustementEnvoi`).
    var aAjuster: [CGWindowID: FenetreAAjuster] = [:]
    var jetonAjustement: UInt64 = 0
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
/// un logo suit la souris (fantôme) sans sortir de sa pastille, sauf vers la pastille d'un autre bureau :
/// lâché dessus, il y envoie ses fenêtres sans changer le bureau affiché (`BarresController+Envoi`, là où
/// macOS le permet). Ses cibles s'ouvrent dans la pastille (`CiblesGeste`) : dupliquer à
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
    /// suit la souris, ou une pastille se range (jusqu'à la fin du rangement) : ni prévisualisation, ni retour
    /// au bureau de départ, disposition figée.
    var gesteEnCours: Bool {
        geste.decideur.enGlissement || geste.decideur.pastilleBougee || geste.decideur.deplaceBarre
            || geste.decideur.rangePastille || geste.rangement != nil
    }

    /// Une opération lancée par la barre (fermeture, duplication) n'est pas finie.
    var operationEnCours: Bool {
        geste.operation != nil
    }

    /// Une opération qu'un appui ou Échap arrêtent après l'étape en cours (pas un envoi).
    var operationArretable: Bool {
        operationEnCours && geste.messageArret != nil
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
        if operationArretable {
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
        // Un survol qui attendait son délai ne change pas de bureau sous l'appui : le clic ou le geste décide.
        oublierEntreeDifferee()
        geste.optionEvenement = clic.option
        let rangeable = pastilleRangeable(prise, clic: clic)
        geste.decideur.appuyer(
            prise,
            en: clic.point,
            barreMobile: barreDeplacable(prise, clic: clic),
            rangeable: rangeable,
            refuse: rangementRefuse(prise, clic: clic, rangeable: rangeable)
        )
        commencerSuivi(depuis: clic.point)
        return true
    }

    /// Suivi de l'appui retenu : son relâchement, ou les glissements qui en font un geste.
    private func commencerSuivi(depuis point: CGPoint) {
        geste.depart = point
        geste.debut = horloge()
        geste.generation += 1
        geste.signeRecu = true
        geste.boutonContredit = false
        geste.tenueDementie = 0
        geste.glissementsRecus = 0
        geste.distanceMax = 0
        surveiller()
        surveillerRelachement()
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
        if operationArretable {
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
            finir(fin)
            // Plus rien à surveiller, sauf la fermeture que le dépôt a lancée ou la sélection.
            if !operationEnCours {
                arreterSurveillanceSaufSelection()
            }
        }
    }

    /// Ce que fait le relâchement d'un appui avalé.
    private func finir(_ fin: DecideurGeste.Fin) {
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
        case let .poserPastille(_, depart, point):
            poserRangement(en: point, depart: depart)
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
        case let .rangerPastille(prise, depart):
            geste.journal.noter(String(format: "pastille emmenée pour se ranger à %.1f pt", geste.distanceMax))
            commencerRangement(prise, depart: depart, point: point)
        case let .refuserRangement(prise):
            geste.journal.noter(String(format: "pastille emmenée sans pouvoir se ranger à %.1f pt", geste.distanceMax))
            refuserRangement(prise)
        case let .suivreRangement(point):
            suivreRangement(point)
        }
    }

    /// Échap pendant une opération : une fermeture s'arrête après l'étape en cours ; un envoi vers un autre
    /// bureau (`messageArret` à nil) va à son terme, sans rien dire.
    private func demanderArret() {
        guard let message = geste.messageArret else { return }
        geste.arretDemande = true
        dependances.depot?.rangement.arreterApresEtape()
        annoncerEtMontrer(message, ecran: geste.ecranOperation)
    }

    /// Échap ou vrai appui vus par la surveillance du geste.
    func recevoirSurveillance(_ evenement: EvenementSurveille) {
        switch evenement {
        case .echap:
            if geste.decideur.attendRelachement {
                annulerAppui()
            } else if operationEnCours {
                demanderArret()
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

    /// Échap pendant un appui : le glissement, le déplacement de la barre ou le rangement d'une pastille sont
    /// défaits ; le relâchement ne fera rien.
    private func annulerAppui() {
        let deplacait = geste.decideur.deplaceBarre
        let rangeait = geste.decideur.rangePastille
        let glissait = geste.decideur.annuler()
        geste.journal.noter(glissait ? "Échap : glissement annulé"
            : deplacait ? "Échap : déplacement de la barre annulé"
            : rangeait ? "Échap : rangement du bureau annulé" : "Échap : appui annulé")
        if glissait {
            defaireGeste(revenir: true)
        }
        if deplacait {
            abandonnerDeplacement()
        }
        if rangeait {
            abandonnerRangement("Échap")
        }
        if glissait || deplacait || rangeait {
            geste.annoncer(String(localized: "Glisser annulé", comment: "VoiceOver: drag cancelled"))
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
        // Posée, la pastille attend la fin du rangement qu'elle a lancé (un appui est alors refusé).
        if geste.rangement?.pose == false {
            abandonnerRangement(raison)
        }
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
}
