// Gedachte Bildschirme (CGVirtualDisplay) anlegen — Schritt 0b1. Ohne AppKit.
//
// Falle (go-macos, macOS 26.6.2): Fragt der Prozess VOR dem Anlegen irgendetwas über Bildschirme ab, bleibt
// CGDisplayCopyAllDisplayModes für den neuen Bildschirm in diesem Prozess dauerhaft leer. Deshalb ruft `anlegen`
// vor und während des Anlegens KEINE CG-Bildschirmfunktion — auch nicht fürs Protokoll.
// Ein gedachter Bildschirm verschwindet mit dem Prozess-Ende — oder vorher über `freigeben(nummer:)` (Teil Z2).

import CoreGraphics
import Foundation
import TeilerBruecke
import TeilerKit

public enum GedachteBildschirmeFehler: Error, Equatable, CustomStringConvertible {
    case nichtVerfuegbar                       // private Klassen fehlen
    case ungueltigerPlan(String)               // Werte im Plan unbrauchbar — geprüft, bevor irgendetwas angelegt wird
    case anlegenFehlgeschlagen(nummer: Int, grund: String)

    public var description: String {
        switch self {
        case .nichtVerfuegbar:
            return "gedachte Bildschirme nicht verfügbar (private Klasse CGVirtualDisplay fehlt)"
        case .ungueltigerPlan(let text):
            return "Plan ungültig: \(text)"
        case .anlegenFehlgeschlagen(let nummer, let grund):
            return "Bereich \(nummer) ließ sich nicht anlegen: \(grund)"
        }
    }
}

public final class GedachteBildschirme {
    /// Hält die Brücken-Objekte; die Bildschirme selbst hält die Brücke ohnehin bis zum Prozess-Ende (oder `freigeben`) fest.
    private var angelegt: [Int: TLGedachterBildschirm] = [:]

    public init() {}

    /// Bereichsnummer → Bildschirm-ID aller angelegten, noch nicht freigegebenen Bereiche — auch wenn `anlegen` mittendrin warf.
    public var ids: [Int: CGDirectDisplayID] { angelegt.mapValues(\.displayID) }

