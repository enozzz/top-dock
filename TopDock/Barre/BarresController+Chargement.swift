import AppKit

// MARK: - Confirmation par maintien des cibles

/// Poubelle, dupliquer et cisaille ne s'arment qu'après un maintien (`ChargementCible`) : un anneau se
/// remplit autour de la cible, elle s'allume une fois armée, et l'action se fait au relâchement.
extension BarresController {
    /// Tolérance au-delà du bord de la pastille, du côté de la cible du bord (la main qui continue de
    /// quelques points après la poubelle) : 24 pt de côté, 10 pt sous la bande.
    static let toleranceCote: CGFloat = 24
    static let toleranceDessous: CGFloat = 10
    /// Indice donné une fois, quand une cible est relâchée avant d'être armée.
    static let indiceMaintien = String(localized: "Maintenez jusqu'à ce que l'anneau soit plein")

    /// Où est la souris pour le maintien de `genre` : dans la pastille, ou juste au-delà de son bord du
    /// côté de cette cible (si elle touche ce bord). Comme le reste de la barre, la pastille compte depuis
    /// le haut de l'écran : une souris plaquée contre le bord haut pendant le glisser y est.
    func placeMaintien(
        _ point: CGPoint,
        genre: GenreCible?,
        geometrie: GeometrieGeste?
    ) -> (dedans: Bool, tolerance: Bool) {
        guard let geometrie else { return (false, false) }
        var pastille = geometrie.pastille.insetBy(dx: -0.5, dy: -0.5)
        let hautEcran = geste.prise.flatMap { barres[$0.ecran]?.ecran.cadreHaut.minY } ?? pastille.minY
        let haut = min(pastille.minY, hautEcran)
        pastille = CGRect(x: pastille.minX, y: haut, width: pastille.width, height: pastille.maxY - haut)
        if BarresController.contient(pastille, point) {
            return (true, false)
        }
        guard let genre, let zone = geometrie.cibles.first(where: { $0.genre == genre }),
              point.y >= pastille.minY, point.y <= pastille.maxY + Self.toleranceDessous
        else {
            return (false, false)
        }
        let aDroite = zone.zone.upperBound >= geometrie.pastille.maxX - 0.5
            && point.x > pastille.maxX && point.x <= pastille.maxX + Self.toleranceCote
        let aGauche = zone.zone.lowerBound <= geometrie.pastille.minX + 0.5
            && point.x < pastille.minX && point.x >= pastille.minX - Self.toleranceCote
        return (false, aDroite || aGauche)
    }

    /// Souris assez près pour viser un receveur (logo seul, groupe) : dans la pastille (depuis le haut de
    /// l'écran, comme `placeMaintien`), ou jusqu'à `toleranceDessous` sous elle, dans sa largeur. Plus loin,
    /// le fantôme reste collé au bord mais ne vise plus rien.
    func receveurAPortee(_ point: CGPoint, geometrie: GeometrieGeste) -> Bool {
        if placeMaintien(point, genre: nil, geometrie: geometrie).dedans {
            return true
        }
        let pastille = geometrie.pastille.insetBy(dx: -0.5, dy: -0.5)
        return point.x >= pastille.minX && point.x <= pastille.maxX && point.y > pastille.maxY
            && point.y <= pastille.maxY + Self.toleranceDessous
    }

    /// Un mouvement pendant le geste : `genre`, la cible à maintien sous le centre du fantôme (ou aucune).
    @discardableResult
    func chargerCible(_ genre: GenreCible?, point: CGPoint, geometrie: GeometrieGeste?) -> EtatChargement {
        let place = placeMaintien(point, genre: genre, geometrie: geometrie)
        let zone = genre.flatMap { genre in geometrie?.cibles.first { $0.genre == genre } }
        // Le curseur sur l'icône même de la cible (et pas seulement dans sa zone) : la voie rapide.
        let icone = zone.map { $0.cadre.minX - 2 ... $0.cadre.maxX + 2 }
        let etat = geste.chargement.suivre(
            genre,
            curseurDedans: place.dedans && icone?.contains(point.x) == true,
            dansLaPastille: place.dedans,
            dansLaTolerance: place.tolerance,
            point: point,
            a: horloge()
        )
        appliquerChargement(etat)
        return etat
    }

