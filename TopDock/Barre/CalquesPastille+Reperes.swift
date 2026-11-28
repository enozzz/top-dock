import AppKit

/// Suite de logos contigus d'un même groupe dans une pastille, de gauche à droite : un seul fond commun
/// les englobe (`OrdreGroupes.regrouper` met les logos d'un groupe côte à côte).
struct SuiteGroupe: Equatable {
    var groupe: UUID
    var logos: [CGWindowID]
}

/// Teinte du fond commun d'un groupe : remplissage doux, et bordure de 1 pt avec « Augmenter le
/// contraste ».
struct TeinteFondGroupe: Equatable {
    var remplissage: CGColor
    var bordure: CGColor?
    var epaisseur: CGFloat = 1

    /// Opacité du remplissage d'un groupe visé : celle du repos relevée de tant, `remplissageEclaireMax` au
    /// plus ; contour de la couleur du groupe à `opaciteContourEclaire`, de `epaisseurEclairee` pt.
    static let ajoutEclaire: CGFloat = 0.2
    static let remplissageEclaireMax: CGFloat = 0.75
    static let opaciteContourEclaire: CGFloat = 0.9
    static let epaisseurEclairee: CGFloat = 1.5

    /// Teinte du groupe visé par un glisser-déposer : même couleur, plus marquée, avec un contour (celui
    /// d'« Augmenter le contraste » s'il y en a un, un peu plus épais).
    var eclairee: TeinteFondGroupe {
        let alpha = min(remplissage.alpha + Self.ajoutEclaire, Self.remplissageEclaireMax)
        let contour = bordure ?? remplissage.copy(alpha: Self.opaciteContourEclaire)
        return TeinteFondGroupe(
            remplissage: remplissage.copy(alpha: max(alpha, remplissage.alpha)) ?? remplissage,
            bordure: contour,
            epaisseur: bordure == nil ? Self.epaisseurEclairee : Self.epaisseurEclairee + 0.5
        )
    }
}

/// Place du fond commun autour des logos.
enum StyleFondGroupe {
    /// Marge autour des logos (la pastille a 2 pt au-dessus et au-dessous d'eux, 3 pt entre deux logos).
    static let marge: CGFloat = 1.5
    /// Rayon des coins, en part de la hauteur du fond (6 pt au repos, comme la pastille ; plus sous la
    /// loupe, qui agrandit le fond avec ses logos).
    static let rayon: CGFloat = 0.26

    /// Fond qui englobe ces cadres de logos (repère du fond de la pastille).
    static func cadre(_ logos: [CGRect]) -> CGRect? {
        guard let premier = logos.first else { return nil }
        return logos.dropFirst().reduce(premier) { $0.union($1) }.insetBy(dx: -marge, dy: -marge)
    }
}

// MARK: - Repères recalés sur les cadres

/// Les repères (cadres de la sélection, fond commun des groupes) n'utilisent pas `autoresizingMask`,
/// qui arrondit vers l'extérieur et cumule l'erreur (un trait de 1,5 pt devenait 12 pt après une loupe) :
/// ils sont reposés à partir des cadres du modèle, dans la transaction qui change ces cadres
/// (disposition, loupe suivie, retour animé de la loupe), donc avec la même animation.
extension CalquesPastille {
    /// Recale les repères sur les cadres actuels (modèle) du fond et des logos. Le fond d'un groupe
    /// n'englobe que ses logos montrés : caché avec eux pendant qu'on les glisse.
    func ajusterReperes() {
        ajusterCadresSelection()
        ajusterRepereFocus()
        for (cle, place) in fondsGroupes {
            let presents = place.suite.logos.compactMap { logos[$0] }
            guard !presents.isEmpty else {
                place.calque.removeFromSuperlayer()
                fondsGroupes[cle] = nil
                continue
            }
            guard let cadre = StyleFondGroupe.cadre(presents.filter { !$0.isHidden }.map(\.frame)) else {
                if !place.calque.isHidden {
                    place.calque.isHidden = true
                }
                continue
            }
            if place.calque.isHidden {
                place.calque.isHidden = false
                faireParaitre(place.calque)
            }
            if place.calque.frame != cadre {
                place.calque.frame = cadre
            }
            let rayon = (cadre.height * StyleFondGroupe.rayon).rounded()
            if place.calque.cornerRadius != rayon {
                // Sans action : un ressort sur le rayon ne suivrait pas le glissement additif du cadre.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                place.calque.cornerRadius = rayon
                CATransaction.commit()
            }
        }
    }

    /// Fond commun qui reparaît avec ses logos : en fondu, jamais d'un coup.
    private func faireParaitre(_ calque: CALayer) {
        guard !ressorts.modePerformance else { return }
        let fondu = CABasicAnimation(keyPath: "opacity")
        fondu.fromValue = 0
        fondu.toValue = calque.opacity
        fondu.duration = ressorts.animationsReduites ? 0.15 : TrajetIcone.dissolution
        calque.add(fondu, forKey: "paraitre")
    }

    /// Repère de la fenêtre au premier plan (`BarreVue+Focus`), recalé sur le cadre de son logo.
    private func ajusterRepereFocus() {
        for logo in logos.values {
            for repere in logo.sublayers ?? []
                where [BarreVue.nomRepereFocus, BarreVue.nomPointEtagere].contains(repere.name)
            {
                if let style = StyleRepereFocus.lu(repere) {
                    style.ajuster(repere, logo: logo)
                }
            }
        }
    }