    /// Legt ALLE Bereiche an, bevor irgendeine CG-Bildschirmfunktion gerufen wird (auch nicht im Protokoll).
    /// Liefert Bereichsnummer → Bildschirm-ID. Schlägt ein Bereich fehl, wird geworfen; schon angelegte Bereiche
    /// bleiben bestehen und stehen in `ids`; der Aufrufer gibt sie frei.
    ///
    /// `pause` (Sekunden, Vorgabe 0 = alle auf einmal wie bisher): Wartezeit vor jedem Bereich außer dem ersten, damit der
    /// Aufbau einzeln läuft. Messung 10.12.2026, 12 Bereiche: auf einmal ≈ 3 s Standbild am MacBook-Bildschirm, einzeln mit
    /// 1,0 s Pause 0 s; 9 Bereiche (Messbank, 10.12.2026 abends) mit 0,5 s Pause ebenfalls ohne Stillstand — der Halter nimmt 0,5 s. Die Pause ist ein bloßes `Thread.sleep` — keine Ereignisschleife und keine Bildschirmabfrage
    /// dazwischen (siehe Falle im Dateikopf). Geprüft wird sie vor dem ersten Anlegen: endlich, 0 … 5 s.
    public func anlegen(_ neu: [Halterplan.Neu], produkt: UInt32, name: String,
                        pause: Double = 0) throws -> [Int: CGDirectDisplayID] {
        guard TLGedachterBildschirm.verfuegbar() else { throw GedachteBildschirmeFehler.nichtVerfuegbar }
        guard pause.isFinite, pause >= 0, pause <= 5 else {
            throw GedachteBildschirmeFehler.ungueltigerPlan("Pause \(pause) s außerhalb 0…5 s")
        }

        // Erst den ganzen Plan prüfen, dann anlegen — so bleibt bei einem Planfehler nichts halb angelegt.
        guard !neu.isEmpty else { throw GedachteBildschirmeFehler.ungueltigerPlan("keine Bereiche") }
        var nummern = Set<Int>()
        for eintrag in neu {
            guard (1...41).contains(eintrag.nummer) else {   // die Seriennummer trägt nur Nummern 1…41 (Kennung.seriennummer)
                throw GedachteBildschirmeFehler.ungueltigerPlan("Bereichsnummer \(eintrag.nummer) außerhalb 1…41")
            }
            guard nummern.insert(eintrag.nummer).inserted else {
                throw GedachteBildschirmeFehler.ungueltigerPlan("Bereichsnummer \(eintrag.nummer) doppelt")
            }
            guard angelegt[eintrag.nummer] == nil else {
                throw GedachteBildschirmeFehler.ungueltigerPlan("Bereich \(eintrag.nummer) ist schon angelegt")
            }
            guard eintrag.faktor == 1 || eintrag.faktor == 2 else {
                throw GedachteBildschirmeFehler.ungueltigerPlan("Bereich \(eintrag.nummer): Faktor \(eintrag.faktor)")
            }
            guard let _ = ganzzahl(eintrag.pixel.width), let _ = ganzzahl(eintrag.pixel.height),
                  eintrag.pixel.width >= 1, eintrag.pixel.height >= 1 else {
                throw GedachteBildschirmeFehler.ungueltigerPlan("Bereich \(eintrag.nummer): Pixel \(eintrag.pixel)")
            }
            guard eintrag.punkte.width * CGFloat(eintrag.faktor) == eintrag.pixel.width,
                  eintrag.punkte.height * CGFloat(eintrag.faktor) == eintrag.pixel.height else {
                throw GedachteBildschirmeFehler.ungueltigerPlan(
                    "Bereich \(eintrag.nummer): Punkte \(eintrag.punkte) × \(eintrag.faktor) ≠ Pixel \(eintrag.pixel)")
            }
            guard eintrag.bildrate.isFinite, eintrag.bildrate >= 0 else {
                throw GedachteBildschirmeFehler.ungueltigerPlan("Bereich \(eintrag.nummer): Bildrate \(eintrag.bildrate)")
            }
        }

        var ergebnis: [Int: CGDirectDisplayID] = [:]
        for eintrag in neu.sorted(by: { $0.nummer < $1.nummer }) {
            if pause > 0, !ergebnis.isEmpty { Thread.sleep(forTimeInterval: pause) }   // vor jedem Bereich außer dem ersten
            let breite = ganzzahl(eintrag.pixel.width)!
            let hoehe = ganzzahl(eintrag.pixel.height)!
            let bildrate = eintrag.bildrate > 0 ? eintrag.bildrate : 60
            let serie = Kennung.seriennummer(nummer: eintrag.nummer)
            // Modus = PUNKTGRÖSSE, maxPixel = Pixel; hiDPI bei Faktor 2 → macOS bietet dazu den Retina-Modus an (Punkte mit
            // doppelt so vielen Pixeln) und schaltet ihn nicht selbst ein. Gemessen am 05.12.2026 (M0a, macOS 27.2.1): Mit
            // Modus = Pixelgröße fehlt genau dieser Modus in der Liste — sein Retina-Gegenstück läge über maxPixel.
            let punktBreite = ganzzahl(eintrag.punkte.width)!
            let punktHoehe = ganzzahl(eintrag.punkte.height)!
            guard let bildschirm = TLGedachterBildschirm(
                mitName: "\(name) \(eintrag.nummer)",
                modusBreite: punktBreite, modusHoehe: punktHoehe,
                maxPixelBreite: breite, maxPixelHoehe: hoehe,
                hiDPI: eintrag.faktor == 2, bildrate: bildrate,
                produkt: produkt, seriennummer: serie, millimeter: eintrag.millimeter)
            else {
                let grund = TLGedachterBildschirm.letzterFehler ?? "unbekannt"
                Protokoll.schreibe("anlegen: Bereich \(eintrag.nummer) fehlgeschlagen: \(grund)")
                throw GedachteBildschirmeFehler.anlegenFehlgeschlagen(nummer: eintrag.nummer, grund: grund)
            }
            angelegt[eintrag.nummer] = bildschirm
            ergebnis[eintrag.nummer] = bildschirm.displayID
        }
        // Protokoll erst NACH dem Anlegen aller Bereiche und nur mit Werten aus dem Plan / der Brücke.
        let zeilen = ergebnis.keys.sorted().map { nummer -> String in
            let eintrag = neu.first { $0.nummer == nummer }!
            return "Bereich \(nummer) → ID \(ergebnis[nummer]!) (\(Int(eintrag.pixel.width))×\(Int(eintrag.pixel.height)) Px, Faktor \(eintrag.faktor))"
        }
        Protokoll.schreibe("angelegt" + (pause > 0 ? " (einzeln, Pause \(pause) s)" : "") + ": " + zeilen.joined(separator: "; "))
        return ergebnis
    }

    /// Teil Z2 (Abbau einzeln): lässt den Bildschirm des Bereichs los (Brücke `freigeben`) und liefert seine ID, oder nil,
    /// wenn der Bereich nicht (mehr) angelegt ist. Zweimal aufrufen ist harmlos. Ob er verschwunden ist, prüft der Aufrufer.
    @discardableResult
    public func freigeben(nummer: Int) -> CGDirectDisplayID? {
        guard let bildschirm = angelegt.removeValue(forKey: nummer) else { return nil }
        bildschirm.freigeben()
        return bildschirm.displayID
    }

    /// Ganzzahliger Wert in 1…UInt32.max, sonst nil.
    private func ganzzahl(_ wert: CGFloat) -> UInt32? {
        guard wert.isFinite, wert == wert.rounded(), wert >= 0, wert <= CGFloat(UInt32.max) else { return nil }
        return UInt32(wert)
    }
}
