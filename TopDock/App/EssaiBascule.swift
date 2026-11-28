import AppKit

/// `TopDock --essai-bascule` : sur chaque écran, va au bureau suivant puis revient, sans bouger la souris,
/// et affiche le temps d'arrivée. Vérifie en vrai que le changement vise le bon écran, puis quitte.
@MainActor
enum EssaiBascule {
    static var demande: Bool {
        CommandLine.arguments.contains("--essai-bascule")
    }

    static func executer() {
        Task { @MainActor in
            let espaces = EspacesSkyLight()
            let commutateur = CommutateurISS()
            print("Changement instantané disponible : \(commutateur.preparer())")
            for ecran in EcransAppKit().ecrans {
                guard let bureaux = espaces.lire().pour(ecran.identifiant), bureaux.numerotes.count > 1,
                      let depart = bureaux.index(de: bureaux.actif)
                else {
                    continue
                }
                let cible = depart == 0 ? 1 : 0
                for (vers, nom) in [(cible, "aller"), (depart, "retour")] {
                    let debut = ContinuousClock.now
                    let resultat = commutateur.allerA(index: vers, ecran: ecran)
                    var arrive = false
                    while ContinuousClock.now - debut < .seconds(2) {
                        if espaces.lire().pour(ecran.identifiant)?.actif == bureaux.tous[vers].id {
                            arrive = true
                            break
                        }
                        try? await Task.sleep(for: .milliseconds(10))
                    }
                    let duree = ContinuousClock.now - debut
                    let etat = arrive ? "arrivé en \(duree)" : "PAS arrivé"
                    print("Écran \(ecran.identifiant) \(nom) vers l'index \(vers) : \(resultat), \(etat)")
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }
            NSApp.terminate(nil)
        }
    }
}
