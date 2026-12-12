import AppKit
import QuartzCore

// MARK: - Masquage automatique : apparition et disparition

extension BarresController {
    // MARK: Apparition et disparition

    /// La barre de cet écran apparaît. `sousLaSouris` : arrivée sous une souris immobile, rien n'y est survolé avant
    /// que la souris bouge (`BarreVue.attendreMouvement`) : apparaître ne change pas de bureau tout seul.
    func apparaitre(_ identifiant: String, raison: MasquageAutomatique.Raison, sousLaSouris: Bool) {
        annulerApparition(identifiant)
        annulerDisparition(identifiant)
        let phase = phaseMasquage(identifiant)
        guard let barre = barres[identifiant], phase == .cachee || phase == .disparition else { return }
        masquage.phases[identifiant] = .apparition
        masquage.styles[identifiant] = styleMasquage(identifiant)
        masquage.retenues[identifiant] = nil
        if sousLaSouris {
            barre.panel.vue.attendreMouvement()
            masquage.premierSurvol.insert(identifiant)
        }
        noter(.survol, "masquage : barre de \(identifiant) apparaît (\(raison.rawValue))")
        poserMasquage(identifiant)
        animerMasquage(identifiant, vers: 1)
    }

    /// La barre de cet écran se cache : ses aperçus se ferment, ses zones de clic s'en vont aussitôt (un clic pendant
    /// qu'elle remonte va à macOS).
    func disparaitre(_ identifiant: String) {
        annulerApparition(identifiant)
        annulerDisparition(identifiant)
        let phase = phaseMasquage(identifiant)
        guard let barre = barres[identifiant], phase == .affichee || phase == .apparition else { return }
        masquage.phases[identifiant] = .disparition
        masquage.styles[identifiant] = styleMasquage(identifiant)
        masquage.retenues[identifiant] = nil
        masquage.premierSurvol.remove(identifiant)
        barre.panel.vue.oublierAttenteMouvement()
        // Cachée, elle ne retient plus rien après un menu : revenue, elle suit la souris dès son arrivée.
        barre.panel.vue.pointApresMenu = nil
        fermerApercus(sur: identifiant)
        noter(.survol, "masquage : barre de \(identifiant) se cache")
        demanderZones()
        animerMasquage(identifiant, vers: 0)
    }