    /// Montre l'état du chargement (anneau, étiquette, cible armée, annonce) et planifie l'armement. Rien
    /// si l'état n'a pas changé : aucun travail à chaque mouvement de la souris.
    func appliquerChargement(_ etat: EtatChargement) {
        let avant = geste.etatChargement
        guard etat != avant else { return }
        geste.etatChargement = etat
        guard let prise = geste.prise, let vue = barres[prise.ecran]?.panel.vue else { return }
        let maintenant = horloge()
        switch etat {
        case .aucun:
            geste.armementCible?.cancel()
            geste.armementCible = nil
            vue.chargerCible(nil, bureau: prise.bureau, fin: maintenant, duree: 0)
            if case .aucune = geste.cible {
                geste.fantome?.montrerEtiquette(nil, estompe: false)
            }
        case let .chargement(genre, debut, fin):
            // L'anneau suit toujours le maintien de base (début + 0,8 s), même sur la voie rapide : il ne
            // paraît jamais plein sans armement, et il se remplit d'un coup à l'armement.
            let finAnneau = debut.addingTimeInterval(ChargementCible.duree)
            vue.chargerCible(
                genre,
                bureau: prise.bureau,
                fin: finAnneau,
                duree: finAnneau.timeIntervalSince(maintenant)
            )
            geste.fantome?.montrerEtiquette(etiquetteMaintien(genre, prise: prise, armee: false), estompe: false)
            planifierArmement(fin, depuis: avant)
        case let .armee(genre):
            geste.armementCible?.cancel()
            geste.armementCible = nil
            vue.chargerCible(genre, bureau: prise.bureau, fin: maintenant, duree: 0)
            if avant.genreArme != genre {
                geste.annoncer(Self.annonceArmee(genre))
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }
    }

    /// « Maintenir pour fermer 2 fenêtres » pendant le chargement, « Relâcher pour … » une fois armée ;
    /// « Retirer de Travail » pour la cible sans maintien. Une phrase entière par cas, pour la traduction.
    func etiquetteMaintien(_ genre: GenreCible, prise: PriseGeste, armee: Bool) -> String {
        switch genre {
        case .poubelle:
            Self.etiquetteFermer(nombreJete(prise), armee: armee)
        case .cisaille:
            Self.etiquetteDissoudre(groupeEmporte(prise)?.nom, armee: armee)
        case .sortir:
            groupePris(prise).map { String(localized: "Retirer de \($0.nom)", comment: "Group name") }
                ?? String(localized: "Retirer du groupe")
        case .dupliquer:
            Self.etiquetteDupliquer(priseDansSelection(prise) ? nil : groupeEmporte(prise)?.nom, armee: armee)
        }
    }

    private static func etiquetteFermer(_ nombre: Int?, armee: Bool) -> String {
        switch (nombre, armee) {
        case let (nombre?, true): String(localized: "Relâcher pour fermer \(nombre) fenêtres")
        case let (nombre?, false): String(localized: "Maintenir pour fermer \(nombre) fenêtres")
        case (nil, true): String(localized: "Relâcher pour fermer")
        case (nil, false): String(localized: "Maintenir pour fermer")
        }
    }

    private static func etiquetteDissoudre(_ nom: String?, armee: Bool) -> String {
        switch (nom, armee) {
        case let (nom?, true): String(localized: "Relâcher pour dissoudre \(nom)", comment: "Group name")
        case let (nom?, false): String(localized: "Maintenir pour dissoudre \(nom)", comment: "Group name")
        case (nil, true): String(localized: "Relâcher pour dissoudre")
        case (nil, false): String(localized: "Maintenir pour dissoudre")
        }
    }

    private static func etiquetteDupliquer(_ nom: String?, armee: Bool) -> String {
        switch (nom, armee) {
        case let (nom?, true): String(localized: "Relâcher pour dupliquer \(nom)", comment: "Group name")
        case let (nom?, false): String(localized: "Maintenir pour dupliquer \(nom)", comment: "Group name")
        case (nil, true): String(localized: "Relâcher pour ouvrir une nouvelle fenêtre")
        case (nil, false): String(localized: "Maintenir pour ouvrir une nouvelle fenêtre")
        }
    }

    /// Une seule tâche par chargement : elle arme la cible à l'instant prévu si la souris n'a plus bougé.
    private func planifierArmement(_ fin: Date, depuis avant: EtatChargement) {
        if case let .chargement(_, _, finAvant) = avant, finAvant == fin, geste.armementCible != nil {
            return
        }
        geste.armementCible?.cancel()
        let attendre = dependances.attendre
        let generation = geste.generation
        let delai = max(0, fin.timeIntervalSince(horloge()))
        geste.armementCible = Task { [weak self] in
            try? await attendre(.milliseconds(Int((delai * 1000).rounded(.up))))
            guard let self, !Task.isCancelled, geste.generation == generation, let prise = geste.prise else { return }
            geste.armementCible = nil
            let etat = geste.chargement.etat(a: horloge())
            appliquerChargement(etat)
            if let genre = etat.genreArme, geste.cible != .cible(genre) {
                geste.cible = .cible(genre)
                montrer(.cible(genre), prise: prise)
            }
        }
    }

    /// La cible au relâchement (une cible pas encore armée n'en est pas une : l'indice est alors donné).
    func cibleAuRelachement(_ prise: PriseGeste, en point: CGPoint) -> CibleDepot {
        let cible = cible(au: point, armer: false)
        if cible == .aucune {
            signalerLacherTropTot(ecran: prise.ecran)
        }
        return cible
    }

    /// Relâché avant que la cible soit armée : rien ne se passe ; une seule fois, la bulle dit comment faire.
    func signalerLacherTropTot(ecran: String) {
        guard case .chargement = geste.etatChargement, !geste.indiceMaintienDonne else { return }
        geste.indiceMaintienDonne = true
        annoncerEtMontrer(Self.indiceMaintien, ecran: ecran)
    }

    /// Fin du geste ou Échap : plus de chargement.
    func oublierChargement() {
        geste.chargement.annuler()
        geste.armementCible?.cancel()
        geste.armementCible = nil
        geste.etatChargement = .aucun
    }

    static func annonceArmee(_ genre: GenreCible) -> String {
        switch genre {
        case .poubelle: String(localized: "Relâcher pour fermer")
        case .dupliquer: String(localized: "Relâcher pour dupliquer")
        case .cisaille: String(localized: "Relâcher pour dissoudre le groupe")
        case .sortir: String(localized: "Relâcher pour retirer du groupe")
        }
    }

    /// « chargement poubelle 0.42 », « poubelle armée », ou rien (fin de la ligne `Fantôme`).
    func texteChargement() -> String? {
        switch geste.etatChargement {
        case .aucun: nil
        case let .chargement(genre, _, _):
            "chargement \(genre.rawValue) " + String(format: "%.2f", geste.etatChargement.progression(a: horloge()))
        case let .armee(genre): "\(genre.rawValue) armée"
        }
    }
}
