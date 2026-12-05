import SwiftUI

// MARK: - Icônes et Organiser

extension PreferencesVue {
    /// Page Icônes : affichage, survol, ordre, regroupement, fenêtres particulières et repères.
    var sectionsIcones: some View {
        Group {
            sectionAffichageIcones
            sectionSurvolIcones
            sectionOrdreIcones
            sectionRegroupement
            sectionFenetresParticulieres
            sectionReperes
        }
        .disabled(!modele.reglages.contenuElargi.logosAffiches)
    }

    private var sectionAffichageIcones: some View {
        Section {
            Picker(selection: $modele.reglages.iconesDe) {
                Text("Tous les bureaux").tag(Reglages.IconesDe.tousLesBureaux)
                Text("Le bureau courant seul").tag(Reglages.IconesDe.bureauCourant)
            } label: {
                Text("Icônes montrées sur")
                if modele.reglages.bureauCourantPartout {
                    Text("Sans effet : seule la pastille du bureau courant est montrée.")
                } else {
                    Text("Avec « Le bureau courant seul », les autres pastilles ne montrent que leur numéro.")
                }
            }
            .disabled(modele.reglages.bureauCourantPartout)
            curseur("Taille des icônes", \.tailleLogo, Reglages.bornesTailleLogo, pas: 2, format: .points)
            curseur("Espace entre les icônes", \.margeIcones, Reglages.bornesMargeIcones, pas: 1, format: .points)
        } header: {
            Text("Affichage")
        }
    }

    private var sectionSurvolIcones: some View {
        Section {
            Toggle("Loupe au survol", isOn: $modele.reglages.loupe)
                .coupeParLeMode(modele.reglages.modePerformance)
            curseur(
                "Agrandissement maximal",
                \.agrandissementLoupe,
                Reglages.bornesLoupe,
                pas: 0.1,
                format: .fois
            )
            .disabled(!modele.reglages.loupe)
            .coupeParLeMode(modele.reglages.modePerformance)
            Toggle(isOn: $modele.reglages.logosAutresBureauxActifs) {
                Text("Icônes des autres bureaux actives")
                if modele.reglages.effectifs.loupe {
                    Text("Loupe, et un clic amène la fenêtre directement, comme sur le bureau courant.")
                } else {
                    Text("Un clic amène la fenêtre directement, comme sur le bureau courant.")
                }
            }
        } header: {
            Text("Survol")
        } footer: {
            aide("""
            La loupe agit toujours sur le bureau courant. « Icônes des autres bureaux actives » : sur toutes \
            les autres pastilles, celle que montre le survol comprise. Coupé, un clic sur l'icône d'un autre \
            bureau va d'abord à ce bureau.
            """)
        }
    }

    private var sectionOrdreIcones: some View {
        Section {
            Picker("Ordre des icônes", selection: $modele.reglages.ordreLogos) {
                Text("Utilisation récente").tag(Reglages.OrdreLogos.recent)
                Text("Par app, de A à Z").tag(Reglages.OrdreLogos.parApp)
                Text("Par app, de Z à A").tag(Reglages.OrdreLogos.parAppInverse)
                Text("Ouverture, la plus ancienne d'abord").tag(Reglages.OrdreLogos.ouvertureAncienne)
                Text("Ouverture, la plus récente d'abord").tag(Reglages.OrdreLogos.ouvertureRecente)
                Text("Personnalisé").tag(Reglages.OrdreLogos.personnalise)
            }
            LabeledContent {
                Button("Oublier…") { oublierOrdreDemande = true }
                    .disabled(modele.apps?.ordre.isEmpty ?? true)
                    .accessibilityLabel(Text("Oublier l'ordre personnalisé…"))
            } label: {
                Text("Ordre personnalisé")
                Text("Apps rangées : \(modele.apps?.ordre.count ?? 0)")
            }
        } header: {
            Text("Ordre")
        } footer: {
            if modele.reglages.ordreLogos == .personnalise {
                aide(modele.reglages.glisserDeposer
                    ? """
                    Glissez une icône à sa nouvelle place, comme dans le Dock : l'ordre vaut pour tous les \
                    bureaux et tous les écrans. Un arrêt sur une autre icône groupe toujours.
                    """
                    : "Ordre gardé mais figé : le glisser-déposer est coupé (Organiser).")
            }
        }
    }

