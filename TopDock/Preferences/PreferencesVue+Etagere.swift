import SwiftUI

// MARK: - Étagère et apps gardées

extension PreferencesVue {
    /// Page Étagère : apps sans fenêtre, puis apps gardées et icônes placées.
    var sectionsEtagere: some View {
        Group {
            sectionAppsSansFenetre
            sectionAppsGardees
        }
        .disabled(!modele.reglages.contenuElargi.logosAffiches)
    }

    private var sectionAppsSansFenetre: some View {
        Section {
            Picker("Apps montrées dans l'étagère", selection: $modele.reglages.appsSansFenetre) {
                Text("Aucune").tag(Reglages.AppsSansFenetre.non)
                Text("Les apps ouvertes").tag(Reglages.AppsSansFenetre.ouvertes)
                Text("Les apps ouvertes et les apps gardées").tag(Reglages.AppsSansFenetre.ouvertesEtGardees)
            }
            if modele.reglages.appsSansFenetre == .ouvertesEtGardees {
                LabeledContent {
                    HStack {
                        Button("Importer les apps du Dock") { importees = modele.importerAppsDuDock() }
                        Button("Oublier…") { oublierGardeesDemande = true }
                            .disabled(modele.apps?.gardees.isEmpty ?? true)
                            .accessibilityLabel(Text("Oublier les apps gardées…"))
                    }
                } label: {
                    Text("Apps gardées : \(modele.apps?.gardees.count ?? 0)")
                    if let importees {
                        Text("Apps ajoutées depuis le Dock : \(importees)")
                    }
                }
            }
        } header: {
            Text("Apps sans fenêtre")
        } footer: {
            aide("""
            L'étagère est au bout de la barre : les apps ouvertes y sont atténuées avec un point, les apps \
            éteintes en gris. Un clic les ouvre. Pour garder une app : clic droit sur son icône › « Garder \
            l'app » › « Sans bureau (étagère) ».
            """)
        }
    }

    private var sectionAppsGardees: some View {
        Section {
            visibiliteGardees("Sur le bureau courant", \.gardeesCourant, pastille: true)
            visibiliteGardees("Sur les autres bureaux", \.gardeesAutres, pastille: true)
            visibiliteGardees("Dans l'étagère", \.gardeesSansBureau, pastille: false)
            Picker(selection: $modele.reglages.gardeesRestent) {
                Text("Jamais").tag(Reglages.PorteeOuvertes.jamais)
                Text("Ouvertes dans ce bureau").tag(Reglages.PorteeOuvertes.ceBureau)
                Text("Ouvertes dans un bureau de cet écran").tag(Reglages.PorteeOuvertes.cetEcran)
                Text("Ouvertes dans un bureau affiché").tag(Reglages.PorteeOuvertes.bureauxAffiches)
                Text("Ouvertes n'importe où").tag(Reglages.PorteeOuvertes.partout)
            } label: {
                Text("Garder leur place même ouvertes")
                Text("""
                Sur un bureau, la fenêtre de l'app prend la place de son icône gardée (une seule icône). Dans \
                l'étagère, l'app reste tant que ses fenêtres sont dans la portée choisie.
                """)
            }
            Toggle(isOn: $modele.reglages.gardeesSansDoublon) {
                Text("Sans doublon")
                Text("Une app gardée sur un bureau ne se répète pas dans l'étagère.")
            }
            LabeledContent {
                Button("Oublier…") { oublierPlaceesDemande = true }
                    .disabled(modele.apps?.placees.isEmpty ?? true)
                    .accessibilityLabel(Text("Oublier les icônes placées…"))
            } label: {
                Text("Icônes placées : \(modele.apps?.placees.count ?? 0)")
                Text("Sans fenêtre de l'app à cet endroit, un clic sur son icône en ouvre une.")
            }
        } header: {
            Text("Apps gardées")
        } footer: {
            aide("""
            Clic droit sur une icône › « Garder l'app » : sans bureau (dans l'étagère), sur un ou plusieurs \
            bureaux, ou dans son groupe. Les trois premiers choix disent quand ces icônes sont montrées.
            """)
        }
    }
}
