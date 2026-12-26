// Einstieg der App „Teiler“ (Aufgabe G): Menüleisten-App ohne Dock-Symbol.
// Schreiben in eine geschlossene Pipe (Halter weg) liefert einen Fehler statt SIGPIPE.
import AppKit
import TeilerKit

// Abnahmebild des Fensters (Attrappe, keine Sitzung): vor allem anderen, endet immer hier (falsche Argumente: Ausgang 2).
if CommandLine.arguments.contains("--fensterbild") {
    #if DEBUG
    exit(MainActor.assumeIsolated { Fensterbild.ausfuehren(CommandLine.arguments) })
    #else
    FileHandle.standardError.write(Data("--fensterbild gibt es nur in der Debug-Bauart.\n".utf8))
    exit(2)
    #endif
}

signal(SIGPIPE, SIG_IGN)

/// App-Ende nur über das Ende der Teilung: läuft eine, wird sie erst beendet (`.terminateLater`), dann `reply(true)`.
@MainActor final class AppDelegat: NSObject, NSApplicationDelegate {
    private let sitzung: Sitzung
    var erneutGeoeffnet: (() -> Void)?
    init(sitzung: Sitzung) { self.sitzung = sitzung }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        sitzung.vorAppEnde()
    }

    /// Erneutes Öffnen der laufenden App: Fenster zeigen (ohne Dock-Symbol passierte sonst sichtbar nichts).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        erneutGeoeffnet?()
        return false
    }
}

let startparameter = Startparameter.lies(Array(CommandLine.arguments.dropFirst()))

MainActor.assumeIsolated {
    Protokoll.schreibe("App: Start — Argumente \(CommandLine.arguments.dropFirst().joined(separator: " "))")
    let protokolluhr = Protokollpflege.starten()
    let app = NSApplication.shared
    let sitzung = Sitzung(start: startparameter)
    let delegat = AppDelegat(sitzung: sitzung)
    app.delegate = delegat                       // schwacher Verweis — `delegat` lebt bis zum Ende von app.run()
    let steuerung = AppSteuerung(sitzung: sitzung)
    delegat.erneutGeoeffnet = { [weak steuerung] in steuerung?.fensterZeigen() }
    steuerung.starten(probe: startparameter.istProbe)
    sitzung.nachDemStart()
    app.run()
    withExtendedLifetime((delegat, steuerung, protokolluhr)) {}
}