    private var sectionRegroupement: some View {
        Section {
            Toggle(isOn: $modele.reglages.regrouperParApp) {
                Text("Une icône par app")
                Text("""
                Dans chaque pastille, les fenêtres d'une même app partagent une icône, avec leur nombre. Avec \
                les groupes de fenêtres, l'ordre d'importance décide (page du même nom).
                """)
            }
            Toggle("Aussi dans les groupes de fenêtres", isOn: $modele.reglages.regrouperDansLesGroupes)
                .padding(.leading, 16)
                .disabled(!modele.reglages.regrouperParApp)
        } header: {
            Text("Regroupement")
        }
    }

    private var sectionFenetresParticulieres: some View {
        Section {
            Toggle(isOn: $modele.reglages.fenetresReduites) {
                Text("Montrer les fenêtres réduites")
                Text("Estompées, avec un petit trait, dans la pastille de leur bureau.")
            }
            Picker(selection: $modele.reglages.rouvrirReduite) {
                Text("Suivre la fenêtre").tag(Reglages.RouvrirReduite.suivre)
                Text("Rester ici").tag(Reglages.RouvrirReduite.resterIci)
            } label: {
                Text("En rouvrir une")
                Text("macOS la rouvre toujours sur son bureau ; « Suivre » y va avec elle.")
            }
            .padding(.leading, 16)
            .disabled(!modele.reglages.fenetresReduites)
            Picker(selection: $modele.reglages.fenetresSecondaires) {
                Text("Dans l'icône de leur app").tag(Reglages.FenetresSecondaires.dansLeLogo)
                Text("Une icône chacune").tag(Reglages.FenetresSecondaires.logoAPart)
                Text("Masquées").tag(Reglages.FenetresSecondaires.masquees)
            } label: {
                Text("Fenêtres secondaires")
                Text("""
                Dialogues, palettes flottantes et Coup d'œil. Dans l'icône de leur app : « +1 » en haut à gauche \
                de l'icône, et la liste dans son aperçu et son menu ; une icône à part si l'app n'a pas d'autre \
                fenêtre sur ce bureau. Masquées : absentes de la barre.
                """)
            }
        } header: {
            Text("Fenêtres réduites et secondaires")
        }
    }

    private var sectionReperes: some View {
        Section {
            Picker(selection: $modele.reglages.repereFocus) {
                Text("Aucun").tag(Reglages.RepereFocus.aucun)
                Text("Anneau").tag(Reglages.RepereFocus.anneau)
                Text("Point").tag(Reglages.RepereFocus.point)
                Text("Soulignement").tag(Reglages.RepereFocus.soulignement)
                Text("Fond derrière l'icône").tag(Reglages.RepereFocus.plaque)
            } label: {
                Text("Fenêtre active")
                Text("Un repère sur l'icône de la fenêtre qui a le focus.")
            }
            .coupeParLeMode(modele.reglages.modePerformance)
            Picker(selection: $modele.reglages.badgesApps) {
                Text("Aucun").tag(Reglages.PlaceBadges.non)
                Text("Sur la fenêtre la plus récente").tag(Reglages.PlaceBadges.plusRecente)
                Text("Sur toutes ses fenêtres").tag(Reglages.PlaceBadges.toutes)
            } label: {
                Text("Badges des apps")
                Text("Le badge rouge du Dock (messages non lus…).")
            }
            .coupeParLeMode(modele.reglages.modePerformance)
            Picker(selection: $modele.reglages.badgesSur) {
                Text("Toutes les apps").tag(Reglages.CibleBadges.toutes)
                Text("Les apps gardées seulement").tag(Reglages.CibleBadges.gardeesSeules)
                Text("Les apps gardées en priorité").tag(Reglages.CibleBadges.gardeesEnPriorite)
            } label: {
                Text("Apps concernées")
                Text("En priorité : sur l'icône gardée de l'app quand elle est montrée, sinon sur ses fenêtres.")
            }
            .padding(.leading, 16)
            .disabled(modele.reglages.badgesApps == .non)
            .coupeParLeMode(modele.reglages.modePerformance)
        } header: {
            Text("Repères")
        }
    }

