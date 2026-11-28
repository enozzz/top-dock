import CoreGraphics

/// Ce qu'une lecture des genres sait de l'instant : l'app au premier plan, Top Dock, et l'horloge.
struct ContexteGenres: Sendable {
    var appDevant: pid_t?
    var monPid: pid_t
    /// Horloge monotone (s), pour les délais des apps sans réponse sûre.
    var instant: Double
}

/// Lit le genre des fenêtres candidates d'une lecture de l'index, hors du fil principal.
///
/// L'accessibilité ne voit que les fenêtres des bureaux affichés : une nouvelle fenêtre affichée est
/// demandée une fois (une lecture par app, délai court), et sa réponse gardée (`SuiviGenres`) ; une
/// fenêtre d'un bureau non affiché garde la règle d'avant jusqu'à ce qu'on la voie. Les fenêtres de
/// Top Dock ne sont jamais demandées (son fil principal répondrait) : `IndexFenetres` les trie lui-même.
struct LecteurGenres {
    nonisolated static func lire(
        _ descriptions: [DescriptionFenetre],
        affichees: Set<CGWindowID>,
        suivi: SuiviGenres,
        systeme: FenetresSysteme,
        contexte: ContexteGenres
    ) -> (genres: [CGWindowID: GenreFenetre], suivi: SuiviGenres) {
        var lecteur = LecteurGenres(suivi: suivi, systeme: systeme, contexte: contexte)
        let candidates = descriptions.filter(ClasseurFenetres.estCandidate)
        lecteur.demander(candidates.filter { affichees.contains($0.id) })
        var genres: [CGWindowID: GenreFenetre] = [:]
        for description in candidates {
            genres[description.id] = lecteur.classer(description)
        }
        // Les apps parties sont oubliées (un pid peut resservir).
        let presentes = Set(candidates.map(\.pid))
        lecteur.garde.natures = lecteur.garde.natures.filter { presentes.contains($0.key) }
        lecteur.garde.echecs = lecteur.garde.echecs.filter { presentes.contains($0.key) }
        return (genres, lecteur.garde)
    }

    private let suivi: SuiviGenres
    private let systeme: FenetresSysteme
    private let contexte: ContexteGenres
    /// Ce qui est gardé pour la lecture suivante.
    private var garde = SuiviGenres()
    /// Fenêtres demandées à l'accessibilité, par app, et les réponses (pas de réponse : l'app n'a pas répondu).
    private var voulues: [pid_t: Set<CGWindowID>] = [:]
    private var lues: [pid_t: [CGWindowID: LectureAX]] = [:]

    private mutating func nature(_ pid: pid_t) -> NatureApp {
        if let connue = garde.natures[pid] ?? suivi.natures[pid] {
            garde.natures[pid] = connue
            return connue
        }
        let lue = pid == contexte.monPid ? NatureApp.reguliere : systeme.nature(de: pid)
        garde.natures[pid] = lue
        return lue
    }

    /// Demande les nouvelles fenêtres affichées, une lecture par app (ni Top Dock ni Coup d'œil), sauf aux
    /// apps sans réponse sûre dont le délai court encore.
    private mutating func demander(_ affichees: [DescriptionFenetre]) {
        for description in affichees where suivi.genres[description.id] == nil
            && description.pid != contexte.monPid && nature(description.pid) != .coupDOeil
        {
            voulues[description.pid, default: []].insert(description.id)
        }
        let accordee = !voulues.isEmpty && systeme.accessibiliteAccordee
        for (pid, fenetres) in voulues {
            guard accordee, suivi.aRedemander(pid, fenetres: fenetres, instant: contexte.instant) else {
                garde.echecs[pid] = suivi.echecs[pid]
                continue
            }
            if let reponse = systeme.lireAX(pid: pid, voulues: fenetres, titres: nature(pid) == .barreDeMenus) {
                lues[pid] = reponse
            } else {
                garde.noterEchec(pid, fenetres: fenetres, instant: contexte.instant, ancien: suivi.echecs[pid])
            }
        }
    }

