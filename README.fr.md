<p align="center"><img src="docs/images/icone.png" width="128" height="128" alt="Icône de Top Dock"></p>

<h1 align="center">Top Dock</h1>

<p align="center">
Vos bureaux (Spaces) et leurs fenêtres, toujours en vue, au centre de la barre de menus du Mac.
</p>

<p align="center">
<a href="https://github.com/enozzz/top-dock/releases"><img src="https://img.shields.io/github/v/release/enozzz/top-dock?include_prereleases&label=t%C3%A9l%C3%A9charger" alt="Dernière version"></a>
<img src="https://img.shields.io/badge/statut-b%C3%AAta-orange" alt="Bêta">
<img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14 ou plus">
<a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-green" alt="Licence MIT"></a>
<a href="https://github.com/sponsors/enozzz"><img src="https://img.shields.io/badge/soutenir-%E2%9D%A4-ea4aaa?logo=githubsponsors&logoColor=white" alt="Soutenir Top Dock"></a>
</p>

<p align="center"><a href="https://enozzz.github.io/top-dock/">Site web</a> · <a href="README.md">Read in English</a></p>

<p align="center"><img src="docs/images/barre-au-repos.png" width="589" alt="Top Dock dans la barre de menus : trois pastilles de bureaux avec les logos de leurs fenêtres, dont deux groupés en orange, et l'étagère des apps sans fenêtre au bout"></p>

Top Dock est une petite app de barre de menus pour macOS, gratuite et open source : un indicateur de
bureaux virtuels (Spaces) qui permet aussi d'en changer et montre leurs fenêtres. Une pastille par
bureau sur chaque écran, avec un logo pour chacune de ses fenêtres : on sait toujours sur quel bureau
on est et où tout se trouve. On survole une pastille pour jeter un œil à un bureau, on clique pour y
aller, et on range ses fenêtres et ses bureaux sans quitter la barre.

Top Dock ne remplace pas le Dock : il comble le vide entre le Dock, qui montre les apps, et Mission
Control, qu'il faut ouvrir. Il est particulièrement utile avec le Dock masqué.

