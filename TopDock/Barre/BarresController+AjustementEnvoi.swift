import AppKit

// MARK: - Fenêtres envoyées sur un autre écran

/// macOS envoie une fenêtre sur le bureau d'un autre écran sans changer sa taille : venue d'un écran plus
/// grand, elle peut dépasser par le haut (barre de titre hors d'atteinte), par le bas ou par les côtés. Des
/// apps se replacent elles-mêmes ; d'autres ignorent même que leur fenêtre a bougé (`FenetrePosable`). Une
/// fois arrivée, elle est ramenée dans la zone utile de son nouvel écran (`CadreDansEcran`), sans le Dock
/// ni la barre de menus. macOS ne donne une fenêtre à l'accessibilité que sur un bureau affiché : envoyée
/// sur un bureau caché, elle attend qu'il le soit (relu à chaque `rafraichir`), et la suit si elle passe
/// sur un autre bureau du même écran. Un bureau montré le temps d'un survol ne compte pas : l'essai attend
/// qu'on y reste. Un envoi sur le même écran garde le cadre, qui y tenait déjà.
extension BarresController {
    /// Essais de suite sans élément d'accessibilité ou lue sur un autre écran avant d'y renoncer (app qui ne
    /// répond pas à l'accessibilité, fenêtre ramenée à la main sur un autre écran) ; le compte repart à chaque
    /// affichage du bureau.
    static let echecsAjustementMax = 4
    /// Essais en tout, quels que soient les affichages : une app qui ne répond pas ne retient pas la file
    /// des actions à chaque visite de son bureau.
    static let essaisAjustementMax = 12
    /// Ajustements d'une même fenêtre au plus : une app qui la replace chaque fois l'emporte.
    static let ajustementsMax = 2
    /// Lectures dans l'écran, à `relectureAjustement` d'écart, avant de l'oublier.
    static let lecturesDedans = 2
    /// Attente entre deux essais, sans compter les `rafraichir` qui tombent entre-temps : l'accessibilité peut
    /// ne pas avoir encore la fenêtre arrivée, et macOS ou l'app peuvent la replacer après coup.
    static let relectureAjustement: Duration = .milliseconds(300)

    /// Les fenêtres arrivées sur le bureau d'un autre écran que celui qu'elles ont quitté sont notées, puis
    /// ramenées aussitôt dans leur nouvel écran si leur bureau est affiché.
    func noterAAjuster(
        _ arrivees: [CGWindowID],
        vers bureau: UInt64,
        departs: [CGWindowID: (fenetre: Fenetre, bureau: UInt64)]
    ) {
        guard !arrivees.isEmpty else { return }
        let espaces = espacesAjustement()
        guard let ecran = espaces.ecran(duBureau: bureau) else { return }
        let affiche = espaces.contains { $0.actif == bureau }
        for id in arrivees {
            guard let depart = departs[id], espaces.ecran(duBureau: depart.bureau) != ecran else { continue }
            geste.jetonAjustement &+= 1
            geste.aAjuster[id] = FenetreAAjuster(
                fenetre: depart.fenetre,
                bureau: bureau,
                ecran: ecran,
                jeton: geste.jetonAjustement
            )
            if !affiche {
                noter(
                    .operation,
                    "fenêtre \(id) à ramener dans l'écran \(ecran) quand le bureau \(bureau) sera affiché"
                )
            }
        }
        ajusterEnvoyees(espaces: espaces)
    }

    /// Essaie de ramener chaque fenêtre en attente dont le bureau est affiché ; oublie celles fermées,
    /// parties sur un autre écran, ou dont l'écran n'est plus là.
    func ajusterEnvoyees(espaces: [BureauxEcran]) {
        guard actif, !ecransInstables, !geste.aAjuster.isEmpty else { return }
        // Un retour au bureau de départ demandé (fin d'un survol) l'emporte sur ce que macOS signale encore.
        let affiches = Set(espaces.map { bureauAffiche($0.identifiant, actif: $0.actif) })
        for (id, attente) in geste.aAjuster where !attente.enCours {
            guard let bureau = bureauSuivi(id, attente: attente, espaces: espaces),
                  let cible = ecranCible(attente.ecran)
            else {
                geste.aAjuster[id] = nil
                continue
            }
            geste.aAjuster[id]?.bureau = bureau
            guard affiches.contains(bureau), !montreParUnSurvol(bureau, ecran: attente.ecran) else {
                // Bureau caché : au prochain affichage, l'essai part aussitôt et ses échecs recomptent de zéro.
                // Une relecture déjà prévue n'y peut plus rien (`relecture` ne vaut plus son numéro).
                if attente.echecs > 0 || attente.relecture != nil {
                    geste.aAjuster[id]?.echecs = 0
                    geste.aAjuster[id]?.relecture = nil
                }
                continue
            }
            guard attente.relecture == nil else { continue }
            geste.aAjuster[id]?.enCours = true
            geste.aAjuster[id]?.essais += 1
            let actions = dependances.actions
            let jeton = attente.jeton
            Task { [weak self] in
                let resultat = await actions.ramener(attente.fenetre, vers: cible)
                self?.finAjustement(id, jeton: jeton, resultat)
            }
        }
    }

