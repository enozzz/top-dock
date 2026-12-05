import AppKit

/// Surveillance d'un geste de la barre : Échap et vrais appuis, et le filet d'un relâchement manqué.
extension BarresController {
    /// Échap et les vrais appuis, dès l'appui retenu et jusqu'à la fin de l'opération.
    func surveiller() {
        actualiserZonesEchap()
        guard let echap = dependances.depot?.echap, !echap.active else { return }
        echap.demarrer { [weak self] in self?.recevoirSurveillance($0) }
    }

    /// Un relâchement manqué (interception coupée en route) oublie l'appui, sans clic, ou annule le
    /// glissement, dès qu'on le constate. Le bouton est tenu si NSEvent ou l'état HID le dit enfoncé, ou
    /// si l'appui ou un glissement est arrivé depuis le tour précédent. Un appui réel avalé n'atteint pas
    /// NSEvent : seul l'état HID le voit, même souris immobile (pause au-dessus de la pastille visée,
    /// poubelle visée). Les événements imités n'ont pas d'état
    /// HID : seuls leurs glissements prouvent la tenue. Le relâchement manqué n'est constaté qu'après
    /// deux tours de suite sans aucune de ces preuves. Le filet ne tourne que de l'appui à la fin du geste.
    func surveillerRelachement() {
        geste.filet?.cancel()
        let attendre = dependances.attendre
        let generation = geste.generation
        geste.filet = Task { [weak self] in
            while !Task.isCancelled {
                try? await attendre(EtatGeste.periodeFilet)
                guard let self, !Task.isCancelled, geste.generation == generation,
                      geste.decideur.attendRelachement
                else {
                    return
                }
                guard !tenueConstatee() else {
                    geste.tenueDementie = 0
                    continue
                }
                geste.tenueDementie += 1
                guard geste.tenueDementie >= 2 else { continue }
                geste.filet = nil
                poserBarreSansRelachement()
                oublierGeste("bouton relevé selon macOS (\(geste.etatBoutons())), relâchement pas vu")
                return
            }
        }
    }

    /// Un tour du filet : vrai si quelque chose dit le bouton tenu. La première contradiction de NSEvent
    /// (par l'état HID ou par des glissements) est notée au journal.
    private func tenueConstatee() -> Bool {
        let signe = geste.signeRecu
        geste.signeRecu = false
        if geste.boutonEnfonce() {
            return true
        }
        if geste.boutonEnfonceHID() {
            if !geste.boutonContredit {
                geste.boutonContredit = true
                geste.journal
                    .noter("bouton relevé selon NSEvent mais enfoncé selon HID (\(geste.etatBoutons())) : gardé")
            }
            return true
        }
        guard signe else { return false }
        // Seul l'appui vient d'arriver : rien ne contredit encore macOS.
        if geste.glissementsRecus == 0 {
            geste.journal.noter("bouton relevé selon macOS (\(geste.etatBoutons())), appui reçu : gardé")
        } else if !geste.boutonContredit {
            geste.boutonContredit = true
            geste.journal.noter("bouton relevé selon macOS (\(geste.etatBoutons())) mais glissements reçus : gardé")
        }
        return true
    }

    func finirFilet() {
        geste.filet?.cancel()
        geste.filet = nil
    }
}
