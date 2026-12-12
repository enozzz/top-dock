import AppKit

// MARK: - Masquage automatique

/// Top Dock caché hors survol, comme le Dock (`MasquageAutomatique` pour les règles et le calcul). La barre de chaque
/// écran garde sa place, sa disposition et sa fenêtre : seule la fenêtre remonte hors de l'écran (`cadreFenetre`) ou
/// s'efface, et elle revient exactement où elle était. Cachée, elle ne reçoit ni clics ni souris, ne publie aucune zone
/// à l'interception, et seule sa bande au repos reste donnée à l'écoute des glissements de fenêtres, qui la fait
/// apparaître. La souris est lue par le moniteur des zones de la barre de menus (`suivreSourisZones`), seulement tant
/// que le masquage vaut pour une barre ; aucune attente ne tourne au repos.
extension BarresController {
    // MARK: État

    /// Pourquoi le masquage ne cache pas la barre de cet écran, le réglage allumé : VoiceOver (la barre reste à portée
    /// de son curseur), ou la barre de menus que macOS masque et que la barre suit déjà (« Se cacher avec la barre de
    /// menus ») : elle se cache et revient avec elle, sans seconde animation.
    func suspensionMasquage(_ identifiant: String) -> String? {
        if voiceOverActif() {
            return "VoiceOver"
        }
        if barreMenusMasqueeParMacOS(), reglages(de: identifiant).suivreBarreMenus {
            return "barre de menus masquée par macOS"
        }
        return nil
    }

    func masquageEffectif(_ identifiant: String) -> Bool {
        reglages.masquageAutomatique && suspensionMasquage(identifiant) == nil
    }

    func phaseMasquage(_ identifiant: String) -> MasquageAutomatique.Phase {
        if let phase = masquage.phases[identifiant] {
            return phase
        }
        return masquageEffectif(identifiant) ? .cachee : .affichee
    }

    /// La barre de cet écran n'est pas entièrement là (cachée, ou en route) : ni zones de clic, ni zones de la barre
    /// de menus.
    func masqueeAuto(_ identifiant: String) -> Bool {
        phaseMasquage(identifiant) != .affichee
    }

    func progressionMasquage(_ identifiant: String) -> CGFloat {
        masquage.progressions[identifiant] ?? (phaseMasquage(identifiant) == .cachee ? 0 : 1)
    }

    /// Style de la fenêtre de cet écran : celui de son animation en cours, ou celui d'aujourd'hui une fois cachée (un
    /// écran posé au-dessus entre-temps la fait passer sur place).
    private func styleCourant(_ identifiant: String) -> MasquageAutomatique.Style {
        phaseMasquage(identifiant) == .cachee ? styleMasquage(identifiant)
            : masquage.styles[identifiant] ?? styleMasquage(identifiant)
    }

    func styleMasquage(_ identifiant: String) -> MasquageAutomatique.Style {
        MasquageAutomatique.style(
            performance: reglages.modePerformance,
            animationsReduites: dependances.apparence.animationsReduites,
            sousUnEcran: masquage.sousUnEcran.contains(identifiant)
        )
    }

    /// Remontée de la fenêtre de `barre`, dont le cadre voulu est `cadre` sans elle (`cadreFenetre`).
    func decalageMasquage(_ barre: Barre, cadre: NSRect) -> CGFloat {
        let identifiant = barre.ecran.identifiant
        let progression = progressionMasquage(identifiant)
        guard progression < 1 else { return 0 }
        return MasquageAutomatique.decalage(
            progression: progression,
            style: styleCourant(identifiant),
            course: barre.ecran.cadre.maxY - cadre.minY
        )
    }

    /// Opacité de la fenêtre de cet écran (1 hors masquage).
    func alphaMasquage(_ identifiant: String) -> CGFloat {
        let phase = phaseMasquage(identifiant)
        guard phase != .affichee else { return 1 }
        return MasquageAutomatique.alpha(
            progression: progressionMasquage(identifiant),
            style: styleCourant(identifiant),
            phase: phase
        )
    }