    /// Bureau montré par un survol, la visite d'un autre écran ou un aperçu en taille réelle, que la sortie
    /// ramène à son bureau de départ : pas encore affiché pour de bon. La file des actions reste libre pour
    /// le clic qui finit le survol, et ces passages ne comptent pas comme des essais.
    func montreParUnSurvol(_ bureau: UInt64, ecran: String) -> Bool {
        if let survol, survol.bascule, survol.ecran == ecran, survol.origine != bureau {
            return true
        }
        if let visite = visiteAutreEcran, visite.ecran == ecran, visite.origine != bureau {
            return true
        }
        if let visite = visiteApercu, visite.ecran == ecran, visite.origine != bureau {
            return true
        }
        return false
    }

    /// Fin d'un survol ou d'une visite (`fini`) : un bureau où l'on est resté (clic) est essayé 0,3 s plus tard,
    /// après les actions du clic (premier plan) ; les `rafraichir` d'ici là attendent. Revenu au bureau de
    /// départ, rien ne part.
    func relancerAjustementsApresSurvol(si fini: Bool) {
        guard fini, actif, !geste.aAjuster.isEmpty else { return }
        geste.jetonAjustement &+= 1
        let relecture = geste.jetonAjustement
        for (id, attente) in geste.aAjuster where !attente.enCours {
            geste.aAjuster[id]?.relecture = relecture
        }
        apres(Self.relectureAjustement) { [weak self] in
            self?.finRelecture(relecture)
        }
    }

    /// Relecture `numero` échue : les attentes qui l'attendaient sont libres, puis essayées si les barres sont
    /// là (masquées, elles ne lisent pas les bureaux).
    private func finRelecture(_ numero: UInt64) {
        for (id, attente) in geste.aAjuster where attente.relecture == numero {
            geste.aAjuster[id]?.relecture = nil
        }
        guard actif else { return }
        ajusterEnvoyees(espaces: espacesAjustement())
    }

    /// Barres masquées : les relectures prévues sont annulées avec leurs tâches ; les essais repartent au
    /// prochain `rafraichir`.
    func oublierRelecturesAjustement() {
        for id in geste.aAjuster.keys {
            geste.aAjuster[id]?.relecture = nil
            geste.aAjuster[id]?.echecs = 0
        }
    }

    /// Bureaux lus une fois par survol (`EspacesSurvol`) : pas de lecture synchrone du serveur de fenêtres
    /// pendant la loupe.
    private func espacesAjustement() -> [BureauxEcran] {
        espacesSurvol.lire(maintenant: horloge()) { dependances.espaces.lire() }
    }

    /// Zone utile d'un écran et cadres des écrans (coordonnées du haut), `nil` s'il n'est plus là.
    func ecranCible(_ identifiant: String) -> EcranCible? {
        let ecrans = dependances.ecrans.ecrans
        guard let ecran = ecrans.first(where: { $0.identifiant == identifiant }) else { return nil }
        return EcranCible(
            zone: CadreDansEcran.zone(ecran, visible: dependances.cadreVisible(ecran)),
            cadre: ecran.cadreHaut,
            autres: ecrans.filter { $0.identifiant != identifiant }.map(\.cadreHaut)
        )
    }

    /// Le bureau où la barre montre la fenêtre (l'arrivée d'un envoi que l'index n'a pas encore vu), s'il est
    /// sur l'écran de son arrivée ; `nil` si elle est fermée ou partie sur un autre écran (renvoyée, écran
    /// débranché dont macOS a déplacé les bureaux).
    private func bureauSuivi(_ id: CGWindowID, attente: FenetreAAjuster, espaces: [BureauxEcran]) -> UInt64? {
        guard let montre = geste.envoyees[id]?.arrivee ?? fenetreEtBureau(id)?.bureau else { return nil }
        return espaces.ecran(duBureau: montre) == attente.ecran ? montre : nil
    }

    private func finAjustement(_ id: CGWindowID, jeton: UInt64, _ resultat: AjustementFenetre) {
        // Remplacée entre-temps (renvoyée) : ce résultat ne vaut plus pour elle.
        guard var attente = geste.aAjuster[id], attente.jeton == jeton else { return }
        attente.enCours = false
        var garder = bilan(id, &attente, resultat)
        if garder, attente.essais >= Self.essaisAjustementMax {
            noter(.operation, "fenêtre \(id) pas ramenée dans l'écran \(attente.ecran) : trop d'essais")
            garder = false
        }
        guard garder else {
            geste.aAjuster[id] = nil
            return
        }
        // Un numéro par relecture : une relecture prévue avant un aller-retour de bureau ne lance pas un
        // second essai à côté de celui de l'affichage suivant.
        geste.jetonAjustement &+= 1
        let relecture = geste.jetonAjustement
        attente.relecture = relecture
        geste.aAjuster[id] = attente
        apres(Self.relectureAjustement) { [weak self] in
            self?.finRelecture(relecture)
        }
    }

