// Bildpruefung.swift — ruft den Prüfer `bildpruefer`: „Nimmt der eingebaute Bildschirm noch neue Bilder an?“ (A3)
// Der Prüfer liegt neben dem App-Programm (Bündel: Contents/MacOS/, Entwicklung: .build/debug/), wie `teiler-halter`.
// Vertrag: genau eine Ergebniszeile; ausgewertet wird nur über `Bildbefund.ausProzess`. Fehlt der Prüfer, startet er
// nicht oder läuft er über die Frist, ist das Urteil UNBESTIMMT — das lässt nie etwas durchfallen.

import Foundation
import TeilerKit

@MainActor enum Bildpruefung {
    private static let frist: TimeInterval = 8

    /// Startet den Prüfer (`--sekunden 3 --groesse 16`), beendet ihn nach 8 s hart und ruft `fertig` GENAU EINMAL
    /// auf dem Hauptthread (Signal/Frist/nicht startbar → unbestimmt; die Zeile beginnt dann mit „WARNUNG:“).
    static func starte(_ fertig: @escaping @MainActor (_ zeile: String, _ befund: Bildbefund) -> Void) {
        let messung = Messung(fertig)
        guard let url = pfad() else {
            DispatchQueue.main.async { MainActor.assumeIsolated { messung.ende(zeile: "WARNUNG: Prüfer fehlt neben der App", exitcode: nil) } }
            return
        }
        let prozess = Process()
        let ausgabe = Pipe()
        prozess.executableURL = url
        prozess.arguments = ["--sekunden", "3", "--groesse", "16"]
        prozess.standardInput = FileHandle.nullDevice
        prozess.standardOutput = ausgabe
        prozess.standardError = FileHandle.nullDevice
        prozess.terminationHandler = { p in
            let daten = ausgabe.fileHandleForReading.readDataToEndOfFile()
            let zeile = String(decoding: daten, as: UTF8.self).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            let code: Int32? = p.terminationReason == .exit ? p.terminationStatus : nil
            DispatchQueue.main.async { MainActor.assumeIsolated { messung.ende(zeile: zeile, exitcode: code) } }
        }
        do { try prozess.run() } catch {
            prozess.terminationHandler = nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated { messung.ende(zeile: "WARNUNG: Prüfer nicht startbar (\(error.localizedDescription))", exitcode: nil) }
            }
            return
        }
        let pid = prozess.processIdentifier
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + frist, leeway: .milliseconds(50))
        timer.setEventHandler {
            MainActor.assumeIsolated {
                guard !messung.beendet else { return }
                kill(pid, SIGKILL)       // der terminationHandler sammelt den Prozess ein; `fertig` kommt jetzt, einmalig
                messung.ende(zeile: "WARNUNG: Prüfer nach \(Int(frist)) s hart beendet", exitcode: nil)
            }
        }
        messung.timer = timer
        timer.resume()
    }

    /// Hält `fertig` und sorgt dafür, dass es nur einmal läuft — Frist und Prozess-Ende können fast gleichzeitig kommen.
    @MainActor private final class Messung {
        private var fertig: (@MainActor (String, Bildbefund) -> Void)?
        var timer: DispatchSourceTimer?
        var beendet: Bool { fertig == nil }
        init(_ fertig: @escaping @MainActor (String, Bildbefund) -> Void) { self.fertig = fertig }

        func ende(zeile: String, exitcode: Int32?) {
            guard let f = fertig else { return }
            fertig = nil
            timer?.cancel(); timer = nil
            f(zeile, Bildbefund.ausProzess(exitcode: exitcode, zeile: zeile))
        }
    }

    /// `bildpruefer` liegt neben der App-Binärdatei.
    private static func pfad() -> URL? {
        guard let url = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("bildpruefer"),
              FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url
    }
}
