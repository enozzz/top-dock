import SwiftUI

/// Petit schéma de la barre de menus : il applique vraiment `position` à une barre et à une place d'exemple
/// (`ParametresMiseEnPage.positionner`), pour montrer d'un coup d'œil où Top Dock se place.
struct SchemaPosition: View {
    let position: PositionBarre
    /// Largeur de l'écran réglé : une position choisie se lit à sa vraie place.
    let largeurEcran: CGFloat

    private static let marge: CGFloat = 30
    private static let largeur: CGFloat = 340
    private static let hauteur: CGFloat = 26
    /// Trois bureaux, le deuxième courant, puis l'étagère.
    private static let pastilles: [ClosedRange<CGFloat>] = [4 ... 74, 78 ... 188, 192 ... 262]
    private static let etagere: ClosedRange<CGFloat> = 270 ... 336
    private static let icones: [CGFloat] = [92, 118, 144]
    private static let tailleIcone: CGFloat = 20
    private static let etendues = EtenduesBarre(
        tout: 0 ... largeur,
        bureaux: 4 ... 262,
        bureauCourant: 78 ... 188,
        iconesCourantes: 92 ... 164,
        etagere: etagere
    )

    /// Menus et icônes d'exemple, proportionnés à l'écran, assez courts pour laisser sa place à la barre.
    private var place: PlaceBarre {
        let largeur = max(largeurEcran, 800)
        return PlaceBarre(largeurEcran: largeur, finMenus: largeur * 0.17, debutIcones: largeur * 0.15)
    }

    /// Abscisse de la barre d'exemple, et du point de l'écran visé (`nil` : automatique).
    private var calcul: (x: CGFloat, cible: CGFloat?) {
        let disposition = DispositionBarre(
            x: place.centre(largeur: Self.largeur),
            largeur: Self.largeur,
            pastilles: [],
            marge: Self.marge
        )
        let placee = ParametresMiseEnPage.standard.positionner(
            disposition,
            position: position,
            etendues: Self.etendues,
            place: place
        )
        return (placee.x, position.abscisse(place: place, marge: Self.marge))
    }

    var body: some View {
        let (x, cible) = calcul
        let place = place
        Canvas { contexte, taille in
            let echelle = taille.width / place.largeurEcran
            func cadre(_ debut: CGFloat, _ fin: CGFloat, marge: CGFloat = 0) -> CGRect {
                CGRect(
                    x: debut * echelle,
                    y: marge,
                    width: (fin - debut) * echelle,
                    height: taille.height - 2 * marge
                )
            }
            func remplir(_ rect: CGRect, _ couleur: Color, rayon: CGFloat = 3) {
                contexte.fill(Path(roundedRect: rect, cornerRadius: rayon), with: .color(couleur))
            }
            remplir(cadre(0, place.largeurEcran), .secondary.opacity(0.12), rayon: 5)
            remplir(cadre(8, place.finMenus, marge: 8), .secondary.opacity(0.35))
            remplir(
                cadre(place.largeurEcran - place.debutIcones, place.largeurEcran - 8, marge: 8),
                .secondary.opacity(0.35)
            )
            remplir(cadre(x, x + Self.largeur, marge: 2), .secondary.opacity(0.2), rayon: 5)
            for (rang, pastille) in Self.pastilles.enumerated() {
                let couleur = rang == 1 ? Color.accentColor.opacity(0.75) : .secondary.opacity(0.45)
                remplir(cadre(x + pastille.lowerBound, x + pastille.upperBound, marge: 5), couleur)
            }
            remplir(cadre(x + Self.etagere.lowerBound, x + Self.etagere.upperBound, marge: 5), .secondary.opacity(0.3))
            for icone in Self.icones {
                remplir(cadre(x + icone, x + icone + Self.tailleIcone, marge: 8), .white.opacity(0.85), rayon: 2)
            }
            if let cible {
                let ligne = CGRect(x: cible * echelle - 0.75, y: 0, width: 1.5, height: taille.height)
                contexte.fill(Path(ligne), with: .color(.orange))
            }
        }
        .frame(height: Self.hauteur)
        // Les menus ci-dessous disent déjà tout à VoiceOver.
        .accessibilityHidden(true)
    }
}