    var sectionOrganiser: some View {
        Section {
            // Mode d'emploi replié : la section reste lisible d'un coup d'œil.
            DisclosureGroup("Glisser une icône") {
                aide("""
                Glissez une icône : elle reste dans sa pastille, où des cibles apparaissent (sauf vers la \
                pastille d'un autre bureau, voir plus bas). Lâchée sur la poubelle, tout à droite, elle ferme sa \
                fenêtre (⌥ : toutes celles de l'app sur ce bureau) ; sur une autre icône, après un court arrêt \
                dessus, elle forme un groupe avec elle (ou rejoint son groupe) ; sur « Dupliquer », tout à \
                gauche, elle ouvre une nouvelle fenêtre de l'app. La poubelle, « Dupliquer » et les ciseaux \
                s'arment après un maintien : un anneau se remplit (presque aussitôt si le curseur s'arrête sur \
                la cible), puis relâchez ; lâchée avant, ou en passant vite, rien ne se passe. Lâchée ailleurs, \
                l'icône revient à sa place ; Échap annule.
                """)
            }
            DisclosureGroup("Changer une fenêtre de bureau") {
                aide("""
                Glissez une icône sur la pastille d'un autre bureau, de cet écran ou d'un autre : la pastille \
                s'éclaire, et l'icône lâchée y envoie sa fenêtre (une icône groupée, tout son groupe ; une icône \
                choisie, toute la sélection), sans quitter le bureau affiché. Le clic droit fait de même : \
                « Déplacer vers » sur une icône, « Déplacer le groupe vers » sur une icône groupée, « Déplacer N \
                fenêtres vers » sur une sélection. Une fenêtre réduite, en plein écran ou sur tous les bureaux ne \
                part pas ainsi. Il faut macOS 26.4 ou plus récent ; si macOS refuse, glissez la fenêtre \
                elle-même sur une pastille : elle y va, et vous avec.
                """)
            }
            DisclosureGroup("Groupes de fenêtres") {
                aide("""
                Une icône groupée emporte tout son groupe : la poubelle ferme ses fenêtres, les ciseaux le \
                dissolvent, « Dupliquer » le duplique ; avec ⌥ au début du geste, elle part seule, pour la \
                retirer du groupe ou rejoindre une autre icône. Un clic sur une icône groupée amène le groupe ; \
                s'il est déjà devant, un clic n'amène que cette fenêtre.
                """)
            }
            DisclosureGroup("Déplacer Top Dock") {
                aide("""
                Tenez une pastille non sélectionnée par son numéro ou par le fond à côté de ses icônes, et \
                emmenez-la de côté : tout Top Dock suit la souris. Lâché, il reste là, et sa position est retenue \
                (pour cet écran s'il y en a plusieurs) : page « Position dans la barre », « Position choisie ». Pour \
                le recentrer, choisissez-y cet écran dans « S'applique à », puis « Automatique ». Échap annule ; \
                lâché tout près de son départ, il y revient.
                """)
            }
            DisclosureGroup("Ranger les bureaux") {
                aide("""
                ⌘ + glissez une pastille vers la gauche ou la droite, par son numéro ou par une de ses icônes : \
                elle suit la souris, les autres s'écartent, et son bureau prend la place où vous la lâchez parmi \
                ceux de son écran, sans changer le bureau affiché ; l'ordre change aussi dans Mission Control, qui \
                peut rester ouvert pendant le geste. Une pastille sélectionnée (⌘ + clic) se glisse aussi sans ⌘, \
                par son numéro ou le fond à côté de ses icônes, et emmène les autres pastilles sélectionnées de son \
                écran, réunies dans leur ordre ; elles restent sélectionnées. Le clic droit range une pastille, ou \
                des pastilles sélectionnées qui se suivent, d'une place à la fois. \
                Échap annule ; lâchée sous la barre, elle revient. \
                Le geste demande le glisser-déposer (Organiser). Il faut macOS 26.4 ou plus récent ; si macOS \
                refuse, rangez les bureaux dans Mission Control.
                """)
            }
            DisclosureGroup("Sélection multiple") {
                aide("""
                ⌘ + clic sur des icônes ou des pastilles pour en choisir plusieurs (⇧ + clic pour étendre) : \
                glissez une icône choisie sur sa poubelle pour fermer toutes les fenêtres choisies, ou une pastille \
                choisie de côté, par son numéro, pour ranger les bureaux choisis ; clic droit pour les fermer, les \
                grouper ou les déplacer vers un autre bureau (bureaux choisis : clic droit › « Fermer N bureaux », \
                ou « Déplacer N bureaux à gauche » ou « … à droite » s'ils se suivent). Échap vide la sélection.
                """)
            }
        } header: {
            Text("Mode d'emploi")
        }
    }
}
