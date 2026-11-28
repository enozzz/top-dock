# Contributing

Thanks for your interest in Top Dock.

## Bugs and ideas

Open an [issue](https://github.com/enozzz/top-dock/issues/new/choose), in English or French. For a bug,
the most useful things are the steps that lead to it, your macOS version, your displays, and a report
saved right after the problem (menu bar icon › **Save a Report**, file in `~/Library/Logs/Top Dock`).
Read the report before attaching it: it lists identifiers of displays, desktops, windows and apps, the
names of your displays and window groups, your Mac model and language, and the settings you changed.

Top Dock is a permanent indicator of your desktops and their windows, and a place to organize them. It
doesn't try to replace the Dock, and ideas are weighed against that direction.

## Code

This repository receives the code of each version. Pull requests are welcome as proposals: an accepted
change is brought into the next version by hand, and you are credited in the release notes. For anything
larger than a fix, open an issue first.

The code, its comments and its documentation are in French. The essentials:

- Swift 6 with strict concurrency, AppKit and Core Animation, macOS 14 or later; no global state, no
  force unwrap. Every access to macOS goes through the adapters in `TopDock/Systeme`, so that tests can
  replace them.
- `make lint` and `make test` must pass. The Xcode project is generated from `project.yml` by
  `make generate`; never edit `TopDock.xcodeproj`.
- Every text shown in the interface goes through `String(localized:)` and gets its English, Spanish,
  German and Italian translations in `TopDock/Resources/Localizable.xcstrings`.
- Performance matters: under 1 % of CPU at rest, no timer running without a reason, nothing longer
  than 8 ms during an animation.

---

## Contribuer

Signalements et idées : ouvrez une [issue](https://github.com/enozzz/top-dock/issues/new/choose), en
français ou en anglais, avec si possible un rapport enregistré juste après le problème (icône de la
barre de menus › **Enregistrer un rapport**), relu avant d'être joint.

Ce dépôt reçoit le code de chaque version. Les pull requests sont les bienvenues comme propositions :
une modification acceptée est reprise à la main dans la version suivante, et son auteur est cité dans
les notes de version. Pour plus qu'un correctif, ouvrez d'abord une issue. Les règles du code sont
celles de la partie anglaise ci-dessus.