> **Bêta.** Top Dock est une app jeune. Elle sert tous les jours, mais vous pouvez tomber sur des bugs
> ou des finitions inégales : [signalez-les](https://github.com/enozzz/top-dock/issues/new/choose), ça
> aide beaucoup.

## Ce que fait Top Dock

**Voir où tout se trouve**

- Une pastille par bureau sur chaque écran, numérotée comme dans Mission Control, avec un logo par
  fenêtre (les plus récentes d'abord, ou regroupées par app). Au choix, une étagère pour les apps
  ouvertes sans fenêtre, et les bureaux de vos autres écrans.
- La barre se place dans la place libre entre les menus de l'app et les icônes de droite. On peut la
  laisser passer sur eux, la déplacer en emmenant une pastille de côté, ou redimensionner ses parties en
  tirant leurs bords.
- Effet loupe comme le Dock, avec le titre de la fenêtre pointée.
- En option, chaque fenêtre de Mission Control porte la grande icône de son app, pour les reconnaître
  d'un coup d'œil (macOS 27 ou plus).

<p align="center"><img src="docs/images/loupe-et-titre.png" width="679" alt="La pastille sous la souris grossie, avec le titre de la fenêtre sous son logo"></p>

**Changer de bureau aussitôt**

- Survolez une pastille : son bureau apparaît tout de suite, sans l'animation de glissement. Quittez la
  barre : vous revenez au bureau de départ. Cliquez : vous y restez.
- Un clic sur un logo met sa fenêtre au premier plan.

**Aperçus**

- Survolez un logo pour voir les miniatures des fenêtres de cette app ; une pause sur l'une la montre en
  taille réelle.
- Au choix, des bureaux entiers en miniature, leurs fenêtres écartées comme dans Mission Control. La
  fenêtre ou le bureau sous la souris peut aussi grossir, et le reste s'assombrir.

<p align="center"><img src="docs/images/apercus-des-fenetres.png" width="800" alt="Miniatures des trois fenêtres de TextEdit, dont une sur un autre bureau, sous la barre (mode clair)"></p>
<p align="center"><img src="docs/images/bureaux-en-miniature.png" width="800" alt="Trois bureaux en miniature côte à côte sous la barre, chacun avec son fond d'écran et ses fenêtres"></p>

**Ranger**

- Glissez une fenêtre par sa barre de titre sur une pastille pour l'emporter sur ce bureau. Ou lâchez
  son logo, un groupe ou une sélection sur la pastille d'un autre bureau pour y envoyer les fenêtres en
  restant où vous êtes ; le clic droit propose aussi « Déplacer vers » (macOS 26.4 ou plus).
- Glissez un logo sur la poubelle et maintenez jusqu'à ce que l'anneau se remplisse pour fermer sa
  fenêtre, ou sur « Dupliquer » pour en ouvrir une nouvelle.
- Un clic du milieu (la molette) sur un logo ferme sa fenêtre, comme un onglet ; sur la pastille d'un
  bureau, il ferme ce bureau s'il n'a aucune fenêtre, et sur une icône de l'étagère, il quitte l'app. Ce
  qui va se fermer s'estompe d'abord et se ferme quand la souris quitte la barre et les aperçus ; d'ici
  là, un autre clic dessus l'annule.
- Lâchez un logo sur un autre pour grouper leurs fenêtres, comme les dossiers d'iOS : un clic amène tout
  le groupe devant. Un groupe se renomme et prend une couleur.
- Créez un bureau avec le « + » qui apparaît au survol, fermez-en un par un clic droit sur sa pastille.
- Rangez les bureaux : ⌘ + glisser une pastille, ou clic droit › « Déplacer le bureau à gauche » ou
  « … à droite » (macOS 26.4 ou plus). Les pastilles sélectionnées se déplacent ensemble, et se glissent
  aussi sans ⌘, par leur numéro.
- ⌘ + clic et ⇧ + clic pour choisir plusieurs fenêtres ou bureaux et agir sur tous d'un coup.

**S'adapte à votre Mac**

- Masquage automatique comme le Dock si vous le voulez ; beaucoup de préférences par écran, et un mode
  performance.
- Pas besoin de désactiver la protection de l'intégrité du système (SIP) : Top Dock fonctionne avec
  elle activée.
- Fonctionne avec VoiceOver, « Réduire les animations », « Réduire la transparence » et « Augmenter le
  contraste ».
- En français, anglais, espagnol, allemand et italien.
- Sobre : environ 0,2 % de processeur au repos.

## Top Dock et les apps voisines

- **Les indicateurs de bureau** comme WhichSpace ou Spaceman affichent le bureau actuel, ou chaque
  bureau, dans la barre de menus. Top Dock montre aussi les fenêtres de chacun, change de bureau au
  survol et permet de ranger fenêtres et bureaux depuis la barre.
- **Les sélecteurs de fenêtres** comme AltTab montrent vos fenêtres quand on appuie sur un raccourci.
  Top Dock les garde en vue, bureau par bureau.
- **Les gestionnaires de fenêtres** comme Rectangle ou yabai placent et redimensionnent les fenêtres.
  Top Dock ne le fait pas : il les complète plutôt qu'il ne les remplace.

## Installer

macOS 14 Sonoma ou plus, sur Mac à puce Apple ou Intel.

1. Téléchargez `TopDock.dmg` depuis la dernière version de la
   [page des versions](https://github.com/enozzz/top-dock/releases).
2. Ouvrez-le et glissez **TopDock** dans **Applications**.
3. Ouvrez Top Dock. La première fois, macOS refuse de l'ouvrir : cette version n'est pas encore
   notarisée par Apple, ce qui demande un compte développeur payant. Fermez le message sans mettre l'app
   à la corbeille, ouvrez **Réglages Système › Confidentialité et sécurité**, descendez jusqu'au message
   sur Top Dock, cliquez sur **Ouvrir quand même**, puis confirmez (macOS peut demander votre mot de
   passe). Sur macOS 14, vous pouvez aussi faire Ctrl + clic sur l'app dans Applications et choisir
   **Ouvrir**.
4. Top Dock explique, puis demande deux autorisations : **Accessibilité** et **Enregistrement de
   l'écran**. Après avoir autorisé l'Enregistrement de l'écran, cliquez sur **Relancer Top Dock** quand
   il le propose.

Top Dock vit dans la barre de menus : son icône donne accès à **Préférences…**, **Autorisations…**,
**Pause** et **Quitter Top Dock**.

**Mises à jour.** Il n'y a pas encore de mise à jour automatique. Pour être prévenu des nouvelles
versions, cliquez sur **Watch › Custom › Releases** en haut de cette page. Pour mettre à jour, quittez
Top Dock, remplacez-le dans Applications par le nouveau téléchargement, puis autorisez-le encore une
fois avec **Ouvrir quand même**. macOS peut alors ne plus reconnaître les autorisations : si Top Dock en
signale une manquante alors qu'elle est cochée, sélectionnez Top Dock dans cette liste des Réglages
Système, retirez-le avec **−**, puis autorisez-le de nouveau.

**Désinstaller.** Quittez Top Dock depuis son icône, puis mettez-le à la corbeille. Vous pouvez aussi le
retirer des listes Accessibilité et Enregistrement de l'écran de Réglages Système › Confidentialité et
sécurité. Ses préférences sont dans `~/Library/Preferences/io.github.enozzz.topdock.plist` et ses
rapports dans `~/Library/Logs/Top Dock` (dans le Finder, **Aller › Aller au dossier…**).

## Vie privée

- Pas de compte, pas de statistiques, pas de pistage. Cette version ne fait aucune requête réseau.
- **Accessibilité** : changer de bureau, mesurer la barre de menus, donner le focus, fermer des fenêtres,
  ajuster une fenêtre envoyée sur un écran plus petit, recevoir les clics sur la barre, retenir la souris
  au bord de l'écran quand des aperçus y sont coupés et, si vous les activez, poser les icônes des apps
  sur les fenêtres de Mission Control. Le clavier n'est écouté que pour Échap, pendant un glisser ou une
  sélection dans la barre, et Top Dock regarde depuis quand une touche a été pressée, jamais laquelle.
  Les raccourcis globaux facultatifs passent par les raccourcis standard du système. Sans cette
  autorisation, Top Dock montre les bureaux mais ne permet pas d'en changer.
- **Enregistrement de l'écran** : seulement pour les aperçus et les titres des fenêtres. Les captures
  restent en mémoire et ne sont jamais écrites sur le disque. macOS peut afficher un instant son
  indicateur d'enregistrement pendant la capture d'un aperçu, et à partir de macOS 15 il demande de
  temps en temps de confirmer cette autorisation. Sans elle, pas d'aperçus, et le nom de l'app remplace
  les titres.
- **Enregistrer un rapport**, dans le menu de l'icône, écrit un fichier texte dans
  `~/Library/Logs/Top Dock` et ne l'envoie nulle part. Il contient des identifiants d'écrans, de bureaux,
  de fenêtres et d'apps, le nom de vos écrans, le modèle et la langue de votre Mac, les préférences que
  vous avez changées et le nom de vos groupes de fenêtres, jamais un titre de fenêtre. Relisez-le avant
  de le joindre à un signalement.

## Limites connues

- **Créer et fermer un bureau** se fait directement quand macOS le permet (versions récentes), sans
  ouvrir Mission Control. Sinon, ou si macOS refuse, Top Dock passe par Mission Control, qui s'ouvre un
  instant ; s'il ne répond pas comme prévu sur une version de macOS, ces actions sont grisées
  (« Réessayer » dans Préférences › Bureaux).
- **Changer une fenêtre de bureau** en lâchant son logo sur une pastille, ou par « Déplacer vers », demande
  macOS 26.4 ou plus, qui le permet à une app sans désactiver la protection de l'intégrité du système
  (SIP) ; avant, le logo reste dans sa pastille. Glisser la fenêtre elle-même, par sa barre de titre, sur
  une pastille marche partout. Il faut les raccourcis « Déplacer d’un Space vers la gauche / la droite »
  (Ctrl + flèche gauche et Ctrl + flèche droite, actifs par défaut) de Réglages Système › Clavier ›
  Raccourcis clavier… › Mission Control.
- **Ranger les bureaux** depuis la barre demande macOS 26.4 ou plus ; avant, ou si macOS refuse,
  utilisez Mission Control.
- Les aperçus d'un bureau non affiché montrent la dernière image connue, marquée d'une horloge.
- Une fenêtre fermée alors qu'elle était réduite ou en plein écran reste dans son groupe jusqu'au
  relancement de Top Dock.
- **MacBook à encoche** : la barre passe d'un côté de l'encoche, mais ce n'a été essayé jusqu'ici
  qu'avec une encoche simulée. Si macOS cache l'icône de Top Dock parce que la barre de menus est trop
  chargée, son menu et les Préférences deviennent inaccessibles : faites de la place en retirant
  d'autres icônes, ou réglez d'avance un raccourci « Ouvrir les Préférences » dans Préférences › Clics et
  raccourcis.
- Quand la place manque dans la barre de menus, la barre se réduit, jusqu'à la seule pastille du bureau
  affiché, ou se cache.

## Compiler depuis les sources

Il faut Xcode 26 ou plus et [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/enozzz/top-dock.git
cd top-dock
make install
```

`make install` compile la configuration Release, la copie dans `~/Applications/TopDock.app` et la
lance. `make test` lance les tests ; `make lint` demande SwiftLint et SwiftFormat
(`brew install swiftlint swiftformat`).

Sans certificat, l'app est signée ad hoc et macOS peut redemander les autorisations après chaque
compilation. Pour les garder, copiez `Config/Signature.local.xcconfig.exemple` en
`Config/Signature.local.xcconfig` et indiquez-y votre équipe Apple Development.

Le code et ses commentaires sont en français ; [CONTRIBUTING.md](CONTRIBUTING.md) en résume les règles.

## Vos retours

Signalements et idées sont les bienvenus dans les [issues](https://github.com/enozzz/top-dock/issues), en
français ou en anglais. Lisez [CONTRIBUTING.md](CONTRIBUTING.md) avant de proposer une modification, et
[SECURITY.md](SECURITY.md) pour signaler un problème de sécurité en privé.

## Soutenir Top Dock

Top Dock est libre et gratuit. S'il vous simplifie la vie, vous pouvez soutenir son développement sur
[GitHub Sponsors](https://github.com/sponsors/enozzz), par un don ponctuel ou mensuel. Merci !

## Licence et remerciements

Top Dock est un logiciel libre sous [licence MIT](LICENSE).

- Le changement de bureau instantané utilise la bibliothèque C
  d'[InstantSpaceSwitcher](https://github.com/jurplel/InstantSpaceSwitcher), de jurplel, sous licence
  MIT ([Vendor/ISS](Vendor/ISS)).
- L'envoi d'une fenêtre sur un autre bureau est adapté de [WhichSpace](https://github.com/gechr/WhichSpace),
  de George Christou, sous licence MIT.
- La mise au premier plan d'une seule fenêtre, sans les autres de son app, est adaptée de
  [yabai](https://github.com/asmvik/yabai), d'Åsmund Vikane, sous licence MIT.
- Les mises à jour reposent sur [Sparkle](https://sparkle-project.org), sous licence MIT ; elles restent
  inactives tant qu'il n'y a pas de version signée.

Leurs licences sont jointes à l'app, dans `Contents/Resources/licences-tierces.txt`.
