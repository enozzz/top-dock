import SwiftUI

// MARK: - Loupe et assombrissement des aperçus

extension PreferencesVue {
    /// Les icônes se posent sur les miniatures : leur loupe a un effet.
    private var iconesPosees: Bool {
        reglagesMontres.iconesAlignees && !iconesDansLaBarre
    }

    /// La section a quelque chose à régler : des icônes posées, ou des bureaux en miniature.
    var loupeApercusPossible: Bool {
        iconesPosees || reglagesMontres.bureauxEnMiniature
    }

    /// Loupe des icônes posées, des bureaux côte à côte et des fenêtres des bureaux en miniature, et assombrissement
    /// de ce que la souris ne vise pas. Chaque curseur n'apparaît qu'avec son effet allumé.
    var sectionLoupeApercus: some View {
        Section {
            if iconesPosees {
                Toggle(isOn: profil(\.loupeIcones)) {
                    Text("Grossir l'icône survolée")
                    Text("Les icônes posées sur les aperçus grossissent sous la souris, à part de la barre.")
                }
                if reglagesMontres.loupeIcones {
                    curseurApercus(
                        "Grossissement des icônes",
                        \.grossissementIcones,
                        ReglagesApercus.bornesGrossissementIcones,
                        pas: 0.1,
                        format: .fois
                    )
                    .padding(.leading, 16)
                }
            }
            if reglagesMontres.bureauxCoteACote {
                Toggle(isOn: profil(\.loupeBureaux)) {
                    Text("Grossir le bureau visé")
                    Text("""
                    Sur la barre, celui de la pastille survolée ; sur les aperçus, celui sous la souris. \
                    Il grossit vers le bas, plus bas que les autres.
                    """)
                }
                if reglagesMontres.loupeBureaux {
                    curseurApercus(
                        "Grossissement des bureaux",
                        \.grossissementBureaux,
                        ReglagesApercus.bornesGrossissementBureaux,
                        pas: 0.1,
                        format: .fois
                    )
                    .padding(.leading, 16)
                }
            }
            if reglagesMontres.bureauxEnMiniature {
                Toggle(isOn: profil(\.loupeFenetres)) {
                    Text("Grossir la fenêtre visée")
                    Text(
                        """
                        Dans un bureau en miniature, la fenêtre où la souris se pose gagne autant de points, \
                        quelle que soit sa taille.
                        """
                    )
                }
                if reglagesMontres.loupeFenetres {
                    curseurApercus(
                        "Grossissement des fenêtres",
                        \.grossissementFenetres,
                        ReglagesApercus.bornesGrossissementFenetres,
                        pas: 0.1,
                        format: .fois
                    )
                    .padding(.leading, 16)
                }
                Picker(selection: profil(\.assombrir)) {
                    Text("Jamais").tag(ReglagesApercus.Assombrir.jamais)
                    Text("Au survol de la barre").tag(ReglagesApercus.Assombrir.barre)
                    Text("Au survol des aperçus").tag(ReglagesApercus.Assombrir.apercus)
                    Text("Dans les deux cas").tag(ReglagesApercus.Assombrir.toujours)
                } label: {
                    Text("Assombrir ce qui n'est pas visé")
                    if reglagesMontres.bureauxCoteACote {
                        Text("Les autres bureaux, et selon le réglage le reste du bureau visé.")
                    } else {
                        Text("Le reste du bureau, sauf la fenêtre visée.")
                    }
                }
                if reglagesMontres.assombrir != .jamais {
                    // Un bureau seul n'a pas d'autres bureaux à assombrir : tout sauf la fenêtre visée.
                    if reglagesMontres.bureauxCoteACote {
                        Picker(selection: profil(\.porteeAssombrissement)) {
                            Text("Tout sauf la fenêtre visée").tag(ReglagesApercus.PorteeAssombrissement.horsFenetre)
                            Text("Seulement les autres bureaux")
                                .tag(ReglagesApercus.PorteeAssombrissement.autresBureaux)
                        } label: {
                            Text("Ce qui s'assombrit")
                            Text("Avec « Seulement les autres bureaux », le bureau visé reste clair en entier.")
                        }
                        .padding(.leading, 16)
                    }
                    curseurApercus(
                        "Assombrissement",
                        \.assombrissement,
                        ReglagesApercus.bornesAssombrissement,
                        pas: 0.05,
                        format: .pourcentage
                    )
                    .padding(.leading, 16)
                }
            }
        } header: {
            if reglagesMontres.bureauxEnMiniature {
                Text("Loupe et assombrissement")
            } else {
                Text("Loupe")
            }
        } footer: {
            if reglagesMontres.bureauxEnMiniature {
                aide("""
                « Au survol de la barre » : le bureau de la pastille et la fenêtre de l'icône survolées restent \
                clairs. « Au survol des aperçus » : ceux sous la souris.
                """)
            }
        }
    }
}
