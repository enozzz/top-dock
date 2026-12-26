# Journal des versions

Toutes les versions de Top Dock, la plus récente en haut.

## [Non publié]

## [0.6.0] - 2026-12-26

Sixième bêta : le clic du milieu ferme sans surprise, à la fin du survol, et quitte une app de l'étagère ;
une fenêtre envoyée sur un écran plus petit s'y adapte ; et le début du survol se fait en un seul mouvement.

- Nouveau : un clic du milieu (la molette) ne ferme plus aussitôt ce qu'il vise. La fenêtre, l'icône ou le
  bureau s'estompe, et un autre clic dessus (clic du milieu ou clic gauche) l'annule ; tout se ferme quand
  la souris quitte la barre et les aperçus. Au choix dans Préférences › Clics et raccourcis, réglage
  « Moment de la fermeture » : « À la fin du survol », ou « Tout de suite », qui ferme aussitôt, sans
  estomper.
- Nouveau : un clic du milieu sur une icône de l'étagère quitte l'app, à la fin du survol ou tout de suite
  selon ce même réglage.
- Avec « À la fin du survol », le réglage par défaut, une fenêtre fermée alors que les aperçus la montrent
  garde son icône, estompée comme son aperçu, jusqu'à ce que la souris quitte la barre et les aperçus :
  l'icône ne disparaît plus en revenant sur la barre.
- La molette est ignorée un court instant après un clic du milieu : fermer une fenêtre ainsi ne fait plus
  défiler les aperçus ni la barre par mégarde.
- Une fenêtre envoyée depuis la barre (macOS 26.4 ou plus) sur un bureau d'un écran plus petit s'adapte à
  cet écran : elle est rapetissée et replacée pour y tenir en entier, sous la barre de menus et au-dessus
  du Dock, au lieu de dépasser par le haut. Ramenée ensuite sur le grand écran, elle ne dépasse pas non
  plus. Envoyée sur un bureau qui n'est pas affiché, elle s'adapte dès qu'il l'est.
- Au début du survol, tout se fait en un seul mouvement : la loupe monte sur la même courbe que les
  pastilles qui apparaissent, au lieu de filer puis de s'arrêter net, et le « + » arrive en même temps
  qu'elles, au lieu de faire repartir la barre juste après. Il sort du bord de la dernière pastille et y
  reste collé : il ne paraît plus sortir du milieu de cette pastille.
