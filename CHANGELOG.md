# Journal des versions

Toutes les versions de Top Dock, la plus récente en haut.

## [Non publié]

## [0.3.0] - 2026-12-09

Troisième bêta : le clic du milieu ferme une fenêtre ou un bureau vide, et le menu d'une icône suit celui
du Dock.

- Le clic du milieu ferme, comme sur un onglet : sur une icône, sa fenêtre (une par clic sur une icône qui
  réunit plusieurs fenêtres) ; sur une miniature des aperçus, cette fenêtre ; sur la pastille d'un bureau
  vide (sans aucune fenêtre, même réduite), ce bureau. Il se règle dans Préférences › Clics et raccourcis
  (s'il y était sur « Rien », il ferme aussi désormais). Les boutons latéraux de la souris ne ferment rien.
- Le menu d'une icône suit celui du Dock, à l'envers puisqu'il s'ouvre vers le bas : « Fermer la fenêtre »
  en tête (⌥ pour « Quitter »), la liste des fenêtres en bas, celle de l'icône cochée. Sur une icône qui
  réunit plusieurs fenêtres, le menu nomme celle qui se ferme, et « Fermer les N fenêtres de l'icône » les
  ferme toutes ; quand sa fenêtre se ferme, l'icône reste en place et montre la suivante.
- Tant qu'un menu du clic droit est ouvert, la barre reste telle quelle, même la souris sur le menu ; fermé
  d'un clic ailleurs, il ne laisse plus la pastille et ses icônes agrandies. Comme dans le Dock, la bulle
  du titre s'efface quand le menu s'ouvre, et le menu s'ouvre juste sous l'icône au lieu de recouvrir la
  barre.
- Un titre de fenêtre très long n'élargit plus les menus : il est abrégé, et entier dans l'infobulle.
- Avec « Rester en place et s'estomper », survoler les icônes de droite de la barre de menus que Top Dock
  recouvre le fait de nouveau s'effacer : une mesure ratée de ces icônes ne l'en empêche plus, même après
  une relance.
- macOS 14 ou plus, puce Apple ou Intel. Cette version n'est pas notarisée par Apple et ne se met pas
  encore à jour toute seule.

## [0.2.0] - 2026-12-05

Deuxième bêta : envoyer des fenêtres sur un autre bureau et ranger les bureaux depuis la barre, sans
ouvrir Mission Control (macOS 26.4 ou plus).

- Sur macOS 26.4 ou plus, lâcher le logo d'une fenêtre, un groupe ou une sélection sur la pastille d'un
  autre bureau les y envoie, sans quitter le bureau affiché ; le clic droit propose aussi « Déplacer
  vers ».
- Créer et fermer des bureaux depuis la barre se fait sans ouvrir Mission Control quand macOS le permet.
  Un bureau fermé ainsi envoie ses fenêtres sur le bureau affiché.
- Sur macOS 26.4 ou plus, ranger les bureaux : ⌘ + glisser une pastille, ou « Déplacer le bureau à
  gauche » et « … à droite » dans son menu, même Mission Control ouvert. Les pastilles sélectionnées se
  rangent ensemble et se glissent aussi sans ⌘, par leur numéro.
- Le cadre des pastilles sélectionnées suit leur forme quand la loupe les agrandit.
- Pendant Mission Control, la barre ne bondit plus au survol : elle garde sa taille, sans loupe ni
  aperçus, et le survol n'y change pas de bureau ; la pastille sous la souris s'éclaire, le clic et le
  rangement marchent comme ailleurs.
- macOS 14 ou plus, puce Apple ou Intel. Cette version n'est pas notarisée par Apple et ne se met pas
  encore à jour toute seule.

## [0.1.0] - 2026-12-01

Première bêta publique. Top Dock sert tous les jours, mais vous pouvez tomber sur des bugs ou des
finitions inégales : signalez-les dans les [issues](https://github.com/enozzz/top-dock/issues/new/choose).

- Une pastille par bureau sur chaque écran, au centre de la barre de menus, avec les logos de ses
  fenêtres ; loupe et titre de la fenêtre au survol.
- Changement de bureau instantané au survol, retour au bureau de départ en quittant la barre, clic pour
  y rester.
- Aperçus des fenêtres, en taille réelle après une courte pause, et bureaux entiers en miniature.
- Glisser une fenêtre sur une pastille l'emporte sur ce bureau.
- Fermer, dupliquer et grouper des fenêtres en glissant leurs logos ; les groupes marchent comme les
  dossiers d'iOS.
- Créer et fermer des bureaux depuis la barre.
- Masquage automatique comme le Dock, préférences par écran, mode performance.
- VoiceOver, « Réduire les animations », « Réduire la transparence » et « Augmenter le contraste » ; en
  français, anglais, espagnol, allemand et italien.
- macOS 14 ou plus, puce Apple ou Intel. Cette version n'est pas notarisée par Apple et ne se met pas
  encore à jour toute seule.
