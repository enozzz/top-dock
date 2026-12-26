import AppKit

// MARK: - Contenu et VoiceOver

extension ApercusVue {
    /// Contenu à la taille du panneau d'origine.
    func recalerContenu() {
        let taille = etatEcart.taille == .zero ? bounds.size : etatEcart.taille
        contenu.frame = CGRect(origin: .zero, size: taille)
    }

    /// Une miniature = un bouton qui agit (`accessibilityPerformPress`), placé en coordonnées de l'écran.
    func construireAccessibilite(_ elements: [ElementApercu], reste: Int, groupes: [Int?]) {
        guard let disposition else { return }
        boutons = zip(elements, disposition.cellules).enumerated().map { rang, paire in
            let bouton = BoutonMiniature(titre: paire.0.titre, ancienne: paire.0.capture?.ancienne == true)
            bouton.setAccessibilityParent(self)
            if disposition.cadreCommun != nil || groupes[safe: rang].flatMap(\.self) != nil {
                // Un clic sur une fenêtre d'un groupe amène tout le groupe.
                bouton.setAccessibilityHelp(TextesApercus.aideGroupe)
            }
            bouton.setAccessibilityIndex(rang)
            bouton.setAccessibilityElement(!paire.0.fenetre.estBureauVide)
            // Recalculé à chaque lecture : le panneau a pu bouger depuis (loupe, autre logo).
            let cellule = paire.1
            // Lu à chaque demande : la rangée a pu glisser, et ce qu'elle a de découpé n'est pas à l'écran.
            bouton.cadreLu = { [weak self] in
                guard let self, let actuelle = self.disposition else { return .zero }
                // Sous la loupe des fenêtres, la miniature grossie ou reculée.
                return cadreVisible(calquesMiniatures[safe: rang]?.cadreLoupe ?? actuelle
                    .cellules[safe: rang] ?? cellule)
            }
            bouton.appui = { [weak self] in self?.clic?(rang) }
            return bouton
        }
        construireBoutonsBureaux(elements)
        // Lu à chaque demande : le crayon suit le bord droit du panneau.
        groupe.bouton.cadreLu = { [weak self] in self.map { $0.cadreEcran($0.groupe.crayon.frame) } ?? .zero }
        if reste > 0 {
            setAccessibilityHelp(TextesApercus.autresFenetres(reste))
        } else {
            setAccessibilityHelp(nil)
        }
    }

    /// Boutons des miniatures dans l'ordre de lecture : côte à côte, celui de la rangée ; dans un bureau en
    /// miniature, seul ou en case, de haut en bas puis de gauche à droite, là où sont les fenêtres (écartées
    /// ou non), et non de la plus en arrière à la plus en avant.
    var boutonsDansLOrdre: [BoutonMiniature] {
        guard let disposition, disposition.cellules.count == boutons.count else { return boutons }
        let bureaux = disposition.cadreCommun != nil
            ? [Array(boutons.indices)]
            : disposition.groupesInclus.filter { $0.bureau != nil }.map(\.rangs)
        var ordre = Array(boutons.indices)
        for rangs in bureaux {
            let places = rangs.filter(ordre.indices.contains).sorted()
            let lus = Self.ordreDeLecture(places, cellules: disposition.cellules)
            for (place, rang) in zip(places, lus) {
                ordre[place] = rang
            }
        }
        return ordre.map { boutons[$0] }
    }

    /// `rangs` rangés comme on lit : par lignes (une cellule dont le milieu tombe dans la hauteur de la ligne
    /// en cours la rejoint), chacune de gauche à droite.
    static func ordreDeLecture(_ rangs: [Int], cellules: [CGRect]) -> [Int] {
        let parHaut = rangs.sorted { (cellules[$0].minY, $0) < (cellules[$1].minY, $1) }
        var lignes: [[Int]] = []
        var bas = -CGFloat.infinity
        for rang in parHaut {
            let cellule = cellules[rang]
            if !lignes.isEmpty, cellule.midY <= bas {
                lignes[lignes.count - 1].append(rang)
                bas = max(bas, cellule.maxY)
            } else {
                lignes.append([rang])
                bas = cellule.maxY
            }
        }
        return lignes.flatMap { ligne in ligne.sorted { (cellules[$0].minX, $0) < (cellules[$1].minX, $1) } }
    }

    /// Cadre pour VoiceOver : sur une bande, ce qui en est à l'écran.
    func cadreVisible(_ cadre: CGRect) -> CGRect {
        guard disposition?.bande != nil else { return cadreEcran(cadre) }
        let visible = cadre.intersection(bounds)
        // Hors du cadre : un filet contre le bord par où il est sorti.
        return cadreEcran(visible.isNull
            ? CGRect(x: cadre.minX < 0 ? 0 : bounds.maxX - 1, y: cadre.minY, width: 1, height: cadre.height)
            : visible)
    }

    /// Rectangle de la vue (y vers le bas) en coordonnées de l'écran (y vers le haut).
    func cadreEcran(_ rectangle: CGRect) -> CGRect {
        guard let window else { return rectangle }
        return window.convertToScreen(convert(rectangle, to: nil))
    }

    /// Annonce à VoiceOver l'ouverture du panneau, ou ses nouvelles miniatures.
    func annoncer() {
        poster(self, .layoutChanged)
    }

    /// Le panneau se ferme : ses miniatures disparaissent pour VoiceOver.
    func annoncerFermeture() {
        poster(self, .uiElementDestroyed)
    }
}
