import SwiftUI

/// Contenu de la fenêtre « Réglages de Top Dock ».
struct PreferencesVue: View {
    @ObservedObject var modele: ModelePreferences

    /// Module dont le rétablissement attend une confirmation.
    @State private var aRetablir: Module?
    /// « Tout rétablir » attend une confirmation.
    @State private var toutRetablirDemande = false
    /// « Oublier l'ordre personnalisé… » attend une confirmation.
    @State var oublierOrdreDemande = false
    /// « Oublier les apps gardées… » attend une confirmation ; apps ajoutées par le dernier import.
    @State var oublierGardeesDemande = false
    @State var importees: Int?
    /// « Oublier les icônes placées… » attend une confirmation.
    @State var oublierPlaceesDemande = false

    var body: some View {
        HStack(spacing: 0) {
            barreLaterale
                .frame(width: Self.largeurBarreLaterale)
            Divider()
            page(modele.moduleChoisi)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // La taille est donnée par `PreferencesWindowController` ; ici, le contenu remplit la fenêtre.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert(
            Text("Rétablir les préférences par défaut ?"),
            isPresented: Binding(get: { aRetablir != nil }, set: {
                if !$0 {
                    aRetablir = nil
                }
            }),
            presenting: aRetablir
        ) { module in
            Button("Rétablir", role: .destructive) { modele.reinitialiser(module) }
            Button("Annuler", role: .cancel) {}
        } message: { module in
            Text(messageRetablir(module))
        }
        .alert(Text("Oublier l'ordre personnalisé ?"), isPresented: $oublierOrdreDemande) {
            Button("Oublier", role: .destructive) { modele.oublierOrdre() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("""
            L'ordre repart de l'usage récent, puis se fige. Ce n'est pas une préférence : « Rétablir » n'y \
            touche pas.
            """)
        }
        .alert(Text("Oublier les icônes placées ?"), isPresented: $oublierPlaceesDemande) {
            Button("Oublier", role: .destructive) { modele.oublierIconesPlacees() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("""
            Les icônes placées sur les bureaux et dans les groupes disparaissent ; les fenêtres restent. Ce \
            n'est pas une préférence : « Rétablir » n'y touche pas.
            """)
        }
        .alert(Text("Oublier les apps gardées ?"), isPresented: $oublierGardeesDemande) {
            Button("Oublier", role: .destructive) { modele.oublierAppsGardees() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("""
            Elles quittent l'étagère quand elles sont éteintes. Ce n'est pas une préférence : « Rétablir » n'y \
            touche pas.
            """)
        }
        .alert(Text("Rétablir toutes les préférences par défaut ?"), isPresented: $toutRetablirDemande) {
            Button("Tout rétablir", role: .destructive) { modele.toutReinitialiser() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("""
            Tous les modules reprennent leurs préférences par défaut (préférences changées : \
            \(Module.modificationsTotales(dans: modele.reglages))). Vos groupes de fenêtres sont gardés, \
            ainsi que le lancement à l'ouverture de session.
            """)
        }
    }

    /// Largeur de la barre latérale : 220 pt, ou plus pour que le plus long titre de module tienne dans
    /// la langue de l'app (texte des lignes de 15 pt ; icône, point et interrupteur compris : 135 pt autour).
    static var largeurBarreLaterale: CGFloat {
        let police = NSFont.systemFont(ofSize: 15)
        let titre = Module.allCases
            .map { ($0.titre as NSString).size(withAttributes: [.font: police]).width + CGFloat($0.profondeur) * 14 }
            .max() ?? 0
        return max(220, (titre + 135).rounded(.up))
    }

    // MARK: Barre latérale

    private var barreLaterale: some View {
        List(selection: Binding<Module?>(
            get: { modele.moduleChoisi },
            set: {
                if let module = $0 {
                    modele.moduleChoisi = module
                }
            }
        )) {
            ForEach(Module.ordreAffichage) { module in
                ligne(module).tag(module)
            }
        }
        .listStyle(.sidebar)
    }

    /// Une ligne de la barre latérale : nom, point si un réglage diffère du défaut, interrupteur.
    private func ligne(_ module: Module) -> some View {
        let inactif = module.raisonInactif(modele.reglages) != nil
        return HStack(spacing: 6) {
            Label(module.titre, systemImage: module.symbole)
                .lineLimit(1)
            Spacer(minLength: 4)
            if module.modifications(dans: modele.reglages) > 0 {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
                    .help(Text("Préférences changées"))
                    .accessibilityLabel(Text("Préférences changées"))
            }
            if let interrupteur = module.interrupteur {
                Toggle(module.titre, isOn: Binding(
                    get: { modele.reglages[keyPath: interrupteur] },
                    set: { modele.reglages[keyPath: interrupteur] = $0 }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .disabled(module.coupeParPerformance(modele.reglages) || module.indisponible)
            }
        }
        .padding(.leading, CGFloat(module.profondeur) * 14)
        .opacity(inactif ? 0.5 : 1)
    }

    // MARK: Pages

    private func page(_ module: Module) -> some View {
        Form {
            if let raison = module.raisonInactif(modele.reglages) {
                Section {
                    Text(raison).foregroundStyle(.orange)
                    if module.coupeParPerformance(modele.reglages) {
                        Button("Désactiver le mode performance") { modele.reglages.modePerformance = false }
                    }
                }
            }
            if let effet = module.effetPerformance(modele.reglages) {
                Section {
                    Text(effet).foregroundStyle(.orange)
                    Button("Désactiver le mode performance") { modele.reglages.modePerformance = false }
                }
            }
            if module.interrupteur != nil {
                sectionInterrupteur(module)
            }
            sections(module)
            sectionRetablir(module)
            if module == .general {
                sectionAPropos
            }
        }
        .formStyle(.grouped)
    }

    /// Bas de chaque page : rétablir ce module (et, sur la page Général, tout Top Dock).
    private func sectionRetablir(_ module: Module) -> some View {
        let modifications = module.modifications(dans: modele.reglages)
        return Section {
            LabeledContent {
                Button("Rétablir…") { aRetablir = module }
                    .disabled(modifications == 0)
            } label: {
                Text("Préférences par défaut de ce module")
                if modifications > 0 {
                    Text("Préférences changées : \(modifications)")
                }
            }
            if module == .general {
                LabeledContent {
                    Button("Tout rétablir…") { toutRetablirDemande = true }
                        .disabled(Module.modificationsTotales(dans: modele.reglages) == 0)
                } label: {
                    Text("Préférences par défaut de tout Top Dock")
                }
            }
            if modele.avantRetablissement != nil {
                Button("Annuler le dernier rétablissement") { modele.annulerRetablissement() }
            }
        } footer: {
            if module.enfants.isEmpty {
                EmptyView()
            } else {
                aide("Les sous-sections de ce module sont rétablies avec lui.")
            }
        }
    }

    private func messageRetablir(_ module: Module) -> String {
        let modifications = module.modifications(dans: modele.reglages)
        return module.enfants.isEmpty
            ? String(localized: """
            Les préférences de « \(module.titre) » reprennent leur valeur par défaut (préférences changées : \
            \(modifications)).
            """)
            : String(localized: """
            Les préférences de « \(module.titre) » et de ses sous-sections reprennent leur valeur par défaut \
            (préférences changées : \(modifications)).
            """)
    }

    /// Explication sous une section.
    func aide(_ texte: LocalizedStringKey) -> some View {
        Text(texte)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var sectionDemarrage: some View {
        Section("Démarrage") {
            if modele.bureauxIllisibles {
                Text(AutorisationsVue.messageBureauxIllisibles).foregroundStyle(.orange)
            }
            Toggle("Lancer Top Dock à l'ouverture de session", isOn: $modele.reglages.lancementALOuverture)
            if let explication = modele.explicationLancement {
                HStack {
                    Text(explication).foregroundStyle(.secondary)
                    Spacer()
                    Button("Ouvrir les Réglages Système…", action: modele.ouvrirReglagesLancement)
                }
            }
            if let erreur = modele.erreurLancement {
                Text(erreur).foregroundStyle(.red)
            }
            Toggle(isOn: $modele.reglages.autorisationsAuDemarrage) {
                Text("Signaler les autorisations manquantes")
                Text("Au lancement, une fenêtre explique ce qui manque et comment l'accorder.")
            }
        }
    }

    private var sectionMisesAJour: some View {
        Section {
            Toggle("Rechercher les mises à jour automatiquement", isOn: $modele.verificationAutomatique)
            LabeledContent("Version \(Self.version)") {
                Button("Rechercher maintenant…", action: modele.rechercherMisesAJour)
            }
        } header: {
            Text("Mises à jour")
        } footer: {
            aide("Une fois par jour, Top Dock regarde si une nouvelle version est publiée et vous la propose.")
        }
    }

    /// Version affichée (CFBundleShortVersionString).
    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// Curseur dont les changements sont regroupés pendant qu'on le tire.
    func curseur(
        _ titre: LocalizedStringKey,
        _ chemin: WritableKeyPath<Reglages, CGFloat>,
        _ bornes: ClosedRange<CGFloat>,
        pas: CGFloat,
        format: FormatValeur
    ) -> some View {
        curseur(
            titre,
            Binding<CGFloat>(
                get: { modele.reglages[keyPath: chemin] },
                set: { modele.reglages[keyPath: chemin] = $0 }
            ),
            defaut: Reglages.standard[keyPath: chemin],
            (bornes, pas),
            format: format
        )
    }

    /// Le même curseur sur une valeur quelconque (`valeur` peut être celle d'un écran).
    func curseur(
        _ titre: LocalizedStringKey,
        _ valeur: Binding<CGFloat>,
        defaut: CGFloat?,
        _ course: (bornes: ClosedRange<CGFloat>, pas: CGFloat),
        format: FormatValeur
    ) -> some View {
        let (bornes, pas) = course
        let aimante = Binding<CGFloat>(
            get: { valeur.wrappedValue },
            // Léger aimant : à moins d'un pas (ou 2 % de la course) de la valeur par défaut, on y est.
            set: { nouvelle in
                valeur.wrappedValue = defaut.map { Defaut.aimanter(nouvelle, defaut: $0, pas: pas, bornes: bornes) }
                    ?? nouvelle
            }
        )
        return LabeledContent(titre) {
            HStack {
                Slider(value: aimante, in: bornes, step: pas) { modele.enEdition = $0 }
                    .overlay(alignment: .bottomLeading) {
                        if let defaut {
                            Defaut.repere(defaut, bornes: bornes)
                        }
                    }
                    .accessibilityLabel(titre)
                    .accessibilityValue(format.voix(valeur.wrappedValue))
                    .accessibilityHint(defaut.map { Text("Par défaut : \(format.texte($0))") } ?? Text(verbatim: ""))
                Text(format.texte(valeur.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Valeur d'un curseur : affichée à côté (« 120 pt ») et lue par VoiceOver (« 120 points »).
struct FormatValeur: Sendable {
    let texte: @Sendable (CGFloat) -> String
    let voix: @Sendable (CGFloat) -> String

    static let points = FormatValeur(
        texte: { String(localized: "\(Int($0.rounded())) pt", comment: "Slider value in points (abbreviated)") },
        voix: { valeur in
            let nombre = Int(valeur.rounded())
            return nombre > 1
                ? String(localized: "\(nombre) points", comment: "VoiceOver: slider value in points, plural")
                : String(localized: "\(nombre) point", comment: "VoiceOver: slider value in points, singular")
        }
    )
    static let pourcentage = FormatValeur(
        texte: { String(localized: "\(Int(($0 * 100).rounded())) %", comment: "Slider value in percent") },
        voix: {
            String(localized: "\(Int(($0 * 100).rounded())) pour cent", comment: "VoiceOver: slider value in percent")
        }
    )
    static let secondes = FormatValeur(
        texte: { String(localized: "\(centiemes($0)) s", comment: "Slider value in seconds (abbreviated)") },
        voix: { valeur in
            let texte = centiemes(valeur)
            // Français : singulier sous 2 ; « 1 seconde » à part pour les langues au pluriel dès 0,5.
            if valeur == 1 {
                return String(localized: "1 seconde", comment: "VoiceOver: slider value of exactly one second")
            }
            return valeur >= 2
                ? String(localized: "\(texte) secondes", comment: "VoiceOver: slider value in seconds, plural")
                : String(localized: "\(texte) seconde", comment: "VoiceOver: slider value in seconds, singular")
        }
    )
    static let fois = FormatValeur(
        texte: { String(localized: "× \(decimale($0))", comment: "Slider value: magnification factor") },
        voix: { String(localized: "\(decimale($0)) fois", comment: "VoiceOver: magnification factor (e.g. 1.5 times)") }
    )

    /// Nombre à deux décimales au plus (« 0,3 », « 0,25 », « 1 » en français), au format de la région.
    static func centiemes(_ valeur: CGFloat) -> String {
        Double(valeur).formatted(.number.precision(.fractionLength(0 ... 2)).locale(.current))
    }

    /// Nombre à une décimale, au format de la région.
    static func decimale(_ valeur: CGFloat) -> String {
        Double(valeur).formatted(.number.precision(.fractionLength(1)).locale(.current))
    }
}

// MARK: - Sections de chaque page

private extension PreferencesVue {
    /// Sections propres à un module, entre son interrupteur et « Rétablir ».
    @ViewBuilder
    func sections(_ module: Module) -> some View {
        switch module {
        case .general:
            sectionContenu
            sectionDemarrage
            if modele.misesAJourDisponibles {
                sectionMisesAJour
            }
        case .bureaux:
            Group {
                sectionPastilles
                sectionSurvol
            }
            .disabled(!modele.reglages.bureauxAffiches)
            sectionGlisserFenetres
        case .icones:
            sectionsIcones
        case .etagere:
            sectionsEtagere
        case .organiser:
            sectionOrganiser
        case .apercus:
            sectionsApercus
        case .sansClic:
            sectionSansClic
        case .actions, .apparence, .ecrans, .focusEcrans, .missionControl, .performance, .place, .position:
            sectionsSuite(module)
        }
    }

    /// Suite de `sections` : Clics et raccourcis, Apparence, Position, Ordre d'importance, Écrans, Focus entre
    /// écrans et Mission Control.
    @ViewBuilder
    func sectionsSuite(_ module: Module) -> some View {
        switch module {
        case .actions:
            sectionActionsSouris
            sectionRaccourcis
        case .apparence:
            sectionFond
            sectionTransparence
        case .place:
            sectionImportance
        case .position:
            sectionsPosition
        case .ecrans:
            sectionEcrans
            sectionMasquage
            sectionBarreMenus
            sectionPorteeEcrans
            if modele.ecransPersonnalisables.count > 1 {
                sectionPersonnaliserEcran
            }
        case .focusEcrans:
            sectionFocusEcrans
        case .missionControl:
            sectionIconesMissionControl
        case .performance:
            sectionPerformance
        default:
            EmptyView()
        }
    }

    /// Haut de la page d'un module qu'on peut couper : le même interrupteur que dans la barre latérale.
    func sectionInterrupteur(_ module: Module) -> some View {
        Section {
            if let interrupteur = module.interrupteur {
                Toggle(isOn: Binding(
                    get: { modele.reglages[keyPath: interrupteur] },
                    set: { modele.reglages[keyPath: interrupteur] = $0 }
                )) {
                    Text(module.libelleInterrupteur)
                    Text(module.resume)
                }
                .disabled(module.coupeParPerformance(modele.reglages) || module.indisponible)
            }
        }
    }
}

// MARK: - À propos

extension PreferencesVue {
    private var sectionAPropos: some View {
        Section {
            LabeledContent("Top Dock", value: String(localized: "Version \(Self.version)"))
            Link("Code source, aide et signalement de problèmes", destination: Self.depot)
            Link("Soutenir Top Dock", destination: Self.dons)
            if let enregistrerRapport = modele.enregistrerRapport {
                LabeledContent {
                    Button("Enregistrer un rapport") { _ = enregistrerRapport() }
                } label: {
                    Text("Un souci ?")
                    Text("""
                    Enregistre l'activité des 30 dernières secondes et l'état des barres dans \
                    ~/Library/Logs/Top Dock, sans rien envoyer.
                    """)
                }
            }
        } header: {
            Text("À propos")
        } footer: {
            aide("Logiciel libre et gratuit, sous licence MIT. Top Dock ne collecte aucune donnée.")
        }
    }

    /// Dépôt public de Top Dock.
    private static let depot = URL(string: "https://github.com/enozzz/top-dock") ?? URL(fileURLWithPath: "/")

    /// Page GitHub Sponsors : les dons passent par GitHub, qui ne montre que le nom du compte.
    private static let dons = URL(string: "https://github.com/sponsors/enozzz") ?? URL(fileURLWithPath: "/")
}
