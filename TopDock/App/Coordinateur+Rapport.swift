import AppKit

// MARK: - Journal d'activité et rapport d'un problème

extension Coordinateur {
    /// Lignes de `--diagnostic` de l'app en marche (aussi jointes à un rapport).
    var lignesEtat: [String] {
        let clavier = "Clavier : \(miseEnPage.clavierAilleurs ? "sur un autre Mac" : "sur ce Mac")"
        return barres.lignesDiagnostic() + [adaptateurs.gestionBureaux?.ligneVoie].compactMap(\.self)
            + miseEnPage.lignesSonde + lignesFocus
            + [suiviBarreMenus.ligneDiagnostic, clavier, sourceSouris.ligneDiagnostic]
            + [adaptateurs.murSouris?.ligneDiagnostic].compactMap(\.self)
    }

    /// Enregistre tout de suite un rapport dans `~/Library/Logs/Top Dock` (`rapport-AAAA-MM-JJ-HHMMSS.txt`),
    /// sans fenêtre ni envoi : l'utilisateur le joint à son signalement s'il le veut. L'activité
    /// est figée à l'instant de la demande ; le journal de macOS, lu hors du fil principal, complète ensuite
    /// le même fichier. Un son confirme l'enregistrement, un bip dit qu'il a échoué.
    @discardableResult
    func enregistrerRapport(archive: ArchiveRapports = .systeme) -> URL? {
        activite.noter(.rapport, "rapport demandé")
        let rapport = figerRapport()
        let nom = RapportActivite.nomFichier(rapport.instant)
        let fichier = archive.enregistrer(rapport.texteFichier(), nom: nom)
        if fichier == nil {
            NSSound.beep()
        } else {
            NSSound(named: "Glass")?.play()
        }
        let instant = rapport.instant
        let debut = instant.addingTimeInterval(-activite.duree)
        Task {
            let lignes = await Task.detached(priority: .utility) {
                RapportsSysteme.lireJournal(depuis: debut, jusqua: instant)
            }.value
            var complet = rapport
            complet.journalSysteme = lignes
            archive.enregistrer(complet.texteFichier(), nom: nom)
        }
        return fichier
    }

    /// Le rapport à cet instant : activité, état des barres (lignes de `--diagnostic`), système, réglages.
    func figerRapport() -> RapportActivite {
        var rapport = RapportActivite(instant: activite.maintenant, activite: activite.entrees())
        rapport.dureeActivite = activite.duree
        rapport.etat = lignesEtat
        let gestion = adaptateurs.autorisations
        let autorisations = Autorisation.allCases.map { "\($0) \(gestion.accordee($0) ? "accordée" : "REFUSÉE")" }
        rapport.systeme = RapportsSysteme.lignesSysteme() + [
            "Autorisations : " + autorisations.joined(separator: ", "),
            "En pause : \(enPause ? "oui" : "non"), écrans en veille : \(ecransEndormis ? "oui" : "non")",
        ]
        rapport.reglagesModifies = RapportActivite.reglagesModifies(reglages)
        return rapport
    }

    /// Événement d'un service, au journal d'activité.
    func noterEvenement(_ evenement: Evenement) {
        let categorie: JournalActivite.Categorie = switch evenement {
        case .apparence: .app
        case .bureaux: .bureaux
        case .ecrans: .ecrans
        case .fenetres: .fenetres
        case .mesures: .mesures
        }
        activite.noter(categorie, "événement \(evenement)\(enPause ? " (en pause : ignoré)" : "")")
    }

    /// Réglages changés, au journal d'activité (les clés seulement).
    func noterReglages(_ anciens: Reglages, _ nouveaux: Reglages) {
        let cles = RapportActivite.clesChangees(anciens, nouveaux)
        guard !cles.isEmpty else { return }
        activite.noter(.reglages, "changés : " + cles.joined(separator: ", "))
    }
}
