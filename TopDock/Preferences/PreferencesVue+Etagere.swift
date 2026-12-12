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

    /// L'étagère est montrée sur un écran au moins (préférence générale, ou propre à un écran).
    var etagereQuelquePart: Bool {
        modele.reglages.appsSansFenetre != .non
            || modele.reglages.surchargesEcrans.values.contains { $0.appsSansFenetre.map { $0 != .non } ?? false }
    }

    /// Des apps éteintes peuvent être montrées : apps gardées dans une étagère, ou icônes placées.
    private var eteintesQuelquePart: Bool {
        let gardees: (Reglages.AppsSansFenetre?) -> Bool = { $0 == .ouvertesEtGardees }
        return gardees(modele.reglages.appsSansFenetre)
            || modele.reglages.surchargesEcrans.values.contains { gardees($0.appsSansFenetre) }
            || !(modele.apps?.placees.isEmpty ?? true)
    }

    private var sectionAppsSansFenetre: some View {
        Section {
            Picker("Apps montrées dans l'étagère", selection: $modele.reglages.appsSansFenetre) {
                Text("Aucune").tag(Reglages.AppsSansFenetre.non)
                Text("Les apps ouvertes").tag(Reglages.AppsSansFenetre.ouvertes)
                Text("Les apps ouvertes et les apps gardées").tag(Reglages.AppsSansFenetre.ouvertesEtGardees)
            }
            if etagereQuelquePart {
                Toggle(isOn: $modele.reglages.etagereAuSurvol) {
                    Text("Montrer l'étagère seulement au survol de la barre")
                    Text("""
                    Cachée le reste du temps, elle apparaît au bout de la barre. Avec VoiceOver, elle reste \
                    affichée.
                    """)
                }
            }
            if eteintesQuelquePart {
                Toggle(isOn: $modele.reglages.eteintesEnCouleur) {
                    Text("Apps éteintes en couleur")
                    Text("""
                    Une app gardée qui n'est pas ouverte garde ses couleurs au lieu du gris ; le point sous les apps \
                    ouvertes les distingue encore. Les icônes placées aussi.
                    """)
                }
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
            if modele.reglages.eteintesEnCouleur {
                aide("""
                L'étagère est au bout de la barre : les apps ouvertes y sont atténuées avec un point, les apps \
                éteintes un peu plus, sans point. Un clic les ouvre. Pour garder une app : clic droit sur son icône \
                › « Garder l'app » › « Sans bureau (étagère) ».
                """)
            } else {
                aide("""
                L'étagère est au bout de la barre : les apps ouvertes y sont atténuées avec un point, les apps \
                éteintes en gris. Un clic les ouvre. Pour garder une app : clic droit sur son icône › « Garder \
                l'app » › « Sans bureau (étagère) ».
                """)
            }
        }
    }

    private var sectionAppsGardees: some View {
        Section {
            visibiliteGardees("Sur le bureau courant", \.gardeesCourant, pastille: true)
            visibiliteGardees("Sur les autres bureaux", \.gardeesAutres, pastille: true)
            // Étagère montrée seulement au survol : ses apps gardées la suivent, sans autre choix.
            if modele.reglages.etagereAuSurvol {
                LabeledContent("Dans l'étagère") { Text("Avec l'étagère, au survol de la barre") }
            } else {
                visibiliteGardees("Dans l'étagère", \.gardeesSansBureau, pastille: false)
            }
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
