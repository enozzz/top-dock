import SwiftUI

// MARK: - Aperçus et délais

extension PreferencesVue {
    /// Réglage du genre de bureau montré (bureau courant ou autres bureaux, ou tous les bureaux).
    func profil<Valeur>(_ chemin: WritableKeyPath<ReglagesApercus, Valeur>) -> Binding<Valeur> {
        Binding(
            get: { modele.reglages[keyPath: modele.cheminApercus][keyPath: chemin] },
            set: { valeur in modele.modifierApercus { $0[keyPath: chemin] = valeur } }
        )
    }

    /// Curseur d'un réglage du genre de bureau montré.
    func curseurApercus(
        _ titre: LocalizedStringKey,
        _ chemin: WritableKeyPath<ReglagesApercus, CGFloat>,
        _ bornes: ClosedRange<CGFloat>,
        pas: CGFloat,
        format: FormatValeur
    ) -> some View {
        curseur(titre, profil(chemin), defaut: ReglagesApercus.standard[keyPath: chemin], (bornes, pas), format: format)
    }

    private var texteCopie: LocalizedStringKey {
        modele.apercusAutresMontres
            ? "Copier toutes ces préférences vers le bureau courant"
            : "Copier toutes ces préférences vers les autres bureaux"
    }

    /// Un écran, au moins, peut montrer les aperçus pris sur `ou`.
    private func manque(pour ou: Reglages.OuApercus) -> Reglages.ManqueApercus? {
        modele.reglages.manquePartout(pour: ou, ecrans: modele.ecrans.map(\.id))
    }

    /// Le genre d'aperçu en vigueur : une rangée d'icônes seules n'a pas de pastille à montrer en miniature.
    var modeMontre: ReglagesApercus.Mode {
        modele.autresBureauxPossibles ? reglagesMontres.mode : .fenetres
    }

    private var titreEcart: LocalizedStringKey {
        guard modele.apercusParGenre else { return "Écartement des fenêtres" }
        return modele.apercusAutresMontres
            ? "Écartement des fenêtres (autres bureaux)"
            : "Écartement des fenêtres (bureau courant)"
    }

    /// Le pied de l'écart dit ce que font les choix montrés, et rien d'autre.
    private var piedEcart: LocalizedStringKey {
        guard reglagesMontres.ecarter else {
            return "Sans écart, le bureau en miniature est montré tel quel et les icônes restent dans la barre."
        }
        guard reglagesMontres.gardeLaVisee else {
            return """
            Les fenêtres d'un groupe s'écartent d'un bloc, à leur place les unes par rapport aux autres. Les règles \
            allumées ci-dessus comptent dans l'ordre : en cas de conflit, la première l'emporte.
            """
        }
        return """
        Les fenêtres d'un groupe s'écartent d'un bloc, à leur place les unes par rapport aux autres. Les règles \
        allumées ci-dessus comptent dans l'ordre : en cas de conflit, la première l'emporte. « Durée de maintien » : \
        la fenêtre visée reste choisie ce temps, même si la souris passe sur une voisine.
        """
    }

    /// Un bureau en miniature dont les fenêtres ne s'écartent pas garde ses icônes dans la barre : sans autre
    /// aperçu que des bureaux, « Icônes en face des aperçus » n'aurait aucun effet.
    var iconesDansLaBarre: Bool {
        modeMontre == .bureau && !reglagesMontres.ecarter
    }

    var reglagesMontres: ReglagesApercus {
        modele.reglages[keyPath: modele.cheminApercus]
    }

    /// Page Aperçus, du général au détail : chaque choix révèle ce qui en dépend, rien n'y reste sans effet.
    @ViewBuilder var sectionsApercus: some View {
        if modele.reglages.apercus {
            sectionApercus
            if reglagesMontres.actifs, modele.apercusMontresPossibles, !modele.autresBureauxInvisibles {
                sectionFenetresApercus
                // La place des fenêtres avant leur présentation : « Icônes en face des aperçus » en dépend.
                if reglagesMontres.ecartPossible {
                    sectionEcart
                }
                sectionPresentationApercus
                if loupeApercusPossible {
                    sectionLoupeApercus
                }
                sectionTailleReelle
            }
            if modele.apercusQuelquePart {
                sectionDelais
            }
        }
    }

