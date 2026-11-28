# ISS (InstantSpaceSwitcher)

Bibliothèque C qui change de bureau (Space) sans animation en imitant un balayage de trackpad très rapide.

- Origine : [InstantSpaceSwitcher](https://github.com/jurplel/InstantSpaceSwitcher) de jurplel, licence MIT (voir `LICENSE`).
- Reprise de l'original au commit [`f7616e4`](https://github.com/jurplel/InstantSpaceSwitcher/commit/f7616e4), avec les modifications ci-dessous.
- Modifications par rapport à l'original :
  - `iss_init_sans_tap()` : prépare les prédictions sans installer d'event tap (pas d'interception du clavier ni des gestes) ;
  - `iss_oublier_predictions()` : oublie les prédictions même pendant un geste, quand macOS a ignoré un balayage.
- Ajouts pour Top Dock (dans ce dépôt) :
  - `iss_switch_to_index_at_point(index, point)` : vise l'écran qui contient `point` (lecture des bureaux et position des événements de balayage) au lieu de l'écran sous la souris, et dit ce qui s'est passé (`ISSResultat` : envoyé, déjà là, hors bornes, échec) ;
  - `iss_init_sans_tap()` suit aussi le réglage « défilement naturel » (sinon le sens des changements s'inverse quand on le modifie), et `iss_destroy()` retire toujours cet observateur.

Ne pas modifier ces fichiers sans le noter ici.
