import AppKit

// MARK: - Fenêtre arrivée, aperçus ouverts

/// Une fenêtre ouverte depuis la barre prend sa place parmi les aperçus ouverts. Ce que la souris vise ne bouge pas, et
/// un aperçu en taille réelle ou un choix sans clic en cours n'est jamais coupé : elle attend qu'il finisse.
extension Apercus {
    /// La fenêtre arrivée prend sa place, si les aperçus la montrent. Une miniature estompée (fenêtre fermée) retient
    /// la rangée : la nouvelle attend alors l'ouverture suivante. Réglée pour fermer tout de suite, la rangée se
    /// referme au contraire sur la place des fenêtres fermées.
    func accueillir(_ logo: LogoSurvole) {
        let montrees = Set(toutes)
        let arrivee = fenetresChoisies(logo).contains { !$0.estBureauVide && !montrees.contains($0.id) }
        guard ouverts != nil, disparues.isEmpty ? arrivee : fermeAussitot else { return }
        guard !occupes else {
            accueilAttendu = true
            return
        }
        journal?(arrivee ? "aperçus : fenêtre ouverte depuis la barre ajoutée" : "aperçus : fenêtres fermées retirées")
        elargir(logo)
    }

    /// Aperçus ouverts de neuf : ils montrent l'état du moment, sans fenêtre arrivée en attente, ni fermée que la barre
    /// ne montre plus.
    func repartirDeLInstant() {
        disparues = fermetures.parties
        accueilAttendu = false
    }

    /// Taille réelle montrée, bureau visité, ou choix sans clic en cours : refaire les aperçus y mettrait fin.
    private var occupes: Bool {
        reel.fenetre != nil || bureauVisite != nil || retenue != nil || bureauRetenu != nil
    }

    /// L'un d'eux vient de finir : la fenêtre qui attendait entre au tour suivant (la fin peut venir d'une ouverture
    /// ou d'une fermeture en cours).
    func reprendreAccueil() {
        guard accueilAttendu else { return }
        Task { [weak self] in
            guard let self, accueilAttendu, !occupes else { return }
            accueilAttendu = false
            accueilRepris?()
        }
    }

    /// Décalage de la rangée, refaite de `avant` à `apres`, qui garde à sa place ce que la souris vise : la fenêtre
    /// sous elle (ou celle de l'icône survolée dans la barre), sinon son bureau, sinon la première qui reste. Côte à
    /// côte, un bureau est une case : c'est elle qui reste, ses fenêtres pouvant s'y écarter autrement. `nil` si rien
    /// n'est commun aux deux. Pur.
    nonisolated static func decalage(
        de avant: DispositionApercus,
        a apres: DispositionApercus,
        montrees: [CGWindowID],
        neuves: [CGWindowID],
        visee: ViseeApercus
    ) -> CGFloat? {
        func bureau(_ bureau: UInt64) -> CGFloat? {
            guard let ancienne = avant.groupesInclus.first(where: { $0.bureau == bureau }),
                  let nouvelle = apres.groupesInclus.first(where: { $0.bureau == bureau })
            else {
                return nil
            }
            return ancienne.cadre.minX - nouvelle.cadre.minX
        }
        func fenetre(_ rang: Int) -> CGFloat? {
            guard let id = montrees[safe: rang], let ancienne = avant.cellules[safe: rang],
                  let nouvelle = neuves.firstIndex(of: id).flatMap({ apres.cellules[safe: $0] })
            else {
                return nil
            }
            return ancienne.minX - nouvelle.minX
        }
        return visee.bureau.flatMap(bureau) ?? visee.fenetre.flatMap(fenetre)
            ?? montrees.indices.lazy.compactMap(fenetre).first
    }
}
