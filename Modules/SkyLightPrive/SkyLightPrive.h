// API privées de SkyLight (le serveur de fenêtres) utilisées par Top Dock pour lire les bureaux
// et les fenêtres de tous les bureaux. Non documentées par Apple : à revérifier à chaque version de macOS.
//
// Liaison faible (weak_import, et SkyLight.framework en -weak_framework dans project.yml) : si une
// version de macOS retire l'une d'elles, Top Dock se lance quand même ; `SkyLightPriveDisponible()` le
// dit, et `EspacesSkyLight` ne lit alors aucun bureau (mode réduit) au lieu de planter.
#ifndef SKYLIGHT_PRIVE_H
#define SKYLIGHT_PRIVE_H

#include <ApplicationServices/ApplicationServices.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

typedef int32_t SLSConnectionID;
typedef uint64_t SLSSpaceID;

/// Connexion du processus au serveur de fenêtres.
extern SLSConnectionID SLSMainConnectionID(void) __attribute__((weak_import));

/// Un dictionnaire par écran : « Display Identifier », « Current Space », « Spaces ».
/// La fonction ne prend en réalité que `cid` (comme chez yabai et Hammerspoon) ; le second paramètre,
/// toujours NULL, est sans effet sur arm64 et garde la même déclaration qu'ISS.
extern CFArrayRef SLSCopyManagedDisplaySpaces(SLSConnectionID cid, CFStringRef display)
    __attribute__((weak_import));

/// Numéros des fenêtres des bureaux donnés (y compris ceux qui ne sont pas affichés).
extern CFArrayRef SLSCopyWindowsWithOptionsAndTags(
    SLSConnectionID cid, uint32_t owner, CFArrayRef spaces, uint32_t options,
    uint64_t *setTags, uint64_t *clearTags) __attribute__((weak_import));

// Barre de menus masquée automatiquement : `enabled` reçoit un booléen dans son octet de poids faible.
extern int SLSGetMenuBarAutohideEnabled(SLSConnectionID cid, int *enabled) __attribute__((weak_import));

static inline bool SLSBarreMenusLisible(void) {
    return &SLSMainConnectionID != NULL && &SLSGetMenuBarAutohideEnabled != NULL;
}

/// Bureaux sur lesquels se trouvent les fenêtres données (masque 0x7 : tous les types de bureaux).
extern CFArrayRef SLSCopySpacesForWindows(SLSConnectionID cid, int mask, CFArrayRef windows)
    __attribute__((weak_import));

/// Vrai si les quatre fonctions de SkyLight ci-dessus existent sur ce macOS.
static inline bool SkyLightPriveDisponible(void) {
    return &SLSMainConnectionID != NULL && &SLSCopyManagedDisplaySpaces != NULL
        && &SLSCopyWindowsWithOptionsAndTags != NULL && &SLSCopySpacesForWindows != NULL;
}

/// Propriété de la connexion au serveur de fenêtres (`CurseurSysteme`).
extern CGError SLSSetConnectionProperty(
    SLSConnectionID cid, SLSConnectionID target, CFStringRef key, CFTypeRef value) __attribute__((weak_import));

static inline bool SLSProprieteConnexionDisponible(void) {
    return &SLSMainConnectionID != NULL && &SLSSetConnectionProperty != NULL;
}

/// Rappel d'une notification du serveur de fenêtres adressée à une connexion : type, données, taille, contexte.
typedef void (*SLSRappelNotification)(uint32_t type, void *data, size_t length, void *context);

/// Notifications du serveur de fenêtres pour une connexion (`TransitionsSkyLight`).
extern CGError SLSRegisterConnectionNotifyProc(
    SLSConnectionID cid, SLSRappelNotification handler, uint32_t type, void *context) __attribute__((weak_import));
extern CGError SLSRemoveConnectionNotifyProc(
    SLSConnectionID cid, SLSRappelNotification handler, uint32_t type, void *context) __attribute__((weak_import));

static inline bool SLSNotificationsConnexionDisponibles(void) {
    return &SLSMainConnectionID != NULL && &SLSRegisterConnectionNotifyProc != NULL
        && &SLSRemoveConnectionNotifyProc != NULL;
}

/// Met une app au premier plan en ne levant que sa fenêtre la plus en avant (Process Manager de Carbon,
/// public mais retiré de Swift). `kAXFrontmostAttribute` ramène aussi ses autres fenêtres, jusque sur
/// l'autre écran, et peut rendre le focus à la dernière fenêtre utilisée. Vrai si macOS l'a fait.
static inline bool TopDockActiverFenetreDevant(pid_t pid) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    ProcessSerialNumber processus = {0, 0};
    return GetProcessForPID(pid, &processus) == noErr
        && SetFrontProcessWithOptions(&processus, kSetFrontProcessFrontWindowOnly) == noErr;
