import AppKit

/// Mesure de la loupe, active avec celle du « + » (`--mesurer-plus`, notification `mesurerPlus`) : à
/// l'ouverture de la loupe sur une barre, elle relève à chaque image affichée (horloge d'images de la
/// barre, 4 s au plus ou jusqu'à la fermeture) l'écart entre les cadres affichés et les cadres voulus des
/// logos, et entre la rangée affichée et la sienne. La loupe pose ses cadres sans animation : un écart
/// est une animation qui se bat avec elle (rebond). `--diagnostic` en donne la synthèse :
/// `Loupe <écran> : K ouvertures, N images, M animées, écart max D pt (pastille et logos), R pt (rangée), B bosses
/// au plus par logo, saut max S pt (rangée à l'écran), J sauts des logos souris immobile (max X pt)` (relevés de la
/// dernière ouverture). Rien au repos.
@MainActor
final class MesureLoupe: NSObject {
    struct Releve: Equatable {
        /// Ouvertures de la loupe depuis le début de la mesure : passer d'une pastille à l'autre ne la
        /// ferme pas (une fermeture suivie d'une réouverture est un rebond).
        var ouvertures = 0
        var images = 0
        var animees = 0
        var ecartLogos: CGFloat = 0
        var ecartRangee: CGFloat = 0
        /// Largeur voulue de chaque logo, image par image, et ses bosses (maxima locaux au-delà de 0,5 pt) :
        /// une traversée de la pastille en donne une par logo, un rebond deux ou plus.
        var largeurs: [CGWindowID: [CGFloat]] = [:]
        /// Bord gauche affiché de la rangée à l'écran (fenêtre comprise), et son plus grand saut d'une image à
        /// l'autre : la loupe ne la déplace pas, un saut est un décalage de la fenêtre et de la rangée qui ne
        /// tombent pas sur la même image.
        var rangeeEcran: CGFloat?
        var sautRangee: CGFloat = 0
        /// Logos affichés à l'écran (bord gauche, fenêtre comprise) et souris de l'image précédente : un logo
        /// qui bouge sous une souris immobile est un rebond (la loupe suit la souris, rien d'autre).
        var logosEcran: [CGWindowID: CGFloat] = [:]
        var souris: NSPoint?
        var sautsImmobile = 0
        var sautImmobileMax: CGFloat = 0

        var bossesMax: Int {
            largeurs.values.map(MesureLoupe.bosses).max() ?? 0
        }
    }

    /// Nombre de maxima locaux d'une suite, à 0,5 pt près.
    nonisolated static func bosses(_ suite: [CGFloat]) -> Int {
        var bosses = 0
        var monte = false
        var extreme = suite.first ?? 0
        for valeur in suite.dropFirst() {
            if monte {
                if valeur > extreme {
                    extreme = valeur
                } else if extreme - valeur > 0.5 {
                    bosses += 1
                    monte = false
                    extreme = valeur
                }
            } else if valeur < extreme {
                extreme = valeur
            } else if valeur - extreme > 0.5 {
                monte = true
                extreme = valeur
            }
        }
        return bosses + (monte ? 1 : 0)
    }

    static let duree: CFTimeInterval = 4
    /// Au-delà, l'image compte comme animée.
    static let seuil: CGFloat = 0.5

    private(set) var releves: [String: Releve] = [:]
    private var lien: CADisplayLink?
    private var lecture: (() -> (logos: CGFloat, rangee: CGFloat)?)?
    private var largeurs: (() -> [CGWindowID: CGFloat])?
    private var rangeeEcran: (() -> CGFloat?)?
    private var logosEcran: (() -> [CGWindowID: CGFloat])?
    private var ecran: String?
    private var debut: CFTimeInterval = 0