    /// Fond commun du groupe d'un logo (`nil` s'il n'est pas groupé).
    func fondGroupe(de logo: CGWindowID) -> CALayer? {
        fondsGroupes.values.first { $0.suite.logos.contains(logo) }?.calque
    }

    /// Bloc de chaque logo montré pour la loupe : le rang de sa suite de groupe, ou `nil` hors groupe.
    var blocsLoupe: [Int?] {
        guard !fondsGroupes.isEmpty else { return [] }
        var bloc: [CGWindowID: Int] = [:]
        for (rang, place) in fondsGroupes.values.enumerated() {
            for logo in place.suite.logos {
                bloc[logo] = rang
            }
        }
        return montrees.map { bloc[$0.fenetre.id] }
    }

    /// Pose, met à jour ou retire les fonds des groupes (`suites` : une par suite de logos groupés,
    /// `teinte` : celle de son groupe), sans animation. Rien n'a changé (cas de chaque coloration) :
    /// aucun calque n'est touché ni recalé.
    func poserFonds(_ suites: [SuiteGroupe], teinte: (UUID) -> TeinteFondGroupe) {
        var voulus: [CGWindowID: SuiteGroupe] = [:]
        for suite in suites {
            if let premier = suite.logos.first {
                voulus[premier] = suite
            }
        }
        var change = false
        var nouveaux: [CALayer] = []
        var partants: [CALayer] = []
        for (cle, place) in fondsGroupes where voulus[cle] != place.suite {
            partants.append(place.calque)
            fondsGroupes[cle] = nil
            teintesFonds[cle] = nil
            change = true
        }
        for (cle, suite) in voulus {
            let repos = teinte(suite.groupe)
            teintesFonds[cle] = repos
            let couleurs = suite.groupe == groupeEclaire ? repos.eclairee : repos
            let calque = fondsGroupes[cle]?.calque ?? {
                let nouveau = (fond.delegate as? Ressorts).map(CALayer.barre) ?? CALayer()
                nouveau.name = BarreVue.nomRepereGroupe
                // Au-dessus du fond de la pastille, sous le numéro et les logos.
                nouveau.zPosition = -0.5
                nouveau.opacity = 0
                fond.addSublayer(nouveau)
                nouveaux.append(nouveau)
                change = true
                return nouveau
            }()
            fondsGroupes[cle] = (suite, calque)
            Self.teindre(calque, couleurs)
        }
        if change {
            ajusterReperes()
        }
        // Un nouveau groupe apparaît en fondu (le fondu court de « Réduire les animations »).
        if !nouveaux.isEmpty {
            changerCalques(anime: true) { nouveaux.forEach { $0.opacity = 1 } }
        }
        retirerEnFondu(partants)
    }

    /// Pose une teinte sur un fond commun ; rien n'est touché de ce qui ne change pas.
    private static func teindre(_ calque: CALayer, _ couleurs: TeinteFondGroupe) {
        if calque.backgroundColor != couleurs.remplissage {
            calque.backgroundColor = couleurs.remplissage
        }
        let epaisseur: CGFloat = couleurs.bordure == nil ? 0 : couleurs.epaisseur
        if calque.borderWidth != epaisseur {
            calque.borderWidth = epaisseur
        }
        if calque.borderColor != couleurs.bordure {
            calque.borderColor = couleurs.bordure
        }
    }

    /// Éclaire tout le fond commun du groupe visé par un glisser-déposer (`nil` : plus aucun), et éteint
    /// celui d'avant : sa couleur, plus marquée, et un contour. Le remplissage suit le ressort des
    /// couleurs ; « Réduire les animations » (`ressorts`) : coupé net, sans fondu.
    func eclairerGroupe(_ groupe: UUID?) {
        guard groupe != groupeEclaire else { return }
        let ancien = groupeEclaire
        groupeEclaire = groupe
        let touches = fondsGroupes.filter { $0.value.suite.groupe == ancien || $0.value.suite.groupe == groupe }
        guard !touches.isEmpty else { return }
        changerCalques(anime: !ressorts.animationsReduites) {
            for (cle, place) in touches {
                guard let repos = teintesFonds[cle] else { continue }
                Self.teindre(place.calque, place.suite.groupe == groupe ? repos.eclairee : repos)
            }
        }
    }

    /// Fonds communs des groupes montrés (repère du fond), de gauche à droite : un par suite de logos
    /// contigus, sur leurs cadres d'arrivée (modèle) ; un fond dont tous les logos sont cachés n'en a pas.
    var zonesFonds: [(groupe: UUID, cadre: CGRect)] {
        fondsGroupes.values.compactMap { place -> (groupe: UUID, cadre: CGRect)? in
            let cadres = place.suite.logos.compactMap { logos[$0] }.filter { !$0.isHidden }.map(\.frame)
            return StyleFondGroupe.cadre(cadres).map { (place.suite.groupe, $0) }
        }
        .sorted { $0.cadre.minX < $1.cadre.minX }
    }

    /// Un groupe défait (dissous, fenêtre sortie, autre suite) : son fond s'efface en fondu, comme il est
    /// apparu (fondu court de « Réduire les animations »), puis le calque est retiré. Il n'est plus un
    /// repère dès maintenant (nom effacé).
    private func retirerEnFondu(_ partants: [CALayer]) {
        guard !partants.isEmpty else { return }
        partants.forEach { $0.name = nil }
        changerCalques(anime: true) { partants.forEach { $0.opacity = 0 } }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            partants.forEach { $0.removeFromSuperlayer() }
        }
    }
}
