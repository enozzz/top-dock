import AppKit

extension ContenuPastille {
    /// Numéros fictifs des icônes placées (au-delà de ceux de macOS, à part de ceux de l'étagère).
    static let premierIdPlacee: CGWindowID = 0xE000_0000

    /// Numéro fictif stable d'une icône placée (FNV-1a de son app et de son lieu).
    static func idPlacee(_ icone: IconePlacee) -> CGWindowID {
        let lieu = switch icone.lieu {
        case let .bureau(ecran, numero): "\(ecran)#\(numero)"
        case let .groupe(groupe): groupe.uuidString
        }
        var empreinte: UInt32 = 2_166_136_261
        for octet in "\(icone.bundle)@\(lieu)".utf8 {
            empreinte = (empreinte ^ UInt32(octet)) &* 16_777_619
        }
        return premierIdPlacee | (empreinte & 0x0FFF_FFFF)
    }
}

/// Une icône placée montrée dans une pastille : sa « fenêtre » fictive (pid négatif, propre à elle : elle
/// n'est jamais réunie avec une autre), et l'état de son app.
struct PlaceeMontree {
    let icone: IconePlacee
    let fenetre: Fenetre
    let ouverte: Bool
}

// MARK: - Icônes placées

/// « Icônes placées » : une app épinglée sur un bureau ou dans un groupe. Si elle y a déjà une fenêtre,
/// rien de plus (une seule icône) ; sinon une icône placée, dans l'état visuel de l'étagère (atténuée
/// avec un point si l'app tourne, en gris si elle est éteinte), à sa place dans l'ordre courant. Un clic
/// va sur ce bureau, active l'app et ouvre une nouvelle fenêtre par son menu « Nouvelle fenêtre » (une
/// app éteinte est lancée, elle ouvre sa première fenêtre) ; pour un groupe, la nouvelle fenêtre y entre
/// dès que l'index la voit sur ce bureau. Un bureau est retenu par son numéro : fermé, ses icônes
/// placées ne se montrent plus (gardées, elles reviennent avec un bureau de ce numéro).
extension BarresController {
    /// Attente de la fenêtre ouverte par une icône placée dans un groupe.
    struct AttentePlacee {
        let bundle: String
        let bureau: UInt64
        let groupe: UUID
        let avant: Set<CGWindowID>
        let echeance: Date
    }

    static let delaiAttentePlacee: TimeInterval = 10

    /// Icônes placées à montrer dans une pastille de ces fenêtres : celles de son bureau (`placees`) et
    /// celles d'un groupe qui y est, sans fenêtre de leur app à cet endroit.
    func placeesMontrees(
        _ placees: [IconePlacee],
        fenetres: [Fenetre],
        groupeDe: [CGWindowID: UUID]
    ) -> [PlaceeMontree] {
        let presents = Set(fenetres.compactMap { groupeDe[$0.id] })
        let groupees = (dependances.apps?.placees ?? []).filter { icone in
            guard case let .groupe(groupe) = icone.lieu, presents.contains(groupe) else { return false }
            return !fenetres.contains { $0.bundle == icone.bundle && groupeDe[$0.id] == groupe }
        }
        let surLeBureau = placees.filter { icone in !fenetres.contains { $0.bundle == icone.bundle } }
        let source = dependances.appsOuvertes
        return (surLeBureau + groupees).enumerated().map { rang, icone in
            PlaceeMontree(
                icone: icone,
                fenetre: Fenetre(id: ContenuPastille.idPlacee(icone), pid: -pid_t(rang + 1), bundle: icone.bundle),
                ouverte: source?.pid(de: icone.bundle) != nil
            )
        }
    }

    /// Pastille qui manque de place (« +n ») : ses icônes placées passent après ses fenêtres, donc les
    /// premières derrière le « +n » (ordre d'importance par défaut). Pur.
    static func cederPlacees(_ contenus: [ContenuPastille], disposition: DispositionBarre) -> [ContenuPastille] {
        zip(contenus, disposition.pastilles).map { contenu, pastille in
            guard pastille.logos.reste > 0, !contenu.placees.isEmpty else { return contenu }
            var cede = contenu
            cede.fenetres = contenu.fenetres.filter { contenu.placees[$0.id] == nil }
                + contenu.fenetres.filter { contenu.placees[$0.id] != nil }
            return cede
        }
    }

    /// Clic sur une icône placée : aller sur son bureau, puis ouvrir une fenêtre de l'app.
    func ouvrirPlacee(_ icone: IconePlacee, identifiant: String, index: Int) {
        guard let barre = barres[identifiant], let contenu = barre.contenus[safe: index] else { return }
        let bureau = contenu.bureau
        let bundle = icone.bundle
        let toutes = dependances.index.fenetresParBureau.values.flatMap(\.self)
        let avant = Set(toutes.filter { $0.bundle == bundle }.map(\.id))
        if case let .groupe(groupe) = icone.lieu {
            attentePlacee = AttentePlacee(
                bundle: bundle,
                bureau: bureau,
                groupe: groupe,
                avant: avant,
                echeance: horloge().addingTimeInterval(delaiAttentePlacee)
            )
        }
        cliquer(identifiant: identifiant, index: index, focus: false)
        // Pastille d'un autre écran : son bureau arrive sur cet écran-là.
        let ecran = contenu.ecranAutre ?? identifiant
        quandAffiche(bureau, ecran: ecran) { [weak self] in
            self?.ouvrirFenetre(bundle, ecran: ecran)
        }
    }

