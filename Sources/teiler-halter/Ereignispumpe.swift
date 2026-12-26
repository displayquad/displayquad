// Ereignispumpe — Teil Z4 (Einzelabbau wirksam). Die EINZIGE Datei des Halters mit AppKit.
//
// Gemessen 10.12.2026 (Zweig probe-weg): Ohne AppKit-Ereignisse sieht der Halter-Prozess das Verschwinden eines freigegebenen
// gedachten Bildschirms nie in `CGGetActiveDisplayList`; mit `NSApplication` und `nextEvent` nach ~0,4 s. Deshalb schaltet
// `Dienst` die Pumpe vor jedem Freigeben und vor jedem Blick auf den Bestand ein (nie vor dem Anlegen — da darf keine
// Bildschirmfunktion laufen) und wartet darüber.
// Nichts auf stdout (dort läuft die JSON-Leitung zur App); Meldungen nur ins Protokoll.

import AppKit
import Foundation
import TeilerKit

enum Ereignispumpe {

    private static var an = false

    /// Mehrfach rufen ist harmlos. `NSApplication` anlegen, ohne Dock-Symbol und Menü (`.prohibited`), und starten. Das Ergebnis von
    /// `setActivationPolicy` geht nur ins Protokoll — die Pumpe läuft auch, wenn es `false` ist.
    static func einschalten() {
        guard !an else { return }
        an = true
        let app = NSApplication.shared
        let ok = app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        Protokoll.schreibe("dienst: Ereignispumpe an (setActivationPolicy(.prohibited) \(ok ? "ja" : "nein"))")
    }

    /// Wartet `sekunden` und arbeitet dabei AppKit-Ereignisse ab (`nextEvent` bis zur Frist, dann `sendEvent`).
    static func warte(_ sekunden: TimeInterval) {
        let bis = Date(timeIntervalSinceNow: max(0, sekunden))
        while Date() < bis {
            if let ereignis = NSApp.nextEvent(matching: .any, until: bis, inMode: .default, dequeue: true) {
                NSApp.sendEvent(ereignis)
            }
        }
    }
}
