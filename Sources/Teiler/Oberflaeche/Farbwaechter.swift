// Farbwaechter.swift — Farbverzeichnis-Wächter (Bauplan Teil D). Beim Start: gemerkte Bildschirme zählen, Last und Fäden der
// Farbdienste messen (Last zweimal im Abstand von 60 s), alles ins Protokoll und in einen Verlauf (UserDefaults „farbverlauf“,
// letzte 30 Einträge). Er misst und schreibt nur mit: kein Hinweis im Fenster, nichts mit Administratorrechten.
//
// „Keine Teilung dazwischen“ ohne Eingriff in die Sitzung: `AppSteuerung.aktualisieren()` meldet jede Zustandsänderung der Sitzung
// über `sitzungGeaendert()` (die Sitzung ruft `aenderung` bei jedem Wechsel des Zustands). Ein Lastpaar gilt nur, wenn die
// Sitzung bei der ersten und bei der zweiten Messung `.aus` war UND dazwischen keine Änderung gemeldet wurde.
import Foundation
import TeilerKit
import TeilerSystem

@MainActor final class Farbwaechter {
    static let gemeinsam = Farbwaechter()

    private static let verlaufSchluessel = "farbverlauf"
    private static let verlaufLaenge = 30
    private static let abstand: UInt64 = 60_000_000_000      // 60 s

    private var zustandWarAus: (() -> Bool)?
    private var aenderungSeitMessung = false
    private var gestartet = false

    /// Aus `AppSteuerung.starten()`: `istAus` fragt den Zustand der Sitzung.
    func starten(istAus: @escaping () -> Bool) {
        guard !gestartet else { return }
        gestartet = true
        zustandWarAus = istAus
        Task { await messen() }
    }

    /// Von `AppSteuerung.aktualisieren()` bei jeder Änderung der Sitzung gerufen.
    func sitzungGeaendert() { aenderungSeitMessung = true }

    private func messen() async {
        let zahl = await Farbverzeichnis.imHintergrund { Farbverzeichnis.zaehlen() }
        aenderungSeitMessung = false
        let aus1 = zustandWarAus?() ?? false
        let last1 = await Farbverzeichnis.imHintergrund { Farbverzeichnis.last() }
        let faeden = await Farbverzeichnis.imHintergrund { Farbverzeichnis.faeden() }
        let datum = Date()
        Protokoll.schreibe("Farben: \(text(zahl, "gemerkte Bildschirme")) · Last der Farbdienste \(prozent(last1)) · \(text(faeden, "Fäden"))")
        verlaufEintragen(datum: datum, zahl: zahl, last1: last1, last2: nil, faeden: faeden, paarGilt: nil)

        try? await Task.sleep(nanoseconds: Self.abstand)
        let last2 = await Farbverzeichnis.imHintergrund { Farbverzeichnis.last() }
        let aus2 = zustandWarAus?() ?? false
        let paarGilt = aus1 && aus2 && !aenderungSeitMessung
        if paarGilt {
            Protokoll.schreibe("Farben: Last nach 60 s \(prozent(last2)) (erste \(prozent(last1)); keine Teilung dazwischen)")
        } else {
            Protokoll.schreibe("Farben: Last nach 60 s \(prozent(last2)) — Paar zählt nicht, zwischen den Messungen lief eine Teilung")
        }
        verlaufEintragen(datum: datum, zahl: zahl, last1: last1, last2: last2, faeden: faeden, paarGilt: paarGilt)
    }

    // MARK: Verlauf

    private func verlaufEintragen(datum: Date, zahl: Int?, last1: Double?, last2: Double?, faeden: Int?, paarGilt: Bool?) {
        var eintrag: [String: Any] = ["datum": ISO8601DateFormatter().string(from: datum)]
        if let z = zahl { eintrag["zahl"] = z }
        if let l = last1 { eintrag["last1"] = l }
        if let l = last2 { eintrag["last2"] = l }
        if let f = faeden { eintrag["faeden"] = f }
        if let g = paarGilt { eintrag["paarGilt"] = g }
        var liste = UserDefaults.standard.array(forKey: Self.verlaufSchluessel) as? [[String: Any]] ?? []
        if let letzter = liste.last, letzter["datum"] as? String == eintrag["datum"] as? String { liste.removeLast() }   // zweiter Schritt ersetzt den ersten
        liste.append(eintrag)
        UserDefaults.standard.set(Array(liste.suffix(Self.verlaufLaenge)), forKey: Self.verlaufSchluessel)
    }

    private func text(_ wert: Int?, _ name: String) -> String { wert.map { "\($0) \(name)" } ?? "\(name) unbekannt" }
    private func prozent(_ wert: Double?) -> String { wert.map { String(format: "%.1f %%", $0) } ?? "unbekannt" }
}