    /// Cachée ou en train de se cacher, la fenêtre laisse passer souris et clics vers ce qui est dessous ; en train
    /// d'apparaître, elle les reçoit déjà, comme le Dock.
    func sourisIgnoreeMasquage(_ identifiant: String) -> Bool {
        let phase = phaseMasquage(identifiant)
        return phase == .cachee || phase == .disparition
    }

    /// La fenêtre de cet écran prend la hauteur et l'opacité de son masquage, d'un bloc, sans redisposer (comme quand
    /// elle suit la barre de menus).
    func poserMasquage(_ identifiant: String) {
        guard let barre = barres[identifiant] else { return }
        let panel = barre.panel
        let ignorer = sourisIgnoreeMasquage(identifiant)
        if panel.ignoresMouseEvents != ignorer {
            panel.ignoresMouseEvents = ignorer
        }
        guard barre.visible else { return }
        let haut = cadreFenetre(barre).minY
        if panel.frame.minY != haut {
            panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: haut))
        }
        panel.alphaValue = alphaMasquage(identifiant)
    }

    /// Bande de la fenêtre de la barre au repos, en coordonnées du haut (en haut de l'écran, quel que soit son
    /// masquage) : là où une fenêtre glissée la fait apparaître, et l'origine où viser ses pastilles.
    func bandeRepos(_ barre: Barre) -> CGRect {
        CGRect(
            x: barre.panel.frame.minX,
            y: barre.ecran.cadreHaut.minY,
            width: barre.panel.frame.width,
            height: barre.ecran.hauteurBarreMenus
        )
    }

    /// Écrans sous un autre écran, relus avec les écrans à chaque rafraîchissement (pas à chaque mouvement). Un écran
    /// posé au-dessus ou retiré : les barres cachées passent aussitôt au style qui lui convient.
    func noterEcransMasquage(_ ecrans: [Ecran]) {
        guard reglages.masquageAutomatique else { return }
        let sous = Set(ecrans.filter { $0.aUnEcranAuDessus(parmi: ecrans) }.map(\.identifiant))
        guard sous != masquage.sousUnEcran else { return }
        masquage.sousUnEcran = sous
        for identifiant in barres.keys where phaseMasquage(identifiant) == .cachee {
            poserMasquage(identifiant)
        }
    }

    // MARK: Réglage et événements

    /// Remet chaque barre dans l'état que veut le réglage (à chaque rafraîchissement, réglage changé, menu fermé) :
    /// une barre nouvelle naît cachée, une barre dont le masquage est coupé ou suspendu revient, une barre affichée que
    /// la souris a quittée se cachera.
    func actualiserMasquage() {
        observerVoiceOver(voiceOverUtile)
        guard actif, reglages.masquageAutomatique || masquage.phases.values.contains(where: { $0 != .affichee }) else {
            return
        }
        // Mission Control refermé, la souris restée au bord : le prochain mouvement réessaie (une lecture de
        // CGWindowList par rafraîchissement au plus).
        masquage.refusMissionControl.removeAll()
        for identifiant in barres.keys.sorted() {
            guard let barre = barres[identifiant] else { continue }
            let effectif = masquageEffectif(identifiant)
            guard let phase = masquage.phases[identifiant] else {
                // Barre nouvelle (lancement, écran branché, réveil) : cachée d'emblée si le masquage vaut.
                masquage.phases[identifiant] = effectif ? .cachee : .affichee
                masquage.progressions[identifiant] = effectif ? 0 : 1
                masquage.styles[identifiant] = styleMasquage(identifiant)
                if effectif {
                    poserMasquage(identifiant)
                }
                continue
            }
            if !effectif {
                if phase == .cachee || phase == .disparition {
                    let raison: MasquageAutomatique.Raison = reglages.masquageAutomatique ? .suspendu : .reglageCoupe
                    apparaitre(identifiant, raison: raison, sousLaSouris: false)
                }
            } else if phase == .affichee || phase == .apparition, barre.visible, !sourisSurSaBarre(identifiant) {
                planifierDisparition(identifiant)
            }
        }
        suivreSourisZones()
    }

    /// Le réglage vient d'être allumé ou coupé (Préférences, clic droit) : les barres déjà là partent de leur place,
    /// pour glisser hors de l'écran une fois la souris partie, plutôt que de disparaître d'un coup comme une barre
    /// nouvelle. Coupé, `actualiserMasquage` fait revenir celles qui sont cachées.
    func masquageReglageChange() {
        noter(.reglages, reglages.masquageAutomatique ? "masquage automatique allumé" : "masquage automatique coupé")
        guard reglages.masquageAutomatique else {
            observerVoiceOver(voiceOverUtile)
            return
        }
        // Une barre cachée pour une autre raison (plein écran) reviendra cachée.
        for (identifiant, barre) in barres where masquage.phases[identifiant] == nil {
            masquage.phases[identifiant] = barre.visible ? .affichee : .cachee
            masquage.progressions[identifiant] = barre.visible ? 1 : 0
        }
    }

    /// VoiceOver compte pour le masquage automatique (suspendu) et pour l'étagère cachée au repos (montrée).
    var voiceOverUtile: Bool {
        actif && (reglages.masquageAutomatique || reglages.etagereAuSurvol)
    }

    /// VoiceOver allumé ou coupé en cours de route : le masquage se suspend ou reprend aussitôt, et l'étagère cachée au
    /// repos apparaît ou repart, sans attendre le filet des barres. Observé seulement l'un de ces réglages allumé.
    func observerVoiceOver(_ utile: Bool) {
        guard utile != (observationVoiceOver != nil) else { return }
        guard utile else {
            observationVoiceOver?.invalidate()
            observationVoiceOver = nil
            return
        }
        observationVoiceOver = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
            let barres = self
            Task { @MainActor in
                barres?.noter(.reglages, "VoiceOver changé : masquage et étagère relus")
                barres?.voiceOverChange()
            }
        }
    }

    /// VoiceOver changé : l'étagère cachée au repos est relue (`etagereMontree`), puis le masquage (`rafraichir` le
    /// fait aussi).
    func voiceOverChange() {
        guard reglages.etagereAuSurvol else {
            actualiserMasquage()
            return
        }
        rafraichir(force: true)
    }

    /// Le moniteur des zones est utile au masquage : une barre visible au moins où il vaut.
    var ecouteMasquage: Bool {
        actif && reglages.masquageAutomatique
            && barres.contains { identifiant, barre in barre.visible && masquageEffectif(identifiant) }
    }

    /// Mouvement de la souris (coordonnées du haut) : au bord haut, une barre cachée apparaîtra ; partie de sa barre et
    /// de ses aperçus, une barre affichée se cachera.
    func suivreSourisMasquage(_ point: CGPoint) {
        guard reglages.masquageAutomatique else { return }
        for (identifiant, barre) in barres where barre.visible && masquageEffectif(identifiant) {
            let souris = Self.enAppKit(point, ecran: barre.ecran)
            switch phaseMasquage(identifiant) {
            case .cachee:
                if auBordMasquage(souris, barre: barre) {
                    attendreAuBord(identifiant, souris: souris)
                } else {
                    annulerApparition(identifiant)
                }
            case .disparition:
                // Revenue sur la barre qui s'en va : elle revient, comme le Dock.
                if sourisSurSaBarre(identifiant, souris: souris) {
                    apparaitre(identifiant, raison: .retourSouris, sousLaSouris: true)
                } else if auBordMasquage(souris, barre: barre) {
                    attendreAuBord(identifiant, souris: souris)
                }
            case .affichee, .apparition:
                if sourisSurSaBarre(identifiant, souris: souris) {
                    annulerDisparition(identifiant)
                } else {
                    planifierDisparition(identifiant)
                }
            }
        }
    }

    /// Une fenêtre glissée arrive en `point` (coordonnées du haut) sur la bande d'une barre cachée : elle apparaît
    /// aussitôt, pour qu'on puisse déposer la fenêtre sur une pastille (`BarresController+Glissement`).
    func apparaitrePourGlissement(en point: CGPoint) {
        guard reglages.masquageAutomatique else { return }
        for (identifiant, barre) in barres where barre.visible && masqueeAuto(identifiant) {
            let phase = phaseMasquage(identifiant)
            guard phase == .cachee || phase == .disparition, SuiviGlissement.contient(bandeRepos(barre), point) else {
                continue
            }
            apparaitre(identifiant, raison: .glissementFenetre, sousLaSouris: false)
        }
    }

    /// Une bulle va s'afficher sous la barre de cet écran : cachée, elle apparaît ; elle restera tant que la bulle est
    /// là, puis se cachera si la souris est ailleurs (`bulleRetiree`).
    func apparaitrePourBulle(_ identifiant: String) {
        guard reglages.masquageAutomatique else { return }
        outilsBureaux.bulle.retiree = { [weak self] ecran in self?.bulleRetiree(ecran) }
        let phase = phaseMasquage(identifiant)
        if phase == .cachee || phase == .disparition, barres[identifiant]?.visible == true {
            apparaitre(identifiant, raison: .message, sousLaSouris: false)
        }
    }

    private func bulleRetiree(_ identifiant: String) {
        let phase = phaseMasquage(identifiant)
        guard masquageEffectif(identifiant), phase == .affichee || phase == .apparition,
              !sourisSurSaBarre(identifiant)
        else {
            return
        }
        planifierDisparition(identifiant)
    }

    /// La barre de cet écran est cachée pour une autre raison (plein écran, place manquante) : elle reviendra cachée.
    func masquageAvecLaBarre(_ identifiant: String, vue: BarreVue) {
        guard masquageEffectif(identifiant), masquage.phases[identifiant] != nil else { return }
        annulerApparition(identifiant)
        annulerDisparition(identifiant)
        arreterAnimationMasquage(identifiant)
        masquage.phases[identifiant] = .cachee
        masquage.progressions[identifiant] = 0
        masquage.premierSurvol.remove(identifiant)
        vue.oublierAttenteMouvement()
    }

    // MARK: Souris

    /// La souris (coordonnées d'AppKit, la vraie sinon) est sur la barre de cet écran, sa place au repos ou ses
    /// aperçus.
    func sourisSurSaBarre(_ identifiant: String, souris point: NSPoint? = nil) -> Bool {
        guard let barre = barres[identifiant], barre.visible,
              phaseMasquage(identifiant) != .cachee else { return false }
        let souris = point ?? dependances.ecrans.souris
        if Self.contient(barre.panel.frame, souris) || Self.contient(barre.cadre, souris) {
            return true
        }
        guard let apercus, apercus.ouverts?.ecran.identifiant == identifiant else { return false }
        return apercus.contient(souris)
    }

    /// La souris touche le bord haut de l'écran de `barre`, dans la largeur de sa place (sans les menus ni les icônes
    /// qu'elle recouvre).
    func auBordMasquage(_ souris: NSPoint, barre: Barre) -> Bool {
        let ecran = barre.ecran
        let bande = masquage.sousUnEcran.contains(ecran.identifiant)
            ? MasquageAutomatique.bandeSousUnEcran : MasquageAutomatique.bande
        // D'abord la hauteur : presque tous les mouvements s'arrêtent là.
        guard souris.y <= ecran.cadre.maxY, souris.y >= ecran.cadre.maxY - bande else { return false }
        return MasquageAutomatique.auBord(souris, ecran: ecran.cadre, zone: zoneMasquage(barre), bande: bande)
    }

    /// Abscisses globales du bord haut qui font apparaître `barre`.
    func zoneMasquage(_ barre: Barre) -> ClosedRange<CGFloat> {
        let stricte = dependances.miseEnPage.place(pour: barre.ecran)
        let origine = barre.ecran.cadre.minX
        let debut = origine + stricte.finMenus
        let libre = debut ... max(debut, origine + stricte.largeurEcran - stricte.debutIcones)
        return MasquageAutomatique.zone(repos: barre.cadreRepos.minX ... barre.cadreRepos.maxX, libre: libre)
    }

    /// Point en coordonnées du haut (`CGEvent`) vers celles d'AppKit.
    static func enAppKit(_ point: CGPoint, ecran: Ecran) -> NSPoint {
        NSPoint(x: point.x, y: ecran.cadreHaut.minY + ecran.cadre.maxY - point.y)
    }

    /// Ce qui garde la barre de cet écran affichée.
    func retenuesMasquage(_ identifiant: String) -> MasquageAutomatique.Retenues {
        MasquageAutomatique.Retenues(
            sourisDessus: sourisSurSaBarre(identifiant),
            menuOuvert: menuOuvert,
            geste: gesteEnCours,
            glissementFenetre: glissementFenetreEnCours(),
            selection: selectionActive,
            tirage: tirageEnCours,
            renommage: groupesBarres.renommage != nil,
            operation: operationExclusive,
            survol: survol?.ecran == identifiant,
            bulle: outilsBureaux.bulleCreee?.ecran == identifiant
        )
    }

    // MARK: Attentes

    /// La souris au bord haut en `souris` : la pause commence, ou reprend de zéro si la souris est sortie de son rayon
    /// (elle glisse le long du bord sans s'y arrêter).
    private func attendreAuBord(_ identifiant: String, souris: NSPoint) {
        // Refusée sous Mission Control : rien n'est retenté avant que la souris quitte le bord.
        guard !masquage.refusMissionControl.contains(identifiant) else { return }
        if masquage.apparitions[identifiant] != nil,
           MasquageAutomatique.arretee(souris, depuis: masquage.departsPause[identifiant])
        {
            return
        }
        masquage.apparitions.removeValue(forKey: identifiant)?.cancel()
        masquage.departsPause[identifiant] = souris
        planifierApparition(identifiant)
    }

    private func planifierApparition(_ identifiant: String) {
        guard masquage.apparitions[identifiant] == nil else { return }
        let attendre = dependances.attendre
        masquage.apparitions[identifiant] = Task { [weak self] in
            do {
                try await attendre(MasquageAutomatique.delaiApparition)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            masquage.apparitions[identifiant] = nil
            masquage.departsPause[identifiant] = nil
            let phase = phaseMasquage(identifiant)
            guard let barre = barres[identifiant], barre.visible, masquageEffectif(identifiant),
                  phase == .cachee || phase == .disparition,
                  auBordMasquage(dependances.ecrans.souris, barre: barre)
            else {
                return
            }
            // Mission Control montre ses bureaux en haut de l'écran : la barre ne vient pas dessus.
            guard !dependances.fenetres.missionControlAffiche() else {
                masquage.refusMissionControl.insert(identifiant)
                noter(.survol, "masquage : barre de \(identifiant) gardée cachée (Mission Control)")
                return
            }
            apparaitre(identifiant, raison: .bordHaut, sousLaSouris: true)
        }
    }

    /// La souris a quitté le bord haut (ou la barre apparaît) : la pause et un refus s'oublient.
    func annulerApparition(_ identifiant: String) {
        masquage.apparitions.removeValue(forKey: identifiant)?.cancel()
        masquage.departsPause[identifiant] = nil
        masquage.refusMissionControl.remove(identifiant)
    }

    func planifierDisparition(_ identifiant: String) {
        guard masquage.disparitions[identifiant] == nil else { return }
        let attendre = dependances.attendre
        masquage.disparitions[identifiant] = Task { [weak self] in
            do {
                try await attendre(MasquageAutomatique.delaiDisparition)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            masquage.disparitions[identifiant] = nil
            essayerDisparition(identifiant)
        }
    }

    func annulerDisparition(_ identifiant: String) {
        masquage.disparitions.removeValue(forKey: identifiant)?.cancel()
    }

    /// Fin de la pause après le départ de la souris : la barre se cache, sauf si quelque chose la retient. Retenue,
    /// rien n'attend : le prochain mouvement, la fermeture d'un menu ou le prochain rafraîchissement réessaient.
    private func essayerDisparition(_ identifiant: String) {
        let phase = phaseMasquage(identifiant)
        guard let barre = barres[identifiant], barre.visible, masquageEffectif(identifiant),
              phase == .affichee || phase == .apparition
        else {
            return
        }
        if let raison = retenuesMasquage(identifiant).raison {
            if masquage.retenues[identifiant] != raison {
                masquage.retenues[identifiant] = raison
                noter(.survol, "masquage : barre de \(identifiant) gardée (\(raison))")
            }
            return
        }
        disparaitre(identifiant)
    }
}