#pragma clang diagnostic pop
}

/// Met une app au premier plan avec une fenêtre précise devant (mode `kCPSUserGenerated`, 0x200 : sans
/// lever ses autres fenêtres), et événement que le serveur de fenêtres envoie à l'app pour qu'une de ses
/// fenêtres devienne la fenêtre clé (enregistrement de 0xF8 octets).
extern CGError _SLPSSetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t window, uint32_t mode)
    __attribute__((weak_import));
extern CGError SLPSPostEventRecordTo(ProcessSerialNumber *psn, uint8_t *bytes) __attribute__((weak_import));

/// Vrai si les deux fonctions ci-dessus existent sur ce macOS.
static inline bool TopDockActivationFenetreDisponible(void) {
    return &_SLPSSetFrontProcessWithOptions != NULL && &SLPSPostEventRecordTo != NULL;
}

/// Résultat de `TopDockActiverFenetre`.
typedef CF_ENUM(int32_t, TopDockActivation) {
    /// Fonctions absentes, ou activation refusée par macOS : rien n'a été fait.
    TopDockActivationRefusee = 0,
    /// L'app est au premier plan avec la fenêtre devant, et la fenêtre a reçu ses deux événements.
    TopDockActivationFaite = 1,
    /// L'app est au premier plan, mais macOS a refusé un des deux événements : la fenêtre n'est peut-être
    /// pas clé.
    TopDockActivationSansCle = 2,
};

/// Met l'app au premier plan avec `fenetre` devant et clé, sans lever ses autres fenêtres (méthode de
/// yabai, MIT). `SetFrontProcessWithOptions` lève la fenêtre clé de l'app, que l'app remet devant à son
/// activation même quand une autre fenêtre a été levée ou rendue principale juste avant : une fenêtre sur
/// un autre écran passait alors devant aussi. Ici, la fenêtre est nommée au serveur de fenêtres, puis
/// rendue clé par les deux événements qu'il enverrait à l'app pour un clic sur elle. Leur position, dans
/// l'écran comme dans la fenêtre, est placée loin hors de tout écran (-1 000 000, comme yabai) : laissée à
/// zéro dans l'écran, c'était le coin haut gauche de l'écran principal, qui déclenchait un coin actif, et
/// certaines apps (apps web de Chrome) se fermaient sur ce faux clic.
static inline TopDockActivation TopDockActiverFenetre(pid_t pid, uint32_t fenetre) {
    if (!TopDockActivationFenetreDisponible()) {
        return TopDockActivationRefusee;
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    ProcessSerialNumber processus = {0, 0};
    if (GetProcessForPID(pid, &processus) != noErr) {
        return TopDockActivationRefusee;
    }
#pragma clang diagnostic pop
    if (_SLPSSetFrontProcessWithOptions(&processus, fenetre, 0x200) != kCGErrorSuccess) {
        return TopDockActivationRefusee;
    }
    uint8_t evenement[0xF8] = {0};
    const double horsEcran = -1000000.0;
    evenement[0x04] = 0xF8;
    evenement[0x3A] = 0x10;
    memcpy(evenement + 0x10, &horsEcran, sizeof horsEcran);
    memcpy(evenement + 0x18, &horsEcran, sizeof horsEcran);
    memcpy(evenement + 0x20, &horsEcran, sizeof horsEcran);
    memcpy(evenement + 0x28, &horsEcran, sizeof horsEcran);
    memcpy(evenement + 0x3C, &fenetre, sizeof(uint32_t));
    evenement[0x08] = 0x01;
    CGError appui = SLPSPostEventRecordTo(&processus, evenement);
    evenement[0x08] = 0x02;
    CGError relachement = SLPSPostEventRecordTo(&processus, evenement);
    return appui == kCGErrorSuccess && relachement == kCGErrorSuccess ? TopDockActivationFaite
                                                                     : TopDockActivationSansCle;
}

/// Numéro de fenêtre (CGWindowID) d'un élément d'accessibilité (fonction privée de HIServices), liée en
/// faible. Ne pas l'appeler directement : passer par `NumeroFenetreAX` (Swift), qui teste sa présence.
extern AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *identifier)
    __attribute__((weak_import));

/// Vrai si `_AXUIElementGetWindow` existe sur ce macOS.
static inline bool NumeroFenetreAXDisponible(void) {
    return &_AXUIElementGetWindow != NULL;
}

#endif