    func commencer(
        ecran: String,
        vue: NSView,
        largeurs: @escaping () -> [CGWindowID: CGFloat],
        lire: @escaping () -> (logos: CGFloat, rangee: CGFloat)?
    ) {
        arreter()
        self.largeurs = largeurs
        rangeeEcran = { [weak vue] in
            guard let vue = vue as? BarreVue, let fenetre = vue.window else { return nil }
            return fenetre.frame.minX + BarreVue.affiche(vue.rangee).minX
        }
        logosEcran = { [weak vue] in
            guard let vue = vue as? BarreVue, let fenetre = vue.window else { return [:] }
            return vue.logosAffichesLoupe().mapValues { fenetre.frame.minX + $0 }
        }
        releves[ecran] = Releve(ouvertures: (releves[ecran]?.ouvertures ?? 0) + 1)
        self.ecran = ecran
        lecture = lire
        debut = CACurrentMediaTime()
        let horloge = vue.displayLink(target: self, selector: #selector(image(_:)))
        horloge.add(to: .main, forMode: .common)
        lien = horloge
    }

    @objc private func image(_: CADisplayLink) {
        guard let ecran, var releve = releves[ecran], let ecarts = lecture?(),
              CACurrentMediaTime() - debut < Self.duree
        else {
            arreter()
            return
        }
        releve.images += 1
        if max(ecarts.logos, ecarts.rangee) > Self.seuil {
            releve.animees += 1
        }
        releve.ecartLogos = max(releve.ecartLogos, ecarts.logos)
        releve.ecartRangee = max(releve.ecartRangee, ecarts.rangee)
        let logosEcran = logosEcran?() ?? [:]
        let souris = NSEvent.mouseLocation
        if souris == releve.souris {
            let saut = logosEcran.compactMap { id, x in releve.logosEcran[id].map { abs(x - $0) } }.max() ?? 0
            if saut > Self.seuil {
                releve.sautsImmobile += 1
                releve.sautImmobileMax = max(releve.sautImmobileMax, saut)
            }
        }
        releve.souris = souris
        releve.logosEcran = logosEcran
        if let x = rangeeEcran?() {
            if let avant = releve.rangeeEcran {
                releve.sautRangee = max(releve.sautRangee, abs(x - avant))
            }
            releve.rangeeEcran = x
        }
        for (id, largeur) in largeurs?() ?? [:] {
            releve.largeurs[id, default: []].append(largeur)
        }
        releves[ecran] = releve
    }

    func arreter() {
        lien?.invalidate()
        lien = nil
        lecture = nil
        ecran = nil
    }

    func oublier() {
        arreter()
        releves.removeAll()
    }

    func lignes() -> [String] {
        releves.keys.sorted().compactMap { ecran in
            releves[ecran].map { releve in
                String(
                    format: "Loupe \(ecran) : %d ouvertures, %d images, %d animées, "
                        + "écart max %.1f pt (pastille et logos), %.1f pt (rangée), "
                        + "%d bosses au plus par logo, saut max %.1f pt (rangée à l'écran), "
                        + "%d sauts des logos souris immobile (max %.1f pt)",
                    releve.ouvertures,
                    releve.images,
                    releve.animees,
                    releve.ecartLogos,
                    releve.ecartRangee,
                    releve.bossesMax,
                    releve.sautRangee,
                    releve.sautsImmobile,
                    releve.sautImmobileMax
                )
            }
        }
    }
}

extension BarreVue {
    /// Largeur voulue de chaque logo de la pastille de la loupe (mesure de la loupe).
    func largeursLoupe() -> [CGWindowID: CGFloat] {
        guard let index = pastilleLoupe, ordre.indices.contains(index), let calques = pastilles[ordre[index]] else {
            return [:]
        }
        return calques.logos.mapValues(\.frame.width)
    }

    /// Bord gauche affiché de chaque logo de la pastille de la loupe, dans la vue (mesure de la loupe).
    func logosAffichesLoupe() -> [CGWindowID: CGFloat] {
        guard let index = pastilleLoupe, ordre.indices.contains(index), let calques = pastilles[ordre[index]],
              let racine = layer.map({ $0.presentation() ?? $0 }) else { return [:] }
        return calques.logos.mapValues { logo in
            let affiche = logo.presentation() ?? logo
            return affiche.convert(affiche.bounds, to: racine).minX
        }
    }

    /// Écarts entre cadres affichés et voulus des logos de la pastille de la loupe, et de la rangée
    /// (mesure de la loupe) ; `nil` sans loupe ouverte.
    func ecartsLoupe() -> (logos: CGFloat, rangee: CGFloat)? {
        guard let index = pastilleLoupe, ordre.indices.contains(index), let calques = pastilles[ordre[index]] else {
            return nil
        }
        // Écart entre affiché et voulu des logos qui portent une animation de place ou de taille (une image
        // de retard sans animation ne compte pas), et de la rangée.
        let animes = ([calques.fond] + Array(calques.logos.values)).filter { logo in
            (logo.animationKeys() ?? []).contains { $0.hasPrefix("glissement.") }
        }
        let logos = animes.map { logo in
            let affiche = Self.affiche(logo)
            return max(abs(affiche.minX - logo.frame.minX), abs(affiche.width - logo.frame.width), 0.6)
        }.max() ?? 0
        let rangeeAnimee = !(rangee.animationKeys() ?? []).isEmpty
        let rangeeAffichee = Self.affiche(rangee)
        return (logos, rangeeAnimee ? max(0.6, abs(rangeeAffichee.minX - rangee.frame.minX)) : 0)
    }
}
