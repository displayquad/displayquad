// Kurzbefehl.swift — ruft den mitgelieferten Kurzbefehl „DisplayQuad“ aus Apples App Kurzbefehle (plaene/ohne-warnseite.md, Baustein K/F).
// Er stellt Fenster; DisplayQuad selbst braucht dafür keine Erlaubnis. Gebaut wird er von `werkzeuge/kurzbefehl-bauen.py`.
import Foundation
import TeilerKit

enum Kurzbefehl {
    static let name = "DisplayQuad"

    /// Ein Aufruf nach dem anderen. `Fensterwaechter.ordne` läuft ganz darauf: Die Lage muss beim Start des Aufrufs frisch sein.
    static let warteschlange = DispatchQueue(label: "Teiler.Kurzbefehl", qos: .userInitiated)

    private static let sperre = NSLock()
    private static let merker = "kurzbefehlDa"
    /// Unter `sperre`. Überdauert das Programm-Ende: Antwortet `shortcuts` beim Anmelden noch langsam, öffnete sich sonst das Fenster.
    nonisolated(unsafe) private static var letzteAntwort = UserDefaults.standard.bool(forKey: merker)

    /// Steht der Kurzbefehl in der App Kurzbefehle? Fragt `shortcuts list`, blockiert höchstens 0,5 s; bei Zeitüberschreitung gilt
    /// die letzte Antwort. Aus jedem Thread.
    static func vorhanden() -> Bool {
        let rohr = Pipe(), ende = jetzt() + 0.45
        let ausgang = starte(["list"], ausgabe: rohr, nachfrist: 0.05) { jetzt() < ende }
        try? rohr.fileHandleForWriting.close()   // sonst käme das Ende der Ausgabe nie an
        sperre.lock()
        defer { sperre.unlock() }
        if ausgang == 0 {
            let text = String(decoding: rohr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let da = text.components(separatedBy: "\n").contains(name)
            if da != letzteAntwort { UserDefaults.standard.set(da, forKey: merker) }
            letzteAntwort = da
        }
        return letzteAntwort
    }

    /// Leerlauf (`{}`) vor dem ersten Eingriff: true = der Kurzbefehl lief bis `bis` (fester Zeitpunkt, `systemUptime`) ohne Fehler durch.
    static func probe(darf: @escaping @Sendable () -> Bool, bis: TimeInterval) async -> Bool {
        await withCheckedContinuation { fortsetzung in
            warteschlange.async { fortsetzung.resume(returning: laufe([:], darf: darf, bis: bis) == 0) }
        }
    }

    /// Ein Aufruf, höchstens 5 s. Nur auf `warteschlange`. Wird `darf` falsch oder ist `bis` erreicht, endet er sofort: Danach bewegt
    /// sich nichts mehr. Rückgabe: Ausgang von `shortcuts`, nil = nicht gestartet oder abgebrochen.
    @discardableResult
    static func laufe(_ eintraege: [String: Kurzbefehleingabe.Eintrag], darf: () -> Bool, bis: TimeInterval) -> Int32? {
        dispatchPrecondition(condition: .onQueue(warteschlange))
        _ = altlasten
        let beginn = jetzt(), ende = min(beginn + 5, bis)
        // Die Datei enthält Fenstertitel: nur für den Nutzer lesbar, gleich danach weg.
        let datei = FileManager.default.temporaryDirectory.appendingPathComponent("\(vorsatz)\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: datei) }
        guard let inhalt = try? JSONSerialization.data(withJSONObject: eintraege.mapValues(\.json)),
              FileManager.default.createFile(atPath: datei.path, contents: inhalt, attributes: [.posixPermissions: 0o600]) else {
            Protokoll.schreibe("Kurzbefehl: Eingabedatei nicht schreibbar")
            return nil
        }
        let ausgang = starte(["run", name, "--input-path", datei.path], ausgabe: FileHandle.nullDevice, nachfrist: 0.3) {
            darf() && jetzt() < ende
        }
        Protokoll.schreibe(String(format: "Kurzbefehl: %d Einträge, %@, %.2f s", eintraege.count,
                                  ausgang.map { "Ausgang \($0)" } ?? "abgebrochen oder nicht gestartet", jetzt() - beginn))
        return ausgang
    }

    // MARK: -

    private static let vorsatz = "displayquad-ziele-"

    /// Beim ersten Gebrauch: Eingabedateien löschen, die ein Absturz mitten im Aufruf liegen ließ.
    private static let altlasten: Void = {
        let ort = FileManager.default.temporaryDirectory
        for n in (try? FileManager.default.contentsOfDirectory(atPath: ort.path)) ?? [] where n.hasPrefix(vorsatz) {
            try? FileManager.default.removeItem(at: ort.appendingPathComponent(n))
        }
    }()

    private static func jetzt() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Startet `shortcuts`, wenn `offen()` unmittelbar davor gilt, und beendet es, sobald es nicht mehr gilt (Blick alle 20 ms);
    /// reagiert es nicht binnen `nachfrist`, hart. nil = nicht gestartet oder abgebrochen.
    private static func starte(_ argumente: [String], ausgabe: Any, nachfrist: TimeInterval, solange offen: () -> Bool) -> Int32? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = argumente
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = ausgabe
        p.standardError = FileHandle.nullDevice
        guard offen(), (try? p.run()) != nil else { return nil }
        while p.isRunning {
            guard offen() else {
                p.terminate()
                let schluss = jetzt() + nachfrist
                while p.isRunning, jetzt() < schluss { usleep(5_000) }
                if p.isRunning { kill(p.processIdentifier, SIGKILL) }
                return nil
            }
            usleep(20_000)
        }
        return p.terminationStatus
    }
}