    /// Glisse (ou fond) la fenêtre vers `cible`, depuis là où elle en est : un retour en route repart de là, en moins
    /// de temps. Une image par rafraîchissement de l'écran (`ImagesMasquage`), seulement pendant l'animation.
    private func animerMasquage(_ identifiant: String, vers cible: CGFloat) {
        arreterAnimationMasquage(identifiant)
        let depart = progressionMasquage(identifiant)
        let style = masquage.styles[identifiant] ?? .instantane
        let duree = MasquageAutomatique.duree(style) * Double(abs(cible - depart))
        guard duree > 0, let vue = barres[identifiant]?.panel.vue else {
            masquage.progressions[identifiant] = cible
            terminerMasquage(identifiant)
            return
        }
        masquage.compteurImages += 1
        let numero = masquage.compteurImages
        masquage.images[identifiant] = numero
        masquage.arretsImages[identifiant] = imagesMasquage(vue) { [weak self] ecoule in
            guard let self, masquage.images[identifiant] == numero else { return false }
            return imageMasquage(identifiant, avancee: ecoule / duree, depart: depart, cible: cible)
        }
        // Filet : une horloge qui ne bat pas (écran éteint) ne laisse pas la barre en route.
        let attendre = dependances.attendre
        masquage.animations[identifiant] = Task { [weak self] in
            do {
                try await attendre(.milliseconds(Int(duree * 1000) + 500))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, masquage.images[identifiant] == numero else { return }
            noter(.survol, "masquage : animation de \(identifiant) finie sans son horloge")
            _ = imageMasquage(identifiant, avancee: 1, depart: depart, cible: cible)
        }
    }

    /// Une image de l'animation, à son `avancee` de 0 à 1 ; rend faux une fois arrivée.
    private func imageMasquage(_ identifiant: String, avancee: Double, depart: CGFloat, cible: CGFloat) -> Bool {
        masquage.progressions[identifiant] = depart + (cible - depart) * MasquageAutomatique.adoucie(avancee)
        guard avancee < 1 else {
            arreterAnimationMasquage(identifiant)
            terminerMasquage(identifiant)
            return false
        }
        poserMasquage(identifiant)
        return true
    }

    /// Fenêtre recréée en pleine animation (`remplacerPanneau`) : l'horloge de l'ancienne vue ne bat plus une fois
    /// celle-ci retirée, l'animation repart de là où elle en est, vers la même arrivée, sur la nouvelle.
    func relancerAnimationMasquage(_ identifiant: String) {
        guard masquage.images[identifiant] != nil else { return }
        switch phaseMasquage(identifiant) {
        case .apparition:
            animerMasquage(identifiant, vers: 1)
        case .disparition:
            animerMasquage(identifiant, vers: 0)
        case .affichee, .cachee:
            break
        }
    }

    /// L'animation en cours sur cet écran s'arrête là où elle en est.
    func arreterAnimationMasquage(_ identifiant: String) {
        masquage.images[identifiant] = nil
        masquage.arretsImages.removeValue(forKey: identifiant)?()
        masquage.animations.removeValue(forKey: identifiant)?.cancel()
    }

    private func terminerMasquage(_ identifiant: String) {
        switch phaseMasquage(identifiant) {
        case .apparition:
            masquage.phases[identifiant] = .affichee
            masquage.progressions[identifiant] = 1
            poserMasquage(identifiant)
            if let barre = barres[identifiant], barre.panel.vue.apparueSousLaSouris {
                // La barre en place : le premier mouvement compte depuis ce point.
                let souris = dependances.ecrans.souris
                let vue = barre.panel.vue
                if Self.contient(barre.panel.frame, souris) {
                    vue.attendreMouvement(depuis: vue.convert(barre.panel.convertPoint(fromScreen: souris), from: nil))
                } else {
                    vue.oublierAttenteMouvement()
                }
            }
            demanderZones()
            // Arrivée sans la souris (fenêtre glissée ressortie, souris partie en route) : elle se cachera.
            if masquageEffectif(identifiant), !sourisSurSaBarre(identifiant) {
                planifierDisparition(identifiant)
            }
        case .disparition:
            masquage.phases[identifiant] = .cachee
            masquage.progressions[identifiant] = 0
            poserMasquage(identifiant)
            demanderZones()
        case .affichee, .cachee:
            break
        }
    }
}

/// Horloge d'images du masquage automatique : un `CADisplayLink` de la vue de la barre, calé sur son écran (une image
/// par rafraîchissement, 120 Hz compris), qui ne bat que pendant une apparition ou une disparition.
@MainActor
final class ImagesMasquage: NSObject {
    /// Lance une horloge sur `vue` : `image` reçoit le temps écoulé depuis son départ et rend faux pour l'arrêter. Rend
    /// de quoi l'arrêter avant (appelé sur le fil principal).
    typealias Lanceur = @MainActor (_ vue: NSView, _ image: @escaping @MainActor (TimeInterval) -> Bool) -> () -> Void

    private let image: @MainActor (TimeInterval) -> Bool
    private var lien: CADisplayLink?
    private var debut: CFTimeInterval?

    private init(image: @escaping @MainActor (TimeInterval) -> Bool) {
        self.image = image
    }

    static func lancer(vue: NSView, image: @escaping @MainActor (TimeInterval) -> Bool) -> () -> Void {
        let horloge = ImagesMasquage(image: image)
        let lien = vue.displayLink(target: horloge, selector: #selector(imageSuivante(_:)))
        lien.add(to: .main, forMode: .common)
        horloge.lien = lien
        return { [weak horloge] in MainActor.assumeIsolated { horloge?.arreter() } }
    }

    @objc private func imageSuivante(_ lien: CADisplayLink) {
        // Compté depuis l'image d'avant : la première avance déjà d'une image.
        let debut = debut ?? lien.timestamp
        self.debut = debut
        if !image(lien.targetTimestamp - debut) {
            arreter()
        }
    }

    private func arreter() {
        lien?.invalidate()
        lien = nil
    }
}
