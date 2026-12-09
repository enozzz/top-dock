import AppKit

// MARK: - Diagnostic des icônes

extension MiseEnPage {
    /// Lignes de `--diagnostic` : `Sonde des icônes <écran> : de <x> à <x>, N sondes, fin <bord trouvé |
    /// milieu atteint | barre touchée | plafond | masquée | mission control | aucune icône> ; fonds <pids> ;
    /// vu <suites>` (abscisses depuis le bord gauche de l'écran ; i icône, e<pid> élément, m<pid> menu,
    /// r rien, f fenêtre, p fenêtre de Top Dock, c bande des bureaux de Mission Control), ou `sautée
    /// (balayage espacé)`, ou `écartée (mission control affiché)`. Puis `Icônes supposées <écran> : N pt, bord
    /// inconnu` pour chaque écran dont la largeur des icônes est supposée, pas mesurée.
    var lignesSonde: [String] {
        let sondes = icones.bilans.keys.sorted().compactMap { identifiant in
            icones.bilans[identifiant].map { "Sonde des icônes \(identifiant) : \($0)" }
        }
        let supposees = icones.supposees.sorted().compactMap { identifiant in
            icones.debut[identifiant].map { "Icônes supposées \(identifiant) : \(Int($0)) pt, bord inconnu" }
        }
        return sondes + supposees
    }
}
