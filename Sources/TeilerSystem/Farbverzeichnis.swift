// Farbverzeichnis — liest, wie voll das Geräteverzeichnis der Farbverwaltung (ColorSync) ist, und wie stark die
// Farbdienste gerade arbeiten. Nur lesen, nichts ändern, nichts mit Administratorrechten (Bauplan Teil D).
// Alle Funktionen blockieren kurz (ColorSync-Aufruf bzw. `ps`) — NICHT auf dem Hauptfaden rufen;
// `imHintergrund` führt sie auf einer eigenen Warteschlange aus.

import ColorSync
import Foundation
import TeilerKit

public enum Farbverzeichnis {
    /// Programmnamen der beiden Farbdienste (`ps` zeigt sie mit vollem Pfad, verglichen wird der letzte Teil).
    public static let dienste = ["colorsync.displayservices", "colorsyncd"]

    /// Anzahl der gemerkten Bildschirm-Geräte (verschiedene Kennungen der Geräteklasse „Bildschirm“, wie
    /// `werkzeuge/farbgeraete.swift`). nil, wenn ColorSync gar nichts geliefert hat.
    public static func zaehlen() -> Int? {
        final class Sammler { var kennungen = Set<String>(); var gesehen = 0 }
        let sammler = Sammler()
        ColorSyncIterateDeviceProfiles({ info, kontext in
            guard let info = info, let kontext = kontext else { return true }
            let s = Unmanaged<Sammler>.fromOpaque(kontext).takeUnretainedValue()
            s.gesehen += 1
            let d = info as NSDictionary as! [String: Any]
            let klasse = d[kColorSyncDeviceClass.takeUnretainedValue() as String] as? String
            if klasse == (kColorSyncDisplayDeviceClass.takeUnretainedValue() as String) {
                s.kennungen.insert("\(d[kColorSyncDeviceID.takeUnretainedValue() as String] ?? "?")")
            }
            return true
        }, Unmanaged.passUnretained(sammler).toOpaque())
        return sammler.gesehen == 0 ? nil : sammler.kennungen.count
    }

    /// Summierte CPU-Last (Prozent, wie `ps` sie meldet) beider Farbdienste; nil, wenn nicht lesbar.
    public static func last() -> Double? {
        guard let aus = ps(["-A", "-o", "pid=,pcpu=,comm="]) else { return nil }
        return Farbregel.lastAusPs(aus, namen: dienste)?.last
    }

    /// Summe der Fäden beider Farbdienste (`ps -M -p <Nummer>`); nil, wenn nicht lesbar. Nur für Verlauf und Protokoll.
    public static func faeden() -> Int? {
        guard let aus = ps(["-A", "-o", "pid=,pcpu=,comm="]), let l = Farbregel.lastAusPs(aus, namen: dienste) else { return nil }
        var summe = 0
        for pid in l.pids {
            guard let m = ps(["-M", "-p", "\(pid)"]), let n = Farbregel.faedenAusPsM(m) else { return nil }
            summe += n
        }
        return summe
    }

    /// Führt `arbeit` auf einer Hintergrund-Warteschlange aus und liefert das Ergebnis.
    public static func imHintergrund<T: Sendable>(_ arbeit: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { weiter in
            DispatchQueue.global(qos: .utility).async { weiter.resume(returning: arbeit()) }
        }
    }

    private final class Gelesen: @unchecked Sendable { var daten = Data() }

    /// `/bin/ps` (setuid root, sieht auch die Dienste von root) mit Zeitgrenze 5 s; nil bei Fehler.
    private static func ps(_ argumente: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = argumente
        let rohr = Pipe()
        p.standardOutput = rohr
        p.standardError = FileHandle.nullDevice
        // Eine gemeinsame Frist von 5 s für Lesen UND Prozessende; danach wird beendet und nil geliefert.
        let beendet = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in beendet.signal() }
        do { try p.run() } catch { return nil }
        let speicher = Gelesen()
        let leser = DispatchGroup()
        leser.enter()
        DispatchQueue.global(qos: .utility).async { speicher.daten = rohr.fileHandleForReading.readDataToEndOfFile(); leser.leave() }
        let ende = DispatchTime.now() + 5
        if beendet.wait(timeout: ende) == .timedOut { p.terminate(); return nil }
        if leser.wait(timeout: ende) == .timedOut { return nil }
        guard p.terminationStatus == 0 else { return nil }
        return String(decoding: speicher.daten, as: UTF8.self)
    }
}