    /// Note le résultat d'un essai au journal et dans son attente ; `false` si la fenêtre n'est plus à
    /// essayer.
    private func bilan(_ id: CGWindowID, _ attente: inout FenetreAAjuster, _ resultat: AjustementFenetre) -> Bool {
        let ecran = attente.ecran
        switch resultat {
        case let .ajustee(avant, apres):
            if let precedent = attente.avant, CadreDansEcran.proches(precedent, avant) {
                noter(
                    .operation,
                    "fenêtre \(id) pas restée dans l'écran \(ecran) : de nouveau \(Self.texteCadreFenetre(avant)), "
                        + "refusé par son app ou replacée par elle"
                )
            } else {
                noter(
                    .operation,
                    "fenêtre \(id) ramenée dans l'écran \(ecran) : "
                        + "\(Self.texteCadreFenetre(avant)) → \(Self.texteCadreFenetre(apres))"
                )
            }
            attente.avant = avant
            attente.ajustements += 1
            attente.dedans = 0
            // Relue pour s'assurer qu'elle y est restée.
            return attente.ajustements < Self.ajustementsMax
        case let .dejaDedans(place):
            attente.dedans += 1
            // Relue une fois de plus : une app se replace parfois elle-même un instant après l'arrivée.
            guard attente.dedans >= Self.lecturesDedans else { return true }
            if attente.ajustements == 0 {
                noter(.operation, "fenêtre \(id) déjà dans l'écran \(ecran) : \(Self.texteCadreFenetre(place))")
            }
            return false
        case .refusee:
            noter(.operation, "fenêtre \(id) pas ramenée dans l'écran \(ecran) : refusé par son app")
            return false
        case .ailleurs, .inaccessible:
            // Sans élément d'accessibilité, ou lue sur un autre écran (cadre pas encore à jour juste après
            // l'envoi, ou fenêtre ramenée là à la main) : essayée de nouveau. Bureau quitté pendant l'essai :
            // le compte repart au prochain `rafraichir` ou à la relecture, qui le voient caché.
            attente.echecs += 1
            guard attente.echecs >= Self.echecsAjustementMax else { return true }
            let raison = if case let .ailleurs(place) = resultat {
                "sur un autre écran, laissée où elle est (\(Self.texteCadreFenetre(place)))"
            } else {
                "sans accessibilité"
            }
            noter(.operation, "fenêtre \(id) pas ramenée dans l'écran \(ecran) : \(raison)")
            return false
        }
    }

    /// Ligne de `--diagnostic`, seulement s'il y a des fenêtres en attente :
    /// « Fenêtres à ramener : 10 (bureau 8, écran B[, en cours | , relecture attendue]), … ».
    var ligneAjustements: String? {
        guard !geste.aAjuster.isEmpty else { return nil }
        let liste = geste.aAjuster.keys.sorted().compactMap { id -> String? in
            guard let attente = geste.aAjuster[id] else { return nil }
            let etat = attente.enCours ? ", en cours" : attente.relecture != nil ? ", relecture attendue" : ""
            return "\(id) (bureau \(attente.bureau), écran \(attente.ecran)\(etat))"
        }
        return "Fenêtres à ramener : " + liste.joined(separator: ", ")
    }

    /// « 1600×1300 en 100,-200 » : des nombres seulement (journal d'activité).
    nonisolated static func texteCadreFenetre(_ cadre: CGRect) -> String {
        "\(Int(cadre.width))×\(Int(cadre.height)) en \(Int(cadre.minX)),\(Int(cadre.minY))"
    }
}

/// Une fenêtre arrivée sur le bureau d'un autre écran, à ramener dans la zone utile de cet écran.
struct FenetreAAjuster: Equatable {
    let fenetre: Fenetre
    /// Son bureau : celui de l'arrivée, ou un autre du même écran où elle est passée depuis.
    var bureau: UInt64
    /// L'écran de son arrivée.
    let ecran: String
    /// Numéro de l'attente : le résultat d'un essai lancé pour une attente remplacée depuis est ignoré.
    let jeton: UInt64
    /// Essais de suite sans élément d'accessibilité ou lue sur un autre écran, depuis le dernier affichage.
    var echecs = 0
    /// Essais en tout.
    var essais = 0
    /// Ajustements déjà faits.
    var ajustements = 0
    /// Sa place avant le dernier ajustement.
    var avant: CGRect?
    /// Lectures dans l'écran depuis le dernier ajustement.
    var dedans = 0
    /// Un essai est en cours.
    var enCours = false
    /// Numéro de la relecture prévue après le dernier essai : le suivant l'attend, pas le prochain
    /// `rafraichir`.
    var relecture: UInt64?
}

extension [BureauxEcran] {
    /// L'écran d'un bureau (plein écran compris).
    func ecran(duBureau bureau: UInt64) -> String? {
        first { $0.tous.contains { $0.id == bureau } }?.identifiant
    }
}
