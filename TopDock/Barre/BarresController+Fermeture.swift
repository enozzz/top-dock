import AppKit

// MARK: - Fermer des fenêtres

extension BarresController {
    /// Ferme `fenetres` (celles d'un logo : clic du milieu, menu). L'accessibilité ne voit que les fenêtres du
    /// bureau affiché : sur un bureau affiché de son écran, chaque bouton de fermeture est pressé aussitôt, sans
    /// rien quitter (un survol continue) ; sur un autre (« clic seulement », icônes des autres bureaux), par le
    /// rangement, comme la poubelle : aller sur son bureau, fermer, revenir. `bureau` : celui de la pastille,
    /// quand l'index ne dit pas où sont les fenêtres (réduites).
    func fermerFenetres(_ fenetres: [Fenetre], bureau: UInt64) {
        let fenetres = fenetres.filter { !$0.estBureauVide }
        guard actif, !fenetres.isEmpty, !operationExclusive else { return }
        let espaces = dependances.espaces.lire()
        // Toutes sur un bureau affiché (« Tous les bureaux » compris, que l'index range sur chacun) : là, où
        // l'accessibilité les voit déjà ; sinon le bureau que l'index leur donne.
        let index = dependances.index
        let ids = Set(fenetres.map(\.id))
        let affiche = espaces.map(\.actif).first { actif in
            ids.isSubset(of: (index.fenetresParBureau[actif] ?? []).map(\.id))
        }
        let lus = bureauxLus(ids)
        let bureau = affiche ?? (lus.count == 1 ? lus.first ?? bureau : bureau)
        let liste = fenetres.map { String($0.id) }.joined(separator: ", ")
        let ecran = espaces.first { $0.tous.contains { $0.id == bureau } }?.identifiant
        let parBureau = lus.count > 1 && affiche == nil && dependances.depot != nil
            ? ecran.flatMap { fermetureParBureau(fenetres, ecran: $0) } : nil
        guard let ecran, parBureau != nil || !espaces.contains(where: { $0.actif == bureau }) else {
            noter(.operation, "fermeture des fenêtres \(liste) du bureau affiché \(bureau)")
            fenetres.forEach(dependances.actions.fermer)
            relireIndexApresFermeture()
            return
        }
        guard dependances.depot != nil else { return }
        let nom = fenetres.first.flatMap { dependances.actions.nomApp($0.pid) } ?? fenetres.first?.bundle ?? ""
        // L'opération change de bureau : les aperçus se ferment (rien ne s'y visite pendant ce temps), et un survol
        // d'un autre écran y revient au bureau de départ (celui de cet écran, le rangement y revient lui-même).
        fermerApercus()
        if let ailleurs = survol?.ecran, ailleurs != ecran {
            quitterSurvolPourBureaux(ailleurs)
        }
        lancer(ecran: ecran, fenetres: fenetres.count, parBureau ?? { rangement, retour in
            let bilan = await rangement.fermer(fenetres, bureau: bureau, ecran: ecran, retour: retour)
            return Self.messageFermeture(bilan, nom: nom)
        })
    }

    /// Une fenêtre se ferme souvent en moins d'un dixième de seconde, parfois après une animation : lue deux fois.
    func relireIndexApresFermeture() {
        for delai in [100, 300] {
            apres(.milliseconds(delai)) { [weak self] in self?.dependances.index.rafraichir() }
        }
    }

    /// « Icônes seules » : la pastille unique mêle les fenêtres de tous les bureaux de l'écran, et de ceux des autres
    /// écrans si le réglage les réunit. Chacune est fermée sur le sien, le bureau affiché d'abord. `nil` ailleurs, ou
    /// si toutes sont sur le bureau affiché.
    func fermetureParBureau(_ fenetres: [Fenetre], ecran: String) -> OperationRangement? {
        let espaces = dependances.espaces.lire()
        guard reglages(de: ecran).contenu == .iconesSeules, let affiche = espaces.strictementPour(ecran)?.actif else {
            return nil
        }
        let ecrans = [ecran] + espaces.map(\.identifiant).filter { $0 != ecran }
        // Sur le bureau affiché et sur d'autres (« Tous les bureaux ») : fermée ici.
        let ici = Set(fenetresAvecReduites(affiche).map(\.id))
        let localisees = fenetres.map { fenetre in
            for candidat in ecrans where !ici.contains(fenetre.id) {
                if let bureau = bureauDe(fenetre.id, ecran: candidat, espaces: espaces) {
                    return FenetreLocalisee(fenetre: fenetre, bureau: bureau, ecran: candidat)
                }
            }
            return FenetreLocalisee(fenetre: fenetre, bureau: affiche, ecran: ecran)
        }
        guard localisees.contains(where: { $0.bureau != affiche }) else { return nil }
        return fermeture(localisees, ecranPrincipal: ecran)
    }
}