- Une fenêtre ouverte depuis la barre (une app de l'étagère, une icône gardée, « Nouvelle fenêtre ») prend
  aussitôt sa place dans la pastille de son bureau et dans les aperçus ouverts, sans attendre que la souris
  en sorte.
- Une icône glissée vers la pastille d'un autre bureau passe d'une pastille à l'autre sans revenir un
  instant au bord de sa pastille de départ.
- Une fenêtre choisie dans les aperçus (d'un clic ou en mode sans clic) pendant qu'elle est montrée en
  taille réelle reste à sa place : elle ne disparaît plus un instant avant de revenir au premier plan.
- « Pause » arrête désormais aussi le focus entre écrans, les icônes dans Mission Control et les raccourcis
  « Aller au bureau N », qui continuaient. Tout revient à la reprise.
- Les pastilles d'un autre écran, dans une barre, montrent les mêmes icônes que sur leur écran : fenêtres
  réduites et icônes gardées comprises.
- Un raccourci « Aller au bureau N » tapé pendant un survol de la barre est respecté : la sortie de la
  barre ne ramène plus au bureau d'avant. Il vise aussi le bon écran quand les écrans n'ont pas la même
  hauteur.
- « Icônes seules » : jeter sur la poubelle une fenêtre d'un autre bureau, ou fermer d'un coup celles de
  plusieurs bureaux, marche désormais : chaque fenêtre est fermée sur son bureau.
- VoiceOver : activer une app de l'étagère ou une icône sans fenêtre l'ouvre, comme un clic ; la pastille
  d'un bureau d'un autre écran est lue avec son écran (« Écran 2 · Bureau 1 »).
- Corrections : les badges de l'étagère ne disparaissent plus pendant le survol quand il révèle des apps
  gardées ; dans le menu de l'icône de Top Dock, dans la barre de menus, la liste des bureaux ne montre
  plus l'étagère comme un bureau et compte toutes leurs fenêtres ; dans Préférences › Clics et raccourcis,
  un seul champ de raccourci attend une combinaison à la fois ; une barre déplacée au bout d'un très grand
  écran (plus de 3000 points) y reste.
- macOS 14 ou plus, puce Apple ou Intel. Cette version n'est pas notarisée par Apple et ne se met pas encore
  à jour toute seule.

## [0.5.0] - 2026-12-15

Cinquième bêta : en option, une loupe et un assombrissement pour les bureaux en miniature ; une force
réglable pour retenir la souris au bord de l'écran quand des aperçus y sont coupés ; et un clic sur l'icône
d'une fenêtre qui ne met qu'elle devant.

- Nouveau, coupé par défaut, quand les aperçus montrent des bureaux en miniature (Préférences › Aperçus,
  « Au survol, montrer » : « Le bureau de la pastille, en miniature »). Plus bas sur la même page, dans
  « Loupe et assombrissement » : « Grossir la fenêtre visée » grossit dans l'aperçu la fenêtre sous la
  souris, et les autres rapetissent un peu pour lui faire place ; « Assombrir ce qui n'est pas visé »
  assombrit le reste, au survol de la barre, des aperçus ou des deux (avec des bureaux côte à côte, au choix
  seulement les autres bureaux).
- Au même endroit, coupé par défaut, pour les bureaux en miniature côte à côte : « Grossir le bureau visé »
  grossit, avec ses fenêtres, le bureau de la pastille survolée ou celui sous la souris. Il descend plus bas
  que les autres, qui se poussent sur les côtés sans rétrécir.
- La loupe des icônes posées sur les aperçus se règle désormais à part de celle de la barre, dont elle
  reprend d'abord les préférences (« Grossir l'icône survolée », même section, nommée « Loupe » si aucun
  bureau n'est montré en miniature).
- Aperçus coupés par le bord de l'écran : poussée contre la languette du bord (celle qui fait entrer les
  aperçus cachés), la souris s'y arrête et glisse vers le haut ou le bas, sans plus passer un instant sur
  l'écran d'à côté ; le focus, s'il suit la souris, ne saute plus d'un écran à l'autre. Nouveau : lancée
  assez vite, elle passe, et les aperçus se ferment. La force se règle de « Sans mur » à « Complet » (elle
  ne passe plus tant que des aperçus restent cachés), à mi-course par défaut : Préférences › Aperçus ›
  Présentation, « Mur de la languette ». Une fois tous les aperçus entrés, le mur faiblit.
- Écartement des fenêtres, avec des bureaux en miniature côte à côte (Préférences › Aperçus) : choisissez
  les bureaux dont les fenêtres s'écartent au survol d'une pastille (aucun, le sien ou tous), puis au survol
  des aperçus (celui sous la souris ou tous). L'ancien « Toujours » est gardé : il s'appelle désormais
  « Tous les bureaux », ou « Dès le survol de la pastille » pour un bureau seul.
- Préférences › Aperçus : par défaut, les mêmes préférences valent pour tous les bureaux. Pour régler à part
  le bureau courant, allumez « Préférences à part pour le bureau courant » (déjà allumé si vous les aviez
  réglées différemment).
- Un clic sur l'icône d'une fenêtre (hors d'un groupe), ou le focus qui suit la souris d'un écran à l'autre,
  ne met plus devant que cette fenêtre : avec une fenêtre du Finder sur chaque écran, celle de l'autre écran
  passait devant aussi et gardait le clavier.
- Bureaux en miniature : l'aperçu ne garde plus, en haut, la place de la barre de menus ; une fenêtre
  agrandie y monte jusqu'au bord, sans vide au-dessus d'elle.
- Bureaux en miniature côte à côte : en descendant vers les aperçus, même vite ou en biais, on arrive sur
  celui qu'on visait, et non sur son voisin. Un geste de côté sur le bas de la pastille agrandie fait
  défiler les aperçus, comme dans la barre.
- Contour de la barre avec le fond Liquid Glass (macOS 26 ou plus) : ses deux bouts ne paraissent plus
  coupés, son liseré est plus doux, et son bas reste droit de chaque côté de la pastille agrandie par la
  loupe.
- Corrections : quand la souris quitte les aperçus, les icônes reprennent exactement leur place dans la
  barre, au lieu d'apparaître un instant en double à côté ; le point sous l'icône d'une app ouverte n'est
  plus coupé par le bas de la barre.
- macOS 14 ou plus, puce Apple ou Intel. Cette version n'est pas notarisée par Apple et ne se met pas encore
  à jour toute seule.

## [0.4.0] - 2026-12-12

Quatrième bêta : en option, la grande icône de chaque app sur ses fenêtres dans Mission Control, une
étagère plus réglable, et des menus qui suivent la souris aussi bien que celui du Dock.

- Nouveau, coupé par défaut (Préférences › Icônes dans Mission Control, macOS 27 ou plus) : chaque
  fenêtre de Mission Control porte la grande icône de son app, pour la reconnaître d'un coup d'œil. La taille
  des icônes se règle ; sur une petite fenêtre, l'icône est réduite pour ne pas la cacher.
- L'étagère peut se cacher au repos et n'apparaître qu'au survol de la barre, et ses apps éteintes peuvent
  garder leurs couleurs au lieu du gris (Préférences › Étagère) ; l'opacité de ses icônes se règle dans
  Préférences › Apparence. Au survol d'une app éteinte, la bulle donne son nom (« App Store ») et non plus
  son identifiant.
- L'étagère ne laisse plus de vide à côté de ses icônes : la place qu'on lui donne (en tirant son trait ou le
  bord droit de la barre, ou dans les Préférences) devient un maximum. Elle se resserre sur ses icônes et les
  pastilles à sa gauche prennent le reste, même au-delà de leur largeur maximale (Préférences › Bureaux) ; une
  app de plus la fait grandir vers la gauche jusqu'à ce maximum, puis ses icônes se chevauchent comme avant.
- « Quitter » est maintenant toujours visible dans le menu d'une icône, sans ⌥, sous « Masquer » et séparé
  de « Fermer la fenêtre » par un trait (sauf pour le Finder, comme dans le Dock). Il apparaît aussi pour les
  apps de l'étagère et celles gardées sur un bureau ou dans un groupe, quand elles sont ouvertes. « Masquer »
  et « Quitter » ne répètent plus le nom de l'app, comme dans le Dock.
- Les menus de Top Dock (clic droit, icône de la barre de menus) suivent la souris aussi bien que celui du
  Dock, même quand elle va vite, et la ligne sous le curseur arrêté est surlignée. Comme dans le Dock,
  l'icône cliquée du bouton droit s'assombrit légèrement tant que son menu est ouvert.
- Le clic droit sur la pastille d'un bureau d'un autre écran, ou sur l'une de ses icônes, ouvre le même menu
  que sur la barre de son écran.
- Après un menu du clic droit, la barre reste telle quelle tant que la souris ne bouge pas : un clic droit
  sur une autre icône ouvre son menu sans que la loupe se déplace entre les deux.
- Avec le bureau en miniature dans les aperçus, passer d'une pastille à sa voisine le long de la barre
  montre son bureau aussitôt, sans le léger temps d'attente d'avant.
- Quand la souris reste entre la barre et les aperçus, par exemple pour cliquer en haut d'une fenêtre ou
  saisir son bord, les aperçus se referment et l'écran revient au bureau de départ, comme quand la souris
  quitte la barre : dès qu'elle s'y arrête si elle n'est pas encore allée sur les aperçus, et dans tous les
  cas au bout de 0,4 seconde. Aller et venir entre la barre et les aperçus les garde ouverts, et un clic à
  cet endroit atteint toujours la fenêtre dessous.
- La loupe suit la souris sans à-coups au survol des icônes, et la pastille d'un bout de la barre y descend
  dans le prolongement de son bord, d'un seul tenant, sans encoche.
- Corrections : la pastille dont les aperçus sont ouverts ne clignote plus quand la souris passe sur son
  bas ; un morceau du fond de la barre ne reste plus à côté d'elle quand la loupe passe d'un coup d'une
  pastille à l'autre ; le « + » qui crée un bureau ne disparaît et ne réapparaît plus quand la souris se
  promène sur l'étagère ou sur la pastille d'un bureau d'un autre écran.
- macOS 14 ou plus, puce Apple ou Intel. Cette version n'est pas notarisée par Apple et ne se met pas
  encore à jour toute seule.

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