    /// L'app au premier plan, puis « Nouvelle fenêtre » par son menu ; éteinte, elle est lancée.
    private func ouvrirFenetre(_ bundle: String, ecran: String) {
        guard let source = dependances.appsOuvertes else { return }
        attendreOuverture(de: bundle)
        guard let pid = source.pid(de: bundle), let menusApps = dependances.menusApps else {
            source.ouvrir(bundle)
            return
        }
        source.ouvrir(bundle)
        let nom = dependances.actions.nomApp(pid) ?? bundle
        let cle = UUID()
        taches[cle] = Task { [weak self] in
            let moyen = await Task.detached { ChoixNouvelleFenetre.choisir(dans: menusApps, pid: pid) }.value
            guard let self, !Task.isCancelled else { return }
            taches[cle] = nil
            guard let moyen else {
                annoncerEtMontrer(String(localized: "\(nom) ne propose pas de nouvelle fenêtre"), ecran: ecran)
                return
            }
            _ = await Task.detached { menusApps.ouvrir(moyen, pid: pid) }.value
        }
    }

    /// Plus long en mode performance : la fenêtre n'est vue qu'à une lecture, toutes les 9 s.
    private var delaiAttentePlacee: TimeInterval {
        reglages.modePerformance ? 3 * Self.delaiAttentePlacee : Self.delaiAttentePlacee
    }

    /// À chaque rafraîchissement : la fenêtre attendue par une icône placée dans un groupe y entre dès
    /// que l'index la voit sur son bureau ; après le délai, l'attente est abandonnée (aucune minuterie).
    func verifierAttentePlacee() {
        guard let attente = attentePlacee else { return }
        guard horloge() < attente.echeance else {
            attentePlacee = nil
            return
        }
        let nouvelle = (dependances.index.fenetresParBureau[attente.bureau] ?? [])
            .first { $0.bundle == attente.bundle && !attente.avant.contains($0.id) }
        guard let nouvelle else { return }
        attentePlacee = nil
        ajouterAuGroupe([nouvelle], groupe: attente.groupe)
    }

    /// Menu du clic droit sur une icône placée : ouvrir une fenêtre ici, quitter l'app si elle est ouverte, la
    /// retirer.
    func menuPlacee(_ icone: IconePlacee, fenetre: Fenetre, identifiant: String, index: Int) -> NSMenu {
        let menu = NSMenu()
        let nom = nomEtagere(fenetre)
        menu.addItem(.sectionHeader(title: nom))
        menus.ajouter(menu, String(localized: "Ouvrir une fenêtre ici")) { [weak self] in
            self?.ouvrirPlacee(icone, identifiant: identifiant, index: index)
        }
        // Le logo d'une icône placée n'a pas le numéro du processus : celui de l'app ouverte, s'il y en a une.
        if let pid = dependances.appsOuvertes?.pid(de: icone.bundle) {
            menu.addItem(.separator())
            menus.ajouterQuitter(menu, fenetre: Fenetre(id: fenetre.id, pid: pid, bundle: icone.bundle))
        }
        let groupe: UUID? = if case let .groupe(id) = icone.lieu {
            id
        } else {
            nil
        }
        ajouterAppGardee(menu, bundle: icone.bundle, identifiant: identifiant, groupe: groupe)
        return menu
    }

    /// Ligne de `--diagnostic` : `Placées : <bundle> sur <écran> bureau <n> | dans le groupe « nom », … ;
    /// montrées <écran> logo <id>, …` (ou `aucune`).
    func lignePlacees() -> String {
        let placees = dependances.apps?.placees ?? []
        guard !placees.isEmpty else { return "Placées : aucune" }
        let lieux = placees.map { icone in
            switch icone.lieu {
            case let .bureau(ecran, numero): "\(icone.bundle) sur \(ecran) bureau \(numero)"
            case let .groupe(id): "\(icone.bundle) dans le groupe « \(etatGroupes.groupe(id: id)?.nom ?? "?") »"
            }
        }
        let montrees = barres.keys.sorted().flatMap { identifiant in
            (barres[identifiant]?.contenus ?? [])
                .flatMap { $0.placees.keys.sorted().map { "\(identifiant) logo \($0)" } }
        }
        return "Placées : " + lieux.joined(separator: ", ") + " ; montrées "
            + (montrees.isEmpty ? "aucune" : montrees.joined(separator: ", "))
    }
}
