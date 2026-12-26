// Selbstwaechter.swift — beendet die App selbst, wenn ihr Hauptthread hängt (Aufgabe G).
//
// Der Puls-Takt der Halterverbindung (Hauptwarteschlange, je 0,5 s) setzt hier einen Zeitstempel. Ein eigener Zeitgeber auf
// einer Hintergrund-Warteschlange prüft ab „bereit“ je 0,5 s: Ist der Stempel älter als 5 s, steht der Hauptthread —
// dann `_exit(1)`. Der Halter sieht danach EOF auf seiner Eingabe, räumt selbst ab (echte Bildschirme zurück) und endet;
// macOS entfernt die Bereiche (ohne Rückweg im Plan endet er sofort, macOS stellt alles zurück).
// Vor „bereit“ läuft der Wächter nicht (dort schützt der `alarm` des Halters).

import Foundation
import TeilerKit

final class Selbstwaechter: @unchecked Sendable {
    /// Ältester erlaubter Stempel (Sekunden).
    static let grenze: TimeInterval = 5

    private let sperre = NSLock()
    private var stempelZeit: TimeInterval = 0
    private var zeitgeber: DispatchSourceTimer?
    private let warteschlange = DispatchQueue(label: "Teiler.Selbstwaechter", qos: .userInteractive)

    /// Startet die Prüfung (mehrfacher Aufruf: nichts). Setzt sofort einen frischen Stempel.
    func starte() {
        sperre.lock()
        guard zeitgeber == nil else { sperre.unlock(); return }
        stempelZeit = ProcessInfo.processInfo.systemUptime
        let t = DispatchSource.makeTimerSource(queue: warteschlange)
        zeitgeber = t
        sperre.unlock()
        t.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.pruefe() }
        t.resume()
        Protokoll.schreibe("Selbstwächter: an (Grenze \(Int(Self.grenze)) s)")
    }

    /// Lebenszeichen des Hauptthreads (vom Puls-Takt). Aus jedem Thread.
    func stempel() {
        sperre.lock()
        stempelZeit = ProcessInfo.processInfo.systemUptime
        sperre.unlock()
    }

    /// Beendet die Prüfung. Mehrfach und aus jedem Thread aufrufbar.
    func stoppe() {
        sperre.lock()
        let t = zeitgeber
        zeitgeber = nil
        sperre.unlock()
        if let t {
            t.cancel()
            Protokoll.schreibe("Selbstwächter: aus")
        }
    }

    private func pruefe() {
        sperre.lock()
        let aktiv = zeitgeber != nil
        let alter = ProcessInfo.processInfo.systemUptime - stempelZeit
        sperre.unlock()
        guard aktiv, alter > Self.grenze else { return }
        Protokoll.schreibe("Selbstwächter: Hauptthread steht seit \(String(format: "%.1f", alter)) s — App beendet sich (_exit). "
                           + "Der Halter sieht EOF, räumt ab und endet; macOS stellt zurück.")
        _exit(1)
    }
}
