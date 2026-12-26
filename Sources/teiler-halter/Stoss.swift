// Stoss.swift — `teiler-halter stoss <Hauptbildschirm>` (plaene/schwarzer-kasten.md). Ohne AppKit, bis auf die Ereignispumpe.
//
// Nach einem Umzug kann die schwarze Unterlage der App „Bildschirmfreigabe“ auf einem falschen Bildschirm liegen. Die App baut sie neu,
// sobald irgendeine Spiegelung beginnt oder endet. Dafür legt dieser kurze Prozess EINEN Platzhalter an, lässt ihn 0,6 s den
// Hauptbildschirm spiegeln und gibt ihn gespiegelt frei. Kein anderer Bildschirm rückt dabei. (Spiegelte stattdessen ein Bereich, rückten
// die Nachbarn heran, und die App baute an der Ecke des Hauptbildschirms, 25.12.2026.)
// Eigener Prozess, weil im Halter schon Bildschirme abgefragt sind (Falle in GedachteBildschirme.swift).
// Ausgang 0 = gespiegelt und wieder weg, sonst 1. Den Erfolg prüft der Aufrufer.

import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

enum Stoss {

    static func laufen(_ argumente: [String]) -> Never {
        guard argumente.count == 1, let haupt = CGDirectDisplayID(argumente[0]) else { abbruch("stoss braucht die ID des Hauptbildschirms") }
        signal(SIGTERM, SIG_DFL)
        signal(SIGALRM, SIG_DFL)
        signaleFreigeben()
        alarm(20)   // unter Last gemessen 8,5 s (25.12.2026)
        let beginn = jetzt()

        // Vor dem Anlegen KEINE Bildschirmabfrage — deshalb kommt der Hauptbildschirm als Angabe.
        let punkte = CGSize(width: 853, height: 1440), pixel = CGSize(width: 1706, height: 2880)
        let gedachte = GedachteBildschirme()
        let platzhalter: CGDirectDisplayID
        do {
            platzhalter = try gedachte.anlegen([.init(nummer: 9, punkte: punkte, pixel: pixel, faktor: 2, bildrate: 60,
                                                      millimeter: CGSize(width: pixel.width * 0.1165, height: pixel.height * 0.1165),
                                                      ursprung: .zero)],
                                               produkt: Kennung.produktPlatzhalter, name: "Platzhalter")[9]!
        } catch {
            Protokoll.schreibe("stoss: \(error)")
            exit(1)
        }
        Ereignispumpe.einschalten()
        let hindernis = spiegle(platzhalter, von: haupt)
        gedachte.freigeben(nummer: 9)

        let frist = jetzt() + 3
        var weg = false
        while !weg, jetzt() < frist {
            Ereignispumpe.warte(0.05)
            weg = online().map { !$0.contains(platzhalter) } ?? false
        }
        // Der Fensterdienst räumt nach dem Verschwinden noch bis 0,4 s; endet der Prozess vorher, steht das Bild.
        Anordnung.pause(1, warte: Ereignispumpe.warte)
        Protokoll.schreibe("stoss: " + (hindernis ?? "Platzhalter \(platzhalter) spiegelte \(haupt)") + (weg ? ", weg" : ", NOCH DA")
                           + " nach \(sek(jetzt() - beginn))")
        exit(hindernis == nil && weg ? 0 : 1)
    }

    /// nil = 0,6 s gespiegelt, sonst der Grund; freigegeben wird danach in jedem Fall.
    private static func spiegle(_ platzhalter: CGDirectDisplayID, von haupt: CGDirectDisplayID) -> String? {
        guard Anordnung.warteAktiv([platzhalter], hoechstens: 3, warte: Ereignispumpe.warte) else { return "Platzhalter nicht aktiv" }
        guard !Dienst.gesperrt() else { return "gesperrt" }
        guard CGMainDisplayID() == haupt else { return "Hauptbildschirm ist \(CGMainDisplayID()) statt \(haupt)" }
        func echte() -> [CGDirectDisplayID: CGRect]? {
            online().map { ids in Dictionary(ids.filter { $0 != platzhalter }.map { ($0, CGDisplayBounds($0)) }, uniquingKeysWith: { a, _ in a }) }
        }
        guard let vorher = echte() else { return "Bildschirme nicht lesbar" }
        do {
            try Anordnung.spiegeln(platzhalter, von: haupt)
        } catch {
            return "\(error)"
        }
        let bis = jetzt() + 0.6
        while jetzt() < bis {
            Ereignispumpe.warte(0.1)
            if let nun = echte(), nun != vorher { return "echte Bildschirme verändert: \(nun)" }
        }
        return CGDisplayMirrorsDisplay(platzhalter) == haupt ? nil : "Spiegelung nicht bestätigt"
    }

    /// Angeschlossene Bildschirme, auch gespiegelte (sie fehlen in der aktiven Liste). nil = nicht lesbar oder leer.
    private static func online() -> [CGDirectDisplayID]? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 64), anzahl: UInt32 = 0
        guard CGGetOnlineDisplayList(64, &ids, &anzahl) == .success, anzahl > 0 else { return nil }
        return Array(ids.prefix(Int(anzahl)))
    }
}
