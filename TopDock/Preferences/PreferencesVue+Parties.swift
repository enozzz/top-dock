import SwiftUI

// MARK: - Place de chaque partie

/// Place des bureaux de l'écran, de ceux des autres écrans et de l'étagère : posée en tirant un bord de la barre ou le
/// trait entre deux de ses parties (`BarresController+Parties`), ou ici ; automatique, chacune a la place de ses
/// icônes.
extension PreferencesVue {
    var sectionParties: some View {
        let places = modele.bloc(\.zones.parties, \.parties)
        let enCours = modele.lireParties(modele.ecranDePosition?.id)
        // Les parties de la barre, et celles qui ont une place choisie même absentes (pour pouvoir l'oublier).
        let montrees = PartieBarre.allCases.filter { partie in
            partie == .bureaux || enCours[partie] != nil || places.wrappedValue[partie] != nil
        }
        return Section {
            blocEcran("Place des parties propre à cet écran", \.zones.parties, \.parties) {
                ForEach(montrees, id: \.self) { partie in
                    if partie == .bureaux, bureauxVariables {
                        ligneBureauxVariables
                    } else {
                        lignePartie(partie, places, enCours: enCours[partie])
                    }
                }
            }
        } header: {
            Text("Place de chaque partie")
        } footer: {
            aide("""
            Tirez un bord de Top Dock, comme celui d'une fenêtre : la partie de ce côté grandit ou rétrécit, \
            l'autre bout de Top Dock ne bouge pas (sa position passe à « Position choisie » s'il le faut). Tirez le \
            trait entre deux parties, comme une colonne de tableur : l'une grandit de ce que l'autre perd. Pendant \
            un survol aussi, y compris sur les bureaux des autres écrans qui apparaissent. Un double-clic rend leur \
            place automatique, celle de leurs icônes. Chaque pastille reste entre ses largeurs minimale et maximale \
            (page Bureaux), sauf pour prendre la place que l'étagère laisse, et quand la place manque, les parties \
            se serrent quand même.
            """)
        }
    }

    @ViewBuilder
    private func lignePartie(
        _ partie: PartieBarre,
        _ places: Binding<PlacesParties>,
        enCours: EtatPartie?
    ) -> some View {
        let bornes = enCours?.bornes ?? PlacesParties.bornes
        let borner = { (valeur: CGFloat) in min(max(valeur.rounded(), bornes.lowerBound), bornes.upperBound) }
        let choisie = Binding<Bool>(
            get: { places.wrappedValue[partie] != nil },
            set: { places.wrappedValue[partie] = $0 ? borner(enCours?.place ?? Self.placeSansBarre) : nil }
        )
        Picker(selection: choisie) {
            Text("Automatique").tag(false)
            Text("Choisie").tag(true)
        } label: {
            Text(Self.nom(partie))
            if choisie.wrappedValue, partie == .etagere {
                // Un maximum : plus large que ses icônes, elle s'y resserre (`ajusterEtagere`).
                Text("Un maximum : elle se resserre sur ses icônes, la partie à sa gauche prend le reste.")
            } else if choisie.wrappedValue {
                Text("Tirer un bord ou un trait de Top Dock la change aussi.")
            } else if let enCours {
                Text("La place de ses icônes : \(FormatValeur.points.texte(enCours.place)).")
            } else {
                Text("La place de ses icônes.")
            }
        }
        .pickerStyle(.segmented)
        if let place = places.wrappedValue[partie] {
            if bornes.upperBound > bornes.lowerBound {
                curseur(
                    Self.titreCurseur(partie),
                    Binding(get: { borner(place) }, set: { places.wrappedValue[partie] = $0.rounded() }),
                    defaut: nil,
                    (bornes, 1),
                    format: .points
                )
            } else {
                // Rien à régler : la partie n'a qu'une place possible ici.
                LabeledContent(Self.titreCurseur(partie)) {
                    Text(FormatValeur.points.texte(bornes.lowerBound)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    /// « Pastilles montrées » ne montre pas tous les bureaux (sur l'écran réglé) : leur partie suit le bureau
    /// affiché, une place choisie n'aurait pas d'effet (`Reglages.parametres`).
    private var bureauxVariables: Bool {
        let propres = modele.ecranDePosition.map { modele.reglages.pour(ecran: $0.id) } ?? modele.reglages
        return propres.bureauxMontres != .tous
    }

    private var ligneBureauxVariables: some View {
        LabeledContent {
            Text("Automatique").foregroundStyle(.secondary)
        } label: {
            Text(Self.nom(.bureaux))
            Text("""
            « Pastilles montrées » ne montre pas tous les bureaux : leur place suit le bureau affiché, et rien \
            de ce qui les touche ne se tire.
            """)
        }
    }

    /// Place proposée quand la barre de l'écran n'est pas affichée.
    private static let placeSansBarre: CGFloat = 200

    private static func nom(_ partie: PartieBarre) -> LocalizedStringKey {
        switch partie {
        case .bureaux: "Bureaux de l'écran"
        case .ecrans: "Bureaux des autres écrans"
        case .etagere: "Étagère"
        }
    }

    private static func titreCurseur(_ partie: PartieBarre) -> LocalizedStringKey {
        switch partie {
        case .bureaux: "Place des bureaux de l'écran"
        case .ecrans: "Place des bureaux des autres écrans"
        case .etagere: "Place maximale de l'étagère"
        }
    }
}
