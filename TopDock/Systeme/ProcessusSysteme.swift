import Darwin

/// Heure de lancement d'un processus : avec son numéro, elle distingue un processus relancé qui aurait
/// repris le même numéro (groupes de fenêtres gardés d'un lancement de Top Dock à l'autre).
protocol Processus: Sendable {
    /// Microsecondes depuis 1970, ou `nil` si le processus n'existe pas.
    func lancement(_ pid: pid_t) -> UInt64?
}

struct ProcessusSysteme: Processus {
    func lancement(_ pid: pid_t) -> UInt64? {
        var info = proc_bsdinfo()
        let taille = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, taille) == taille else { return nil }
        return info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }
}
