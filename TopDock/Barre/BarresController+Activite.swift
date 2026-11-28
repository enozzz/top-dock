// MARK: - Journal d'activité

extension BarresController {
    /// Note une étape au journal d'activité des 30 dernières secondes (rapport d'un problème).
    func noter(_ categorie: JournalActivite.Categorie, _ texte: @autoclosure () -> String) {
        dependances.activite?.noter(categorie, texte())
    }

    /// `retenirAppui`, puis ce que le glisser-déposer en a fait (son journal, qui repart de cet appui).
    func retenirEtNoterAppui(_ clic: ClicIntercepte) -> Bool {
        let retenu = retenirAppui(clic)
        if clic.bouton == .gauche {
            noter(.geste, geste.journal.texte(vide: "appui gauche"))
        }
        return retenu
    }
}