    /// Premier niveau : pour quel genre de bureau, et quel genre d'aperçu.
    private var sectionApercus: some View {
        Section {
            if modele.autresBureauxPossibles {
                Toggle(isOn: $modele.apercusDistincts) {
                    Text("Préférences à part pour le bureau courant")
                    Text("""
                    Le bureau où vous êtes (pendant un survol, celui de départ) se règle à part, par exemple pour \
                    n'ouvrir des aperçus que sur les autres bureaux. Coupé, les préférences montrées ici valent \
                    pour tous les bureaux.
                    """)
                }
            }
            if modele.apercusParGenre {
                Picker("Préférences pour", selection: $modele.apercusAutresMontres) {
                    Text("Le bureau courant").tag(false)
                    Text("Les autres bureaux").tag(true)
                }
                .pickerStyle(.segmented)
                Button(texteCopie) { modele.copierApercus() }
            }
            // Communs, les aperçus se coupent par l'interrupteur du module : seulement pour en rendre.
            if modele.apercusParGenre {
                Toggle("Aperçus sur ces bureaux", isOn: profil(\.actifs))
            } else if !reglagesMontres.actifs {
                Toggle("Aperçus sur tous les bureaux", isOn: profil(\.actifs))
            }
            if modele.autresBureauxInvisibles {
                HStack {
                    Text("Les autres bureaux n'apparaissent pas dans la barre, même au survol.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Montrer les autres bureaux") { modele.reglages.montrerIcones(pour: .bureauxDeLEcran) }
                }
            } else if reglagesMontres.actifs, modele.autresBureauxPossibles {
                Picker("Au survol, montrer", selection: profil(\.mode)) {
                    Text("Les fenêtres de l'icône").tag(ReglagesApercus.Mode.fenetres)
                    Text("Le bureau de la pastille, en miniature").tag(ReglagesApercus.Mode.bureau)
                }
                .pickerStyle(.radioGroup)
            }
        } header: {
            Text("Aperçus")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let incoherence = modele.incoherenceApercus {
                    HStack {
                        Text(incoherence).font(.footnote).foregroundStyle(.orange)
                        Spacer()
                        if modele.logosAutresBureauxInertes {
                            Button("Activer ces icônes") { modele.reglages.logosAutresBureauxActifs = true }
                        }
                    }
                }
                if let raison = modele.raisonApercusInactifs {
                    HStack {
                        Text(raison).font(.footnote).foregroundStyle(.orange)
                        Spacer()
                        if !modele.ecranAutorise {
                            Button("Autorisations…", action: modele.ouvrirAutorisations)
                        }
                    }
                }
                aide("""
                Un aperçu s'ouvre sous la barre. Après une pause sur une miniature, la fenêtre peut s'afficher en \
                taille réelle ; un clic la met au premier plan, et un clic sur le fond d'un bureau y emmène. Une \
                petite horloge signale une image peut-être ancienne.
                """)
            }
        }
    }

    /// Deuxième niveau : quels bureaux, et, pour les fenêtres d'une icône, lesquelles et comment.
    private var sectionFenetresApercus: some View {
        Section {
            if modeMontre == .fenetres {
                Picker("Fenêtres montrées", selection: profil(\.quoi)) {
                    Text("La fenêtre ou le groupe de l'icône").tag(Reglages.QuoiApercus.fenetre)
                    Text("Toutes celles de la même app").tag(Reglages.QuoiApercus.memeApp)
                    Text("Toutes les fenêtres").tag(Reglages.QuoiApercus.toutes)
                }
            }
            if modele.autresBureauxPossibles {
                pickerOuApercus
                ligneIconesManquantes
            }
            if modele.autresBureauxPossibles, modeMontre == .fenetres, reglagesMontres.ou != .bureau,
               reglagesMontres.quoi != .fenetre
            {
                Picker("Sur les autres bureaux, montrer", selection: profil(\.ailleurs)) {
                    Text("Les mêmes fenêtres").tag(ReglagesApercus.Mode.fenetres)
                    Text("Chaque bureau en miniature, côte à côte").tag(ReglagesApercus.Mode.bureau)
                }
                .pickerStyle(.radioGroup)
            }
            lignesBureauxMontres
            if modeMontre == .fenetres {
                Picker(selection: profil(\.groupes)) {
                    Text("Un seul cadre").tag(Reglages.ApercuDesGroupes.cadre)
                    Text("Miniatures côte à côte").tag(Reglages.ApercuDesGroupes.coteACote)
                } label: {
                    Text("Aperçu des groupes")
                    Text("Pour tous les groupes montrés, y compris ceux d'autres bureaux ou d'autres écrans.")
                }
            }
        } header: {
            Text(modeMontre == .fenetres ? "Fenêtres de l'icône" : "Bureaux montrés")
        }
    }

    private var pickerOuApercus: some View {
        Picker(selection: profil(\.ou)) {
            optionOu(modeMontre == .fenetres ? "Le bureau de l'icône" : "Le bureau de la pastille", .bureau)
            optionOu("Tous les bureaux de cet écran", .bureauxDeLEcran)
            // Écran débranché : le choix enregistré reste montré, coché.
            if modele.ecrans.count > 1 || [.bureauxAffiches, .tousLesBureaux].contains(reglagesMontres.ou) {
                optionOu("Les bureaux affichés de tous les écrans", .bureauxAffiches)
                optionOu("Tous les bureaux de tous les écrans", .tousLesBureaux)
            }
        } label: {
            Text("Prendre sur")
            Text("""
            Ce qui vient d'ailleurs est côte à côte avec le bureau, dans l'ordre réel des bureaux, chaque écran du \
            côté où il est posé. Avec la fenêtre seule de l'icône, chaque autre bureau est en miniature.
            """)
        }
        .pickerStyle(.radioGroup)
    }

    /// Choix de `ou`, grisé tant que la barre ne montre pas les icônes de ces fenêtres.
    private func optionOu(_ titre: LocalizedStringKey, _ valeur: Reglages.OuApercus) -> some View {
        Text(titre).tag(valeur)
            .selectionDisabled(manque(pour: valeur) != nil)
    }

    /// Aucun aperçu sans icône : ce qui manque à la barre pour les choix grisés, et de quoi le montrer.
    @ViewBuilder private var ligneIconesManquantes: some View {
        let plusLoin: Reglages.OuApercus = modele.ecrans.count > 1 ? .tousLesBureaux : .bureauxDeLEcran
        if let manque = manque(pour: plusLoin) {
            HStack {
                Text(manque == .autresBureaux
                    ? "Un aperçu d'un autre bureau demande son icône dans la barre, au moins au survol."
                    : "Un aperçu d'un autre écran demande son icône dans la barre, au moins au survol.")
                    .font(.footnote)
                    .foregroundStyle(self.manque(pour: reglagesMontres.ou) == nil ? .gray : .orange)
                Spacer()
                Button(titreMontrer(manque)) {
                    modele.reglages.montrerIcones(pour: manque == .autresBureaux ? .bureauxDeLEcran : plusLoin)
                }
            }
        }
    }

    private func titreMontrer(_ manque: Reglages.ManqueApercus) -> LocalizedStringKey {
        guard manque == .autresBureaux else { return "Montrer les autres écrans" }
        return modele.reglages.bureauxMontres == .courant ? "Montrer les autres bureaux" : "Montrer leurs icônes"
    }

    /// Choix du lieu de la taille réelle : sur le bureau courant seul, la fenêtre est déjà sur le bureau affiché.
    private var tailleReelleAilleurs: Bool {
        reglagesMontres.tailleReelle && (modele.autresConcernes || reglagesMontres.ou != .bureau)
    }

    /// La visite d'un bureau a un effet sur le genre de bureau montré (communs : sur l'un des deux).
    private var bureauTailleReellePossible: Bool {
        !modele.autresMontres && visiteBureauPossible(courant: true)
            || modele.autresConcernes && visiteBureauPossible(courant: false)
    }

    private func visiteBureauPossible(courant: Bool) -> Bool {
        modele.reglages.visiteBureauPossible(courant: courant, ecrans: modele.ecrans.map(\.id))
    }

    /// Une pause sur une miniature : la fenêtre en taille réelle, et où.
    private var sectionTailleReelle: some View {
        Section {
            Toggle("Montrer la fenêtre en taille réelle", isOn: profil(\.tailleReelle))
            if tailleReelleAilleurs {
                Picker("Où la montrer", selection: profil(\.tailleReelleSurSonBureau)) {
                    Text("À sa place, sur le bureau affiché").tag(false)
                    Text("Sur son bureau, le temps de l'aperçu").tag(true)
                }
                .pickerStyle(.radioGroup)
            }
            if bureauTailleReellePossible {
                Toggle(isOn: profil(\.bureauTailleReelle)) {
                    Text("Montrer le bureau en taille réelle")
                    Text(
                        "Une pause sur le fond de son aperçu y emmène l'écran, le temps de l'aperçu ; un clic y reste."
                    )
                }
            }
        } header: {
            Text("Taille réelle")
        } footer: {
            if tailleReelleAilleurs {
                aide("« Sur son bureau » : l'écran y passe le temps de l'aperçu, puis revient.")
            }
        }
    }

    /// Troisième niveau : la présentation de ce genre d'aperçu, ses options seulement.
    private var sectionPresentationApercus: some View {
        Section {
            curseurApercus("Taille des miniatures", \.taille, ReglagesApercus.bornesTaille, pas: 0.1, format: .fois)
            Toggle(isOn: profil(\.iconesAlignees)) {
                Text("Icônes en face des aperçus")
                if iconesDansLaBarre {
                    Text(
                        """
                        Un bureau en miniature garde ses icônes dans la barre tant que ses fenêtres ne \
                        s'écartent pas.
                        """
                    )
                } else {
                    Text("La souris sur les aperçus, chaque icône sort de la pastille et se pose sur son aperçu.")
                }
            }
            .disabled(iconesDansLaBarre)
            if reglagesMontres.superpositionPossible {
                Toggle("Mettre en valeur les fenêtres de la même app", isOn: profil(\.memeApp))
            }
            if reglagesMontres.rangeePossible {
                Picker(selection: profil(\.languette)) {
                    Text("Au survol").tag(ReglagesApercus.Languette.survol)
                    Text("Au clic").tag(ReglagesApercus.Languette.clic)
                } label: {
                    Text("Languette du bord de l'écran")
                    Text("Elle apparaît quand des aperçus sont cachés par le bord, et les fait entrer un à un.")
                }
                ligneForceMur
            }
        } header: {
            Text("Présentation")
        } footer: {
            if reglagesMontres.rangeePossible {
                aideForceMur
            }
        }
    }

    private var sectionEcart: some View {
        Section {
            Toggle(isOn: profil(\.ecarter)) {
                Text("Écarter les fenêtres")
                Text("Comme dans Mission Control : plus aucune n'en recouvre une autre.")
            }
            if reglagesMontres.ecarter {
                Group {
                    choixMomentEcart
                    // Écartées dès la pastille, les fenêtres ne bougent plus quand la souris arrive : rien à garder.
                    if reglagesMontres.viseeGardable {
                        Toggle(isOn: profil(\.garderPlace)) {
                            Text("La fenêtre visée garde sa place")
                            Text("En allant de l'icône à l'aperçu, sa fenêtre ne bouge pas : la souris arrive dessus.")
                        }
                        if reglagesMontres.garderPlace {
                            curseurApercus(
                                "Durée de maintien",
                                \.maintien,
                                ReglagesApercus.bornesMaintien,
                                pas: 0.05,
                                format: .secondes
                            )
                            .padding(.leading, 16)
                        }
                    }
                    Toggle(isOn: profil(\.grouperParApp)) {
                        Text("Ranger ensemble les fenêtres d'une app")
                        Text("Côte à côte, un peu plus serrées qu'avec les autres fenêtres.")
                    }
                    Toggle(isOn: profil(\.resterPres)) {
                        Text("Garder les fenêtres près de leur place")
                        Text(
                            """
                            Le plus de fenêtres possible près de leur place, plutôt que quelques-unes à leur \
                            place exacte.
                            """
                        )
                    }
                    Toggle(isOn: profil(\.occuperLaPlace)) {
                        Text("Occuper le plus de place")
                        Text("Moins de fond visible, des fenêtres moins réduites.")
                    }
                }
                .padding(.leading, 16)
            }
        } header: {
            Text(titreEcart)
        } footer: {
            aide(piedEcart)
        }
    }

    /// Quels bureaux s'écartent, la souris sur la pastille puis sur les aperçus. Un bureau seul : quand. Les
    /// choix ramenés à ce que ces aperçus montrent (`ecartPastillesEffectif`).
    @ViewBuilder private var choixMomentEcart: some View {
        // Sans pastille à montrer en miniature (rangée d'icônes seules), « le bureau de la pastille » ne vaut rien.
        let pastilles = Binding(
            get: {
                let effectif = reglagesMontres.ecartPastillesEffectif
                return effectif == .sonBureau && modeMontre != .bureau ? .aucun : effectif
            },
            set: { valeur in modele.modifierApercus { $0.ecartPastilles = valeur } }
        )
        let survol: LocalizedStringKey = modeMontre == .bureau
            ? "Au survol d'une pastille, écarter" : "Au survol d'une icône, écarter"
        if reglagesMontres.bureauxCoteACote {
            Picker(selection: pastilles) {
                Text("Aucun bureau").tag(ReglagesApercus.EcartPastilles.aucun)
                if modeMontre == .bureau {
                    Text("Le bureau de la pastille").tag(ReglagesApercus.EcartPastilles.sonBureau)
                }
                Text("Tous les bureaux").tag(ReglagesApercus.EcartPastilles.tous)
            } label: {
                Text(survol)
                Text("Avant même d'aller sur les aperçus.")
            }
            // Tous écartés dès la pastille, ils le restent sur les aperçus.
            if reglagesMontres.ecartPastillesEffectif != .tous {
                Picker("Au survol des aperçus, écarter", selection: profil(\.ecartApercus)) {
                    Text("Le bureau sous la souris").tag(ReglagesApercus.EcartApercus.sousLaSouris)
                    Text("Tous les bureaux").tag(ReglagesApercus.EcartApercus.tous)
                }
            }
        } else {
            Picker("Quand", selection: pastilles) {
                Text("Au survol de l'aperçu").tag(ReglagesApercus.EcartPastilles.aucun)
                Text("Dès le survol de la pastille").tag(ReglagesApercus.EcartPastilles.sonBureau)
            }
        }
    }

    private var sectionDelais: some View {
        Section {
            curseur(
                "Délai avant les aperçus",
                \.delaiApercus,
                Reglages.bornesDelaiApercus,
                pas: 0.05,
                format: .secondes
            )
            if modele.reglages.contenuElargi.loupe {
                curseur(
                    "Délai avant les aperçus, loupe ouverte",
                    \.delaiApercusLoupe,
                    Reglages.bornesDelaiApercus,
                    pas: 0.05,
                    format: .secondes
                )
            }
            curseur(
                "Délai avant de refermer les aperçus",
                \.delaiFermetureApercus,
                Reglages.bornesDelaiFermetureApercus,
                pas: 0.05,
                format: .secondes
            )
            if tailleReelleQuelquePart {
                curseur(
                    "Délai avant la taille réelle",
                    \.delaiTailleReelle,
                    Reglages.bornesDelaiTailleReelle,
                    pas: 0.05,
                    format: .secondes
                )
                curseur(
                    "Délai d'une fenêtre à l'autre en taille réelle",
                    \.delaiVoisineReelle,
                    Reglages.bornesDelaiVoisineReelle,
                    pas: 0.02,
                    format: .secondes
                )
            }
        } header: {
            Text("Délais")
        } footer: {
            if tailleReelleQuelquePart {
                aide("""
                « Avant de refermer » : le temps laissé pour aller de l'icône aux miniatures. « D'une fenêtre \
                à l'autre » : la taille réelle déjà montrée passe à la miniature voisine après cet arrêt.
                """)
            } else {
                aide("« Avant de refermer » : le temps laissé pour aller de l'icône aux miniatures.")
            }
        }
    }

    /// Des aperçus peuvent s'ouvrir avec leur taille réelle, sur l'un des genres de bureaux.
    private var tailleReelleQuelquePart: Bool {
        [true, false].contains { courant in
            modele.reglages.apercusPermisQuelquePart(courant: courant)
                && modele.reglages.reglagesApercus(courant: courant).tailleReelle
                || modele.reglages.reglagesApercus(courant: courant).bureauTailleReelle
                && visiteBureauPossible(courant: courant)
        }
    }
}
