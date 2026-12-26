// Bildprüfung im Halter — ruft das kleine Programm `bildpruefer` als Kind ("Nimmt der eingebaute Bildschirm noch Bilder
// an?") und macht aus seinem Ausgang über `Bildbefund.ausProzess` (TeilerKit) ein Urteil. Ohne AppKit.
//
// Vertrag: genau eine Ergebniszeile auf der Standardausgabe des Prüfers; Ausgang 0 + `LEBT…` · 2 + `EINGEFROREN…` ·
// alles andere (auch Signal, Frist, nicht startbar) ist UNBESTIMMT und lässt nie einen Lauf durchfallen.

import Foundation
import TeilerKit

/// Ein laufender Prüfer als Kind. Wer ihn startet, sammelt ihn auf JEDEM Ausgang wieder ein (`fertig`, `warte` oder
/// `abbrechen`) — sonst bliebe ein Zombie zurück.
final class Prueflauf {
    private let pid: pid_t
    private var lesefd: Int32
    private var leser = Zeilenleser()
    private var geliefert = false        // Ergebnis wurde einmal herausgegeben
    private var eingesammelt = false     // Kind ist beendet und abgeholt, Pipe geschlossen
    private var zeilen: [String] = []

    private init(pid: pid_t, lesefd: Int32) {
        self.pid = pid
        self.lesefd = lesefd
    }

    /// Ordner dieses Programms (dort liegt auch der Prüfer: `Teiler/build/` und `…/Contents/MacOS/`).
    static var pruefer: String {
        let eigener = Bundle.main.executablePath ?? CommandLine.arguments[0]
        return URL(fileURLWithPath: eigener).deletingLastPathComponent().appendingPathComponent("bildpruefer").path
    }

    /// nil = Prüfer fehlt neben dem eigenen Programm (oder ist nicht ausführbar oder nicht startbar).
    static func starte(sekunden: Double) -> Prueflauf? {
        let pfad = pruefer
        guard FileManager.default.isExecutableFile(atPath: pfad) else { return nil }

        var aus: [Int32] = [0, 0]
        guard pipe(&aus) == 0 else { return nil }

        var aktionen: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&aktionen)
        defer { posix_spawn_file_actions_destroy(&aktionen) }
        posix_spawn_file_actions_addopen(&aktionen, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&aktionen, aus[1], 1)
        posix_spawn_file_actions_addopen(&aktionen, 2, "/dev/null", O_WRONLY, 0)

        var attribute: posix_spawnattr_t?
        posix_spawnattr_init(&attribute)
        defer { posix_spawnattr_destroy(&attribute) }
        // Wie beim Dienst: Standardwirkung der Signale, keine Maske; SIGPIPE wird im Halter ignoriert (das erbt man
        // über exec), im Prüfer soll es wieder Standard sein.
        var standard = sigset_t()
        sigemptyset(&standard)
        for s in [SIGTERM, SIGALRM, SIGINT, SIGHUP, SIGPIPE] { sigaddset(&standard, s) }
        posix_spawnattr_setsigdefault(&attribute, &standard)
        var maske = sigset_t()
        sigemptyset(&maske)
        posix_spawnattr_setsigmask(&attribute, &maske)
        posix_spawnattr_setflags(&attribute, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

        let argv: [UnsafeMutablePointer<CChar>?] = [strdup(pfad), strdup("--sekunden"), strdup(String(sekunden)), nil]
        defer { for zeiger in argv { free(zeiger) } }
        var pid: pid_t = 0
        let ergebnis = posix_spawn(&pid, pfad, &aktionen, &attribute, argv, environ)
        close(aus[1])
        guard ergebnis == 0 else {
            meldeFehler("teiler-halter: Prüfer nicht startbar (posix_spawn \(ergebnis)): \(pfad)")
            close(aus[0])
            return nil
        }
        let flags = fcntl(aus[0], F_GETFL)
        _ = fcntl(aus[0], F_SETFL, flags | O_NONBLOCK)
        return Prueflauf(pid: pid, lesefd: aus[0])
    }

    /// Nicht blockierend. Liefert das Ergebnis genau EINMAL, sobald der Prüfer beendet ist; vorher und danach nil.
    func fertig() -> (zeile: String, befund: Bildbefund)? {
        guard !geliefert else { return nil }
        if !eingesammelt {
            leseVerfuegbares()
            var status: Int32 = 0
            let r = waitpid(pid, &status, WNOHANG)
            if r == 0 { return nil }
            if r < 0 && errno == EINTR { return nil }
            eingesammelt = true
            leseVerfuegbares()
            close(lesefd)
            lesefd = -1
            geliefert = true
            let code: Int32? = (r == pid) ? ausgang(status) : nil   // r < 0 (z. B. ECHILD): Status unbekannt
            return auswerten(code)
        }
        return nil
    }

    /// Fragt in 0,1-s-Schritten. Nach der Frist: abbrechen, Befund unbestimmt.
    func warte(hoechstens: Double) -> (zeile: String, befund: Bildbefund) {
        let ende = jetzt() + hoechstens
        while true {
            if let e = fertig() { return e }
            if geliefert { return ("", .unbestimmt("Ergebnis schon abgeholt")) }
            if jetzt() >= ende { break }
            warteKurz(0.1)
        }
        if let e = fertig() { return e }
        abbrechen()
        return ("", .unbestimmt("Prüfer nach \(sek(hoechstens)) nicht fertig — abgebrochen"))
    }

    /// SIGKILL und einsammeln. Tut nichts, wenn das Kind schon eingesammelt ist.
    func abbrechen() {
        guard !eingesammelt else { return }
        kill(pid, SIGKILL)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        eingesammelt = true
        geliefert = true
        if lesefd >= 0 { close(lesefd); lesefd = -1 }
    }

    // MARK: innen

    /// Prozess-Status von Hand lesen: durch Signal beendet → nil; sonst Ausgang.
    private func ausgang(_ status: Int32) -> Int32? {
        if status & 0x7f != 0 { return nil }
        return (status >> 8) & 0xff
    }

    private func auswerten(_ code: Int32?) -> (zeile: String, befund: Bildbefund) {
        let zeile = zeilen.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        return (zeile, Bildbefund.ausProzess(exitcode: code, zeile: zeile))
    }

    /// Liest alles, was ohne Warten in der Pipe liegt.
    private func leseVerfuegbares() {
        guard lesefd >= 0 else { return }
        while true {
            let n = lies(fd: lesefd, in: &leser)
            if n <= 0 { break }
        }
        while let z = leser.naechste() { zeilen.append(z) }
    }
}

/// Meldet das Ergebnis einer Prüfung: `BILD (<phase>): <Zeile>`; bei UNBESTIMMT zusätzlich eine `WARNUNG`-Zeile.
func meldeBildbefund(phase: String, _ ergebnis: (zeile: String, befund: Bildbefund)) {
    ausgabe("BILD (\(phase)): " + (ergebnis.zeile.isEmpty ? ergebnis.befund.wort : ergebnis.zeile))
    if case .unbestimmt(let grund) = ergebnis.befund {
        ausgabe("WARNUNG: BILD (\(phase)): unbestimmt — \(grund)")
    }
}