    /// Genre d'une fenêtre : gardé, sinon lu de la réponse de son app (ou la règle d'avant), et gardé
    /// seulement si la réponse est sûre.
    private mutating func classer(_ description: DescriptionFenetre) -> GenreFenetre {
        if let connu = suivi.genres[description.id] {
            garde.genres[description.id] = connu
            return connu
        }
        let natureApp = nature(description.pid)
        // Réponse de son app, si elle a été demandée pour cette fenêtre.
        let reponse = voulues[description.pid]?.contains(description.id) == true ? lues[description.pid] : nil
        let ax = reponse?[description.id]
        if reponse == nil, let absences = suivi.absences[description.id] {
            garde.absences[description.id] = absences
        }
        // Coup d'œil devant lui-même ne dit pas qui l'a ouvert : le Finder, par défaut.
        let devant = contexte.appDevant == description.pid ? nil : contexte.appDevant
        let genre = ClasseurFenetres.genre(couche: description.couche, nature: natureApp, ax: ax, appDevant: devant)
        // Sûre : l'app l'a décrite (titre compris pour une app de la barre de menus), ou ne l'a pas vue
        // plusieurs fois de suite (pas une fenêtre d'accessibilité) ; Coup d'œil : son hôte est celui de
        // son apparition.
        let provisoire = ax.map { ClasseurFenetres.estProvisoire(genre, nature: natureApp, ax: $0) } ?? false
        let sure = natureApp == .coupDOeil || ax != nil && !provisoire
            || reponse != nil && ax == nil && noterAbsence(description.id)
        if sure {
            garde.genres[description.id] = genre
            garde.absences[description.id] = nil
        } else if provisoire {
            // Toutes ses fenêtres provisoires dans le même échec : redemandée seulement si une autre arrive.
            if garde.echecs[description.pid] == nil {
                garde.noterEchec(
                    description.pid,
                    fenetres: [description.id],
                    instant: contexte.instant,
                    ancien: suivi.echecs[description.pid]
                )
            } else {
                garde.echecs[description.pid]?.fenetres.insert(description.id)
            }
        }
        return genre
    }

    /// Une absence de plus dans la réponse de son app ; vrai à la dernière (le genre est alors gardé).
    private mutating func noterAbsence(_ id: CGWindowID) -> Bool {
        let absences = (suivi.absences[id] ?? 0) + 1
        guard absences < SuiviGenres.absencesGardees else { return true }
        garde.absences[id] = absences
        return false
    }
}

/// Rattache les fenêtres secondaires d'un bureau au logo d'une fenêtre normale de leur app selon le
/// réglage « Fenêtres secondaires ». L'hôte d'une lecture précédente est gardé tant qu'il est là (le nombre
/// ne saute pas d'un logo à l'autre quand on change de document) ; sinon la fenêtre normale la plus
/// récente de son app. Sans fenêtre normale de leur app sur ce bureau, une secondaire prend son propre
/// logo (sinon on ne pourrait plus l'atteindre). Pur.
enum RattachementSecondaires {
    /// Bundle de l'hôte de Coup d'œil par défaut.
    static let finder = "com.apple.finder"

    /// `fenetres` : celles du bureau, dans l'ordre d'usage récent, avec leur genre ; `logos` garde cet
    /// ordre, et chaque liste de `secondaires` aussi. `hotes` : l'hôte de chaque secondaire, lu avant.
    static func rattacher(
        _ fenetres: [(fenetre: Fenetre, genre: GenreFenetre)],
        mode: Reglages.FenetresSecondaires,
        hotes: [CGWindowID: CGWindowID] = [:]
    ) -> (logos: [Fenetre], secondaires: [CGWindowID: [Fenetre]]) {
        let normales = fenetres.filter { $0.genre == .normale }.map(\.fenetre)
        var logos: [Fenetre] = []
        var secondaires: [CGWindowID: [Fenetre]] = [:]
        for (fenetre, genre) in fenetres {
            guard genre.estSecondaire else {
                if genre == .normale {
                    logos.append(fenetre)
                }
                continue
            }
            switch mode {
            case .masquees:
                continue
            case .logoAPart:
                logos.append(fenetre)
            case .dansLeLogo:
                let ancien = hotes[fenetre.id].flatMap { id in normales.first { $0.id == id } }
                if let hote = ancien ?? hote(de: fenetre, genre: genre, parmi: normales) {
                    secondaires[hote.id, default: []].append(fenetre)
                } else {
                    logos.append(fenetre)
                }
            }
        }
        return (logos, secondaires)
    }

    /// La fenêtre normale la plus récente de son app ; pour Coup d'œil, de l'app qui l'a ouvert, sinon
    /// du Finder.
    private static func hote(de fenetre: Fenetre, genre: GenreFenetre, parmi normales: [Fenetre]) -> Fenetre? {
        guard case let .coupDOeil(pid) = genre else {
            return normales.first { $0.pid == fenetre.pid }
        }
        return pid.flatMap { pid in normales.first { $0.pid == pid } } ?? normales.first { $0.bundle == finder }
    }
}
